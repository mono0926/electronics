/// オンデバイス SoundAnalysis（SNClassifySoundRequest）で検出する環境音カテゴリ。
enum AmbientSoundCategory() {
  none,
  applause,
  laughter,
  crying,
  sneeze,
  music,
  doorbell,
  whistle,
  snap;

  String get displayLabel => switch (this) {
    AmbientSoundCategory.none => '',
    AmbientSoundCategory.applause => '拍手',
    AmbientSoundCategory.laughter => '笑い声',
    AmbientSoundCategory.crying => '泣き声',
    AmbientSoundCategory.sneeze => 'くしゃみ',
    AmbientSoundCategory.music => '音楽',
    AmbientSoundCategory.doorbell => 'チャイム',
    AmbientSoundCategory.whistle => '口笛',
    AmbientSoundCategory.snap => '指パッチン',
  };

  String get emoji => switch (this) {
    AmbientSoundCategory.none => '',
    AmbientSoundCategory.applause => '👏',
    AmbientSoundCategory.laughter => '😄',
    AmbientSoundCategory.crying => '🥺',
    AmbientSoundCategory.sneeze => '🤧',
    AmbientSoundCategory.music => '🎵',
    AmbientSoundCategory.doorbell => '🔔',
    AmbientSoundCategory.whistle => '🎶',
    AmbientSoundCategory.snap => '🫰',
  };

  /// Apple SoundAnalysis identifier（または wireName）からカテゴリを推定する。
  static AmbientSoundCategory parse(String? raw) {
    final norm = (raw ?? '').trim().toLowerCase().replaceAll(' ', '_');
    if (norm.isEmpty || norm == 'none') {
      return AmbientSoundCategory.none;
    }
    if (norm == 'applause' ||
        norm.contains('applause') ||
        norm.contains('clap')) {
      return AmbientSoundCategory.applause;
    }
    if (norm == 'laughter' ||
        norm.contains('laugh') ||
        norm.contains('giggle') ||
        norm.contains('chuckle') ||
        norm.contains('snicker')) {
      return AmbientSoundCategory.laughter;
    }
    if (norm == 'crying' ||
        norm.contains('crying') ||
        norm.contains('sobbing') ||
        norm.contains('wail') ||
        norm.contains('whimper')) {
      return AmbientSoundCategory.crying;
    }
    if (norm == 'sneeze' || norm.contains('sneeze')) {
      return AmbientSoundCategory.sneeze;
    }
    if (norm == 'doorbell' ||
        norm.contains('doorbell') ||
        norm.contains('ding_dong') ||
        norm.contains('chime')) {
      return AmbientSoundCategory.doorbell;
    }
    if (norm == 'whistle' || norm.contains('whistl')) {
      return AmbientSoundCategory.whistle;
    }
    if (norm == 'snap' || norm.contains('finger_snap')) {
      return AmbientSoundCategory.snap;
    }
    if (norm == 'music' ||
        norm.contains('music') ||
        norm.contains('singing') ||
        norm.contains('guitar') ||
        norm.contains('piano') ||
        norm.contains('drum')) {
      return AmbientSoundCategory.music;
    }
    return AmbientSoundCategory.none;
  }
}

/// オンデバイス環境音認識イベント。
class const AmbientSoundEvent({
  required final AmbientSoundCategory category,
  required final String rawIdentifier,
  required final double confidence,
  required final DateTime detectedAt,
}) {
  bool get isValid =>
      category != AmbientSoundCategory.none && confidence >= 0.55;
}

/// Apple Vision 全身姿勢推定（VNDetectHumanBodyPoseRequest）の代表的な身体アクション。
enum BodyPoseAction() {
  none,
  armsRaised,
  crouch,
  leftHandUp,
  rightHandUp;

  String get displayLabel => switch (this) {
    BodyPoseAction.none => '',
    BodyPoseAction.armsRaised => 'バンザイ',
    BodyPoseAction.crouch => 'しゃがむ',
    BodyPoseAction.leftHandUp => '左手あげ',
    BodyPoseAction.rightHandUp => '右手あげ',
  };

  static BodyPoseAction parse(String? raw) {
    final norm = (raw ?? '').trim().toLowerCase().replaceAll('_', '');
    return switch (norm) {
      'armsraised' || 'banzai' => BodyPoseAction.armsRaised,
      'crouch' || 'squat' => BodyPoseAction.crouch,
      'lefthandup' => BodyPoseAction.leftHandUp,
      'righthandup' => BodyPoseAction.rightHandUp,
      _ => BodyPoseAction.none,
    };
  }
}

/// iPhone のバッテリー充電状態。
enum DeviceBatteryState() {
  unknown,
  unplugged,
  charging,
  full;

  static DeviceBatteryState parse(String? raw) {
    return switch ((raw ?? '').trim().toLowerCase()) {
      'unplugged' => DeviceBatteryState.unplugged,
      'charging' => DeviceBatteryState.charging,
      'full' => DeviceBatteryState.full,
      _ => DeviceBatteryState.unknown,
    };
  }
}

/// バッテリー・画面輝度・カメラ照度から成るロボットの「体調・周囲環境」スナップショット。
class const DeviceEnvironmentState({
  final double batteryLevel = -1.0,
  final DeviceBatteryState batteryState = DeviceBatteryState.unknown,
  final double screenBrightness = 0.5,
  final double cameraBrightness = 0.5,
}) {
  static const unknown = DeviceEnvironmentState();

  bool get hasBatteryReading => batteryLevel >= 0.0 && batteryLevel <= 1.0;

  int? get batteryPercent =>
      hasBatteryReading ? (batteryLevel * 100.0).round().clamp(0, 100) : null;

  bool get isCharging =>
      batteryState == DeviceBatteryState.charging ||
      batteryState == DeviceBatteryState.full;

  bool get isLowBattery =>
      hasBatteryReading && !isCharging && batteryLevel <= 0.22;

  /// カメラ映像の平均輝度（0..1）または画面輝度から暗所を判定する。
  bool get isDarkRoom => cameraBrightness < 0.16;

  DeviceEnvironmentState copyWith({
    double? batteryLevel,
    DeviceBatteryState? batteryState,
    double? screenBrightness,
    double? cameraBrightness,
  }) {
    return DeviceEnvironmentState(
      batteryLevel: batteryLevel ?? this.batteryLevel,
      batteryState: batteryState ?? this.batteryState,
      screenBrightness: screenBrightness ?? this.screenBrightness,
      cameraBrightness: cameraBrightness ?? this.cameraBrightness,
    );
  }
}
