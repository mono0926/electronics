import 'package:flutter/services.dart';

/// iOS ネイティブ (`MusicPlugin.swift` / `MPMusicPlayerController`) で音楽再生を制御するサービス。
class MusicService() {
  static const _channel = MethodChannel('ai_bot/music');

  Future<Map<String, dynamic>> control(String action) async {
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'control',
        {'action': action},
      );
      return raw?.map((k, v) => MapEntry('$k', v)) ??
          {'ok': false, 'authorized': false, 'status': 'unavailable'};
    } on MissingPluginException {
      return {'ok': false, 'authorized': false, 'status': 'unavailable'};
    } on PlatformException {
      return {'ok': false, 'authorized': false, 'status': 'error'};
    }
  }
}
