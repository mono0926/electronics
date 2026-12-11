import 'dart:async';

import 'package:ai_bot_app/domain/thermal_policy.dart';
import 'package:flutter/services.dart';

/// iOS ネイティブ (`ThermalMonitorPlugin.swift`) から端末発熱状態を監視するサービス。
class ThermalMonitorService() {
  static const _methodChannel = MethodChannel('ai_bot/thermal');
  static const _eventChannel = EventChannel('ai_bot/thermal_events');

  Stream<DeviceThermalLevel>? _stream;

  Stream<DeviceThermalLevel> get thermalStream {
    _stream ??= _eventChannel
        .receiveBroadcastStream()
        .map((event) => ThermalPolicy.parseLevel(event as String?))
        .handleError((Object _) {
          // 非対応プラットフォームでは通常状態を維持
        });
    return _stream!;
  }

  Future<DeviceThermalLevel> currentLevel() async {
    try {
      final raw = await _methodChannel.invokeMethod<String>('getThermalState');
      return ThermalPolicy.parseLevel(raw);
    } on MissingPluginException {
      return DeviceThermalLevel.nominal;
    } on PlatformException {
      return DeviceThermalLevel.nominal;
    }
  }
}
