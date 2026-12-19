import 'dart:async';

import 'package:ai_bot_app/domain/ambient_senses.dart';
import 'package:flutter/services.dart';

/// iOS ネイティブ (`ThermalMonitorPlugin.swift`) と連携し、
/// バッテリー残量・充電状態・画面輝度を取得・監視するサービス。
class DeviceEnvService() {
  static const _methodChannel = MethodChannel('ai_bot/thermal');
  static const _eventChannel = EventChannel('ai_bot/device_env_events');

  Stream<DeviceEnvironmentState>? _envStream;

  Stream<DeviceEnvironmentState> get envStream {
    _envStream ??= _eventChannel
        .receiveBroadcastStream()
        .map(_parseEvent)
        .where((state) => state != null)
        .cast<DeviceEnvironmentState>()
        .handleError((Object _) {
          // 非対応プラットフォーム / テスト環境では無音処理
        });
    return _envStream!;
  }

  static DeviceEnvironmentState? _parseEvent(dynamic event) {
    if (event is! Map) {
      return null;
    }
    return _parseMap(event);
  }

  static DeviceEnvironmentState _parseMap(Map<Object?, Object?> raw) {
    final rawBattery = (raw['batteryLevel'] as num?)?.toDouble() ?? -1.0;
    final batteryLevel = rawBattery >= 0.0 ? rawBattery.clamp(0.0, 1.0) : -1.0;
    final batteryState = DeviceBatteryState.parse(
      raw['batteryState'] as String?,
    );
    final screenBrightness =
        (raw['screenBrightness'] as num?)?.toDouble().clamp(0.0, 1.0) ?? 0.5;
    return DeviceEnvironmentState(
      batteryLevel: batteryLevel,
      batteryState: batteryState,
      screenBrightness: screenBrightness,
    );
  }

  Future<DeviceEnvironmentState> currentEnvironment() async {
    try {
      final raw = await _methodChannel.invokeMapMethod<String, dynamic>(
        'getDeviceEnvironment',
      );
      if (raw == null) {
        return DeviceEnvironmentState.unknown;
      }
      return _parseMap(raw);
    } on MissingPluginException {
      return DeviceEnvironmentState.unknown;
    } on PlatformException {
      return DeviceEnvironmentState.unknown;
    }
  }
}
