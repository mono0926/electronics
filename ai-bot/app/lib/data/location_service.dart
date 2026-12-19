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

/// iOS ネイティブ (`LocationPlugin.swift` / CoreLocation) から現在地を取得するサービス。
class LocationService() {
  static const _channel = MethodChannel('ai_bot/location');

  Future<DeviceLocationResult> getCurrentLocation({
    bool forceRefresh = false,
  }) async {
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'getCurrentLocation',
        {'forceRefresh': forceRefresh},
      );
      if (raw == null) {
        return const DeviceLocationResult(
          authorized: false,
          status: 'unavailable',
        );
      }
      final authorized = raw['authorized'] == true;
      final status = raw['status'] as String?;
      final lat = (raw['latitude'] as num?)?.toDouble();
      final lon = (raw['longitude'] as num?)?.toDouble();
      final acc = (raw['accuracyM'] as num?)?.toDouble();
      final areaName = (raw['areaName'] as String?)?.trim() ?? '';
      final country = (raw['country'] as String?)?.trim() ?? '';
      return DeviceLocationResult(
        authorized: authorized,
        status: status,
        latitude: lat,
        longitude: lon,
        accuracyM: acc,
        areaName: areaName,
        country: country,
      );
    } on MissingPluginException {
      return const DeviceLocationResult(
        authorized: false,
        status: 'unavailable',
      );
    } on PlatformException {
      return const DeviceLocationResult(
        authorized: false,
        status: 'error',
      );
    }
  }
}
