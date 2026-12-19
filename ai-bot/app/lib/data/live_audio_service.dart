import 'dart:async';

import 'package:ai_bot_app/domain/custom_behavior.dart';
import 'package:flutter/services.dart';

/// iOS ネイティブ (`LiveAudioPlugin.swift`) と連携し、
/// 16kHz PCM マイク入力ストリームと 24kHz PCM スピーカー出力を行うサービス。
class LiveAudioService() {
  static const _methodChannel = MethodChannel('ai_bot/audio');
  static const _inputChannel = EventChannel('ai_bot/audio_input');
  static const _outputLevelChannel = EventChannel('ai_bot/audio_output_level');

  Stream<Uint8List>? _micStream;
  Stream<double>? _outputLevelStream;

  Stream<Uint8List> get micStream {
    _micStream ??= _inputChannel
        .receiveBroadcastStream()
        .map((event) {
          if (event is Uint8List) {
            return event;
          }
          return Uint8List(0);
        })
        .where((bytes) => bytes.isNotEmpty);
    return _micStream!;
  }

  Stream<double> get outputLevelStream {
    _outputLevelStream ??= _outputLevelChannel
        .receiveBroadcastStream()
        .map((event) => (event as num?)?.toDouble().clamp(0.0, 1.0) ?? 0.0)
        .handleError((Object _) {
          // 非対応プラットフォーム / テスト環境時は無視
        });
    return _outputLevelStream!;
  }

  Future<bool> startCapture() async {
    try {
      final ok = await _methodChannel.invokeMethod<bool>('startCapture');
      return ok ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<void> stopCapture() async {
    try {
      await _methodChannel.invokeMethod<void>('stopCapture');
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
      await _methodChannel.invokeMethod<void>('playPcm24k', pcmBytes);
    } on MissingPluginException {
      // noop
    } on PlatformException {
      // noop
    }
  }

  Future<void> clearPlayback() async {
    try {
      await _methodChannel.invokeMethod<void>('clearPlayback');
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
      await _methodChannel.invokeMethod<void>('playSoundEffect', {
        'effect': effect,
        'persona': persona,
      });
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
      await _methodChannel.invokeMethod<void>('playCustomMelody', {
        'notes': [
          for (final n in notes)
            {
              'startHz': n.startHz,
              'endHz': n.endHz,
              'durationSec': n.durationMs / 1000.0,
              'gain': n.gain,
            },
        ],
        'persona': persona,
      });
    } on MissingPluginException {
      // noop
    } on PlatformException {
      // noop
    }
  }
}
