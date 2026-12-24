import 'package:ai_bot_app/domain/ambient_senses.dart';
import 'package:ai_bot_app/domain/ble_protocol.dart';
import 'package:ai_bot_app/domain/body_sense.dart';
import 'package:ai_bot_app/domain/bot_memory.dart';
import 'package:ai_bot_app/domain/character_profile.dart';
import 'package:ai_bot_app/domain/companion_life.dart';
import 'package:ai_bot_app/domain/hide_and_seek.dart';
import 'package:ai_bot_app/domain/play_activity.dart';
import 'package:ai_bot_app/domain/robot_mood.dart';
import 'package:ai_bot_app/domain/spatial_map.dart';
import 'package:ai_bot_app/domain/thermal_policy.dart';

export 'package:ai_bot_app/domain/robot_mood.dart';

enum FaceStyle() {
  catRive,
  catIllust,
  oneesanRive,
  oneesanIllust,
  dogRive,
  dogIllust,
  kaomojiRive;

  String get displayLabel => switch (this) {
    FaceStyle.catRive => 'ねこ (Rive)',
    FaceStyle.catIllust => 'ねこ (イラスト)',
    FaceStyle.oneesanRive => 'お姉さん (Rive)',
    FaceStyle.oneesanIllust => 'お姉さん (イラスト)',
    FaceStyle.dogRive => '犬 (Rive)',
    FaceStyle.dogIllust => '犬 (イラスト)',
    FaceStyle.kaomojiRive => '顔文字 (Rive)',
  };

  bool get isRive => switch (this) {
    FaceStyle.catRive ||
    FaceStyle.oneesanRive ||
    FaceStyle.dogRive ||
    FaceStyle.kaomojiRive => true,
    FaceStyle.catIllust ||
    FaceStyle.oneesanIllust ||
    FaceStyle.dogIllust => false,
  };

  bool get isCat => this == FaceStyle.catRive || this == FaceStyle.catIllust;
  bool get isOneesan =>
      this == FaceStyle.oneesanRive || this == FaceStyle.oneesanIllust;
  bool get isDog => this == FaceStyle.dogRive || this == FaceStyle.dogIllust;
  bool get isKaomoji => this == FaceStyle.kaomojiRive;

  CharacterProfile get profile => switch (this) {
    FaceStyle.catRive || FaceStyle.catIllust => CharacterProfile.cat,
    FaceStyle.oneesanRive ||
    FaceStyle.oneesanIllust => CharacterProfile.oneesan,
    FaceStyle.dogRive || FaceStyle.dogIllust => CharacterProfile.dog,
    FaceStyle.kaomojiRive => CharacterProfile.kaomoji,
  };

  CharacterPersona get persona => profile.persona;
}

enum RobotMode() {
  idle,
  followFace,
  liveAi,
  manual,
}

enum FollowMode() {
  off,
  face,
  person,
}

enum CameraCaptureMode() {
  dualComposite,
  frontOnly,
  rearUltraWide,
}

enum BleConnectionStatus() {
  disconnected,
  scanning,
  connecting,
  connected,
  demo,
}

class const FaceDetectionResult({
  required final bool detected,
  required final double centerX,
  required final double centerY,
  required final double width,
  required final double height,
  required final bool dualCameraActive,
  required final String activeCamera,
  final bool personDetected = false,
  final double personCenterX = 0.5,
  final double personCenterY = 0.5,
  final double personWidth = 0.0,
  final double personHeight = 0.0,
  final bool sourceIsFront = true,
  final bool sessionInterrupted = false,
  final bool lidarActive = false,
  final int rearDepthMinMm = 0xFFFF,
  final int rearDepthLeftMm = 0xFFFF,
  final int rearDepthCenterMm = 0xFFFF,
  final int rearDepthRightMm = 0xFFFF,
  final bool frontTrueDepthActive = false,
  final int frontDepthMm = 0xFFFF,
  final double smileScore = 0.0,
  final bool isLookingAtRobot = false,
  final HandGesture handGesture = HandGesture.none,
  final double handCenterX = 0.5,
  final double handCenterY = 0.5,
  final double handConfidence = 0.0,
  final BodyPoseAction bodyPose = BodyPoseAction.none,
  final double ambientBrightness = 0.5,
  final String? recognizedPersonName,
  final double recognizedPersonConfidence = 0.0,
}) {
  static const none = FaceDetectionResult(
    detected: false,
    centerX: 0.5,
    centerY: 0.5,
    width: 0,
    height: 0,
    dualCameraActive: false,
    activeCamera: 'front',
  );

  bool get hasRearLidarDepth =>
      lidarActive && rearDepthMinMm > 0 && rearDepthMinMm < 5000;

  bool get hasFrontTrueDepth =>
      frontTrueDepthActive && frontDepthMm > 0 && frontDepthMm < 5000;

  bool get isSmiling => detected && smileScore >= 0.58;

  String get frontDepthDisplay =>
      hasFrontTrueDepth ? '${(frontDepthMm / 10).round()}cm' : '--';

  String get rearLidarDisplay =>
      hasRearLidarDepth ? '${(rearDepthMinMm / 10).round()}cm' : '--';

  FaceDetectionResult copyWith({
    bool? dualCameraActive,
    String? activeCamera,
    bool? lidarActive,
    bool? frontTrueDepthActive,
  }) {
    final nextLidar = lidarActive ?? this.lidarActive;
    final resetDepth = lidarActive == false;
    final nextFrontTrueDepth =
        frontTrueDepthActive ?? this.frontTrueDepthActive;
    final resetFrontDepth = frontTrueDepthActive == false;
    return FaceDetectionResult(
      detected: detected,
      centerX: centerX,
      centerY: centerY,
      width: width,
      height: height,
      dualCameraActive: dualCameraActive ?? this.dualCameraActive,
      activeCamera: activeCamera ?? this.activeCamera,
      personDetected: personDetected,
      personCenterX: personCenterX,
      personCenterY: personCenterY,
      personWidth: personWidth,
      personHeight: personHeight,
      sourceIsFront: sourceIsFront,
      sessionInterrupted: sessionInterrupted,
      lidarActive: nextLidar,
      rearDepthMinMm: resetDepth ? 0xFFFF : rearDepthMinMm,
      rearDepthLeftMm: resetDepth ? 0xFFFF : rearDepthLeftMm,
      rearDepthCenterMm: resetDepth ? 0xFFFF : rearDepthCenterMm,
      rearDepthRightMm: resetDepth ? 0xFFFF : rearDepthRightMm,
      frontTrueDepthActive: nextFrontTrueDepth,
      frontDepthMm: resetFrontDepth ? 0xFFFF : frontDepthMm,
      smileScore: smileScore,
      isLookingAtRobot: isLookingAtRobot,
      handGesture: handGesture,
      handCenterX: handCenterX,
      handCenterY: handCenterY,
      handConfidence: handConfidence,
      bodyPose: bodyPose,
      ambientBrightness: ambientBrightness,
      recognizedPersonName: recognizedPersonName,
      recognizedPersonConfidence: recognizedPersonConfidence,
    );
  }
}

class const RobotSettings({
  final String apiKey = '',
  final String ephemeralToken = '',
  final String modelName = 'gemini-4-live',
  final String blePin = BleProtocol.defaultBlePin,
  final int maxSpeedPercent = 65,
  final double leftTrim = 1.0,
  final double rightTrim = 1.0,
  final bool dualCameraEnabled = true,
  final bool demoMode = true,
  final bool wakeWordEnabled = true,
  final bool autonomousLifeEnabled = true,
  final bool proactiveVideoEnabled = true,
  final bool soundEffectsEnabled = true,
  final bool showTelemetryHud = true,
  final bool ambientSoundEnabled = true,
  final bool nightModeAutoEnabled = true,
  final bool reflectionEnabled = true,
  final String githubToken = '',
  final String githubRepo = 'mono0926/electronics',
  final bool autoFileCapabilityGap = false,
  final FaceStyle faceStyle = FaceStyle.catRive,
}) {
  static final RegExp _githubRepoPattern = RegExp(
    r'^[A-Za-z0-9](?:[A-Za-z0-9-]{0,38})/[A-Za-z0-9._-]{1,100}$',
  );

  static bool isValidGitHubRepo(String repo) {
    final trimmed = repo.trim();
    if (!_githubRepoPattern.hasMatch(trimmed)) {
      return false;
    }
    final parts = trimmed.split('/');
    final repoName = parts[1];
    return repoName != '.' && repoName != '..';
  }

  bool get hasGeminiCredentials =>
      apiKey.trim().isNotEmpty || ephemeralToken.trim().isNotEmpty;

  bool get hasGitHubCredentials =>
      githubToken.trim().isNotEmpty && isValidGitHubRepo(githubRepo);

  RobotSettings copyWith({
    String? apiKey,
    String? ephemeralToken,
    String? modelName,
    String? blePin,
    int? maxSpeedPercent,
    double? leftTrim,
    double? rightTrim,
    bool? dualCameraEnabled,
    bool? demoMode,
    bool? wakeWordEnabled,
    bool? autonomousLifeEnabled,
    bool? proactiveVideoEnabled,
    bool? soundEffectsEnabled,
    bool? showTelemetryHud,
    bool? ambientSoundEnabled,
    bool? nightModeAutoEnabled,
    bool? reflectionEnabled,
    String? githubToken,
    String? githubRepo,
    bool? autoFileCapabilityGap,
    FaceStyle? faceStyle,
  }) {
    return RobotSettings(
      apiKey: apiKey ?? this.apiKey,
      ephemeralToken: ephemeralToken ?? this.ephemeralToken,
      modelName: modelName ?? this.modelName,
      blePin: blePin ?? this.blePin,
      maxSpeedPercent: maxSpeedPercent ?? this.maxSpeedPercent,
      leftTrim: leftTrim ?? this.leftTrim,
      rightTrim: rightTrim ?? this.rightTrim,
      dualCameraEnabled: dualCameraEnabled ?? this.dualCameraEnabled,
      demoMode: demoMode ?? this.demoMode,
      wakeWordEnabled: wakeWordEnabled ?? this.wakeWordEnabled,
      autonomousLifeEnabled:
          autonomousLifeEnabled ?? this.autonomousLifeEnabled,
      proactiveVideoEnabled:
          proactiveVideoEnabled ?? this.proactiveVideoEnabled,
      soundEffectsEnabled: soundEffectsEnabled ?? this.soundEffectsEnabled,
      showTelemetryHud: showTelemetryHud ?? this.showTelemetryHud,
      ambientSoundEnabled: ambientSoundEnabled ?? this.ambientSoundEnabled,
      nightModeAutoEnabled: nightModeAutoEnabled ?? this.nightModeAutoEnabled,
      reflectionEnabled: reflectionEnabled ?? this.reflectionEnabled,
      githubToken: githubToken ?? this.githubToken,
      githubRepo: githubRepo ?? this.githubRepo,
      autoFileCapabilityGap:
          autoFileCapabilityGap ?? this.autoFileCapabilityGap,
      faceStyle: faceStyle ?? this.faceStyle,
    );
  }
}

class const RobotUiState({
  required final RobotSettings settings,
  required final BleConnectionStatus bleStatus,
  required final BotTelemetry telemetry,
  required final FaceDetectionResult face,
  required final RobotMode mode,
  required final FollowMode followMode,
  required final RobotMood mood,
  required final CameraCaptureMode cameraMode,
  required final int leftMotorPct,
  required final int rightMotorPct,
  required final bool liveConnected,
  final bool wakeWordListening = false,
  required final bool isTurning,
  required final bool isSearchingTarget,
  required final int queuedActionCount,
  required final bool isBeingPetted,
  final double speechLevel = 0.0,
  final SpatialNavigationState spatial = const SpatialNavigationState(),
  final HideAndSeekState hideAndSeek = const HideAndSeekState(),
  final DeviceThermalLevel thermalLevel = DeviceThermalLevel.nominal,
  final CompanionDrives drives = const CompanionDrives(),
  final CompanionBondProfile bond = const CompanionBondProfile(),
  final List<SavedPlace> savedPlaces = const [],
  final CompanionThought? activeThought,
  final PlayActivityState playActivity = const PlayActivityState(),
  final bool isPickedUp = false,
  final HandGesture latestHandGesture = HandGesture.none,
  final int cachedLiveTokens = 0,
  final DeviceEnvironmentState deviceEnv = DeviceEnvironmentState.unknown,
  final AmbientSoundEvent? latestAmbientSound,
  final bool isNightMode = false,
  final String? activePersonName,
  final List<LearnedSkill> learnedSkills = const [],
  final List<DiaryEntry> diaryEntries = const [],
  final List<CapabilityGapRecord> capabilityGaps = const [],
  final List<String> enrolledFaceNames = const [],
  final bool isReflecting = false,
  final BotCalibration calibration = BotCalibration.defaults,
  final bool supportsHardwareCalibration = true,
  final bool calibrationRunning = false,
  final String calibrationStatusText = '',
  final List<String> calibrationLog = const [],
  required final List<MemoryFact> memories,
  required final String userTranscript,
  required final String aiTranscript,
  required final String statusBanner,
}) {
  factory initial() => const RobotUiState(
    settings: RobotSettings(),
    bleStatus: BleConnectionStatus.demo,
    telemetry: BotTelemetry.empty,
    face: FaceDetectionResult.none,
    mode: RobotMode.idle,
    followMode: FollowMode.off,
    mood: RobotMood.neutral,
    cameraMode: CameraCaptureMode.dualComposite,
    leftMotorPct: 0,
    rightMotorPct: 0,
    liveConnected: false,
    isTurning: false,
    isSearchingTarget: false,
    queuedActionCount: 0,
    isBeingPetted: false,
    memories: [],
    userTranscript: '',
    aiTranscript: '',
    statusBanner: 'デモモード待機中（画面タップで会話・テスト可）',
  );

  RobotUiState copyWith({
    RobotSettings? settings,
    BleConnectionStatus? bleStatus,
    BotTelemetry? telemetry,
    FaceDetectionResult? face,
    RobotMode? mode,
    FollowMode? followMode,
    RobotMood? mood,
    CameraCaptureMode? cameraMode,
    int? leftMotorPct,
    int? rightMotorPct,
    bool? liveConnected,
    bool? wakeWordListening,
    bool? isTurning,
    bool? isSearchingTarget,
    int? queuedActionCount,
    bool? isBeingPetted,
    double? speechLevel,
    SpatialNavigationState? spatial,
    HideAndSeekState? hideAndSeek,
    DeviceThermalLevel? thermalLevel,
    CompanionDrives? drives,
    CompanionBondProfile? bond,
    List<SavedPlace>? savedPlaces,
    CompanionThought? activeThought,
    bool clearActiveThought = false,
    PlayActivityState? playActivity,
    bool? isPickedUp,
    HandGesture? latestHandGesture,
    int? cachedLiveTokens,
    DeviceEnvironmentState? deviceEnv,
    AmbientSoundEvent? latestAmbientSound,
    bool clearLatestAmbientSound = false,
    bool? isNightMode,
    String? activePersonName,
    bool clearActivePersonName = false,
    List<LearnedSkill>? learnedSkills,
    List<DiaryEntry>? diaryEntries,
    List<CapabilityGapRecord>? capabilityGaps,
    List<String>? enrolledFaceNames,
    bool? isReflecting,
    BotCalibration? calibration,
    bool? supportsHardwareCalibration,
    bool? calibrationRunning,
    String? calibrationStatusText,
    List<String>? calibrationLog,
    List<MemoryFact>? memories,
    String? userTranscript,
    String? aiTranscript,
    String? statusBanner,
  }) {
    return RobotUiState(
      settings: settings ?? this.settings,
      bleStatus: bleStatus ?? this.bleStatus,
      telemetry: telemetry ?? this.telemetry,
      face: face ?? this.face,
      mode: mode ?? this.mode,
      followMode: followMode ?? this.followMode,
      mood: mood ?? this.mood,
      cameraMode: cameraMode ?? this.cameraMode,
      leftMotorPct: leftMotorPct ?? this.leftMotorPct,
      rightMotorPct: rightMotorPct ?? this.rightMotorPct,
      liveConnected: liveConnected ?? this.liveConnected,
      wakeWordListening: wakeWordListening ?? this.wakeWordListening,
      isTurning: isTurning ?? this.isTurning,
      isSearchingTarget: isSearchingTarget ?? this.isSearchingTarget,
      queuedActionCount: queuedActionCount ?? this.queuedActionCount,
      isBeingPetted: isBeingPetted ?? this.isBeingPetted,
      speechLevel: speechLevel ?? this.speechLevel,
      spatial: spatial ?? this.spatial,
      hideAndSeek: hideAndSeek ?? this.hideAndSeek,
      thermalLevel: thermalLevel ?? this.thermalLevel,
      drives: drives ?? this.drives,
      bond: bond ?? this.bond,
      savedPlaces: savedPlaces ?? this.savedPlaces,
      activeThought: clearActiveThought
          ? null
          : (activeThought ?? this.activeThought),
      playActivity: playActivity ?? this.playActivity,
      isPickedUp: isPickedUp ?? this.isPickedUp,
      latestHandGesture: latestHandGesture ?? this.latestHandGesture,
      cachedLiveTokens: cachedLiveTokens ?? this.cachedLiveTokens,
      deviceEnv: deviceEnv ?? this.deviceEnv,
      latestAmbientSound: clearLatestAmbientSound
          ? null
          : (latestAmbientSound ?? this.latestAmbientSound),
      isNightMode: isNightMode ?? this.isNightMode,
      activePersonName: clearActivePersonName
          ? null
          : (activePersonName ?? this.activePersonName),
      learnedSkills: learnedSkills ?? this.learnedSkills,
      diaryEntries: diaryEntries ?? this.diaryEntries,
      capabilityGaps: capabilityGaps ?? this.capabilityGaps,
      enrolledFaceNames: enrolledFaceNames ?? this.enrolledFaceNames,
      isReflecting: isReflecting ?? this.isReflecting,
      calibration: calibration ?? this.calibration,
      supportsHardwareCalibration:
          supportsHardwareCalibration ?? this.supportsHardwareCalibration,
      calibrationRunning: calibrationRunning ?? this.calibrationRunning,
      calibrationStatusText:
          calibrationStatusText ?? this.calibrationStatusText,
      calibrationLog: calibrationLog ?? this.calibrationLog,
      memories: memories ?? this.memories,
      userTranscript: userTranscript ?? this.userTranscript,
      aiTranscript: aiTranscript ?? this.aiTranscript,
      statusBanner: statusBanner ?? this.statusBanner,
    );
  }
}
