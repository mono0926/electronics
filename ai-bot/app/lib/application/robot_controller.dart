import 'dart:async';

import 'package:ai_bot_app/data/ble_robot_service.dart';
import 'package:ai_bot_app/data/dual_camera_service.dart';
import 'package:ai_bot_app/data/gemini_live_protocol.dart';
import 'package:ai_bot_app/data/gemini_live_service.dart';
import 'package:ai_bot_app/data/live_audio_service.dart';
import 'package:ai_bot_app/data/settings_repository.dart';
import 'package:ai_bot_app/domain/ble_protocol.dart';
import 'package:ai_bot_app/domain/motion_controller.dart';
import 'package:ai_bot_app/domain/robot_state.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

final bleServiceProvider = Provider<BleRobotService>((ref) {
  final svc = BleRobotService();
  ref.onDispose(() => unawaited(svc.dispose()));
  return svc;
});

final dualCameraServiceProvider = Provider<DualCameraService>(
  (ref) => DualCameraService(),
);

final liveAudioServiceProvider = Provider<LiveAudioService>(
  (ref) => LiveAudioService(),
);

final geminiLiveServiceProvider = Provider<GeminiLiveService>((ref) {
  final svc = GeminiLiveService();
  ref.onDispose(() => unawaited(svc.dispose()));
  return svc;
});

final settingsRepositoryProvider = Provider<SettingsRepository>(
  (ref) => SettingsRepository(),
);

final robotControllerProvider = NotifierProvider<RobotController, RobotUiState>(
  RobotController.new,
);

/// ロボットの顔・カメラ・BLE・ジャイロ・Gemini Live AI を統合制御するコントローラ。
class RobotController() extends Notifier<RobotUiState> {
  StreamSubscription<BleConnectionStatus>? _bleStatusSub;
  StreamSubscription<String>? _bleErrSub;
  StreamSubscription<BotTelemetry>? _telemSub;
  StreamSubscription<FaceDetectionResult>? _visionSub;
  StreamSubscription<GyroscopeEvent>? _gyroSub;
  StreamSubscription<Uint8List>? _micSub;
  StreamSubscription<GeminiLiveServerEvent>? _liveEventSub;
  StreamSubscription<bool>? _liveConnSub;
  StreamSubscription<String>? _liveErrSub;

  Timer? _videoFrameTimer;
  Timer? _motionHoldTimer;
  double _integratedYawDeg = 0;
  DateTime? _lastGyroTime;
  Completer<void>? _turnCompleter;
  double? _targetYawDeg;
  Timer? _turnTimeoutTimer;
  int _sequenceEpoch = 0;

  @override
  RobotUiState build() {
    final camera = ref.read(dualCameraServiceProvider);
    final audio = ref.read(liveAudioServiceProvider);
    ref.onDispose(() => _cleanup(camera, audio));
    unawaited(_initialize());
    return RobotUiState.initial();
  }

  BleRobotService get _ble => ref.read(bleServiceProvider);
  DualCameraService get _camera => ref.read(dualCameraServiceProvider);
  LiveAudioService get _audio => ref.read(liveAudioServiceProvider);
  GeminiLiveService get _live => ref.read(geminiLiveServiceProvider);
  SettingsRepository get _settingsRepo => ref.read(settingsRepositoryProvider);

  Future<void> _initialize() async {
    final loaded = await _settingsRepo.load();
    if (!ref.mounted) {
      return;
    }
    state = state.copyWith(settings: loaded);
    _ble.setDemoMode(loaded.demoMode);

    _bleStatusSub = _ble.statusStream.listen((status) {
      state = state.copyWith(bleStatus: status);
    });
    _bleErrSub = _ble.errorStream.listen((err) {
      state = state.copyWith(statusBanner: err);
    });
    _telemSub = _ble.telemetryStream.listen((telem) {
      state = state.copyWith(telemetry: telem);
    });
    _visionSub = _camera.visionStream.listen(_onFaceUpdated);
    _liveEventSub = _live.events.listen(_onLiveEvent);
    _liveConnSub = _live.connectionStream.listen((connected) {
      state = state.copyWith(
        liveConnected: connected,
        mood: connected ? RobotMood.listening : RobotMood.neutral,
        mode: connected ? RobotMode.liveAi : RobotMode.idle,
        statusBanner: connected
            ? 'Gemini Live 会話中（音声＋映像ストリーミング）'
            : _defaultBanner(state.settings),
      );
      if (!connected) {
        _videoFrameTimer?.cancel();
        unawaited(_audio.stopCapture());
      }
    });
    _liveErrSub = _live.errorStream.listen((err) {
      state = state.copyWith(statusBanner: err);
    });

    try {
      await WakelockPlus.enable();
    } on Object catch (_) {
      // テスト環境等で未実装の場合はスキップ
    }
    if (!ref.mounted) {
      return;
    }

    _gyroSub = gyroscopeEventStream().listen(
      _onGyroEvent,
      onError: (Object _) {
        // センサー非対応環境
      },
    );

    if (!kIsWeb) {
      await _startCameraIfPermitted(loaded);
    }
  }

  Future<void> _startCameraIfPermitted(RobotSettings settings) async {
    try {
      final camStatus = await Permission.camera.request();
      if (!camStatus.isGranted) {
        return;
      }
      final started = await _camera.start(
        dualCamera: settings.dualCameraEnabled,
        preferredCamera: state.cameraMode == CameraCaptureMode.rearUltraWide
            ? 'rear'
            : 'front',
      );
      if (!ref.mounted) {
        return;
      }
      state = state.copyWith(
        face: state.face.copyWith(
          dualCameraActive: started.dualActive,
          activeCamera: started.activeCamera,
        ),
      );
    } on Object catch (_) {
      // 実機外では無視
    }
  }

  void _onFaceUpdated(FaceDetectionResult face) {
    if (face.sessionInterrupted) {
      state = state.copyWith(
        face: face,
        statusBanner: '熱保護等でカメラが一時中断しました（省電力シングル切替推奨）',
      );
      return;
    }
    state = state.copyWith(face: face);
    // 顔追従操舵は前面カメラの検出結果のときのみ実行する
    if (face.sourceIsFront &&
        state.mode == RobotMode.followFace &&
        !state.isTurning) {
      final rawCmd = MotionController.computeFollowFace(
        face,
        maxSpeedPct: state.settings.maxSpeedPercent,
        frontDistanceMm: state.telemetry.frontMm,
      );
      unawaited(sendMotor(rawCmd.leftPct, rawCmd.rightPct));
      if (face.detected && state.mood != RobotMood.happy) {
        state = state.copyWith(mood: RobotMood.curious);
      }
    }
  }

  void _onGyroEvent(GyroscopeEvent event) {
    final now = DateTime.now();
    final prev = _lastGyroTime;
    _lastGyroTime = now;
    if (prev == null) {
      return;
    }
    final dtSec = now.difference(prev).inMicroseconds / 1000000.0;
    if (dtSec <= 0 || dtSec > 0.25) {
      return;
    }
    final yawDegPerSec = MotionController.computeTiltCompensatedYawDegPerSec(
      gyroXRadPerSec: event.x,
      gyroZRadPerSec: event.z,
    );
    _integratedYawDeg += yawDegPerSec * dtSec;

    final target = _targetYawDeg;
    if (target != null && state.isTurning) {
      final remaining = target - _integratedYawDeg;
      final cmd = MotionController.computeTurnVelocity(
        remaining,
        maxSpeedPct: state.settings.maxSpeedPercent,
      );
      if (cmd == MotorCommand.stop) {
        _finishGyroTurn();
      } else {
        unawaited(sendMotor(cmd.leftPct, cmd.rightPct));
      }
    }
  }

  Future<void> sendMotor(
    int leftPct,
    int rightPct, {
    bool emergencyStop = false,
  }) async {
    final limited = emergencyStop
        ? MotorCommand.stop
        : MotionController.applyLimitsAndTrim(
            MotorCommand(leftPct, rightPct),
            maxSpeedPct: state.settings.maxSpeedPercent,
            leftTrim: state.settings.leftTrim,
            rightTrim: state.settings.rightTrim,
          );
    state = state.copyWith(
      leftMotorPct: limited.leftPct,
      rightMotorPct: limited.rightPct,
    );
    await _ble.sendMotor(
      leftPct: limited.leftPct,
      rightPct: limited.rightPct,
      emergencyStop: emergencyStop,
    );
  }

  Future<void> emergencyStop() async {
    _sequenceEpoch++;
    _motionHoldTimer?.cancel();
    _finishGyroTurn();
    await sendMotor(0, 0, emergencyStop: true);
    state = state.copyWith(
      mode: RobotMode.idle,
      mood: RobotMood.surprised,
      statusBanner: '緊急停止しました',
    );
  }

  Future<void> setMode(RobotMode mode) async {
    if (mode != RobotMode.liveAi && state.liveConnected) {
      await stopLiveSession();
    }
    if (mode != RobotMode.followFace) {
      await sendMotor(0, 0);
    }
    state = state.copyWith(
      mode: mode,
      mood: mode == RobotMode.followFace
          ? RobotMood.curious
          : RobotMood.neutral,
      statusBanner: switch (mode) {
        RobotMode.idle => _defaultBanner(state.settings),
        RobotMode.followFace => '前面カメラ 顔追従モード稼働中 (APIコスト ¥0)',
        RobotMode.liveAi => 'Gemini Live 会話モード',
        RobotMode.manual => '手動操縦モード',
      },
    );
  }

  Future<void> toggleFaceStyle() async {
    final next = state.settings.faceStyle == FaceStyle.dog
        ? FaceStyle.kaomoji
        : FaceStyle.dog;
    await updateSettings(state.settings.copyWith(faceStyle: next));
  }

  void setMood(RobotMood mood) {
    state = state.copyWith(mood: mood);
  }

  Future<void> setCameraMode(CameraCaptureMode mode) async {
    state = state.copyWith(cameraMode: mode);
    if (mode == CameraCaptureMode.rearUltraWide) {
      await _camera.switchCamera('rear');
    } else if (mode == CameraCaptureMode.frontOnly) {
      await _camera.switchCamera('front');
    }
  }

  /// ジャイロを使って指定角度（例: +180° / -90°）だけその場旋回する。
  Future<void> turnByDegrees(double degrees) async {
    final epoch = ++_sequenceEpoch;
    _motionHoldTimer?.cancel();
    _finishGyroTurn();

    state = state.copyWith(
      isTurning: true,
      mood: RobotMood.curious,
      statusBanner: '${degrees.round()}° ターン中...',
    );

    if (state.settings.demoMode) {
      // デモモードではシミュレーション回転を実行
      final cmd = degrees >= 0
          ? const MotorCommand(45, -45)
          : const MotorCommand(-45, 45);
      await sendMotor(cmd.leftPct, cmd.rightPct);
      await Future<void>.delayed(
        Duration(milliseconds: (degrees.abs() * 5).round().clamp(300, 1400)),
      );
      if (epoch == _sequenceEpoch) {
        await sendMotor(0, 0);
        state = state.copyWith(
          isTurning: false,
          statusBanner: _defaultBanner(state.settings),
        );
      }
      return;
    }

    _integratedYawDeg = 0;
    _targetYawDeg = degrees;
    final completer = Completer<void>();
    _turnCompleter = completer;

    // 初期キック
    final initCmd = MotionController.computeTurnVelocity(
      degrees,
      maxSpeedPct: state.settings.maxSpeedPercent,
    );
    await sendMotor(initCmd.leftPct, initCmd.rightPct);

    // タイムアウト安全弁 (最大 2.5 秒で必ず終了)
    _turnTimeoutTimer?.cancel();
    _turnTimeoutTimer = Timer(
      const Duration(milliseconds: 2500),
      _finishGyroTurn,
    );

    await completer.future;
  }

  void _finishGyroTurn() {
    _turnTimeoutTimer?.cancel();
    _turnTimeoutTimer = null;
    _targetYawDeg = null;
    if (state.isTurning) {
      state = state.copyWith(isTurning: false);
      unawaited(sendMotor(0, 0));
    }
    if (_turnCompleter != null && !_turnCompleter!.isCompleted) {
      _turnCompleter!.complete();
    }
    _turnCompleter = null;
  }

  Future<void> doHappyDance() async {
    final epoch = ++_sequenceEpoch;
    state = state.copyWith(
      mood: RobotMood.happy,
      statusBanner: 'わーい！うれしいダンス中 🐶✨',
    );
    final steps = <(int, int, int)>[
      (50, -50, 220),
      (-50, 50, 260),
      (50, -50, 260),
      (-50, 50, 220),
      (0, 0, 50),
    ];
    for (final (l, r, ms) in steps) {
      if (epoch != _sequenceEpoch) {
        return;
      }
      await sendMotor(l, r);
      await Future<void>.delayed(Duration(milliseconds: ms));
    }
    if (epoch == _sequenceEpoch) {
      state = state.copyWith(statusBanner: _defaultBanner(state.settings));
    }
  }

  Future<void> toggleLiveSession() async {
    if (state.liveConnected) {
      await stopLiveSession();
    } else {
      await startLiveSession();
    }
  }

  Future<void> startLiveSession() async {
    if (!state.settings.hasGeminiCredentials) {
      state = state.copyWith(
        mood: RobotMood.curious,
        statusBanner: '設定画面から Gemini API キーを設定すると音声会話できます！',
      );
      return;
    }

    final micPerm = await Permission.microphone.request();
    if (!micPerm.isGranted) {
      state = state.copyWith(statusBanner: 'マイク権限を許可してください');
      return;
    }

    state = state.copyWith(
      statusBanner: 'Gemini Live API に接続中...',
      userTranscript: '',
      aiTranscript: '',
    );

    final ok = await _live.connect(
      apiKey: state.settings.apiKey,
      ephemeralToken: state.settings.ephemeralToken,
      modelName: state.settings.modelName,
    );
    if (!ok) {
      return;
    }

    await _audio.startCapture();
    await _micSub?.cancel();
    _micSub = _audio.micStream.listen((pcmBytes) {
      _live.sendAudioPcm16k(pcmBytes);
    });

    _videoFrameTimer?.cancel();
    _videoFrameTimer = Timer.periodic(const Duration(seconds: 1), (_) async {
      if (!_live.isConnected) {
        return;
      }
      final jpeg = await _camera.captureJpeg(mode: state.cameraMode);
      if (jpeg != null) {
        _live.sendVideoFrameJpeg(jpeg);
      }
    });
  }

  Future<void> stopLiveSession() async {
    _videoFrameTimer?.cancel();
    _videoFrameTimer = null;
    await _micSub?.cancel();
    _micSub = null;
    await _audio.stopCapture();
    await _live.disconnect();
  }

  void _onLiveEvent(GeminiLiveServerEvent event) {
    if (event.interrupted) {
      unawaited(_audio.clearPlayback());
      state = state.copyWith(mood: RobotMood.listening);
    }

    for (final chunk in event.audioChunks) {
      state = state.copyWith(mood: RobotMood.speaking);
      unawaited(_audio.playPcm24k(chunk));
    }

    if (event.turnComplete && !event.interrupted) {
      state = state.copyWith(mood: RobotMood.listening);
    }

    if (event.inputTranscription != null) {
      state = state.copyWith(userTranscript: event.inputTranscription);
    }
    if (event.outputTranscription != null) {
      state = state.copyWith(aiTranscript: event.outputTranscription);
    }

    for (final call in event.toolCalls) {
      unawaited(_executeToolCall(call));
    }
  }

  Future<void> _executeToolCall(GeminiToolCall call) async {
    var result = <String, dynamic>{'status': 'ok'};
    switch (call.name) {
      case 'move_robot':
        final dir = call.args['direction'] as String? ?? 'forward';
        final durationMs = ((call.args['duration_ms'] as num?)?.toInt() ?? 800)
            .clamp(200, 3000);
        final speed = ((call.args['speed'] as num?)?.toInt() ?? 55).clamp(
          30,
          100,
        );
        final (l, r) = switch (dir) {
          'backward' => (-speed, -speed),
          'left' => (speed ~/ 2, speed),
          'right' => (speed, speed ~/ 2),
          _ => (speed, speed),
        };
        await _runTimedMotion(l, r, durationMs);
        result = {'moved': dir, 'duration_ms': durationMs};
      case 'turn_angle':
        final deg = (call.args['degrees'] as num?)?.toDouble() ?? 180.0;
        await turnByDegrees(deg.clamp(-360.0, 360.0));
        result = {'turned_degrees': deg};
      case 'switch_camera_view':
        final modeStr = call.args['mode'] as String? ?? 'dual_composite';
        final camMode = switch (modeStr) {
          'front' => CameraCaptureMode.frontOnly,
          'rear' => CameraCaptureMode.rearUltraWide,
          _ => CameraCaptureMode.dualComposite,
        };
        await setCameraMode(camMode);
        result = {'camera_mode': modeStr};
      case 'set_expression':
        final moodStr = call.args['mood'] as String? ?? 'happy';
        final mood = RobotMood.values.firstWhere(
          (m) => m.name == moodStr,
          orElse: () => RobotMood.happy,
        );
        setMood(mood);
        result = {'mood': mood.name};
      case 'do_happy_dance':
        await doHappyDance();
        result = {'danced': true};
      case 'stop_robot':
        await emergencyStop();
        result = {'stopped': true};
      default:
        result = {'error': 'unknown tool ${call.name}'};
    }

    _live.sendToolResponse(id: call.id, name: call.name, result: result);
  }

  Future<void> _runTimedMotion(
    int leftPct,
    int rightPct,
    int durationMs,
  ) async {
    final epoch = ++_sequenceEpoch;
    _motionHoldTimer?.cancel();
    await sendMotor(leftPct, rightPct);
    _motionHoldTimer = Timer(Duration(milliseconds: durationMs), () {
      if (epoch == _sequenceEpoch) {
        unawaited(sendMotor(0, 0));
      }
    });
  }

  Future<void> updateSettings(RobotSettings next) async {
    final prevDemo = state.settings.demoMode;
    final prevDual = state.settings.dualCameraEnabled;
    state = state.copyWith(settings: next);
    await _settingsRepo.save(next);

    if (prevDemo != next.demoMode) {
      _ble.setDemoMode(next.demoMode);
      state = state.copyWith(statusBanner: _defaultBanner(next));
    }
    if (prevDual != next.dualCameraEnabled && !kIsWeb) {
      await _startCameraIfPermitted(next);
    }
  }

  String _defaultBanner(RobotSettings s) => s.demoMode
      ? 'デモモード待機中（画面タップで会話・テスト可）'
      : 'BLE 実機モード（${BleProtocol.deviceName}）';

  void _cleanup(DualCameraService camera, LiveAudioService audio) {
    _videoFrameTimer?.cancel();
    _motionHoldTimer?.cancel();
    _turnTimeoutTimer?.cancel();
    unawaited(_bleStatusSub?.cancel());
    unawaited(_bleErrSub?.cancel());
    unawaited(_telemSub?.cancel());
    unawaited(_visionSub?.cancel());
    unawaited(_gyroSub?.cancel());
    unawaited(_micSub?.cancel());
    unawaited(_liveEventSub?.cancel());
    unawaited(_liveConnSub?.cancel());
    unawaited(_liveErrSub?.cancel());
    unawaited(camera.stop());
    unawaited(audio.stopCapture());
  }
}

extension on FaceDetectionResult {
  FaceDetectionResult copyWith({
    bool? dualCameraActive,
    String? activeCamera,
  }) {
    return FaceDetectionResult(
      detected: detected,
      centerX: centerX,
      centerY: centerY,
      width: width,
      height: height,
      dualCameraActive: dualCameraActive ?? this.dualCameraActive,
      activeCamera: activeCamera ?? this.activeCamera,
      sourceIsFront: sourceIsFront,
      sessionInterrupted: sessionInterrupted,
    );
  }
}
