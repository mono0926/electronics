import 'package:ai_bot_app/src/generated/ai_bot_api.g.dart';
import 'package:flutter/services.dart';

/// iOS ネイティブ (`MusicPlugin.swift` / Pigeon `MusicHostApi`) で
/// 音楽再生を制御するサービス。
class MusicService({MusicHostApi? api}) {
  final MusicHostApi _api = api ?? MusicHostApi();

  Future<Map<String, dynamic>> control(String action) async {
    try {
      final res = await _api.control(action);
      return {
        'ok': res.ok,
        'authorized': res.authorized,
        if (res.isPlaying != null) 'isPlaying': res.isPlaying,
        if (res.playbackState != null) 'playbackState': res.playbackState,
        if (res.title != null) 'title': res.title,
        if (res.artist != null) 'artist': res.artist,
        if (res.status != null) 'status': res.status,
        if (res.error != null) 'error': res.error,
      };
    } on MissingPluginException {
      return {'ok': false, 'authorized': false, 'status': 'unavailable'};
    } on PlatformException catch (e) {
      return {
        'ok': false,
        'authorized': false,
        'status': e.code == 'channel-error' ? 'unavailable' : 'error',
      };
    }
  }
}
