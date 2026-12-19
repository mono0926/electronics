import 'package:ai_bot_app/domain/ble_protocol.dart';
import 'package:ai_bot_app/domain/robot_state.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class SettingsRepository([FlutterSecureStorage? storage]) {
  final FlutterSecureStorage _storage = storage ?? const FlutterSecureStorage();

  static const _keyApiKey = 'ai_bot_gemini_api_key';
  static const _keyToken = 'ai_bot_gemini_ephemeral_token';
  static const _keyModel = 'ai_bot_gemini_model';
  static const _keyBlePin = 'ai_bot_ble_pin';
  static const _keyLastBleDeviceId = 'ai_bot_last_ble_device_id';
  static const _keyMaxSpeed = 'ai_bot_max_speed';
  static const _keyLeftTrim = 'ai_bot_left_trim';
  static const _keyRightTrim = 'ai_bot_right_trim';
  static const _keyDualCam = 'ai_bot_dual_cam';
  static const _keyDemoMode = 'ai_bot_demo_mode';
  static const _keyWakeWord = 'ai_bot_wake_word_enabled';
  static const _keyAutonomousLife = 'ai_bot_autonomous_life_enabled';
  static const _keyProactiveVideo = 'ai_bot_proactive_video_enabled';
  static const _keySoundEffects = 'ai_bot_sound_effects_enabled';
  static const _keyShowTelemetryHud = 'ai_bot_show_telemetry_hud';
  static const _keyAmbientSound = 'ai_bot_ambient_sound_enabled';
  static const _keyNightModeAuto = 'ai_bot_night_mode_auto_enabled';
  static const _keyReflection = 'ai_bot_reflection_enabled';
  static const _keyGitHubToken = 'ai_bot_github_token';
  static const _keyGitHubRepo = 'ai_bot_github_repo';
  static const _keyAutoFileGap = 'ai_bot_auto_file_capability_gap';
  static const _keyFaceStyle = 'ai_bot_face_style';

  static const _allKeys = <String>[
    _keyApiKey,
    _keyToken,
    _keyModel,
    _keyBlePin,
    _keyMaxSpeed,
    _keyLeftTrim,
    _keyRightTrim,
    _keyDualCam,
    _keyDemoMode,
    _keyWakeWord,
    _keyAutonomousLife,
    _keyProactiveVideo,
    _keySoundEffects,
    _keyShowTelemetryHud,
    _keyAmbientSound,
    _keyNightModeAuto,
    _keyReflection,
    _keyGitHubToken,
    _keyGitHubRepo,
    _keyAutoFileGap,
    _keyFaceStyle,
  ];

  bool _lastLoadFailed = false;
  bool get lastLoadFailed => _lastLoadFailed;

  Future<RobotSettings> load() async {
    try {
      // readAll() による他 Keychain エントリ（MemoryRepository 等）の不要復号を避けるため
      // 設定専用キーのみを並列取得する
      final entries = await Future.wait([
        for (final key in _allKeys)
          _storage.read(key: key).then((v) => MapEntry(key, v)),
      ]);
      final values = <String, String>{
        for (final e in entries)
          if (e.value != null) e.key: e.value!,
      };
      _lastLoadFailed = false;
      final faceRaw = values[_keyFaceStyle];
      final rawModel = (values[_keyModel] ?? '').trim();
      final resolvedModel =
          rawModel.isEmpty ||
              rawModel == 'gemini-3.8-live' ||
              rawModel == 'models/gemini-3.8-live'
          ? 'gemini-4-live'
          : rawModel;
      return RobotSettings(
        apiKey: values[_keyApiKey] ?? '',
        ephemeralToken: values[_keyToken] ?? '',
        modelName: resolvedModel,
        blePin: (values[_keyBlePin]?.trim().isNotEmpty ?? false)
            ? values[_keyBlePin]!.trim()
            : BleProtocol.defaultBlePin,
        maxSpeedPercent:
            int.tryParse(values[_keyMaxSpeed] ?? '')?.clamp(30, 100) ?? 65,
        leftTrim:
            double.tryParse(values[_keyLeftTrim] ?? '')?.clamp(0.7, 1.0) ?? 1.0,
        rightTrim:
            double.tryParse(values[_keyRightTrim] ?? '')?.clamp(0.7, 1.0) ??
            1.0,
        dualCameraEnabled: values[_keyDualCam] != 'false',
        demoMode: values[_keyDemoMode] != 'false',
        wakeWordEnabled: values[_keyWakeWord] != 'false',
        autonomousLifeEnabled: values[_keyAutonomousLife] != 'false',
        proactiveVideoEnabled: values[_keyProactiveVideo] != 'false',
        soundEffectsEnabled: values[_keySoundEffects] != 'false',
        showTelemetryHud: values[_keyShowTelemetryHud] != 'false',
        ambientSoundEnabled: values[_keyAmbientSound] != 'false',
        nightModeAutoEnabled: values[_keyNightModeAuto] != 'false',
        reflectionEnabled: values[_keyReflection] != 'false',
        githubToken: values[_keyGitHubToken] ?? '',
        githubRepo: (values[_keyGitHubRepo]?.trim().isNotEmpty ?? false)
            ? values[_keyGitHubRepo]!.trim()
            : 'mono0926/electronics',
        autoFileCapabilityGap: values[_keyAutoFileGap] == 'true',
        faceStyle: switch (faceRaw) {
          'catIllust' => FaceStyle.catIllust,
          'oneesanRive' => FaceStyle.oneesanRive,
          'oneesan' || 'oneesanIllust' => FaceStyle.oneesanIllust,
          'dog' || 'dogRive' => FaceStyle.dogRive,
          'dogIllust' => FaceStyle.dogIllust,
          'kaomoji' || 'kaomojiRive' => FaceStyle.kaomojiRive,
          'cat' || 'catRive' || _ => FaceStyle.catRive,
        },
      );
    } on Object catch (_) {
      _lastLoadFailed = true;
      return const RobotSettings();
    }
  }

  Future<void> save(RobotSettings settings) async {
    await Future.wait([
      _storage.write(key: _keyApiKey, value: settings.apiKey),
      _storage.write(key: _keyToken, value: settings.ephemeralToken),
      _storage.write(key: _keyModel, value: settings.modelName),
      _storage.write(key: _keyBlePin, value: settings.blePin),
      _storage.write(
        key: _keyMaxSpeed,
        value: settings.maxSpeedPercent.toString(),
      ),
      _storage.write(key: _keyLeftTrim, value: settings.leftTrim.toString()),
      _storage.write(key: _keyRightTrim, value: settings.rightTrim.toString()),
      _storage.write(
        key: _keyDualCam,
        value: settings.dualCameraEnabled.toString(),
      ),
      _storage.write(key: _keyDemoMode, value: settings.demoMode.toString()),
      _storage.write(
        key: _keyWakeWord,
        value: settings.wakeWordEnabled.toString(),
      ),
      _storage.write(
        key: _keyAutonomousLife,
        value: settings.autonomousLifeEnabled.toString(),
      ),
      _storage.write(
        key: _keyProactiveVideo,
        value: settings.proactiveVideoEnabled.toString(),
      ),
      _storage.write(
        key: _keySoundEffects,
        value: settings.soundEffectsEnabled.toString(),
      ),
      _storage.write(
        key: _keyShowTelemetryHud,
        value: settings.showTelemetryHud.toString(),
      ),
      _storage.write(
        key: _keyAmbientSound,
        value: settings.ambientSoundEnabled.toString(),
      ),
      _storage.write(
        key: _keyNightModeAuto,
        value: settings.nightModeAutoEnabled.toString(),
      ),
      _storage.write(
        key: _keyReflection,
        value: settings.reflectionEnabled.toString(),
      ),
      _storage.write(key: _keyGitHubToken, value: settings.githubToken),
      _storage.write(key: _keyGitHubRepo, value: settings.githubRepo),
      _storage.write(
        key: _keyAutoFileGap,
        value: settings.autoFileCapabilityGap.toString(),
      ),
      _storage.write(key: _keyFaceStyle, value: settings.faceStyle.name),
    ]);
    _lastLoadFailed = false;
  }

  /// 最後に認証接続に成功した BLE デバイス ID（OS 自動再接続用）を読み込む。
  Future<String?> loadLastBleDeviceId() async {
    try {
      final raw = (await _storage.read(key: _keyLastBleDeviceId))?.trim();
      return (raw == null || raw.isEmpty) ? null : raw;
    } on Object catch (_) {
      return null;
    }
  }

  /// 最後に認証接続に成功した BLE デバイス ID を保存（`null`/空文字で削除）する。
  Future<void> saveLastBleDeviceId(String? deviceId) async {
    final trimmed = deviceId?.trim() ?? '';
    if (trimmed.isEmpty) {
      await _storage.delete(key: _keyLastBleDeviceId);
    } else {
      await _storage.write(key: _keyLastBleDeviceId, value: trimmed);
    }
  }
}
