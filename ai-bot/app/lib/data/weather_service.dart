import 'dart:convert';
import 'dart:io';

/// Open-Meteo API（API キー不要・無料）で現在と今日の天気数値を取得する軽量サービス。
class WeatherService({
  final Future<String> Function(Uri uri)? getJson,
}) {
  Future<Map<String, dynamic>> fetchWeather({
    required double latitude,
    required double longitude,
    String areaName = '',
  }) async {
    final uri = Uri.https('api.open-meteo.com', '/v1/forecast', {
      'latitude': latitude.toStringAsFixed(3),
      'longitude': longitude.toStringAsFixed(3),
      'current':
          'temperature_2m,apparent_temperature,weather_code,wind_speed_10m',
      'daily':
          'weather_code,temperature_2m_max,temperature_2m_min,'
          'precipitation_probability_max',
      'timezone': 'auto',
      'forecast_days': '2',
    });

    try {
      final body = await (getJson ?? _defaultGetJson)(uri);
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) {
        return {'ok': false, 'error': 'invalid_response'};
      }
      final current = decoded['current'] as Map<String, dynamic>? ?? const {};
      final daily = decoded['daily'] as Map<String, dynamic>? ?? const {};
      final currentCode = (current['weather_code'] as num?)?.toInt();
      final maxTemps = daily['temperature_2m_max'] as List<dynamic>?;
      final minTemps = daily['temperature_2m_min'] as List<dynamic>?;
      final precipProbs =
          daily['precipitation_probability_max'] as List<dynamic>?;
      final dailyCodes = daily['weather_code'] as List<dynamic>?;

      return {
        'ok': true,
        if (areaName.isNotEmpty) 'area_name': areaName,
        'current_temp_c': current['temperature_2m'],
        'feels_like_c': current['apparent_temperature'],
        'current_weather': describeWmoCode(currentCode),
        'wind_kmh': current['wind_speed_10m'],
        if (maxTemps != null && maxTemps.isNotEmpty)
          'today_max_c': maxTemps.first,
        if (minTemps != null && minTemps.isNotEmpty)
          'today_min_c': minTemps.first,
        if (precipProbs != null && precipProbs.isNotEmpty)
          'today_precip_prob_pct': precipProbs.first,
        if (dailyCodes != null && dailyCodes.length > 1)
          'tomorrow_weather': describeWmoCode(
            (dailyCodes[1] as num?)?.toInt(),
          ),
        if (maxTemps != null && maxTemps.length > 1)
          'tomorrow_max_c': maxTemps[1],
        if (minTemps != null && minTemps.length > 1)
          'tomorrow_min_c': minTemps[1],
        if (precipProbs != null && precipProbs.length > 1)
          'tomorrow_precip_prob_pct': precipProbs[1],
      };
    } on Object catch (_) {
      return {'ok': false, 'error': 'network_error'};
    }
  }

  /// WMO 天気コードを簡潔な日本語表現へ変換する。
  static String describeWmoCode(int? code) => switch (code) {
    0 => '快晴',
    1 => '晴れ',
    2 => '薄曇り',
    3 => '曇り',
    45 || 48 => '霧',
    51 || 53 || 55 || 56 || 57 => '霧雨',
    61 || 63 || 65 || 66 || 67 => '雨',
    71 || 73 || 75 || 77 => '雪',
    80 || 81 || 82 => 'にわか雨',
    85 || 86 => 'にわか雪',
    95 || 96 || 99 => '雷雨',
    _ => '不明',
  };

  static Future<String> _defaultGetJson(Uri uri) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 6);
    try {
      final req = await client.getUrl(uri);
      req.followRedirects = false;
      final res = await req.close().timeout(const Duration(seconds: 8));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw HttpException('HTTP ${res.statusCode}');
      }
      return await res.transform(utf8.decoder).join();
    } finally {
      client.close(force: true);
    }
  }
}
