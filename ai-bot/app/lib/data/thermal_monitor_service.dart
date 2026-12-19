import 'dart:async';

import 'package:ai_bot_app/data/pigeon_stream_helper.dart';
import 'package:ai_bot_app/domain/thermal_policy.dart';
import 'package:ai_bot_app/src/generated/ai_bot_api.g.dart';
import 'package:flutter/services.dart';

/// iOS ネイティブ (`ThermalMonitorPlugin.swift` / Pigeon `ThermalHostApi`) から
/// 端末発熱状態を監視するサービス。
class ThermalMonitorService({ThermalHostApi? api}) {
  final ThermalHostApi _api = api ?? ThermalHostApi();
  Stream<DeviceThermalLevel>? _stream;

  Stream<DeviceThermalLevel> get thermalStream {
    _stream ??= createReusablePigeonBroadcastStream(
      () => _api.thermalEvents().map(ThermalPolicy.parseLevel),
      onSourceError: (_, _) {
        // 非対応プラットフォームでは通常状態を維持
      },
    );
    return _stream!;
  }

  Future<DeviceThermalLevel> currentLevel() async {
    try {
      final raw = await _api.getThermalState();
      return ThermalPolicy.parseLevel(raw);
    } on MissingPluginException {
      return DeviceThermalLevel.nominal;
    } on PlatformException {
      return DeviceThermalLevel.nominal;
    }
  }
}
