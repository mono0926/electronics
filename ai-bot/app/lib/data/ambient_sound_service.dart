import 'dart:async';

import 'package:ai_bot_app/domain/ambient_senses.dart';
import 'package:flutter/services.dart';

/// iOS ネイティブのオンデバイス SoundAnalysis（`SNClassifySoundRequest`）と連携し、
/// 拍手・笑い声・泣き声・くしゃみ・チャイム等の環境音イベントを購読するサービス。
class AmbientSoundService() {
  static const _methodChannel = MethodChannel('ai_bot/wake_word');
  static const _eventChannel = EventChannel('ai_bot/ambient_sound_events');

  Stream<AmbientSoundEvent>? _soundStream;

  Stream<AmbientSoundEvent> get soundStream {
    _soundStream ??= _eventChannel
        .receiveBroadcastStream()
        .map(_parseEvent)
        .where((event) => event != null)
        .cast<AmbientSoundEvent>()
        .handleError((Object _) {
          // 非対応プラットフォーム / テスト環境では無音処理
        });
    return _soundStream!;
  }

  static AmbientSoundEvent? _parseEvent(dynamic event) {
    if (event is! Map) {
      return null;
    }
    final identifier = (event['identifier'] as String? ?? '').trim();
    final categoryRaw = (event['category'] as String? ?? '').trim();
    final parsedCategory = AmbientSoundCategory.parse(categoryRaw);
    final category = parsedCategory != AmbientSoundCategory.none
        ? parsedCategory
        : AmbientSoundCategory.parse(identifier);
    final confidence =
        (event['confidence'] as num?)?.toDouble().clamp(0.0, 1.0) ?? 0.0;
    return AmbientSoundEvent(
      category: category,
      rawIdentifier: identifier.isNotEmpty ? identifier : categoryRaw,
      confidence: confidence,
      detectedAt: DateTime.now(),
    );
  }

  Future<void> setEnabled({required bool enabled}) async {
    try {
      await _methodChannel.invokeMethod<void>(
        'setAmbientSoundEnabled',
        {'enabled': enabled},
      );
    } on MissingPluginException {
      // noop
    } on PlatformException {
      // noop
    }
  }
}
