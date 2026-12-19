import 'dart:async';

import 'package:ai_bot_app/data/pigeon_stream_helper.dart';
import 'package:ai_bot_app/domain/ambient_senses.dart';
import 'package:ai_bot_app/src/generated/ai_bot_api.g.dart';
import 'package:flutter/services.dart';

/// iOS ネイティブ (`ThermalMonitorPlugin.swift` / Pigeon `ThermalHostApi`) と連携し、
/// バッテリー残量・充電状態・画面輝度を取得・監視するサービス。
class DeviceEnvService({ThermalHostApi? api}) {
  final ThermalHostApi _api = api ?? ThermalHostApi();
  Stream<DeviceEnvironmentState>? _envStream;

  Stream<DeviceEnvironmentState> get envStream {
    _envStream ??= createReusablePigeonBroadcastStream(
      () => _api.deviceEnvEvents().map(_fromDto),
      onSourceError: (_, _) {
        // 非対応プラットフォーム / テスト環境では無音処理
      },
    );
    return _envStream!;
  }

  static DeviceEnvironmentState _fromDto(DeviceEnvironmentDto dto) {
    final batteryLevel = dto.batteryLevel >= 0.0
        ? dto.batteryLevel.clamp(0.0, 1.0)
        : -1.0;
    return DeviceEnvironmentState(
      batteryLevel: batteryLevel,
      batteryState: DeviceBatteryState.parse(dto.batteryState),
      screenBrightness: dto.screenBrightness.clamp(0.0, 1.0),
    );
  }

  Future<DeviceEnvironmentState> currentEnvironment() async {
    try {
      final dto = await _api.getDeviceEnvironment();
      return _fromDto(dto);
    } on MissingPluginException {
      return DeviceEnvironmentState.unknown;
    } on PlatformException {
      return DeviceEnvironmentState.unknown;
    }
  }
}
