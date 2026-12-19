import 'dart:async';

import 'package:ai_bot_app/data/pigeon_stream_helper.dart';
import 'package:ai_bot_app/domain/ambient_senses.dart';
import 'package:ai_bot_app/src/generated/ai_bot_api.g.dart';
import 'package:flutter/services.dart';

/// iOS ネイティブのオンデバイス SoundAnalysis (`SNClassifySoundRequest`) と
/// Pigeon `WakeWordHostApi` 経由で連携し、環境音イベントを購読するサービス。
class AmbientSoundService({WakeWordHostApi? api}) {
  final WakeWordHostApi _api = api ?? WakeWordHostApi();
  Stream<AmbientSoundEvent>? _soundStream;

  Stream<AmbientSoundEvent> get soundStream {
    _soundStream ??= createReusablePigeonBroadcastStream(
      () => _api.ambientSoundEvents().map(_fromDto),
      onSourceError: (_, _) {
        // 非対応プラットフォーム / テスト環境では無音処理
      },
    );
    return _soundStream!;
  }

  static AmbientSoundEvent _fromDto(AmbientSoundEventDto dto) {
    final identifier = dto.identifier.trim();
    final categoryRaw = dto.category.trim();
    final parsedCategory = AmbientSoundCategory.parse(categoryRaw);
    final category = parsedCategory != AmbientSoundCategory.none
        ? parsedCategory
        : AmbientSoundCategory.parse(identifier);
    return AmbientSoundEvent(
      category: category,
      rawIdentifier: identifier.isNotEmpty ? identifier : categoryRaw,
      confidence: dto.confidence.clamp(0.0, 1.0),
      detectedAt: DateTime.now(),
    );
  }

  Future<void> setEnabled({required bool enabled}) async {
    try {
      await _api.setAmbientSoundEnabled(enabled);
    } on MissingPluginException {
      // noop
    } on PlatformException {
      // noop
    }
  }
}
