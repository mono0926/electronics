import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;

import 'package:ai_bot_app/data/arkit_spatial_service.dart';
import 'package:ai_bot_app/data/ble_robot_service.dart';
import 'package:ai_bot_app/data/dual_camera_service.dart';
import 'package:ai_bot_app/data/gemini_live_protocol.dart';
import 'package:ai_bot_app/data/gemini_live_service.dart';
import 'package:ai_bot_app/data/haptics_service.dart';
import 'package:ai_bot_app/data/live_audio_service.dart';
import 'package:ai_bot_app/data/memory_repository.dart';
import 'package:ai_bot_app/data/settings_repository.dart';
import 'package:ai_bot_app/data/thermal_monitor_service.dart';
import 'package:ai_bot_app/data/wake_word_service.dart';
import 'package:ai_bot_app/domain/ble_protocol.dart';
import 'package:ai_bot_app/domain/bot_memory.dart';
import 'package:ai_bot_app/domain/character_profile.dart';
import 'package:ai_bot_app/domain/motion_controller.dart';
import 'package:ai_bot_app/domain/path_planner.dart';
import 'package:ai_bot_app/domain/robot_state.dart';
import 'package:ai_bot_app/domain/spatial_map.dart';
import 'package:ai_bot_app/domain/thermal_policy.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

final arkitSpatialServiceProvider = Provider<ArkitSpatialService>(
  (ref) => ArkitSpatialService(),
);

final bleServiceProvider = Provider<BleRobotService>((ref) {
  final svc = BleRobotService();
  ref.onDispose(() => unawaited(svc.dispose()));
  return svc;
});

final dualCameraServiceProvider = Provider<DualCameraService>(
  (ref) => DualCameraService(),
);

final hapticsServiceProvider = Provider<HapticsService>(
  (ref) => HapticsService(),
);

final thermalMonitorServiceProvider = Provider<ThermalMonitorService>(
  (ref) => ThermalMonitorService(),
);

final wakeWordServiceProvider = Provider<WakeWordService>((ref) {
  final svc = WakeWordService();
  ref.onDispose(() => unawaited(svc.dispose()));
  return svc;
});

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

final memoryRepositoryProvider = Provider<MemoryRepository>(
  (ref) => MemoryRepository(),
);

final petResetDurationProvider = Provider<Duration>(
  (ref) => const Duration(milliseconds: 1600),
);

final petLiveIdleTimeoutProvider = Provider<Duration>(
  (ref) => const Duration(seconds: 60),
);

final liveIdleTimeoutProvider = Provider<Duration>(
  (ref) => const Duration(seconds: 180),
);

final robotControllerProvider = NotifierProvider<RobotController, RobotUiState>(
  RobotController.new,
);

sealed class const _QueuedAction();

final class const _DriveAction({
  required final int leftPct,
  required final int rightPct,
  required final int durationMs,
  final int? distanceCm,
  final int? stopAtObstacleMm,
  final bool checkRear = false,
}) extends _QueuedAction;

final class const _TurnAction(final double degrees) extends _QueuedAction;

final class const _DanceAction() extends _QueuedAction;

final class const _WaitAction(final int durationMs) extends _QueuedAction;

/// ロボットの顔・カメラ・BLE・ジャイロ・Gemini Live AI・永続記憶・追従を統合制御するコントローラ。
class RobotController() extends Notifier<RobotUiState> {
  StreamSubscription<BleConnectionStatus>? _bleStatusSub;
  StreamSubscription<String>? _bleErrSub;
  StreamSubscription<BotTelemetry>? _telemSub;
  StreamSubscription<FaceDetectionResult>? _visionSub;
  StreamSubscription<ArkitSpatialUpdate>? _spatialSub;
  StreamSubscription<DeviceThermalLevel>? _thermalSub;
  StreamSubscription<GyroscopeEvent>? _gyroSub;
  StreamSubscription<Uint8List>? _micSub;
  StreamSubscription<double>? _outputLevelSub;
  StreamSubscription<GeminiLiveServerEvent>? _liveEventSub;
  StreamSubscription<bool>? _liveConnSub;
  StreamSubscription<String>? _liveErrSub;
  StreamSubscription<WakeWordHit>? _wakeWordSub;
  StreamSubscription<bool>? _wakeWordStateSub;

  Timer? _videoFrameTimer;
  double _integratedYawDeg = 0;
  DateTime? _lastGyroTime;
  Completer<void>? _turnCompleter;
  double? _targetYawDeg;
  Timer? _turnTimeoutTimer;
  bool _turnTimedOut = false;
  DateTime? _lastTelemetryAt;
  static const _telemetryFreshMaxAge = Duration(milliseconds: 800);
  int _sequenceEpoch = 0;
  int _navEpoch = 0;
  int _spatialEpoch = 0;
  bool _isNavigating = false;
  bool _isStartingSpatial = false;
  OccupancyGrid? _latestSpatialGrid;

  final Queue<_QueuedAction> _actionQueue = Queue<_QueuedAction>();
  bool _isDrainingQueue = false;

  DateTime? _lastTargetSeenAt;
  double _lastTargetCenterX = 0.5;
  static const _searchTimeout = Duration(milliseconds: 3500);

  Timer? _petResetTimer;
  Timer? _petLiveIdleTimer;
  Timer? _liveIdleTimer;
  Timer? _smileResetTimer;
  Timer? _idleTimer;
  DateTime _lastActivityAt = DateTime.now();
  DateTime? _lastPetCueSentAt;
  DateTime? _lastSmileReactionAt;
  DateTime? _lastHapticAt;
  DateTime? _lastWakeTriggerAt;
  static const _idleSleepTimeout = Duration(seconds: 35);

  BotMemorySnapshot _memorySnapshot = BotMemorySnapshot.empty;
  final StringBuffer _pendingUserTranscript = StringBuffer();
  final StringBuffer _pendingAiTranscript = StringBuffer();
  bool _isStartingLive = false;
  bool _isReconnectingLive = false;
  bool _wantsLiveSession = false;
  bool _liveConnectionHadError = false;
  bool _bleBannerIsError = false;
  bool _petTriggeredLive = false;
  bool _thermalForcedSingleCam = false;
  bool _thermalCriticalCueSent = false;
  int _thermalEpoch = 0;
  Future<void> _thermalQueue = Future<void>.value();
  DeviceThermalLevel? _lastQueuedThermalLevel;
  bool _cameraStartedOnce = false;
  int _liveSessionEpoch = 0;
  int _wakeWordEpoch = 0;
  CharacterPersona? _connectedLivePersona;
  CharacterPersona? _activeWakePersona;
  String? _pendingResumptionHandle;
  Future<void> _settingsSaveQueue = Future<void>.value();
  Future<void> _toolCallQueue = Future<void>.value();

  @override
  RobotUiState build() {
    final camera = ref.read(dualCameraServiceProvider);
    final audio = ref.read(liveAudioServiceProvider);
    final spatial = ref.read(arkitSpatialServiceProvider);
    final wakeWord = ref.read(wakeWordServiceProvider);
    ref.onDispose(() => _cleanup(camera, audio, spatial, wakeWord));
    unawaited(_initialize());
    return RobotUiState.initial();
  }

  ArkitSpatialService get _spatial => ref.read(arkitSpatialServiceProvider);
  BleRobotService get _ble => ref.read(bleServiceProvider);
  DualCameraService get _camera => ref.read(dualCameraServiceProvider);
  HapticsService get _haptics => ref.read(hapticsServiceProvider);
  ThermalMonitorService get _thermal => ref.read(thermalMonitorServiceProvider);
  WakeWordService get _wakeWord => ref.read(wakeWordServiceProvider);
  LiveAudioService get _audio => ref.read(liveAudioServiceProvider);
  GeminiLiveService get _live => ref.read(geminiLiveServiceProvider);
  SettingsRepository get _settingsRepo => ref.read(settingsRepositoryProvider);
  MemoryRepository get _memoryRepo => ref.read(memoryRepositoryProvider);

  bool get _isTelemetryFresh {
    if (state.settings.demoMode) {
      return true;
    }
    final ts = _lastTelemetryAt ?? state.telemetry.receivedAt;
    if (ts == null) {
      return false;
    }
    final diff = DateTime.now().difference(ts);
    return !diff.isNegative && diff <= _telemetryFreshMaxAge;
  }

  bool get _frontSensorHealthy {
    if (state.telemetry.isCliffBlocked || state.telemetry.isEstopActive) {
      return false;
    }
    if (state.settings.demoMode) {
      return true;
    }
    final tofHealthy = _isTelemetryFresh && state.telemetry.isFrontTofAvailable;
    return tofHealthy || state.face.hasFrontTrueDepth;
  }

  bool get _rearSensorHealthy {
    if (state.telemetry.isCliffBlocked || state.telemetry.isEstopActive) {
      return false;
    }
    if (state.settings.demoMode) {
      return true;
    }
    final tofHealthy = _isTelemetryFresh && state.telemetry.isRearTofAvailable;
    return tofHealthy || state.face.hasRearLidarDepth;
  }

  int get _effectiveFrontDistanceMm {
    final tofMm = (state.settings.demoMode || _isTelemetryFresh)
        ? state.telemetry.frontMm
        : 0xFFFF;
    return MotionController.fuseFrontDistanceMm(
      tofFrontMm: tofMm,
      trueDepthFrontMm: state.face.hasFrontTrueDepth
          ? state.face.frontDepthMm
          : 0xFFFF,
    );
  }

  int get _effectiveRearDistanceMm {
    final tofMm = (state.settings.demoMode || _isTelemetryFresh)
        ? state.telemetry.rearMm
        : 0xFFFF;
    return MotionController.fuseRearDistanceMm(
      tofRearMm: tofMm,
      lidarRearMinMm: state.face.hasRearLidarDepth
          ? state.face.rearDepthMinMm
          : 0xFFFF,
    );
  }

  Future<void> _initialize() async {
    final loadedSettings = await _settingsRepo.load();
    final loadedMemory = await _memoryRepo.load();
    if (!ref.mounted) {
      return;
    }
    _memorySnapshot = loadedMemory;
    state = state.copyWith(
      settings: loadedSettings,
      memories: loadedMemory.facts,
    );
    _ble.setDemoMode(loadedSettings.demoMode);

    _bleStatusSub = _ble.statusStream.listen((status) {
      String? nextBanner;
      switch (status) {
        case BleConnectionStatus.scanning:
          _bleBannerIsError = false;
          nextBanner = 'BLE デバイス（${BleProtocol.deviceName}）をスキャン中...';
        case BleConnectionStatus.connecting:
          _bleBannerIsError = false;
          nextBanner = 'BLE デバイス（${BleProtocol.deviceName}）へ接続中...';
        case BleConnectionStatus.connected:
          _bleBannerIsError = false;
          nextBanner = 'BLE 接続完了（${BleProtocol.deviceName}）';
        case BleConnectionStatus.demo:
          _bleBannerIsError = false;
          if (!state.liveConnected && state.statusBanner.startsWith('BLE ')) {
            nextBanner = _defaultBanner(state.settings);
          }
        case BleConnectionStatus.disconnected:
          _lastTelemetryAt = null;
          if (_bleBannerIsError) {
            _bleBannerIsError = false;
          } else if (!state.liveConnected &&
              (state.statusBanner.startsWith('BLE デバイス') ||
                  state.statusBanner.startsWith('BLE 接続完了'))) {
            nextBanner = _defaultBanner(state.settings);
          }
      }
      state = state.copyWith(bleStatus: status, statusBanner: nextBanner);
    });
    _bleErrSub = _ble.errorStream.listen((err) {
      _bleBannerIsError = true;
      state = state.copyWith(statusBanner: err);
    });
    _telemSub = _ble.telemetryStream.listen((telem) {
      _lastTelemetryAt = telem.receivedAt ?? DateTime.now();
      state = state.copyWith(telemetry: telem);
    });
    _visionSub = _camera.visionStream.listen(_onFaceUpdated);
    _spatialSub = _spatial.spatialStream.listen(_onSpatialUpdated);
    _outputLevelSub = _audio.outputLevelStream.listen((rawLevel) {
      final level = rawLevel.clamp(0.0, 1.0);
      if (level == 0.0 && state.speechLevel == 0.0) {
        return;
      }
      state = state.copyWith(speechLevel: level);
    });
    _liveEventSub = _live.events.listen(_onLiveEvent);
    _liveConnSub = _live.connectionStream.listen((connected) {
      if ((_isReconnectingLive || _isStartingLive) && !connected) {
        _connectedLivePersona = null;
        return;
      }
      if (!connected) {
        _connectedLivePersona = null;
        _wantsLiveSession = false;
        _petTriggeredLive = false;
        _petLiveIdleTimer?.cancel();
        _petLiveIdleTimer = null;
        _cancelLiveIdleTimer();
      } else {
        _connectedLivePersona ??= state.settings.faceStyle.persona;
      }
      state = state.copyWith(
        liveConnected: connected,
        mood: connected ? RobotMood.listening : RobotMood.neutral,
        mode: connected
            ? RobotMode.liveAi
            : (state.followMode != FollowMode.off
                  ? RobotMode.followFace
                  : RobotMode.idle),
        statusBanner: connected
            ? _connectedBanner(state.settings)
            : (_liveConnectionHadError ? null : _defaultBanner(state.settings)),
      );
      if (!connected) {
        _videoFrameTimer?.cancel();
        _videoFrameTimer = null;
        unawaited(_micSub?.cancel());
        _micSub = null;
        unawaited(_audio.stopCapture());
        state = state.copyWith(speechLevel: 0);
        unawaited(_syncWakeWordListening());
      }
    });
    _liveErrSub = _live.errorStream.listen((err) {
      _liveConnectionHadError = true;
      state = state.copyWith(statusBanner: err);
    });
    _wakeWordSub = _wakeWord.events.listen(
      (hit) => unawaited(_onWakeWordHit(hit)),
    );
    _wakeWordStateSub = _wakeWord.listeningStateStream.listen((listening) {
      if (!ref.mounted || listening) {
        return;
      }
      _activeWakePersona = null;
      if (state.wakeWordListening) {
        state = state.copyWith(
          wakeWordListening: false,
          statusBanner: 'ウェイクワード待機が中断されました（音声割り込み等）',
        );
      }
    });

    if (!kIsWeb) {
      final initialThermal = await _thermal.currentLevel();
      if (!ref.mounted) {
        return;
      }
      await _enqueueThermalChange(initialThermal, allowCameraRestart: false);
      if (!ref.mounted) {
        return;
      }
      _thermalSub = _thermal.thermalStream.listen((level) {
        if (level == _lastQueuedThermalLevel) {
          return;
        }
        unawaited(_enqueueThermalChange(level));
      });
    }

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
      final spatialSupported = await _spatial.isSupported();
      if (!ref.mounted) {
        return;
      }
      state = state.copyWith(
        spatial: state.spatial.copyWith(isSupported: spatialSupported),
      );
      await _startCameraIfPermitted(loadedSettings);
      if (!ref.mounted) {
        return;
      }
      await _syncWakeWordListening();
    }
  }

  Future<void> _startCameraIfPermitted(RobotSettings settings) async {
    try {
      final camStatus = await Permission.camera.request();
      if (!camStatus.isGranted) {
        return;
      }
      final started = await _camera.start(
        dualCamera: settings.dualCameraEnabled && !_thermalForcedSingleCam,
        preferredCamera: state.cameraMode == CameraCaptureMode.rearUltraWide
            ? 'rear'
            : 'front',
      );
      if (!ref.mounted) {
        return;
      }
      _cameraStartedOnce = true;
      state = state.copyWith(
        face: state.face.copyWith(
          dualCameraActive: started.dualActive,
          activeCamera: started.activeCamera,
          lidarActive: started.lidarActive,
        ),
      );
      _idleTimer?.cancel();
      _idleTimer = Timer.periodic(const Duration(seconds: 10), (_) {
        if (!ref.mounted ||
            state.liveConnected ||
            state.followMode != FollowMode.off ||
            state.spatial.isActive ||
            _isDrainingQueue) {
          return;
        }
        if (state.mood == RobotMood.sleepy && !kIsWeb) {
          unawaited(_haptics.play(PetHapticPattern.heartbeat));
          return;
        }
        if (DateTime.now().difference(_lastActivityAt) >= _idleSleepTimeout &&
            state.mood != RobotMood.sleepy) {
          state = state.copyWith(
            mood: RobotMood.sleepy,
            statusBanner: 'すやすやおひるね中…（なでなでして起こしてね）',
          );
        }
      });
    } on Object catch (_) {
      // 実機外では無視
    }
  }

  void _onFaceUpdated(FaceDetectionResult face) {
    if (face.sessionInterrupted) {
      // カメラ中断時は盲目走行を防ぐため進行中の駆動・追従を即座に安全停止する
      _cancelQueuedActions();
      _cancelSpatialNavigation();
      unawaited(sendMotor(0, 0));
      state = state.copyWith(
        face: face,
        followMode: FollowMode.off,
        isSearchingTarget: false,
        statusBanner: '熱保護等でカメラが一時中断したため停止しました（省電力シングル切替推奨）',
      );
      return;
    }
    state = state.copyWith(face: face);

    if (face.detected || face.personDetected) {
      _lastActivityAt = DateTime.now();
      final isThermalCritical =
          state.thermalLevel == DeviceThermalLevel.critical;
      if (state.mood == RobotMood.sleepy &&
          !state.liveConnected &&
          !isThermalCritical) {
        state = state.copyWith(
          mood: RobotMood.happy,
          statusBanner: _defaultBanner(state.settings),
        );
      } else if (!isThermalCritical &&
          state.mood != RobotMood.sleepy &&
          face.sourceIsFront &&
          face.isSmiling &&
          face.isLookingAtRobot &&
          state.mood != RobotMood.speaking &&
          !state.isTurning &&
          !state.isBeingPetted) {
        final now = DateTime.now();
        if (_lastSmileReactionAt == null ||
            now.difference(_lastSmileReactionAt!) >=
                const Duration(seconds: 8)) {
          _lastSmileReactionAt = now;
          unawaited(_haptics.play(PetHapticPattern.smileChime));
          state = state.copyWith(mood: RobotMood.happy);
          _smileResetTimer?.cancel();
          _smileResetTimer = Timer(const Duration(milliseconds: 2200), () {
            if (!ref.mounted) {
              return;
            }
            if (state.mood == RobotMood.happy && !state.isBeingPetted) {
              state = state.copyWith(
                mood: state.liveConnected
                    ? RobotMood.listening
                    : RobotMood.neutral,
              );
            }
          });
        }
      }
    }

    // 追従操舵は前面カメラの検出結果のときのみ実行（アクションキュー実行中・旋回中は譲る）
    if (!face.sourceIsFront ||
        state.followMode == FollowMode.off ||
        _isDrainingQueue ||
        state.isTurning) {
      return;
    }

    if (state.followMode == FollowMode.face) {
      if (state.telemetry.isCliffBlocked || state.telemetry.isEstopActive) {
        unawaited(sendMotor(0, 0));
        return;
      }
      final rawCmd = MotionController.computeFollowFace(
        face,
        maxSpeedPct: state.settings.maxSpeedPercent,
        frontDistanceMm: _effectiveFrontDistanceMm,
        rearDistanceMm: _effectiveRearDistanceMm,
        frontSensorHealthy: _frontSensorHealthy,
        rearSensorHealthy: _rearSensorHealthy,
      );
      unawaited(sendMotor(rawCmd.leftPct, rawCmd.rightPct));
      if (face.detected && state.mood != RobotMood.happy) {
        state = state.copyWith(mood: RobotMood.curious);
      }
      return;
    }

    // FollowMode.person: 後ろ姿・全身追従＋見失い探索
    if (state.telemetry.isCliffBlocked || state.telemetry.isEstopActive) {
      unawaited(sendMotor(0, 0));
      return;
    }
    final hasTarget = face.personDetected || face.detected;
    final now = DateTime.now();
    if (hasTarget) {
      _lastTargetSeenAt = now;
      _lastTargetCenterX = face.personDetected
          ? face.personCenterX
          : face.centerX;
    }
    final canSearch =
        !hasTarget &&
        _lastTargetSeenAt != null &&
        now.difference(_lastTargetSeenAt!) <= _searchTimeout;

    if (state.isSearchingTarget != canSearch) {
      state = state.copyWith(isSearchingTarget: canSearch);
    }

    final rawCmd = MotionController.computeFollowPerson(
      face,
      maxSpeedPct: state.settings.maxSpeedPercent,
      frontDistanceMm: _effectiveFrontDistanceMm,
      rearDistanceMm: _effectiveRearDistanceMm,
      frontSensorHealthy: _frontSensorHealthy,
      rearSensorHealthy: _rearSensorHealthy,
      lastKnownTargetX: _lastTargetCenterX,
      searchWhenLost: canSearch,
    );
    unawaited(sendMotor(rawCmd.leftPct, rawCmd.rightPct));
    if (hasTarget && state.mood != RobotMood.happy && !state.liveConnected) {
      state = state.copyWith(mood: RobotMood.curious);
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

  /// 手動操作ボタン用：追従・AI連続動作キューを中断して即座に手動駆動する。
  Future<void> manualDrive(int leftPct, int rightPct) async {
    _cancelQueuedActions();
    _cancelSpatialNavigation();
    if (state.followMode != FollowMode.off || state.isSearchingTarget) {
      state = state.copyWith(
        followMode: FollowMode.off,
        isSearchingTarget: false,
      );
    }
    await sendMotor(leftPct, rightPct);
  }

  Future<void> emergencyStop() async {
    unawaited(_haptics.play(PetHapticPattern.shiver));
    _cancelLiveIdleTimer();
    _cancelQueuedActions();
    _cancelSpatialNavigation();
    await sendMotor(0, 0, emergencyStop: true);
    state = state.copyWith(
      mode: RobotMode.idle,
      followMode: FollowMode.off,
      isSearchingTarget: false,
      mood: RobotMood.surprised,
      statusBanner: '緊急停止しました',
    );
  }

  void _cancelQueuedActions() {
    _sequenceEpoch++;
    _actionQueue.clear();
    _isDrainingQueue = false;
    _finishGyroTurn();
    state = state.copyWith(queuedActionCount: 0);
  }

  /// 会話接続を切らずに追従モード（off / face / person）だけを独立切替する。
  Future<void> setFollowMode(FollowMode nextMode) async {
    if (nextMode != FollowMode.off) {
      if (state.spatial.isActive) {
        await stopSpatialExploration();
      }
      _cancelQueuedActions();
      _cancelSpatialNavigation();
      _lastTargetSeenAt = DateTime.now();
    } else {
      await sendMotor(0, 0);
    }
    state = state.copyWith(
      followMode: nextMode,
      isSearchingTarget: false,
      mode: state.liveConnected
          ? RobotMode.liveAi
          : (nextMode == FollowMode.off
                ? RobotMode.idle
                : RobotMode.followFace),
      mood: nextMode != FollowMode.off ? RobotMood.curious : RobotMood.neutral,
      statusBanner: switch (nextMode) {
        FollowMode.off =>
          state.liveConnected
              ? 'Gemini Live 会話中（音声＋映像ストリーミング）'
              : _defaultBanner(state.settings),
        FollowMode.face =>
          state.liveConnected
              ? '顔追従 ＋ Gemini Live 会話中'
              : '前面カメラ 顔追従モード稼働中 (APIコスト ¥0)',
        FollowMode.person =>
          state.liveConnected
              ? '後ろ姿追従 ＋ Gemini Live 会話中'
              : '後ろ姿・全身追従モード稼働中 (APIコスト ¥0)',
      },
    );
  }

  Future<void> setMode(RobotMode mode) async {
    if (mode != RobotMode.liveAi && state.liveConnected) {
      await stopLiveSession();
    }
    switch (mode) {
      case RobotMode.followFace:
        await setFollowMode(FollowMode.face);
      case RobotMode.idle:
      case RobotMode.manual:
        await setFollowMode(FollowMode.off);
        state = state.copyWith(mode: mode);
      case RobotMode.liveAi:
        await startLiveSession();
    }
  }

  Future<void> toggleFaceStyle() async {
    unawaited(HapticFeedback.selectionClick());
    final hadLiveIntent = _wantsLiveSession || state.liveConnected;
    const styles = FaceStyle.values;
    final idx = styles.indexOf(state.settings.faceStyle);
    final next = styles[(idx + 1) % styles.length];
    await updateSettings(state.settings.copyWith(faceStyle: next));
    if (!ref.mounted ||
        hadLiveIntent ||
        _wantsLiveSession ||
        state.liveConnected ||
        _liveConnectionHadError) {
      return;
    }
    state = state.copyWith(
      statusBanner: 'キャラ切替: ${next.displayLabel}（声: ${next.profile.voiceName}）',
    );
  }

  /// 画面をなでなでしたときの喜び反応（CoreHaptics＋キャラクター反応＋未接続時オートLive）。
  void onPetted() {
    final now = DateTime.now();
    _lastActivityAt = now;
    final profile = state.settings.faceStyle.profile;
    if (_lastHapticAt == null ||
        now.difference(_lastHapticAt!) >= const Duration(milliseconds: 650)) {
      _lastHapticAt = now;
      unawaited(_haptics.play(PetHapticPattern.forPersona(profile.persona)));
    }
    final petBanner = profile.petBanner;
    _petResetTimer?.cancel();
    state = state.copyWith(
      isBeingPetted: true,
      mood: RobotMood.happy,
      statusBanner: petBanner,
    );
    _petResetTimer = Timer(ref.read(petResetDurationProvider), () {
      if (!ref.mounted) {
        return;
      }
      final isCritical = state.thermalLevel == DeviceThermalLevel.critical;
      final canResetMood = state.mood == RobotMood.happy;
      final canResetBanner =
          state.statusBanner == petBanner &&
          !_isReconnectingLive &&
          !_isStartingLive;
      state = state.copyWith(
        isBeingPetted: false,
        mood: canResetMood
            ? (state.liveConnected
                  ? RobotMood.listening
                  : (isCritical ? RobotMood.sleepy : RobotMood.neutral))
            : null,
        statusBanner: canResetBanner
            ? (isCritical
                  ? state.settings.faceStyle.profile.thermalRestBanner
                  : (state.liveConnected
                        ? _connectedBanner(state.settings)
                        : _defaultBanner(state.settings)))
            : null,
      );
    });

    if (_live.isConnected) {
      if (_petTriggeredLive) {
        _armPetLiveIdleTimer();
      }
      _armLiveIdleTimer();
      if (_lastPetCueSentAt == null ||
          now.difference(_lastPetCueSentAt!) >= const Duration(seconds: 4)) {
        _lastPetCueSentAt = now;
        _live.sendText(profile.petLiveCue);
      }
      return;
    }

    if (state.settings.hasGeminiCredentials &&
        !_isStartingLive &&
        !_isReconnectingLive &&
        !_wantsLiveSession) {
      unawaited(_startPetTriggeredLiveSession(profile.petLiveCue));
    }
  }

  void _armPetLiveIdleTimer() {
    _petLiveIdleTimer?.cancel();
    _petLiveIdleTimer = Timer(ref.read(petLiveIdleTimeoutProvider), () {
      if (ref.mounted && _petTriggeredLive && _live.isConnected) {
        unawaited(stopLiveSession());
      }
    });
  }

  void _armLiveIdleTimer() {
    _liveIdleTimer?.cancel();
    _liveIdleTimer = Timer(ref.read(liveIdleTimeoutProvider), () {
      unawaited(_disconnectLiveForIdle());
    });
  }

  void _cancelLiveIdleTimer() {
    _liveIdleTimer?.cancel();
    _liveIdleTimer = null;
  }

  Future<void> _disconnectLiveForIdle() async {
    if (!ref.mounted || !_live.isConnected || !_wantsLiveSession) {
      return;
    }
    if (state.spatial.isActive || _isDrainingQueue || _isNavigating) {
      _armLiveIdleTimer();
      return;
    }
    await stopLiveSession();
    await Future<void>.delayed(Duration.zero);
    if (ref.mounted &&
        !state.liveConnected &&
        !_wantsLiveSession &&
        !_isStartingLive) {
      state = state.copyWith(
        statusBanner: 'しばらく会話がなかったため省エネ待機に戻りました',
      );
    }
  }

  Future<void> _startPetTriggeredLiveSession(String cue) async {
    if (_isStartingLive ||
        _isReconnectingLive ||
        _wantsLiveSession ||
        _live.isConnected) {
      return;
    }
    _petTriggeredLive = true;
    _lastPetCueSentAt = DateTime.now();
    final ok = await startLiveSession();
    if (!ref.mounted || !ok || !_live.isConnected || !_petTriggeredLive) {
      _petTriggeredLive = false;
      return;
    }
    _live.sendText(cue);
    _armPetLiveIdleTimer();
  }

  void setMood(RobotMood mood) {
    state = state.copyWith(mood: mood);
  }

  Future<void> setCameraMode(CameraCaptureMode mode) async {
    if (state.spatial.isActive) {
      await stopSpatialExploration();
    }
    state = state.copyWith(cameraMode: mode);
    if (mode == CameraCaptureMode.rearUltraWide) {
      await _camera.switchCamera('rear');
    } else if (mode == CameraCaptureMode.frontOnly) {
      await _camera.switchCamera('front');
    }
  }

  /// ジャイロを使って指定角度（例: +180° / -90°）だけその場旋回する（外部API）。
  Future<void> turnByDegrees(double degrees) async {
    _cancelQueuedActions();
    _cancelSpatialNavigation();
    await _performGyroTurn(_sequenceEpoch, degrees);
  }

  Future<void> _performGyroTurn(int epoch, double degrees) async {
    if (epoch != _sequenceEpoch) {
      return;
    }
    _finishGyroTurn();

    state = state.copyWith(
      isTurning: true,
      mood: RobotMood.curious,
      statusBanner: '${degrees.round()}° ターン中...',
    );

    if (state.settings.demoMode) {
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
    _turnTimedOut = false;
    final completer = Completer<void>();
    _turnCompleter = completer;

    final initCmd = MotionController.computeTurnVelocity(
      degrees,
      maxSpeedPct: state.settings.maxSpeedPercent,
    );
    await sendMotor(initCmd.leftPct, initCmd.rightPct);

    // 目標角度に応じたタイムアウト（90°≈2.0s / 180°≈4.0s / 360°≈6.5s）
    final timeoutMs = (degrees.abs() * 22).round().clamp(1800, 6500);
    _turnTimeoutTimer?.cancel();
    _turnTimeoutTimer = Timer(
      Duration(milliseconds: timeoutMs),
      () => _finishGyroTurn(timedOut: true),
    );

    await completer.future;
    if (_turnTimedOut && epoch == _sequenceEpoch && ref.mounted) {
      state = state.copyWith(
        statusBanner:
            '${degrees.round()}° 旋回がタイムアウトしました'
            '（実測 ${_integratedYawDeg.round()}°）',
      );
    }
  }

  void _finishGyroTurn({bool timedOut = false}) {
    _turnTimeoutTimer?.cancel();
    _turnTimeoutTimer = null;
    _targetYawDeg = null;
    if (timedOut) {
      _turnTimedOut = true;
    }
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
    _cancelQueuedActions();
    _cancelSpatialNavigation();
    await _performHappyDance(_sequenceEpoch);
  }

  Future<void> _performHappyDance(int epoch) async {
    unawaited(_haptics.play(PetHapticPattern.dance));
    state = state.copyWith(
      mood: RobotMood.happy,
      statusBanner: 'わーい！うれしいダンス中 🐶✨',
    );
    const steps = <(int, int, int)>[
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

  Future<void> _enqueueActions(List<_QueuedAction> actions) async {
    if (actions.isEmpty) {
      return;
    }
    _cancelSpatialNavigation();
    _actionQueue.addAll(actions);
    state = state.copyWith(queuedActionCount: _actionQueue.length);
    if (_isDrainingQueue) {
      return;
    }
    _isDrainingQueue = true;
    final epoch = _sequenceEpoch;

    try {
      while (_actionQueue.isNotEmpty &&
          epoch == _sequenceEpoch &&
          ref.mounted) {
        final action = _actionQueue.removeFirst();
        state = state.copyWith(queuedActionCount: _actionQueue.length);
        switch (action) {
          case _DriveAction():
            await _performTimedDrive(epoch, action);
          case _TurnAction():
            await _performGyroTurn(epoch, action.degrees);
          case _DanceAction():
            await _performHappyDance(epoch);
          case _WaitAction():
            await Future<void>.delayed(
              Duration(milliseconds: action.durationMs),
            );
        }
      }
    } finally {
      if (epoch == _sequenceEpoch && ref.mounted) {
        _isDrainingQueue = false;
        state = state.copyWith(queuedActionCount: 0);
      }
    }
  }

  Future<void> _performTimedDrive(int epoch, _DriveAction drive) async {
    final useSpatialDist =
        drive.distanceCm != null &&
        drive.distanceCm! > 0 &&
        state.spatial.isActive &&
        state.spatial.pose.trackingState == SpatialTrackingState.normal;
    final startX = state.spatial.pose.x;
    final startZ = state.spatial.pose.z;
    final targetDistM = (drive.distanceCm ?? 0) / 100.0;

    var lastLeft = drive.leftPct;
    var lastRight = drive.rightPct;
    await sendMotor(lastLeft, lastRight);
    const pollMs = 50;
    var elapsedMs = 0;
    var lastRefreshMs = 0;
    while (elapsedMs < drive.durationMs &&
        epoch == _sequenceEpoch &&
        ref.mounted) {
      // ファーム側ガード作動（段差・衝突・ESTOP）を検知したら即座に打ち切る
      if (state.telemetry.isCliffBlocked ||
          state.telemetry.isEstopActive ||
          (!drive.checkRear && state.telemetry.isFrontBlocked) ||
          (drive.checkRear && state.telemetry.isRearBlocked)) {
        break;
      }
      if (useSpatialDist &&
          state.spatial.pose.distanceTo(startX, startZ) >= targetDistM) {
        break;
      }
      final stopMm = drive.stopAtObstacleMm;
      if (stopMm != null) {
        final sensorOk = drive.checkRear
            ? _rearSensorHealthy
            : _frontSensorHealthy;
        final dist = drive.checkRear
            ? _effectiveRearDistanceMm
            : _effectiveFrontDistanceMm;
        if (!sensorOk || dist <= stopMm) {
          break;
        }
      }
      var refreshedThisTick = false;
      if (drive.checkRear && state.face.hasRearLidarDepth) {
        final bias = MotionController.computeReactiveRearAvoidanceBias(
          leftMm: state.face.rearDepthLeftMm,
          centerMm: state.face.rearDepthCenterMm,
          rightMm: state.face.rearDepthRightMm,
        );
        final nextL = (drive.leftPct + bias).clamp(-100, 100);
        final nextR = (drive.rightPct - bias).clamp(-100, 100);
        if (nextL != lastLeft || nextR != lastRight) {
          lastLeft = nextL;
          lastRight = nextR;
          await sendMotor(nextL, nextR);
          lastRefreshMs = elapsedMs;
          refreshedThisTick = true;
        }
      }
      // BLE 350ms コマンドリース期限を更新するため 100ms 毎に明示送信する
      if (!refreshedThisTick && elapsedMs - lastRefreshMs >= 100) {
        await sendMotor(lastLeft, lastRight);
        lastRefreshMs = elapsedMs;
      }
      final slice = (drive.durationMs - elapsedMs).clamp(1, pollMs);
      await Future<void>.delayed(Duration(milliseconds: slice));
      elapsedMs += slice;
    }
    if (epoch == _sequenceEpoch && ref.mounted) {
      await sendMotor(0, 0);
    }
  }

  Future<void> _stopWakeWordListening() async {
    _wakeWordEpoch++;
    final wasActive =
        state.wakeWordListening ||
        _activeWakePersona != null ||
        _wakeWord.isListening;
    _activeWakePersona = null;
    if (state.wakeWordListening) {
      state = state.copyWith(wakeWordListening: false);
    }
    if (wasActive) {
      await _wakeWord.stopListening();
    }
  }

  Future<void> _syncWakeWordListening() async {
    if (!ref.mounted) {
      return;
    }
    final shouldListen =
        !kIsWeb &&
        state.settings.wakeWordEnabled &&
        state.settings.hasGeminiCredentials &&
        !state.liveConnected &&
        !_isStartingLive &&
        !_isReconnectingLive &&
        !_wantsLiveSession &&
        !_live.isConnected &&
        state.thermalLevel != DeviceThermalLevel.critical;
    if (!shouldListen) {
      await _stopWakeWordListening();
      return;
    }

    final persona = state.settings.faceStyle.persona;
    if (state.wakeWordListening &&
        _activeWakePersona == persona &&
        _wakeWord.isListening) {
      return;
    }

    final epoch = ++_wakeWordEpoch;
    final started = await _wakeWord.startListening(
      keywords: state.settings.faceStyle.profile.wakeWords,
    );
    if (!ref.mounted || epoch != _wakeWordEpoch) {
      if (started) {
        await _wakeWord.stopListening();
      }
      return;
    }
    _activeWakePersona = started ? persona : null;
    if (state.wakeWordListening != started) {
      state = state.copyWith(wakeWordListening: started);
    }
  }

  Future<void> _onWakeWordHit(WakeWordHit hit) async {
    if (!ref.mounted ||
        !state.settings.wakeWordEnabled ||
        !state.settings.hasGeminiCredentials ||
        state.liveConnected ||
        _isStartingLive ||
        _isReconnectingLive ||
        _wantsLiveSession ||
        _live.isConnected ||
        state.thermalLevel == DeviceThermalLevel.critical) {
      return;
    }
    final now = DateTime.now();
    if (_lastWakeTriggerAt != null &&
        now.difference(_lastWakeTriggerAt!) < const Duration(seconds: 2)) {
      return;
    }
    _lastWakeTriggerAt = now;

    final profile = state.settings.faceStyle.profile;
    await _stopWakeWordListening();
    if (!ref.mounted) {
      return;
    }

    unawaited(_haptics.play(PetHapticPattern.smileChime));
    state = state.copyWith(
      mood: RobotMood.curious,
      statusBanner: '「${hit.keyword}」を検知！会話の準備をしています...',
    );

    final ok = await startLiveSession();
    if (!ref.mounted) {
      return;
    }
    if (!ok || !_live.isConnected) {
      unawaited(_syncWakeWordListening());
      return;
    }

    final trailing = hit.trailingText.trim();
    if (trailing.isNotEmpty) {
      _live.sendText(hit.transcript.trim());
    } else {
      _live.sendText(profile.wakeLiveCue);
    }
  }

  Future<void> toggleLiveSession() async {
    if (state.liveConnected || _wantsLiveSession || _isStartingLive) {
      await stopLiveSession();
    } else {
      await startLiveSession();
    }
  }

  Future<bool> startLiveSession({String? resumptionHandle}) async {
    if (_isStartingLive || _isReconnectingLive) {
      return false;
    }
    _wantsLiveSession = true;
    _liveConnectionHadError = false;
    final ok = await _startLiveSessionOnce(resumptionHandle: resumptionHandle);
    if (!ok) {
      if (!_isReconnectingLive && ref.mounted) {
        await _resetLiveDisconnectedState();
      }
      return false;
    }
    if (ref.mounted &&
        _wantsLiveSession &&
        state.settings.faceStyle.persona != _connectedLivePersona) {
      _live.clearResumptionHandle();
      await _ensureDesiredLivePersona();
    }
    return ref.mounted && _wantsLiveSession && _live.isConnected;
  }

  Future<bool> _startLiveSessionOnce({String? resumptionHandle}) async {
    if (!state.settings.hasGeminiCredentials) {
      _wantsLiveSession = false;
      _liveConnectionHadError = true;
      state = state.copyWith(
        mood: RobotMood.curious,
        statusBanner: '設定画面から Gemini API キーを設定すると音声会話できます！',
      );
      return false;
    }

    final myEpoch = ++_liveSessionEpoch;
    _isStartingLive = true;
    try {
      await _stopWakeWordListening();
      if (!ref.mounted || myEpoch != _liveSessionEpoch || !_wantsLiveSession) {
        return false;
      }
      final micPerm = await Permission.microphone.request();
      if (!ref.mounted || myEpoch != _liveSessionEpoch || !_wantsLiveSession) {
        return false;
      }
      if (!micPerm.isGranted) {
        _wantsLiveSession = false;
        _liveConnectionHadError = true;
        state = state.copyWith(statusBanner: 'マイク権限を許可してください');
        return false;
      }

      final targetStyle = state.settings.faceStyle;
      state = state.copyWith(
        statusBanner: resumptionHandle != null
            ? 'Gemini Live セッション引き継ぎ再接続中...'
            : 'Gemini Live API に接続中...',
        userTranscript: '',
        aiTranscript: '',
      );

      final ok = await _live.connect(
        apiKey: state.settings.apiKey,
        ephemeralToken: state.settings.ephemeralToken,
        modelName: state.settings.modelName,
        memoryPromptBlock: _memorySnapshot.buildPromptMemoryBlock(
          assistantName: targetStyle.profile.displayName,
        ),
        resumptionHandle: resumptionHandle,
        faceStyle: targetStyle,
      );
      if (!ref.mounted ||
          !ok ||
          myEpoch != _liveSessionEpoch ||
          !_wantsLiveSession ||
          !_live.isConnected) {
        await _stopLiveMediaStreams();
        if (_live.isConnected &&
            (!_wantsLiveSession ||
                !ref.mounted ||
                myEpoch != _liveSessionEpoch)) {
          await _live.disconnect();
        }
        if (!ok) {
          _wantsLiveSession = false;
        }
        return false;
      }

      _connectedLivePersona = targetStyle.persona;
      await _audio.startCapture();
      if (!ref.mounted ||
          myEpoch != _liveSessionEpoch ||
          !_wantsLiveSession ||
          !_live.isConnected) {
        await _stopLiveMediaStreams();
        if (_live.isConnected &&
            (!_wantsLiveSession ||
                !ref.mounted ||
                myEpoch != _liveSessionEpoch)) {
          await _live.disconnect();
        }
        return false;
      }

      await _micSub?.cancel();
      _micSub = _audio.micStream.listen((pcmBytes) {
        _live.sendAudioPcm16k(pcmBytes);
      });

      _restartLiveVideoTimer();
      _armLiveIdleTimer();
      return true;
    } finally {
      _isStartingLive = false;
    }
  }

  void _restartLiveVideoTimer() {
    _videoFrameTimer?.cancel();
    if (!_live.isConnected) {
      _videoFrameTimer = null;
      return;
    }
    final profile = ThermalPolicy.forLevel(state.thermalLevel);
    final intervalSec = profile.effectiveLiveVideoIntervalSec(
      spatialActive: state.spatial.isActive,
    );
    _videoFrameTimer = Timer.periodic(
      Duration(seconds: intervalSec),
      (_) async {
        if (!ref.mounted || !_live.isConnected) {
          return;
        }
        final jpeg = state.spatial.isActive && !state.spatial.isDemoSimulated
            ? await _spatial.captureAnnotatedJpeg(
                waypoints: state.spatial.candidateWaypoints,
                quality: profile.liveJpegQuality,
              )
            : await _camera.captureJpeg(
                mode: state.cameraMode,
                maxWidth: profile.liveJpegMaxWidth,
                quality: profile.liveJpegQuality,
              );
        if (jpeg != null && ref.mounted && _live.isConnected) {
          _live.sendVideoFrameJpeg(jpeg);
        }
      },
    );
  }

  Future<void> _stopLiveMediaStreams() async {
    _videoFrameTimer?.cancel();
    _videoFrameTimer = null;
    await _micSub?.cancel();
    _micSub = null;
    await _audio.stopCapture();
  }

  Future<void> stopLiveSession() async {
    _liveSessionEpoch++;
    _wantsLiveSession = false;
    _petTriggeredLive = false;
    _petLiveIdleTimer?.cancel();
    _petLiveIdleTimer = null;
    _cancelLiveIdleTimer();
    _liveConnectionHadError = false;
    _connectedLivePersona = null;
    _pendingResumptionHandle = null;
    await _flushPendingTranscripts();
    await _stopLiveMediaStreams();
    await _live.disconnect();
    if (!ref.mounted) {
      return;
    }
    state = state.copyWith(speechLevel: 0);
    unawaited(_syncWakeWordListening());
  }

  void _onLiveEvent(GeminiLiveServerEvent event) {
    if (event.interrupted) {
      unawaited(_audio.clearPlayback());
      unawaited(_flushPendingTranscripts());
      state = state.copyWith(mood: RobotMood.listening, speechLevel: 0);
    }

    for (final chunk in event.audioChunks) {
      state = state.copyWith(mood: RobotMood.speaking);
      unawaited(_audio.playPcm24k(chunk));
    }

    var hasConversationActivity =
        event.audioChunks.isNotEmpty ||
        event.turnComplete ||
        event.toolCalls.isNotEmpty;

    if (event.inputTranscription != null) {
      final hasUserText = event.inputTranscription!.trim().isNotEmpty;
      if (_petTriggeredLive && hasUserText) {
        _petTriggeredLive = false;
        _petLiveIdleTimer?.cancel();
        _petLiveIdleTimer = null;
      }
      if (hasUserText) {
        hasConversationActivity = true;
      }
      _pendingUserTranscript.write(event.inputTranscription);
      state = state.copyWith(userTranscript: _pendingUserTranscript.toString());
    }
    if (event.outputTranscription != null) {
      _pendingAiTranscript.write(event.outputTranscription);
      state = state.copyWith(aiTranscript: _pendingAiTranscript.toString());
    }

    if (hasConversationActivity && _live.isConnected && _wantsLiveSession) {
      _armLiveIdleTimer();
    }

    if (event.turnComplete && !event.interrupted) {
      unawaited(_flushPendingTranscripts());
      state = state.copyWith(mood: RobotMood.listening);
    }

    if (event.goAwayTimeLeft != null && !_isReconnectingLive) {
      unawaited(_reconnectLiveWithResumption());
    }

    // Gemini ツール呼び出しは順序逆転（move_robot の後に stop_robot 等）を防ぐため直列実行
    for (final call in event.toolCalls) {
      _toolCallQueue = _toolCallQueue.then((_) async {
        if (!ref.mounted) {
          return;
        }
        await _executeToolCall(call);
      });
    }
  }

  Future<void> _flushPendingTranscripts() async {
    final userText = _pendingUserTranscript.toString().trim();
    final aiText = _pendingAiTranscript.toString().trim();
    _pendingUserTranscript.clear();
    _pendingAiTranscript.clear();
    if (userText.isEmpty && aiText.isEmpty) {
      return;
    }
    var next = _memorySnapshot;
    if (userText.isNotEmpty) {
      next = next.appendTurn(role: 'user', text: userText);
    }
    if (aiText.isNotEmpty) {
      next = next.appendTurn(role: 'assistant', text: aiText);
    }
    _memorySnapshot = next;
    await _memoryRepo.save(next);
  }

  Future<void> _reconnectLiveWithResumption() async {
    if (!state.liveConnected || !_wantsLiveSession) {
      return;
    }
    _pendingResumptionHandle = _live.latestResumptionHandle;
    await _ensureDesiredLivePersona(hasPendingResumption: true);
  }

  static const _validMoveDirections = <String>{
    'forward',
    'backward',
    'left',
    'right',
  };

  _DriveAction _buildDriveAction({
    required String direction,
    int? durationMs,
    int? distanceCm,
    int? speed,
    int? stopAtObstacleCm,
  }) {
    final clampedSpeed = (speed ?? 55).clamp(30, 100);
    final effectiveDuration = distanceCm != null && distanceCm > 0
        ? MotionController.estimateDurationMsForDistanceCm(
            distanceCm,
            speedPct: clampedSpeed,
          )
        : (durationMs ?? 800).clamp(200, 5000);
    // 未知の direction は安全側（停止）へ倒す（前進フォールバック禁止）
    final (l, r) = switch (direction) {
      'forward' => (clampedSpeed, clampedSpeed),
      'backward' => (-clampedSpeed, -clampedSpeed),
      'left' => (clampedSpeed ~/ 2, clampedSpeed),
      'right' => (clampedSpeed, clampedSpeed ~/ 2),
      _ => (0, 0),
    };
    return _DriveAction(
      leftPct: l,
      rightPct: r,
      durationMs: effectiveDuration,
      distanceCm: distanceCm,
      stopAtObstacleMm: stopAtObstacleCm != null ? stopAtObstacleCm * 10 : null,
      checkRear: direction == 'backward',
    );
  }

  Future<void> _executeToolCall(GeminiToolCall call) async {
    var result = <String, dynamic>{'status': 'ok'};
    switch (call.name) {
      case 'move_robot':
        final rawDir = (call.args['direction'] as String?)?.trim();
        if (rawDir == null || !_validMoveDirections.contains(rawDir)) {
          result = {
            'queued': false,
            'error': 'invalid direction: ${rawDir ?? "null"}',
          };
          break;
        }
        final dir = rawDir;
        final durationMs = (call.args['duration_ms'] as num?)?.toInt();
        final distanceCm = (call.args['distance_cm'] as num?)?.toInt();
        final stopAtCm = (call.args['stop_at_obstacle_cm'] as num?)?.toInt();
        final speed = (call.args['speed'] as num?)?.toInt();
        final action = _buildDriveAction(
          direction: dir,
          durationMs: durationMs,
          distanceCm: distanceCm,
          speed: speed,
          stopAtObstacleCm: stopAtCm,
        );
        unawaited(_enqueueActions([action]));
        result = {
          'queued': true,
          'moved': dir,
          'duration_ms': action.durationMs,
          if (state.face.hasRearLidarDepth) ...{
            'rear_lidar_mm': state.face.rearDepthMinMm,
            'rear_lidar_left_mm': state.face.rearDepthLeftMm,
            'rear_lidar_center_mm': state.face.rearDepthCenterMm,
            'rear_lidar_right_mm': state.face.rearDepthRightMm,
          },
        };
      case 'turn_angle':
        final deg = ((call.args['degrees'] as num?)?.toDouble() ?? 180.0).clamp(
          -360.0,
          360.0,
        );
        unawaited(_enqueueActions([_TurnAction(deg)]));
        result = {'queued': true, 'turned_degrees': deg};
      case 'run_action_sequence':
        final rawSteps = call.args['steps'];
        final actions = <_QueuedAction>[];
        if (rawSteps is List) {
          for (final item in rawSteps.take(12)) {
            if (item is! Map) {
              continue;
            }
            final act = item['action'] as String? ?? '';
            switch (act) {
              case 'forward':
              case 'backward':
              case 'left':
              case 'right':
                actions.add(
                  _buildDriveAction(
                    direction: act,
                    durationMs: (item['duration_ms'] as num?)?.toInt(),
                    distanceCm: (item['distance_cm'] as num?)?.toInt(),
                    speed: (item['speed'] as num?)?.toInt(),
                  ),
                );
              case 'turn':
                final deg = ((item['degrees'] as num?)?.toDouble() ?? 90.0)
                    .clamp(-360.0, 360.0);
                actions.add(_TurnAction(deg));
              case 'dance':
                actions.add(const _DanceAction());
              case 'wait':
                final ms = ((item['duration_ms'] as num?)?.toInt() ?? 500)
                    .clamp(100, 3000);
                actions.add(_WaitAction(ms));
            }
          }
        }
        unawaited(_enqueueActions(actions));
        result = {'queued_steps': actions.length};
      case 'set_follow_mode':
        final modeStr = call.args['mode'] as String? ?? 'person';
        final followMode = switch (modeStr) {
          'face' => FollowMode.face,
          'person' => FollowMode.person,
          _ => FollowMode.off,
        };
        await setFollowMode(followMode);
        result = {'follow_mode': followMode.name};
      case 'save_memory':
        final category = call.args['category'] as String? ?? 'episode';
        final content = call.args['content'] as String? ?? '';
        _memorySnapshot = _memorySnapshot.addFact(
          category: category,
          content: content,
        );
        await _memoryRepo.save(_memorySnapshot);
        state = state.copyWith(
          memories: _memorySnapshot.facts,
          statusBanner: content.trim().isNotEmpty
              ? '記憶を保存しました: ${content.trim()}'
              : null,
        );
        result = {
          'saved': true,
          'total_memories': _memorySnapshot.facts.length,
        };
      case 'forget_memory':
        final query = call.args['query'] as String? ?? '';
        final res = _memorySnapshot.forgetFacts(query);
        _memorySnapshot = res.snapshot;
        await _memoryRepo.save(_memorySnapshot);
        state = state.copyWith(
          memories: _memorySnapshot.facts,
          statusBanner: res.removedCount > 0
              ? '記憶を ${res.removedCount} 件忘れました'
              : null,
        );
        result = {'removed_count': res.removedCount};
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
        unawaited(_enqueueActions([const _DanceAction()]));
        result = {'queued': true, 'dance': true};
      case 'stop_robot':
        await emergencyStop();
        result = {'stopped': true};
      case 'start_spatial_exploration':
        final autoTurn180 = call.args['auto_turn_180'] as bool? ?? true;
        final ok = await startSpatialExploration(autoTurn180: autoTurn180);
        result = {
          'started': ok,
          'lidar_mesh_active': state.spatial.lidarMeshActive,
          'demo_simulated': state.spatial.isDemoSimulated,
          'waypoints': [
            for (final w in state.spatial.candidateWaypoints)
              {
                'id': w.id,
                'x_m': double.parse(w.x.toStringAsFixed(2)),
                'z_m': double.parse(w.z.toStringAsFixed(2)),
                'distance_m': double.parse(w.distanceM.toStringAsFixed(2)),
                'bearing_deg': w.bearingDeg.round(),
              },
          ],
        };
      case 'stop_spatial_exploration':
        final autoTurnBack = call.args['auto_turn_back'] as bool? ?? false;
        await stopSpatialExploration(autoTurnBack: autoTurnBack);
        result = {'stopped': true};
      case 'navigate_to_waypoint':
        final wpId = (call.args['waypoint_id'] as num?)?.toInt();
        final xM = (call.args['x_m'] as num?)?.toDouble();
        final zM = (call.args['z_m'] as num?)?.toDouble();
        var ok = false;
        if (wpId != null) {
          ok = await navigateToWaypoint(wpId);
        } else if (xM != null && zM != null) {
          ok = await navigateToWorldPoint(xM, zM);
        }
        result = {
          'navigating': ok,
          'waypoint_count': state.spatial.plannedPath.length,
          if (state.spatial.activeGoal != null) ...{
            'goal_x_m': state.spatial.activeGoal!.x,
            'goal_z_m': state.spatial.activeGoal!.z,
          },
        };
      case 'return_home':
        final ok = await returnHome();
        result = {
          'returning_home': ok,
          'waypoint_count': state.spatial.plannedPath.length,
        };
      case 'inspect_detail':
        final autoTurn180 = call.args['auto_turn_180'] as bool? ?? false;
        final res = await captureInspectDetailPreview(
          autoTurn180: autoTurn180,
        );
        result = {
          'captured': res != null,
          'optical_telephoto': res?.opticalTelephoto ?? false,
          'source': res?.source ?? 'none',
        };
      default:
        result = {'error': 'unknown tool ${call.name}'};
    }

    _live.sendToolResponse(id: call.id, name: call.name, result: result);
  }

  Future<void> deleteMemoryById(String id) async {
    _memorySnapshot = _memorySnapshot.removeFactById(id);
    await _memoryRepo.save(_memorySnapshot);
    state = state.copyWith(memories: _memorySnapshot.facts);
  }

  Future<void> clearAllMemories() async {
    _memorySnapshot = BotMemorySnapshot.empty;
    await _memoryRepo.clear();
    state = state.copyWith(memories: const []);
  }

  Future<void> updateSettings(RobotSettings next) async {
    final prevDemo = state.settings.demoMode;
    final prevDual = state.settings.dualCameraEnabled;
    final prevPersona = state.settings.faceStyle.persona;
    state = state.copyWith(settings: next);

    _settingsSaveQueue = _settingsSaveQueue.then((_) async {
      if (ref.mounted) {
        await _settingsRepo.save(state.settings);
      }
    });
    await _settingsSaveQueue;
    if (!ref.mounted) {
      return;
    }

    if (prevPersona != next.faceStyle.persona) {
      _live.clearResumptionHandle();
      _pendingResumptionHandle = null;
      if (_wantsLiveSession || state.liveConnected) {
        await _ensureDesiredLivePersona();
      }
    }

    if (prevDemo != next.demoMode && !state.liveConnected) {
      _ble.setDemoMode(next.demoMode);
      state = state.copyWith(statusBanner: _defaultBanner(next));
    } else if (prevDemo != next.demoMode) {
      _ble.setDemoMode(next.demoMode);
    }
    if (prevDual != next.dualCameraEnabled &&
        !kIsWeb &&
        !state.spatial.isActive) {
      await _startCameraIfPermitted(next);
    }
    await _syncWakeWordListening();
  }

  Future<void> _ensureDesiredLivePersona({
    bool hasPendingResumption = false,
  }) async {
    if (_isReconnectingLive || _isStartingLive) {
      return;
    }
    _isReconnectingLive = true;
    var resumeOnce = hasPendingResumption;
    try {
      while (ref.mounted &&
          _wantsLiveSession &&
          (resumeOnce ||
              state.settings.faceStyle.persona != _connectedLivePersona)) {
        final targetProfile = state.settings.faceStyle.profile;
        final isPersonaMismatch =
            state.settings.faceStyle.persona != _connectedLivePersona;
        final handle = isPersonaMismatch ? null : _pendingResumptionHandle;
        _pendingResumptionHandle = null;
        resumeOnce = false;
        _liveConnectionHadError = false;

        await _stopLiveMediaStreams();
        await _audio.clearPlayback();
        await _flushPendingTranscripts();
        if (!ref.mounted || !_wantsLiveSession) {
          break;
        }
        state = state.copyWith(
          speechLevel: 0,
          statusBanner:
              '${targetProfile.displayName}（声: ${targetProfile.voiceName}）'
              'に切り替え中...',
        );
        final ok = await _startLiveSessionOnce(resumptionHandle: handle);
        if (!ok) {
          break;
        }
      }
    } finally {
      _isReconnectingLive = false;
      if (ref.mounted && (!_wantsLiveSession || !_live.isConnected)) {
        await _resetLiveDisconnectedState();
      }
    }
  }

  Future<void> _resetLiveDisconnectedState() async {
    _wantsLiveSession = false;
    _petTriggeredLive = false;
    _petLiveIdleTimer?.cancel();
    _petLiveIdleTimer = null;
    _connectedLivePersona = null;
    await _stopLiveMediaStreams();
    if (_live.isConnected) {
      await _live.disconnect();
    }
    if (!ref.mounted) {
      return;
    }
    final wasLive = state.liveConnected || state.mode == RobotMode.liveAi;
    state = state.copyWith(
      liveConnected: false,
      mood: wasLive ? RobotMood.neutral : null,
      mode: state.followMode != FollowMode.off
          ? RobotMode.followFace
          : RobotMode.idle,
      speechLevel: 0,
      statusBanner: _liveConnectionHadError
          ? null
          : _defaultBanner(state.settings),
    );
    unawaited(_syncWakeWordListening());
  }

  String _connectedBanner(RobotSettings s) {
    final profile = s.faceStyle.profile;
    return '${profile.displayName}と会話中（声: ${profile.voiceName}）';
  }

  String _defaultBanner(RobotSettings s) => s.demoMode
      ? 'デモモード待機中（画面タップで会話・テスト可）'
      : 'BLE 実機モード（${BleProtocol.deviceName}）';

  /// 背面 2x 望遠（または探索時 ARKit 高精細フレーム）をスポット撮影して Live へ送信・プレビュー返却する。
  Future<({Uint8List jpeg, bool opticalTelephoto, String source})?>
  captureInspectDetailPreview({bool autoTurn180 = false}) async {
    if (!ref.mounted) {
      return null;
    }
    if (state.spatial.isActive && !state.spatial.isDemoSimulated) {
      final jpeg = await _spatial.captureAnnotatedJpeg(
        waypoints: state.spatial.candidateWaypoints,
        quality: 0.85,
      );
      if (jpeg == null || !ref.mounted) {
        return null;
      }
      if (_live.isConnected) {
        _live.sendVideoFrameJpeg(jpeg);
      }
      return (jpeg: jpeg, opticalTelephoto: false, source: 'arkit_spatial');
    }
    if (autoTurn180) {
      await turnByDegrees(180);
      if (!ref.mounted) {
        return null;
      }
    }
    final res = await _camera.captureTelephotoJpeg();
    if (res == null || !ref.mounted) {
      return null;
    }
    if (_live.isConnected) {
      _live.sendVideoFrameJpeg(res.jpeg);
    }
    return (
      jpeg: res.jpeg,
      opticalTelephoto: res.opticalTelephoto,
      source: res.opticalTelephoto ? 'telephoto_2x' : 'digital_zoom_2x',
    );
  }

  Future<bool> inspectDetail({bool autoTurn180 = false}) async =>
      (await captureInspectDetailPreview(autoTurn180: autoTurn180)) != null;

  Future<void> _enqueueThermalChange(
    DeviceThermalLevel level, {
    bool allowCameraRestart = true,
  }) {
    _lastQueuedThermalLevel = level;
    final myEpoch = ++_thermalEpoch;
    return _thermalQueue = _thermalQueue.then((_) async {
      if (!ref.mounted || myEpoch != _thermalEpoch) {
        return;
      }
      await _applyThermalChange(
        level,
        myEpoch: myEpoch,
        allowCameraRestart: allowCameraRestart,
      );
    });
  }

  Future<void> _applyThermalChange(
    DeviceThermalLevel level, {
    required int myEpoch,
    required bool allowCameraRestart,
  }) async {
    if (!ref.mounted || myEpoch != _thermalEpoch) {
      return;
    }
    final prev = state.thermalLevel;
    state = state.copyWith(thermalLevel: level);
    final profile = ThermalPolicy.forLevel(level);
    if (!kIsWeb) {
      unawaited(
        _camera.setVisionThrottle(
          minIntervalSec: profile.visionMinIntervalSec,
        ),
      );
      unawaited(
        _spatial.setThrottle(
          eventIntervalSec: profile.spatialEventIntervalSec,
          gridIntervalSec: profile.spatialGridIntervalSec,
        ),
      );
    }
    if (state.liveConnected && prev != level) {
      _restartLiveVideoTimer();
    }

    final shouldForceSingle = profile.forceSingleCamera;
    final wasForcedSingle = _thermalForcedSingleCam;
    if (shouldForceSingle) {
      _thermalForcedSingleCam = true;
    }

    var restartedCameraBySpatialStop = false;
    if (profile.pauseSpatialExploration &&
        (state.spatial.isActive || _isStartingSpatial)) {
      restartedCameraBySpatialStop = !state.spatial.isDemoSimulated && !kIsWeb;
      await stopSpatialExploration();
      if (!ref.mounted || myEpoch != _thermalEpoch) {
        return;
      }
    }

    if (shouldForceSingle) {
      // 熱保護 critical 時は走行・追従も停止して安全に冷却休止させる
      _cancelQueuedActions();
      _cancelSpatialNavigation();
      await sendMotor(0, 0);
      if (!ref.mounted || myEpoch != _thermalEpoch) {
        return;
      }
      final charProfile = state.settings.faceStyle.profile;
      if (!wasForcedSingle &&
          !restartedCameraBySpatialStop &&
          allowCameraRestart &&
          _cameraStartedOnce &&
          !kIsWeb &&
          !state.spatial.isActive &&
          state.settings.dualCameraEnabled) {
        await _startCameraIfPermitted(state.settings);
        if (!ref.mounted || myEpoch != _thermalEpoch) {
          return;
        }
      }
      state = state.copyWith(
        followMode: FollowMode.off,
        isSearchingTarget: false,
        mood: state.liveConnected ? null : RobotMood.sleepy,
        statusBanner: charProfile.thermalRestBanner,
      );
      if (_live.isConnected && !_thermalCriticalCueSent) {
        _thermalCriticalCueSent = true;
        _live.sendText(charProfile.thermalRestLiveCue);
      }
      unawaited(_syncWakeWordListening());
      return;
    }

    if (level == DeviceThermalLevel.nominal ||
        level == DeviceThermalLevel.fair) {
      _thermalCriticalCueSent = false;
      if (_thermalForcedSingleCam) {
        _thermalForcedSingleCam = false;
        if (allowCameraRestart &&
            _cameraStartedOnce &&
            !kIsWeb &&
            !state.spatial.isActive &&
            state.settings.dualCameraEnabled) {
          await _startCameraIfPermitted(state.settings);
          if (!ref.mounted || myEpoch != _thermalEpoch) {
            return;
          }
        }
        if (!state.liveConnected) {
          state = state.copyWith(
            mood: RobotMood.neutral,
            statusBanner: _defaultBanner(state.settings),
          );
        }
      }
    }
    unawaited(_syncWakeWordListening());
  }

  void _onSpatialUpdated(ArkitSpatialUpdate update) {
    if (!ref.mounted ||
        !state.spatial.isActive ||
        state.spatial.isDemoSimulated) {
      return;
    }
    final grid = update.grid ?? _latestSpatialGrid;
    if (update.grid != null) {
      _latestSpatialGrid = update.grid;
    }
    final waypoints =
        grid != null &&
            update.pose.trackingState != SpatialTrackingState.notAvailable
        ? grid.generateCandidateWaypoints(update.pose)
        : state.spatial.candidateWaypoints;
    state = state.copyWith(
      spatial: state.spatial.copyWith(
        lidarMeshActive: update.pose.lidarMeshActive,
        pose: update.pose,
        grid: grid,
        candidateWaypoints: waypoints,
        meshAnchorCount: update.meshAnchorCount,
      ),
    );
  }

  /// ARKit + LiDAR 空間マップ探索モードを開始する（MultiCam とは排他切替）。
  Future<bool> startSpatialExploration({bool autoTurn180 = true}) async {
    if (!ref.mounted) {
      return false;
    }
    if (state.spatial.isActive) {
      return true;
    }
    if (ThermalPolicy.forLevel(state.thermalLevel).pauseSpatialExploration) {
      state = state.copyWith(
        statusBanner: state.settings.faceStyle.profile.thermalRestBanner,
      );
      return false;
    }
    if (_isStartingSpatial) {
      return false;
    }
    _isStartingSpatial = true;
    final mySpatialEpoch = ++_spatialEpoch;
    try {
      _cancelQueuedActions();
      _cancelSpatialNavigation();
      if (state.followMode != FollowMode.off) {
        state = state.copyWith(
          followMode: FollowMode.off,
          isSearchingTarget: false,
        );
      }

      final supported = !kIsWeb && await _spatial.isSupported();
      if (!ref.mounted || mySpatialEpoch != _spatialEpoch) {
        return false;
      }

      if (supported) {
        await _camera.stop();
        if (!ref.mounted || mySpatialEpoch != _spatialEpoch) {
          if (ref.mounted && !state.spatial.isActive) {
            await _startCameraIfPermitted(state.settings);
          }
          return false;
        }
        state = state.copyWith(face: FaceDetectionResult.none);
        final started = await _spatial.start();
        if (!ref.mounted || mySpatialEpoch != _spatialEpoch) {
          if (started.started && !kIsWeb) {
            await _spatial.stop();
          }
          if (ref.mounted && !state.spatial.isActive) {
            await _startCameraIfPermitted(state.settings);
          }
          return false;
        }
        if (!started.started) {
          await _startCameraIfPermitted(state.settings);
          state = state.copyWith(
            statusBanner: 'ARKit 空間マップの起動に失敗しました',
          );
          return false;
        }
        final initGrid = OccupancyGrid.empty();
        _latestSpatialGrid = initGrid;
        state = state.copyWith(
          mood: RobotMood.curious,
          spatial: state.spatial.copyWith(
            isActive: true,
            isSupported: true,
            isDemoSimulated: false,
            lidarMeshActive: started.lidarMeshActive,
            pose: SpatialPose(
              lidarMeshActive: started.lidarMeshActive,
            ),
            grid: initGrid,
            plannedPath: const [],
            candidateWaypoints: const [],
            clearGoal: true,
            isNavigating: false,
            meshAnchorCount: 0,
          ),
          statusBanner: started.lidarMeshActive
              ? 'ARKit LiDAR 空間探索モード稼働中'
              : 'ARKit 空間探索モード稼働中',
        );
        _restartLiveVideoTimer();
        if (autoTurn180) {
          unawaited(_enqueueActions([const _TurnAction(180)]));
        }
        return true;
      }

      if (state.settings.demoMode) {
        final demoGrid = OccupancyGrid.demoLivingRoom();
        _latestSpatialGrid = demoGrid;
        final frontYaw = autoTurn180 ? math.pi : 0.0;
        final rearYaw = PathPlanner.normalizeAngleRad(frontYaw + math.pi);
        final demoPose = SpatialPose(
          frontYawRad: frontYaw,
          rearYawRad: rearYaw,
          trackingState: SpatialTrackingState.normal,
        );
        final waypoints = demoGrid.generateCandidateWaypoints(demoPose);
        state = state.copyWith(
          mood: RobotMood.curious,
          spatial: state.spatial.copyWith(
            isActive: true,
            isDemoSimulated: true,
            lidarMeshActive: false,
            pose: demoPose,
            grid: demoGrid,
            plannedPath: const [],
            candidateWaypoints: waypoints,
            clearGoal: true,
            isNavigating: false,
            meshAnchorCount: 0,
          ),
          statusBanner: 'デモ空間探索モード稼働中（マップタップで自律移動テスト可）',
        );
        _restartLiveVideoTimer();
        return true;
      }

      state = state.copyWith(
        statusBanner: 'この端末は ARKit 空間認識に非対応です（デモモードで試行可）',
      );
      return false;
    } finally {
      _isStartingSpatial = false;
    }
  }

  /// 空間マップ探索モードを終了し、通常の前背面 2 眼カメラへ復帰する。
  Future<void> stopSpatialExploration({bool autoTurnBack = false}) async {
    _spatialEpoch++;
    _cancelQueuedActions();
    _cancelSpatialNavigation();
    await sendMotor(0, 0);
    _latestSpatialGrid = null;
    final wasActive = state.spatial.isActive || _isStartingSpatial;
    final wasDemoSim = state.spatial.isDemoSimulated;
    state = state.copyWith(
      mood: state.liveConnected ? RobotMood.listening : RobotMood.neutral,
      face: FaceDetectionResult.none,
      spatial: state.spatial.copyWith(
        isActive: false,
        isDemoSimulated: false,
        lidarMeshActive: false,
        pose: SpatialPose.origin,
        plannedPath: const [],
        candidateWaypoints: const [],
        clearGoal: true,
        isNavigating: false,
        meshAnchorCount: 0,
      ),
      statusBanner: state.liveConnected
          ? _connectedBanner(state.settings)
          : _defaultBanner(state.settings),
    );
    _restartLiveVideoTimer();
    if (wasActive && !wasDemoSim && !kIsWeb) {
      await _spatial.stop();
      await _startCameraIfPermitted(state.settings);
    }
    if (wasActive && autoTurnBack && ref.mounted) {
      unawaited(_enqueueActions([const _TurnAction(180)]));
    }
  }

  /// 映像上に重畳表示されている候補番号 [waypointId] へ A* ナビゲーションする。
  Future<bool> navigateToWaypoint(int waypointId) async {
    if (!state.spatial.isActive) {
      return false;
    }
    SpatialWaypoint? match;
    for (final w in state.spatial.candidateWaypoints) {
      if (w.id == waypointId) {
        match = w;
        break;
      }
    }
    if (match == null) {
      state = state.copyWith(
        statusBanner: '経由点 [$waypointId] が現在の視野内に見つかりません',
      );
      return false;
    }
    final ok = await navigateToWorldPoint(
      match.x,
      match.z,
      label: '経由点 [$waypointId]',
    );
    return ok;
  }

  /// 探索開始時のホーム原点 `(0, 0)` へ A* 経路で帰還する。
  Future<bool> returnHome() {
    if (!state.spatial.isActive) {
      return Future<bool>.syncValue(false);
    }
    return navigateToWorldPoint(0, 0, label: 'ホーム原点 (0, 0)');
  }

  /// ARKit 空間マップをリセットし、家具移動等で残った古い占有セルをクリアする。
  Future<void> resetSpatialMap() async {
    _cancelSpatialNavigation();
    await sendMotor(0, 0);
    if (!state.spatial.isActive) {
      return;
    }
    final nextGrid = state.spatial.isDemoSimulated
        ? OccupancyGrid.demoLivingRoom()
        : OccupancyGrid.empty();
    _latestSpatialGrid = nextGrid;
    if (!state.spatial.isDemoSimulated && !kIsWeb) {
      await _spatial.resetMap();
    }
    if (!ref.mounted) {
      return;
    }
    state = state.copyWith(
      spatial: state.spatial.copyWith(
        grid: nextGrid,
        plannedPath: const [],
        candidateWaypoints: const [],
        clearGoal: true,
        isNavigating: false,
      ),
      statusBanner: '空間マップをリセットしました',
    );
  }

  /// ワールド XZ 座標 `(x, z)` へ A* 経路を計画し 20Hz P 制御で自律移動する。
  Future<bool> navigateToWorldPoint(
    double x,
    double z, {
    String? label,
  }) async {
    if (!state.spatial.isActive) {
      final started = await startSpatialExploration(autoTurn180: false);
      if (!started || !ref.mounted) {
        return false;
      }
    }
    _cancelQueuedActions();
    final epoch = ++_navEpoch;
    final grid = state.spatial.grid ?? OccupancyGrid.empty();
    final pose = state.spatial.pose;
    final goal = SpatialPoint(x, z);
    final path = PathPlanner.findPath(
      grid,
      start: SpatialPoint(pose.x, pose.z),
      goal: goal,
    );
    if (path.isEmpty) {
      _isNavigating = false;
      state = state.copyWith(
        mood: RobotMood.surprised,
        spatial: state.spatial.copyWith(
          isNavigating: false,
          plannedPath: const [],
          clearGoal: true,
        ),
        statusBanner: '${label ?? "指定地点"} への安全な経路が見つかりませんでした',
      );
      return false;
    }

    _isNavigating = true;
    state = state.copyWith(
      mood: RobotMood.curious,
      spatial: state.spatial.copyWith(
        plannedPath: path,
        activeGoal: goal,
        isNavigating: true,
      ),
      statusBanner: '${label ?? "目的地"} へ A* ナビ開始 (${path.length}点)...',
    );
    unawaited(_followPlannedPath(epoch, goal, path, label: label));
    return true;
  }

  void _cancelSpatialNavigation() {
    _navEpoch++;
    _isNavigating = false;
    if (state.spatial.isNavigating ||
        state.spatial.plannedPath.isNotEmpty ||
        state.spatial.activeGoal != null) {
      state = state.copyWith(
        spatial: state.spatial.copyWith(
          isNavigating: false,
          plannedPath: const [],
          clearGoal: true,
        ),
      );
    }
  }

  Future<void> _followPlannedPath(
    int epoch,
    SpatialPoint goal,
    List<SpatialPoint> initialPath, {
    String? label,
  }) async {
    const stepMs = 50;
    const dt = stepMs / 1000.0;
    const maxNavTicks = 900; // 45 秒上限タイムアウト
    const stallWindowTicks = 60; // 3.0 秒間移動なしならスタック検知
    var path = initialPath;
    var wpIdx = 0;
    var replanCount = 0;
    var blockedTicks = 0;
    var trackingLostTicks = 0;
    var totalTicks = 0;
    var stallTicks = 0;
    var stallRefPose = state.spatial.pose;
    var arrived = false;
    var abortReason = '';

    while (epoch == _navEpoch &&
        _isNavigating &&
        ref.mounted &&
        state.spatial.isActive) {
      if (wpIdx >= path.length) {
        arrived = true;
        break;
      }
      totalTicks++;
      if (totalTicks > maxNavTicks) {
        abortReason = 'タイムアウト';
        break;
      }

      final pose = state.spatial.pose;
      if (!state.spatial.isDemoSimulated &&
          pose.trackingState != SpatialTrackingState.normal) {
        await sendMotor(0, 0);
        trackingLostTicks++;
        if (trackingLostTicks >= 40) {
          abortReason = 'トラッキング低下';
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: stepMs));
        continue;
      }
      trackingLostTicks = 0;

      // ファーム側の崖・ESTOP・後方衝突ガード作動時は無限押し付けを防ぐ
      if (state.telemetry.isCliffBlocked || state.telemetry.isEstopActive) {
        await sendMotor(0, 0);
        abortReason = '段差または緊急停止';
        break;
      }

      final isFinal = wpIdx == path.length - 1;
      final res = PathPlanner.computeWaypointDriveCommand(
        pose: pose,
        target: path[wpIdx],
        maxSpeedPct: state.settings.maxSpeedPercent,
        rearDistanceMm: _effectiveRearDistanceMm,
        frontDistanceMm: _effectiveFrontDistanceMm,
        rearLeftMm: state.face.hasRearLidarDepth
            ? state.face.rearDepthLeftMm
            : 0xFFFF,
        rearCenterMm: state.face.hasRearLidarDepth
            ? state.face.rearDepthCenterMm
            : 0xFFFF,
        rearRightMm: state.face.hasRearLidarDepth
            ? state.face.rearDepthRightMm
            : 0xFFFF,
        leadingSensorHealthy:
            state.spatial.isDemoSimulated || _rearSensorHealthy,
        arrivalToleranceM: isFinal ? 0.12 : 0.18,
      );

      if (res.arrived) {
        wpIdx++;
        blockedTicks = 0;
        stallTicks = 0;
        stallRefPose = pose;
        if (wpIdx >= path.length) {
          arrived = true;
          break;
        }
        continue;
      }

      final firmwareBlocked = state.telemetry.isRearBlocked;
      final isLinearDrive = (res.command.leftPct + res.command.rightPct) != 0;
      if (isLinearDrive && !state.spatial.isDemoSimulated) {
        if (pose.distanceTo(stallRefPose.x, stallRefPose.z) >= 0.04) {
          stallRefPose = pose;
          stallTicks = 0;
        } else {
          stallTicks++;
        }
      } else {
        stallTicks = 0;
        stallRefPose = pose;
      }

      if (res.command == MotorCommand.stop ||
          firmwareBlocked ||
          stallTicks >= stallWindowTicks) {
        await sendMotor(0, 0);
        blockedTicks = stallTicks >= stallWindowTicks ? 8 : blockedTicks + 1;
        stallTicks = 0;
        stallRefPose = pose;
        if (blockedTicks >= 8) {
          if (replanCount >= 3) {
            abortReason = '障害物・スタック';
            break;
          }
          replanCount++;
          blockedTicks = 0;
          final grid = state.spatial.grid ?? OccupancyGrid.empty();
          final replanned = PathPlanner.findPath(
            grid,
            start: SpatialPoint(pose.x, pose.z),
            goal: goal,
          );
          if (replanned.isEmpty) {
            abortReason = '迂回経路なし';
            break;
          }
          path = replanned;
          wpIdx = 0;
          state = state.copyWith(
            spatial: state.spatial.copyWith(plannedPath: path),
            statusBanner: '障害物を回避し経路を再探索中 ($replanCount/3)...',
          );
        }
      } else {
        blockedTicks = 0;
        await sendMotor(res.command.leftPct, res.command.rightPct);

        if (state.spatial.isDemoSimulated && ref.mounted) {
          final vNorm = (res.command.leftPct + res.command.rightPct) / 200.0;
          final wNorm = (res.command.leftPct - res.command.rightPct) / 200.0;
          final speedMps = vNorm * 0.72;
          final omegaRadPerSec = wNorm * 2.8;
          final nextFrontYaw = PathPlanner.normalizeAngleRad(
            pose.frontYawRad + omegaRadPerSec * dt,
          );
          final nextRearYaw = PathPlanner.normalizeAngleRad(
            nextFrontYaw + math.pi,
          );
          final nextX = pose.x + math.sin(nextFrontYaw) * speedMps * dt;
          final nextZ = pose.z - math.cos(nextFrontYaw) * speedMps * dt;
          final nextPose = SpatialPose(
            x: nextX,
            y: pose.y,
            z: nextZ,
            frontYawRad: nextFrontYaw,
            rearYawRad: nextRearYaw,
            floorY: pose.floorY,
            trackingState: SpatialTrackingState.normal,
          );
          final demoGrid = state.spatial.grid;
          final nextWps = demoGrid != null
              ? demoGrid.generateCandidateWaypoints(nextPose)
              : state.spatial.candidateWaypoints;
          state = state.copyWith(
            spatial: state.spatial.copyWith(
              pose: nextPose,
              candidateWaypoints: nextWps,
            ),
          );
        }
      }

      await Future<void>.delayed(const Duration(milliseconds: stepMs));
    }

    if (epoch == _navEpoch && ref.mounted) {
      await sendMotor(0, 0);
      _isNavigating = false;
      state = state.copyWith(
        mood: arrived ? RobotMood.happy : RobotMood.surprised,
        spatial: state.spatial.copyWith(
          isNavigating: false,
          plannedPath: const [],
          clearGoal: true,
        ),
        statusBanner: arrived
            ? '${label ?? "目的地"} に到着しました'
            : '${label ?? "目的地"} への移動を中断しました'
                  '${abortReason.isNotEmpty ? "（$abortReason）" : ""}',
      );
    }
  }

  void _cleanup(
    DualCameraService camera,
    LiveAudioService audio,
    ArkitSpatialService spatial,
    WakeWordService wakeWord,
  ) {
    _liveSessionEpoch++;
    _wakeWordEpoch++;
    _navEpoch++;
    _isNavigating = false;
    _wantsLiveSession = false;
    _videoFrameTimer?.cancel();
    _turnTimeoutTimer?.cancel();
    _petResetTimer?.cancel();
    _petLiveIdleTimer?.cancel();
    _cancelLiveIdleTimer();
    _smileResetTimer?.cancel();
    _idleTimer?.cancel();
    unawaited(_bleStatusSub?.cancel());
    unawaited(_bleErrSub?.cancel());
    unawaited(_telemSub?.cancel());
    unawaited(_visionSub?.cancel());
    unawaited(_spatialSub?.cancel());
    unawaited(_thermalSub?.cancel());
    unawaited(_gyroSub?.cancel());
    unawaited(_micSub?.cancel());
    unawaited(_outputLevelSub?.cancel());
    unawaited(_liveEventSub?.cancel());
    unawaited(_liveConnSub?.cancel());
    unawaited(_liveErrSub?.cancel());
    unawaited(_wakeWordSub?.cancel());
    unawaited(_wakeWordStateSub?.cancel());
    unawaited(camera.stop());
    unawaited(audio.stopCapture());
    unawaited(spatial.stop());
    unawaited(wakeWord.stopListening());
  }
}
