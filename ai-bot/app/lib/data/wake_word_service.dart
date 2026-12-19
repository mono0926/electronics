import 'dart:async';

import 'package:ai_bot_app/data/pigeon_stream_helper.dart';
import 'package:ai_bot_app/domain/ja_text_normalizer.dart';
import 'package:ai_bot_app/src/generated/ai_bot_api.g.dart';
import 'package:flutter/services.dart';

/// オンデバイス音声認識でウェイクワードを検知したイベント。
class const WakeWordHit({
  required final String keyword,
  required final String transcript,
  final String trailingText = '',
});

/// 日本語カタカナ・ひらがな・小文字ゆらぎを吸収してウェイクワードを照合する純粋ロジック。
class const WakeWordMatcher._() {
  static String normalizeJa(String input) => JaTextNormalizer.normalize(input);

  static WakeWordHit? match(String transcript, List<String> keywords) {
    final normChars = <String>[];
    final rawEndOffsets = <int>[];

    var offset = 0;
    for (final rune in transcript.runes) {
      final ch = String.fromCharCode(rune);
      offset += ch.length;
      final norm = normalizeJa(ch);
      if (norm.isEmpty) {
        continue;
      }
      for (var i = 0; i < norm.length; i++) {
        normChars.add(norm[i]);
        rawEndOffsets.add(offset);
      }
    }

    final normalizedTranscript = normChars.join();
    if (normalizedTranscript.isEmpty) {
      return null;
    }

    String? matchedKeyword;
    int? bestEndPos;
    for (final kw in keywords) {
      final normKw = normalizeJa(kw);
      if (normKw.isEmpty) {
        continue;
      }
      final idx = normalizedTranscript.indexOf(normKw);
      if (idx >= 0) {
        final endPos = idx + normKw.length;
        if (bestEndPos == null || endPos < bestEndPos) {
          bestEndPos = endPos;
          matchedKeyword = kw;
        }
      }
    }

    if (matchedKeyword == null || bestEndPos == null || bestEndPos <= 0) {
      return null;
    }

    final rawCut = rawEndOffsets[bestEndPos - 1];
    final trailing = JaTextNormalizer.trimEdgePunctuation(
      transcript.substring(rawCut),
    );
    return WakeWordHit(
      keyword: matchedKeyword,
      transcript: transcript,
      trailingText: trailing,
    );
  }
}

/// iOS `SFSpeechRecognizer`（完全オンデバイス・APIコスト ¥0）を Pigeon 経由で仲介するサービス。
class WakeWordService({WakeWordHostApi? api}) {
  final WakeWordHostApi _api = api ?? WakeWordHostApi();

  Stream<WakeWordHit>? _events;
  final _listeningStateController = StreamController<bool>.broadcast();
  bool _isListening = false;

  bool get isListening => _isListening;
  Stream<bool> get listeningStateStream => _listeningStateController.stream;

  Stream<WakeWordHit> get events {
    return _events ??= createReusablePigeonBroadcastStream(
      () => _api
          .wakeWordEvents()
          .map((dto) {
            if (dto.type == 'stopped') {
              _isListening = false;
              if (!_listeningStateController.isClosed) {
                _listeningStateController.add(false);
              }
              return null;
            }
            final keyword = dto.keyword.trim();
            if (keyword.isEmpty) {
              return null;
            }
            return WakeWordHit(
              keyword: keyword,
              transcript: dto.transcript,
              trailingText: dto.trailingText.trim(),
            );
          })
          .where((hit) => hit != null)
          .cast<WakeWordHit>(),
      onSourceError: (_, _) {
        // テスト環境・非対応環境では無音処理
      },
    );
  }

  Future<bool> isSupported() async {
    try {
      return await _api.isSupported();
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> startListening({
    required List<String> keywords,
    String locale = 'ja-JP',
  }) async {
    if (keywords.isEmpty) {
      return false;
    }
    try {
      final ok = await _api.startListening(keywords, locale);
      return _isListening = ok;
    } on MissingPluginException {
      _isListening = false;
      return false;
    } on PlatformException {
      _isListening = false;
      return false;
    }
  }

  Future<void> stopListening({bool deactivateSession = true}) async {
    _isListening = false;
    try {
      await _api.stopListening(deactivateSession);
    } on MissingPluginException {
      // テスト環境等
    } on PlatformException {
      // クローズ時エラーは無視
    }
  }

  Future<void> dispose() async {
    await stopListening();
    await _listeningStateController.close();
  }
}
