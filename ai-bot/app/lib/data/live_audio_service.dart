import 'dart:async';

import 'package:ai_bot_app/data/pigeon_stream_helper.dart';
import 'package:ai_bot_app/domain/custom_behavior.dart';
import 'package:ai_bot_app/src/generated/ai_bot_api.g.dart';
import 'package:flutter/services.dart';

/// iOS ネイティブ (`LiveAudioPlugin.swift` / Pigeon `LiveAudioHostApi`) と連携し、
/// 16kHz PCM マイク入力ストリームと 24kHz PCM スピーカー出力を行うサービス。
class LiveAudioService({LiveAudioHostApi? api}) {
  final LiveAudioHostApi _api = api ?? LiveAudioHostApi();

  Stream<Uint8List>? _micStream;
  Stream<double>? _outputLevelStream;

  Stream<Uint8List> get micStream {
    _micStream ??= createReusablePigeonBroadcastStream(
      () => _api.audioInputEvents().where((bytes) => bytes.isNotEmpty),
      onSourceError: (_, _) {
        // 非対応プラットフォーム / テスト環境時は無視
      },
    );
    return _micStream!;
  }

  Stream<double> get outputLevelStream {
    _outputLevelStream ??= createReusablePigeonBroadcastStream(
      () => _api.audioOutputLevelEvents().map((level) => level.clamp(0.0, 1.0)),
      onSourceError: (_, _) {
        // 非対応プラットフォーム / テスト環境時は無視
      },
    );
    return _outputLevelStream!;
  }

  Future<bool> startCapture() async {
    try {
      return await _api.startCapture();
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<void> stopCapture() async {
    try {
      await _api.stopCapture();
    } on MissingPluginException {
      // noop
    } on PlatformException {
      // noop
    }
  }

  Future<void> playPcm24k(Uint8List pcmBytes) async {
    if (pcmBytes.isEmpty) {
      return;
    }
    try {
      await _api.playPcm24k(pcmBytes);
    } on MissingPluginException {
      // noop
    } on PlatformException {
      // noop
    }
  }

  Future<void> clearPlayback() async {
    try {
      await _api.clearPlayback();
    } on MissingPluginException {
      // noop
    } on PlatformException {
      // noop
    }
  }

  Future<void> playSoundEffect({
    required String effect,
    required String persona,
  }) async {
    try {
      await _api.playSoundEffect(effect, persona);
    } on MissingPluginException {
      // noop
    } on PlatformException {
      // noop
    }
  }

  Future<void> playCustomMelody({
    required List<CustomToneNote> notes,
    required String persona,
  }) async {
    if (notes.isEmpty) {
      return;
    }
    try {
      await _api.playCustomMelody([
        for (final n in notes)
          CustomToneNoteDto(
            startHz: n.startHz,
            endHz: n.endHz,
            durationSec: n.durationMs / 1000.0,
            gain: n.gain,
          ),
      ], persona);
    } on MissingPluginException {
      // noop
    } on PlatformException {
      // noop
    }
  }
}
