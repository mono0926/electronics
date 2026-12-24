import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;

import 'package:ai_bot_app/data/ambient_sound_service.dart';
import 'package:ai_bot_app/data/arkit_spatial_service.dart';
import 'package:ai_bot_app/data/ble_robot_service.dart';
import 'package:ai_bot_app/data/calendar_service.dart';
import 'package:ai_bot_app/data/capability_gap_service.dart';
import 'package:ai_bot_app/data/device_env_service.dart';
import 'package:ai_bot_app/data/dual_camera_service.dart';
import 'package:ai_bot_app/data/gemini_live_protocol.dart';
import 'package:ai_bot_app/data/gemini_live_service.dart';
import 'package:ai_bot_app/data/haptics_service.dart';
import 'package:ai_bot_app/data/live_audio_service.dart';
import 'package:ai_bot_app/data/location_service.dart';
import 'package:ai_bot_app/data/memory_repository.dart';
import 'package:ai_bot_app/data/music_service.dart';
import 'package:ai_bot_app/data/notification_service.dart';
import 'package:ai_bot_app/data/reflection_brain_service.dart';
import 'package:ai_bot_app/data/settings_repository.dart';
import 'package:ai_bot_app/data/thermal_monitor_service.dart';
import 'package:ai_bot_app/data/wake_word_service.dart';
import 'package:ai_bot_app/data/weather_service.dart';
import 'package:ai_bot_app/domain/ambient_senses.dart';
import 'package:ai_bot_app/domain/ble_protocol.dart';
import 'package:ai_bot_app/domain/body_sense.dart';
import 'package:ai_bot_app/domain/bot_memory.dart';
import 'package:ai_bot_app/domain/calibration.dart';
import 'package:ai_bot_app/domain/character_profile.dart';
import 'package:ai_bot_app/domain/choreography.dart';
import 'package:ai_bot_app/domain/companion_life.dart';
import 'package:ai_bot_app/domain/custom_behavior.dart';
import 'package:ai_bot_app/domain/hide_and_seek.dart';
import 'package:ai_bot_app/domain/motion_controller.dart';
import 'package:ai_bot_app/domain/path_planner.dart';
import 'package:ai_bot_app/domain/play_activity.dart';
import 'package:ai_bot_app/domain/robot_state.dart';
import 'package:ai_bot_app/domain/spatial_map.dart';
import 'package:ai_bot_app/domain/thermal_policy.dart';
import 'package:ai_bot_app/domain/visual_change_gate.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

part 'robot_controller_calibration.dart';
part 'robot_controller_companion.dart';
part 'robot_controller_hide_and_seek.dart';
part 'robot_controller_live.dart';
part 'robot_controller_motion.dart';
part 'robot_controller_play.dart';
part 'robot_controller_senses.dart';
part 'robot_controller_spatial.dart';

final arkitSpatialServiceProvider = Provider<ArkitSpatialService>(
  (ref) => ArkitSpatialService(),
);

final bleServiceProvider = Provider<BleRobotService>((ref) {
  final svc = BleRobotService(
    onConnectedDeviceId: (id) {
      unawaited(ref.read(settingsRepositoryProvider).saveLastBleDeviceId(id));
    },
  );
  ref.onDispose(() => unawaited(svc.dispose()));
  return svc;
});

final dualCameraServiceProvider = Provider<DualCameraService>(
  (ref) => DualCameraService(),
);

final hapticsServiceProvider = Provider<HapticsService>(
  (ref) => HapticsService(),
);

final calendarServiceProvider = Provider<CalendarService>(
  (ref) => CalendarService(),
);

final locationServiceProvider = Provider<LocationService>(
  (ref) => LocationService(),
);

final notificationServiceProvider = Provider<NotificationService>(
  (ref) => NotificationService(),
);

final weatherServiceProvider = Provider<WeatherService>(
  (ref) => WeatherService(),
);

final musicServiceProvider = Provider<MusicService>(
  (ref) => MusicService(),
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

final ambientSoundServiceProvider = Provider<AmbientSoundService>(
  (ref) => AmbientSoundService(),
);

final deviceEnvServiceProvider = Provider<DeviceEnvService>(
  (ref) => DeviceEnvService(),
);

final reflectionBrainServiceProvider = Provider<ReflectionBrainService>(
  (ref) => ReflectionBrainService(),
);

final capabilityGapServiceProvider = Provider<CapabilityGapService>(
  (ref) => CapabilityGapService(),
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

final hideAndSeekTickDurationProvider = Provider<Duration>(
  (ref) => const Duration(seconds: 1),
);

final hideAndSeekHintIntervalProvider = Provider<Duration>(
  (ref) => const Duration(seconds: 25),
);

final hideAndSeekMaxSearchDurationProvider = Provider<Duration>(
  (ref) => const Duration(seconds: 120),
);

final lifeTickDurationProvider = Provider<Duration>(
  (ref) => const Duration(seconds: 4),
);

final bodySenseConfirmDurationProvider = Provider<Duration>(
  (ref) => const Duration(milliseconds: 200),
);

final rpsCooldownDurationProvider = Provider<Duration>(
  (ref) => const Duration(milliseconds: 1200),
);

final playRandomProvider = Provider<math.Random>(
  (ref) => math.Random(),
);

final relocalizeTimeoutProvider = Provider<Duration>(
  (ref) => const Duration(seconds: 4),
);

final accelerometerStreamProvider = Provider<Stream<AccelerometerEvent>>(
  (ref) => accelerometerEventStream(),
);

final gyroscopeStreamProvider = Provider<Stream<GyroscopeEvent>>(
  (ref) => gyroscopeEventStream(),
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

final class const _MoodAction(final RobotMood mood) extends _QueuedAction;

/// ロボットの顔・カメラ・BLE・ジャイロ・Gemini Live AI・永続記憶・追従を統合制御するコントローラ。
class RobotController() extends Notifier<RobotUiState> {
  StreamSubscription<BleConnectionStatus>? _bleStatusSub;
  StreamSubscription<String>? _bleErrSub;
  StreamSubscription<BotTelemetry>? _telemSub;
  StreamSubscription<BotCalibration>? _calibSub;
  StreamSubscription<FaceDetectionResult>? _visionSub;
  StreamSubscription<ArkitSpatialUpdate>? _spatialSub;
  StreamSubscription<DeviceThermalLevel>? _thermalSub;
  StreamSubscription<GyroscopeEvent>? _gyroSub;
  StreamSubscription<AccelerometerEvent>? _accelSub;
  StreamSubscription<Uint8List>? _micSub;
  StreamSubscription<double>? _outputLevelSub;
  StreamSubscription<GeminiLiveServerEvent>? _liveEventSub;
  StreamSubscription<bool>? _liveConnSub;
  StreamSubscription<String>? _liveErrSub;
  StreamSubscription<WakeWordHit>? _wakeWordSub;
  StreamSubscription<bool>? _wakeWordStateSub;
  StreamSubscription<AmbientSoundEvent>? _ambientSoundSub;
  StreamSubscription<DeviceEnvironmentState>? _deviceEnvSub;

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
  int _hideAndSeekEpoch = 0;
  int _calibrationEpoch = 0;
  bool _calibrationCancelRequested = false;
  bool _isNavigating = false;
  bool _isStartingSpatial = false;
  OccupancyGrid? _latestSpatialGrid;
  Completer<bool>? _activeNavCompleter;

  Timer? _hideAndSeekTimer;
  Timer? _hideVerifyTimeoutTimer;
  Timer? _hideNextSearchTimer;
  int _hidePatrolEpoch = 0;
  DateTime? _hideAndSeekVerifyIgnoreUntil;
  final HideAndSeekDetectionFilter _hideAndSeekDetectionFilter =
      HideAndSeekDetectionFilter();
  final List<SpatialPoint> _hideAndSeekVisited = [];
  final List<SpatialPoint> _hideAndSeekFailed = [];
  DateTime? _hideAndSeekLastHintAt;
  int _hideAndSeekReadyGraceTicks = 0;
  bool _hideAndSeekUsesSpatial = false;
  final StringBuffer _hideAndSeekVoiceBuffer = StringBuffer();

  Timer? _lifeTimer;
  Timer? _thoughtClearTimer;
  Timer? _playTimer;
  Timer? _handGestureClearTimer;
  int _playEpoch = 0;
  BodySenseDetector _bodySense = BodySenseDetector();
  final SmoothVelocityRamper _velocityRamper = SmoothVelocityRamper();
  final VisualChangeGate _visualGate = VisualChangeGate();
  final StillnessMotionDetector _darumaMotion = StillnessMotionDetector();
  DateTime _lastLifeTickAt = DateTime.now();
  DateTime _lastUserInteractionAt = DateTime.now();
  double _smoothedCameraBrightness = 0.5;
  SpatialPose? _lastWaypointCalcPose;
  final Set<String> _filingCapabilityGapIds = {};
  DateTime? _lastAutonomousActionAt;
  DateTime? _lastProactiveCueAt;
  DateTime? _lastHandGestureAt;
  DateTime? _lastBodyPoseAt;
  DateTime? _lastAmbientSoundReactAt;
  DateTime? _lastRecognizedPersonSeenAt;
  final Map<String, DateTime> _lastGreetedByPerson = {};
  bool _lowBatteryNotified = false;
  HandGesture _lastProcessedHandGesture = HandGesture.none;
  bool _wasPersonVisible = false;
  DateTime? _lastCoSpeechAt;
  DateTime? _lastBondPersistAt;
  bool _forceNextLiveFrame = false;
  late math.Random _playRng = math.Random();
  int _memoryResetEpoch = 0;
  final List<DateTime> _autoFiledGapTimestamps = [];

  final Queue<_QueuedAction> _actionQueue = Queue<_QueuedAction>();
  bool _isDrainingQueue = false;

  DateTime? _lastTargetSeenAt;
  double _lastTargetCenterX = 0.5;
  static const _searchTimeout = Duration(milliseconds: 3500);

  final Map<String, Timer> _activeForegroundTimers = <String, Timer>{};
  final Set<String> _announcedEventKeys = <String>{};
  DateTime? _lastUpcomingEventCheckAt;
  Timer? _petResetTimer;
  Timer? _petLiveIdleTimer;
  Timer? _liveIdleTimer;
  Timer? _turnCompleteGraceTimer;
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
  bool _autoResumedThisSession = false;
  bool _pendingTurnComplete = false;
  bool _liveConnectionHadError = false;
  bool _bleBannerIsError = false;
  bool _petTriggeredLive = false;
  bool _settingsLoaded = false;
  bool _memoryLoaded = false;
  int _pendingPreloadBondXp = 0;
  int _pendingPreloadPetCount = 0;
  String? _pendingPetLiveCueAfterInit;
  bool _isStartingWakeWord = false;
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
  Future<void> _memorySaveQueue = Future<void>.value();
  Future<void> _toolCallQueue = Future<void>.value();
  int _inFlightToolCalls = 0;
  int _toolStopEpoch = 0;

  @override
  RobotUiState build() {
    _bodySense = BodySenseDetector(
      minConfirmDuration: ref.read(bodySenseConfirmDurationProvider),
    );
    _playRng = ref.read(playRandomProvider);
    final camera = ref.read(dualCameraServiceProvider);
    final audio = ref.read(liveAudioServiceProvider);
    final spatial = ref.read(arkitSpatialServiceProvider);
    final wakeWord = ref.read(wakeWordServiceProvider);
    ref.onDispose(() => _cleanup(camera, audio, spatial, wakeWord));
    unawaited(_initialize());
    return RobotUiState.initial();
  }

  /// メモリの並行書き込み競合による古いデータ上書きを防ぐため、直列キュー経由で永続化する。
  /// 初期ロード完了前およびストレージ読み込み失敗中は、空状態での既存データ上書き破壊を防ぐ。
  Future<void> _persistMemorySnapshot() {
    if (!_memoryLoaded || _memoryRepo.lastLoadFailed) {
      return Future<void>.value();
    }
    final snapshot = _memorySnapshot;
    return _memorySaveQueue = _memorySaveQueue
        .then((_) async {
          if (!ref.mounted || !_memoryLoaded || _memoryRepo.lastLoadFailed) {
            return;
          }
          await _memoryRepo.save(snapshot);
        })
        .catchError((Object err, StackTrace _) {
          debugPrint('[RobotController] Memory save failed: $err');
        });
  }

  /// 環境音分類の有効状態を、設定・ナイトモード・サーマル（Swift 側と同じ serious 以上停止）で一元同期する。
  void _syncAmbientSoundEnabled() {
    if (kIsWeb || !ref.mounted) {
      return;
    }
    final thermalPaused = ThermalPolicy.forLevel(
      state.thermalLevel,
    ).pauseAmbientSound;
    unawaited(
      _ambientSound.setEnabled(
        enabled:
            state.settings.ambientSoundEnabled &&
            !state.isNightMode &&
            !thermalPaused,
      ),
    );
  }

  /// 待機復帰時の基準表情を、熱保護・ナイトモード・かくれんぼ目隠し・Live 接続の優先順位で決定する。
  RobotMood _restingMood() {
    if (state.thermalLevel == DeviceThermalLevel.critical ||
        state.isNightMode ||
        state.hideAndSeek.isAntiCheatBlind) {
      return RobotMood.sleepy;
    }
    return state.liveConnected ? RobotMood.listening : RobotMood.neutral;
  }

  /// 待機復帰時の基準バナーを、熱保護・Live 接続・デフォルトの優先順位で決定する。
  String _restingBanner() {
    if (state.thermalLevel == DeviceThermalLevel.critical) {
      return state.settings.faceStyle.profile.thermalRestBanner;
    }
    return state.liveConnected
        ? _connectedBanner(state.settings)
        : _defaultBanner(state.settings);
  }

  Future<void> _clearMemoryStorage() {
    return _memorySaveQueue = _memorySaveQueue
        .then((_) async {
          await _memoryRepo.clear();
        })
        .catchError((Object err, StackTrace _) {
          debugPrint('[RobotController] Memory clear failed: $err');
        });
  }

  RobotUiState get _ui => state;
  set _ui(RobotUiState next) => state = next;
  Ref get _ref => ref;

  ArkitSpatialService get _spatial => ref.read(arkitSpatialServiceProvider);
  BleRobotService get _ble => ref.read(bleServiceProvider);
  DualCameraService get _camera => ref.read(dualCameraServiceProvider);
  HapticsService get _haptics => ref.read(hapticsServiceProvider);
  CalendarService get _calendar => ref.read(calendarServiceProvider);
  LocationService get _location => ref.read(locationServiceProvider);
  NotificationService get _notifications =>
      ref.read(notificationServiceProvider);
  WeatherService get _weather => ref.read(weatherServiceProvider);
  MusicService get _music => ref.read(musicServiceProvider);
  ThermalMonitorService get _thermal => ref.read(thermalMonitorServiceProvider);
  WakeWordService get _wakeWord => ref.read(wakeWordServiceProvider);
  LiveAudioService get _audio => ref.read(liveAudioServiceProvider);
  GeminiLiveService get _live => ref.read(geminiLiveServiceProvider);
  SettingsRepository get _settingsRepo => ref.read(settingsRepositoryProvider);
  MemoryRepository get _memoryRepo => ref.read(memoryRepositoryProvider);
  AmbientSoundService get _ambientSound =>
      ref.read(ambientSoundServiceProvider);
  DeviceEnvService get _deviceEnv => ref.read(deviceEnvServiceProvider);
  ReflectionBrainService get _reflectionBrain =>
      ref.read(reflectionBrainServiceProvider);
  CapabilityGapService get _capabilityGapService =>
      ref.read(capabilityGapServiceProvider);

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

  bool _isDirectionSensorHealthy({required bool isRear}) {
    if (state.telemetry.isCliffBlocked || state.telemetry.isEstopActive) {
      return false;
    }
    if (state.settings.demoMode) {
      return true;
    }
    final tofAvailable = isRear
        ? state.telemetry.isRearTofAvailable
        : state.telemetry.isFrontTofAvailable;
    final depthAvailable = isRear
        ? state.face.hasRearLidarDepth
        : state.face.hasFrontTrueDepth;
    return (_isTelemetryFresh && tofAvailable) || depthAvailable;
  }

  bool get _frontSensorHealthy => _isDirectionSensorHealthy(isRear: false);

  bool get _rearSensorHealthy => _isDirectionSensorHealthy(isRear: true);

  void _clearFollowState({bool clearModeToIdle = false}) {
    if (state.followMode == FollowMode.off &&
        !state.isSearchingTarget &&
        !clearModeToIdle) {
      return;
    }
    state = state.copyWith(
      followMode: FollowMode.off,
      isSearchingTarget: false,
      mode: clearModeToIdle
          ? (state.liveConnected ? RobotMode.liveAi : RobotMode.idle)
          : null,
    );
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
    final (loadedSettings, loadedMemory) = await (
      _settingsRepo.load(),
      _memoryRepo.load(),
    ).wait;
    if (!ref.mounted) {
      return;
    }
    _settingsLoaded = true;
    _memoryLoaded = true;
    var mergedMemory = loadedMemory;
    if (_pendingPreloadBondXp > 0 || _pendingPreloadPetCount > 0) {
      mergedMemory = mergedMemory.recordInteraction(
        xpDelta: _pendingPreloadBondXp,
        petDelta: _pendingPreloadPetCount,
      );
      _pendingPreloadBondXp = 0;
      _pendingPreloadPetCount = 0;
    }
    _memorySnapshot = mergedMemory;
    state = state.copyWith(
      settings: loadedSettings,
      memories: mergedMemory.facts,
      savedPlaces: mergedMemory.places,
      bond: mergedMemory.bond,
      learnedSkills: mergedMemory.skills,
      diaryEntries: mergedMemory.diaryEntries,
      capabilityGaps: mergedMemory.capabilityGaps,
    );
    final pendingPetCue = _pendingPetLiveCueAfterInit;
    _pendingPetLiveCueAfterInit = null;
    if (pendingPetCue != null && loadedSettings.hasGeminiCredentials) {
      unawaited(_startPetTriggeredLiveSession(pendingPetCue));
    }
    final lastBleDeviceId = await _settingsRepo.loadLastBleDeviceId();
    _ble
      ..setAuthPin(loadedSettings.blePin)
      ..setPreferredDeviceId(lastBleDeviceId)
      ..setDemoMode(loadedSettings.demoMode);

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
          _haltActiveMotion();
          if (_bleBannerIsError) {
            _bleBannerIsError = false;
          } else if (!state.liveConnected &&
              (state.statusBanner.startsWith('BLE デバイス') ||
                  state.statusBanner.startsWith('BLE 接続完了'))) {
            nextBanner = _defaultBanner(state.settings);
          }
      }
      state = state.copyWith(
        bleStatus: status,
        supportsHardwareCalibration: _ble.supportsHardwareCalibration,
        calibration: _ble.currentCalibration,
        statusBanner: nextBanner,
      );
    });
    _bleErrSub = _ble.errorStream.listen((err) {
      _bleBannerIsError = true;
      state = state.copyWith(statusBanner: err);
    });
    _telemSub = _ble.telemetryStream.listen((telem) {
      _lastTelemetryAt = telem.receivedAt ?? DateTime.now();
      state = state.copyWith(telemetry: telem);
    });
    _calibSub = _ble.calibrationStream.listen((calib) {
      if (!ref.mounted) {
        return;
      }
      state = state.copyWith(
        calibration: calib,
        supportsHardwareCalibration: _ble.supportsHardwareCalibration,
      );
    });
    _visionSub = _camera.visionStream.listen(_onFaceUpdated);
    _spatialSub = _spatial.spatialStream.listen(_onSpatialUpdated);
    _outputLevelSub = _audio.outputLevelStream.listen((rawLevel) {
      final level = rawLevel.clamp(0.0, 1.0);
      if (level > 0.01) {
        _turnCompleteGraceTimer?.cancel();
        _turnCompleteGraceTimer = null;
      } else if (_pendingTurnComplete &&
          (state.speechLevel > 0.01 || _turnCompleteGraceTimer == null)) {
        _scheduleTurnCompleteRelease(const Duration(milliseconds: 250));
      }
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
        if (_wantsLiveSession &&
            !_autoResumedThisSession &&
            (_live.latestResumptionHandle?.isNotEmpty ?? false) &&
            state.thermalLevel != DeviceThermalLevel.critical) {
          _autoResumedThisSession = true;
          _pendingResumptionHandle = _live.latestResumptionHandle;
          _connectedLivePersona = null;
          _clearPendingTurnComplete();
          state = state.copyWith(liveConnected: false, speechLevel: 0);
          unawaited(_stopLiveMediaStreams());
          unawaited(_attemptUnexpectedDropResume());
          return;
        }
        _connectedLivePersona = null;
        _wantsLiveSession = false;
        _petTriggeredLive = false;
        _petLiveIdleTimer?.cancel();
        _petLiveIdleTimer = null;
        _cancelLiveIdleTimer();
        _clearPendingTurnComplete();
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
      _ambientSoundSub = _ambientSound.soundStream.listen(_onAmbientSoundEvent);
      _syncAmbientSoundEnabled();
      _deviceEnvSub = _deviceEnv.envStream.listen(_onDeviceEnvironmentUpdated);
      final initialEnv = await _deviceEnv.currentEnvironment();
      if (ref.mounted) {
        _onDeviceEnvironmentUpdated(initialEnv);
      }
      if (!ref.mounted) {
        return;
      }
    }

    try {
      await WakelockPlus.enable();
    } on Object catch (_) {
      // テスト環境等で未実装の場合はスキップ
    }
    if (!ref.mounted) {
      return;
    }

    _gyroSub = ref.read(gyroscopeStreamProvider).listen(
      _onGyroEvent,
      onError: (Object _) {
        // センサー非対応環境
      },
    );
    _accelSub = ref.read(accelerometerStreamProvider).listen(
      _onAccelerometerEvent,
      onError: (Object _) {
        // 加速度センサー非対応環境
      },
    );

    if (!kIsWeb) {
      _startIdleTimer();
      _startLifeTimer();
      // 音声ウェイクワード待機は重い DualCam 起動を待たず並列で即立ち上げ、起動直後から音声応答可能にする
      await Future.wait([
        _syncWakeWordListening(),
        () async {
          final (spatialSupported, hasSavedMap, enrolled) = await (
            _spatial.isSupported(),
            _spatial.hasSavedWorldMap(),
            _camera.listEnrolledFaces(),
          ).wait;
          if (!ref.mounted) {
            return;
          }
          state = state.copyWith(
            enrolledFaceNames: enrolled,
            spatial: state.spatial.copyWith(
              isSupported: spatialSupported,
              hasSavedWorldMap: hasSavedMap,
            ),
          );
          await _startCameraIfPermitted(loadedSettings);
        }(),
      ]);
    }
  }

  void _startIdleTimer() {
    _idleTimer?.cancel();
    _idleTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (!ref.mounted ||
          state.liveConnected ||
          state.followMode != FollowMode.off ||
          state.spatial.isActive ||
          state.hideAndSeek.isActive ||
          state.playActivity.isActive ||
          _isDrainingQueue) {
        return;
      }
      if (state.mood == RobotMood.sleepy && !kIsWeb) {
        // ナイトモード・熱保護中は夜間の不要振動を避ける
        if (!state.isNightMode &&
            state.thermalLevel != DeviceThermalLevel.critical) {
          unawaited(_haptics.play(PetHapticPattern.heartbeat));
        }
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
    } on Object catch (_) {
      // 実機外では無視
    }
  }

  void _onFaceUpdated(FaceDetectionResult face) {
    if (face.sessionInterrupted) {
      // カメラ中断時は盲目走行を防ぐため進行中の駆動・追従・かくれんぼ・遊びを即座に安全停止する
      _cancelHideAndSeekSync(stopSpatial: true);
      _cancelPlayActivityTimers();
      _cancelQueuedActions();
      _cancelSpatialNavigation();
      unawaited(sendMotor(0, 0));
      state = state.copyWith(
        face: face,
        followMode: FollowMode.off,
        isSearchingTarget: false,
        hideAndSeek: const HideAndSeekState(),
        playActivity: const PlayActivityState(),
        statusBanner: '熱保護等でカメラが一時中断したため停止しました（省電力シングル切替推奨）',
      );
      return;
    }

    // かくれんぼカウントダウン中（ズル防止）は Vision 検出を完全に遮断する
    if (state.hideAndSeek.isAntiCheatBlind) {
      return;
    }

    state = state.copyWith(face: face);

    if (state.hideAndSeek.phase == HideAndSeekPhase.searching) {
      _handleHideAndSeekVision(
        faceDetected: face.detected,
        personDetected: face.personDetected,
        faceWidth: face.width,
        personHeight: face.personHeight > 0 ? face.personHeight : face.height,
        seenFromRear: !face.sourceIsFront,
        recognizedPersonName: face.recognizedPersonName,
      );
    }

    if (face.detected || face.personDetected) {
      _lastActivityAt = DateTime.now();
      final isThermalCritical =
          state.thermalLevel == DeviceThermalLevel.critical;
      final wasSleepy = state.mood == RobotMood.sleepy;
      var greetedOnArrival = false;
      if (!_wasPersonVisible &&
          !isThermalCritical &&
          !state.isNightMode &&
          state.settings.autonomousLifeEnabled &&
          state.followMode == FollowMode.off &&
          !state.spatial.isActive &&
          !state.hideAndSeek.isActive &&
          !state.playActivity.isActive &&
          !state.isPickedUp &&
          !_isDrainingQueue &&
          !state.isTurning &&
          state.mood != RobotMood.speaking &&
          !state.isBeingPetted) {
        final now = DateTime.now();
        final decision = AutonomousLifePlanner.decideNext(
          drives: state.drives,
          dayPhase: DayPhase.fromDateTime(now),
          personVisible: true,
          personJustArrived: true,
          isLiveConnected: _live.isConnected,
          canMoveSafely:
              !state.telemetry.isCliffBlocked && !state.telemetry.isEstopActive,
          sinceLastInteraction: now.difference(_lastUserInteractionAt),
          sinceLastAutonomousAction: _lastAutonomousActionAt != null
              ? now.difference(_lastAutonomousActionAt!)
              : const Duration(minutes: 5),
          sinceLastProactiveCue: _lastProactiveCueAt != null
              ? now.difference(_lastProactiveCueAt!)
              : const Duration(minutes: 5),
        );
        if (decision.type != AutonomousIntentType.none) {
          greetedOnArrival = true;
          _applyAutonomousDecision(decision, now);
        }
      }
      _wasPersonVisible = true;
      if (wasSleepy &&
          !state.liveConnected &&
          !state.isNightMode &&
          !state.playActivity.isActive &&
          !state.hideAndSeek.isActive &&
          !state.isPickedUp &&
          !isThermalCritical) {
        state = state.copyWith(
          mood: RobotMood.happy,
          statusBanner: _defaultBanner(state.settings),
        );
      } else if (!greetedOnArrival &&
          !isThermalCritical &&
          !state.isNightMode &&
          !state.playActivity.isActive &&
          !state.hideAndSeek.isActive &&
          !state.isPickedUp &&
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
          unawaited(_playEffect(RobotSoundEffect.happy));
          _triggerImmediateVisualFrame();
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
    } else {
      _wasPersonVisible = false;
    }

    _checkDarumaStillness(face);
    if (face.sourceIsFront) {
      _updateCameraBrightness(face.ambientBrightness);
      _handleRecognizedPerson(
        face.recognizedPersonName,
        face.recognizedPersonConfidence,
      );
      if (face.handGesture != HandGesture.none) {
        _handleHandGesture(face.handGesture);
      } else if (state.latestHandGesture != HandGesture.none) {
        _handGestureClearTimer?.cancel();
        _handGestureClearTimer = null;
        state = state.copyWith(latestHandGesture: HandGesture.none);
      }
      if (face.bodyPose != BodyPoseAction.none) {
        _handleBodyPose(face.bodyPose);
      }
    }

    // かくれんぼ中や遊び中・持ち上げ中や追従操舵は前面カメラの検出結果のときのみ実行
    if (state.hideAndSeek.isActive ||
        state.playActivity.isActive ||
        state.isPickedUp ||
        !face.sourceIsFront ||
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

  Future<void> sendMotor(
    int leftPct,
    int rightPct, {
    bool emergencyStop = false,
  }) async {
    if (emergencyStop || (leftPct == 0 && rightPct == 0)) {
      _velocityRamper.emergencyStop();
    }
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

  /// 現在の設置姿勢を新しい重力基準として再キャリブレーションし、「抱っこ中」張り付きを解除する。
  void recalibrateBodyPosture() {
    _bodySense.reset();
    if (state.isPickedUp) {
      state = state.copyWith(
        isPickedUp: false,
        mood: _restingMood(),
        statusBanner: '設置姿勢を再キャリブレーションしました',
      );
    }
  }

  /// 手動操作ボタン用：追従・AI連続動作キュー・かくれんぼを中断して即座に手動駆動する。
  Future<void> manualDrive(int leftPct, int rightPct) async {
    if (state.hideAndSeek.isActive) {
      await stopHideAndSeek();
    }
    if (state.playActivity.isActive) {
      await stopPlayActivity();
    }
    _cancelQueuedActions();
    _cancelSpatialNavigation();
    _clearFollowState();
    if ((leftPct != 0 || rightPct != 0) && state.isPickedUp) {
      _bodySense.reset();
      state = state.copyWith(isPickedUp: false);
    }
    await sendMotor(leftPct, rightPct);
  }

  Future<void> emergencyStop() async {
    unawaited(_haptics.play(PetHapticPattern.shiver));
    _spatialEpoch++;
    _cancelHideAndSeekSync(stopSpatial: false);
    _cancelPlayActivityTimers();
    _cancelLiveIdleTimer();
    _cancelQueuedActions();
    _cancelSpatialNavigation();
    if (state.spatial.isActive || _isStartingSpatial) {
      unawaited(
        stopSpatialExploration(
          updateStatusBanner: false,
          preserveHideAndSeek: true,
        ),
      );
    }
    await sendMotor(0, 0, emergencyStop: true);
    state = state.copyWith(
      mode: RobotMode.idle,
      followMode: FollowMode.off,
      isSearchingTarget: false,
      hideAndSeek: const HideAndSeekState(),
      playActivity: const PlayActivityState(),
      mood: RobotMood.surprised,
      statusBanner: '緊急停止しました',
    );
  }

  Future<void> setFollowMode(FollowMode nextMode) async {
    if (nextMode != FollowMode.off &&
        ThermalPolicy.forLevel(state.thermalLevel).pauseSpatialExploration) {
      state = state.copyWith(
        statusBanner: state.settings.faceStyle.profile.thermalRestBanner,
      );
      return;
    }
    if (nextMode != FollowMode.off) {
      if (state.hideAndSeek.isActive) {
        await stopHideAndSeek();
      }
      if (state.playActivity.isActive) {
        await stopPlayActivity();
      }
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
              ? _connectedBanner(state.settings)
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

  void setMood(RobotMood mood) {
    state = state.copyWith(mood: mood);
  }

  Future<void> updateSettings(RobotSettings next) async {
    final prevDemo = state.settings.demoMode;
    final prevDual = state.settings.dualCameraEnabled;
    final prevPersona = state.settings.faceStyle.persona;
    final prevPin = state.settings.blePin;
    final prevAmbientSound = state.settings.ambientSoundEnabled;
    final prevNightAuto = state.settings.nightModeAutoEnabled;
    final prevProactiveVideo = state.settings.proactiveVideoEnabled;
    state = state.copyWith(settings: next);

    // 初期 Keychain 読み込み完了前、または読み込み失敗時は空デフォルト値で
    // 既存の認証情報（API Key / PAT / BLE PIN 等）を上書き破壊しないよう保存を抑止する
    final canPersistSettings = _settingsLoaded && !_settingsRepo.lastLoadFailed;
    if (canPersistSettings) {
      _settingsSaveQueue = _settingsSaveQueue
          .then((_) async {
            if (ref.mounted &&
                _settingsLoaded &&
                !_settingsRepo.lastLoadFailed) {
              await _settingsRepo.save(state.settings);
            }
          })
          .catchError((Object err, StackTrace _) {
            debugPrint('[RobotController] Settings save failed: $err');
          });
      await _settingsSaveQueue;
      if (!ref.mounted) {
        return;
      }
    }

    if (prevPersona != next.faceStyle.persona) {
      _live.clearResumptionHandle();
      _pendingResumptionHandle = null;
      if (_wantsLiveSession || state.liveConnected) {
        await _ensureDesiredLivePersona();
      }
    }

    if (prevPin != next.blePin) {
      _ble.setAuthPin(next.blePin);
    }
    if (prevDemo != next.demoMode) {
      if (state.spatial.isActive || _isStartingSpatial) {
        await stopSpatialExploration(
          updateStatusBanner: false,
          preserveHideAndSeek: true,
        );
        if (!ref.mounted) {
          return;
        }
      }
      _haltActiveMotion();
      _ble.setDemoMode(next.demoMode);
      if (!state.liveConnected) {
        state = state.copyWith(statusBanner: _restingBanner());
      }
    }
    if (prevDual != next.dualCameraEnabled &&
        !kIsWeb &&
        !state.spatial.isActive) {
      await _startCameraIfPermitted(next);
    }
    if (prevProactiveVideo != next.proactiveVideoEnabled) {
      _live.configureSessionOptions(
        proactiveVideoEnabled: next.proactiveVideoEnabled,
      );
      _visualGate.reset();
      if (state.liveConnected) {
        _restartLiveVideoTimer();
      }
    }
    if (prevAmbientSound != next.ambientSoundEnabled && !kIsWeb) {
      _syncAmbientSoundEnabled();
    }
    if (prevNightAuto != next.nightModeAutoEnabled) {
      _syncNightMode();
    }
    await _syncWakeWordListening();
  }

  /// BLE 切断・デモ切替などのトランスポート遷移時に、全ての自律走行ループ・キュー・追従・空間探索を即座に停止する。
  void _haltActiveMotion() {
    _spatialEpoch++;
    _cancelHideAndSeekSync(stopSpatial: false);
    if (state.hideAndSeek.isActive) {
      state = state.copyWith(hideAndSeek: const HideAndSeekState());
    }
    _cancelPlayActivityTimers();
    if (state.playActivity.isActive) {
      state = state.copyWith(playActivity: const PlayActivityState());
    }
    _cancelQueuedActions();
    _cancelSpatialNavigation();
    if (state.spatial.isActive || _isStartingSpatial) {
      unawaited(
        stopSpatialExploration(
          updateStatusBanner: false,
          preserveHideAndSeek: true,
        ),
      );
    }
    _clearFollowState(clearModeToIdle: true);
    unawaited(_ble.sendMotor(leftPct: 0, rightPct: 0));
  }

  String _connectedBanner(RobotSettings s) {
    final profile = s.faceStyle.profile;
    return '${profile.displayName}と会話中（声: ${profile.voiceName}）';
  }

  String _defaultBanner(RobotSettings s) => s.demoMode
      ? 'デモモード待機中（画面タップで会話・テスト可）'
      : 'BLE 実機モード（${BleProtocol.deviceName}）';

  void _cleanup(
    DualCameraService camera,
    LiveAudioService audio,
    ArkitSpatialService spatial,
    WakeWordService wakeWord,
  ) {
    _liveSessionEpoch++;
    _wakeWordEpoch++;
    _navEpoch++;
    _hideAndSeekEpoch++;
    _hidePatrolEpoch++;
    _playEpoch++;
    _isNavigating = false;
    _wantsLiveSession = false;
    _hideAndSeekTimer?.cancel();
    _hideVerifyTimeoutTimer?.cancel();
    _hideNextSearchTimer?.cancel();
    _lifeTimer?.cancel();
    _thoughtClearTimer?.cancel();
    _playTimer?.cancel();
    _handGestureClearTimer?.cancel();
    _completeActiveNav(false);
    _videoFrameTimer?.cancel();
    _turnTimeoutTimer?.cancel();
    _petResetTimer?.cancel();
    for (final timer in _activeForegroundTimers.values) {
      timer.cancel();
    }
    _activeForegroundTimers.clear();
    _petLiveIdleTimer?.cancel();
    _cancelLiveIdleTimer();
    _turnCompleteGraceTimer?.cancel();
    _smileResetTimer?.cancel();
    _idleTimer?.cancel();
    unawaited(_bleStatusSub?.cancel());
    unawaited(_bleErrSub?.cancel());
    unawaited(_telemSub?.cancel());
    unawaited(_calibSub?.cancel());
    unawaited(_visionSub?.cancel());
    unawaited(_spatialSub?.cancel());
    unawaited(_thermalSub?.cancel());
    unawaited(_gyroSub?.cancel());
    unawaited(_accelSub?.cancel());
    unawaited(_micSub?.cancel());
    unawaited(_outputLevelSub?.cancel());
    unawaited(_liveEventSub?.cancel());
    unawaited(_liveConnSub?.cancel());
    unawaited(_liveErrSub?.cancel());
    unawaited(_wakeWordSub?.cancel());
    unawaited(_wakeWordStateSub?.cancel());
    unawaited(_ambientSoundSub?.cancel());
    unawaited(_deviceEnvSub?.cancel());
    unawaited(camera.stop());
    unawaited(audio.stopCapture());
    unawaited(spatial.stop());
    unawaited(wakeWord.stopListening());
  }
}
