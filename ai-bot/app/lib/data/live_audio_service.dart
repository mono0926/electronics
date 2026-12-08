import 'dart:async';

import 'package:flutter/services.dart';

/// iOS ネイティブ (`LiveAudioPlugin.swift`) と連携し、
/// 16kHz PCM マイク入力ストリームと 24kHz PCM スピーカー出力を行うサービス。
class LiveAudioService() {
  static const _methodChannel = MethodChannel('ai_bot/audio');
  static const _inputChannel = EventChannel('ai_bot/audio_input');

  Stream<Uint8List>? _micStream;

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
}
