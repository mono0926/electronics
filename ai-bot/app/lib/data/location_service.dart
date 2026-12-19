import 'package:ai_bot_app/src/generated/ai_bot_api.g.dart';
import 'package:flutter/services.dart';

/// iPhone の現在地取得結果（オンデマンド単発・プライバシー配慮の約10m〜100m丸め座標）。
class const DeviceLocationResult({
  required final bool authorized,
  final String? status,
  final double? latitude,
  final double? longitude,
  final double? accuracyM,
  final String areaName = '',
  final String country = '',
}) {
  bool get hasCoordinates => latitude != null && longitude != null;

  Map<String, dynamic> toToolJson() => {
    'authorized': authorized,
    if (status != null) 'status': status,
    if (areaName.isNotEmpty) 'area_name': areaName,
    if (country.isNotEmpty) 'country': country,
    if (latitude != null) 'latitude': latitude,
    if (longitude != null) 'longitude': longitude,
    if (accuracyM != null) 'accuracy_m': accuracyM,
    if (!authorized)
      'message':
          'iPhone の「設定」→「プライバシーとセキュリティ」→「位置情報サービス」で許可してください。',
  };
}

/// iOS ネイティブ (`LocationPlugin.swift` / Pigeon `LocationHostApi`) から
/// 現在地を取得するサービス。
class LocationService({LocationHostApi? api}) {
  final LocationHostApi _api = api ?? LocationHostApi();

  Future<DeviceLocationResult> getCurrentLocation({
    bool forceRefresh = false,
  }) async {
    try {
      final res = await _api.getCurrentLocation(forceRefresh);
      return DeviceLocationResult(
        authorized: res.authorized,
        status: res.status,
        latitude: res.latitude,
        longitude: res.longitude,
        accuracyM: res.accuracyM,
        areaName: res.areaName ?? '',
        country: res.country ?? '',
      );
    } on MissingPluginException {
      return const DeviceLocationResult(
        authorized: false,
        status: 'unavailable',
      );
    } on PlatformException catch (e) {
      return DeviceLocationResult(
        authorized: false,
        status: e.code == 'channel-error' ? 'unavailable' : 'error',
      );
    }
  }
}
