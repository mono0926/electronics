import 'package:ai_bot_app/domain/haptic_pattern.dart';
import 'package:flutter/services.dart';

export 'package:ai_bot_app/domain/haptic_pattern.dart';

/// iOS ネイティブ (`CoreHapticsPlugin.swift`) を通じて Taptic Engine 連続触覚を鳴らすサービス。
class HapticsService() {
  static const _channel = MethodChannel('ai_bot/haptics');

  Future<bool> isSupported() async {
    try {
      return (await _channel.invokeMethod<bool>('isSupported')) ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<void> play(PetHapticPattern pattern) async {
    try {
      final played =
          await _channel.invokeMethod<bool>('playPattern', {
            'pattern': pattern.wireName,
          }) ??
          false;
      if (played) {
        return;
      }
    } on MissingPluginException {
      return;
    } on PlatformException {
      // ハードウェア非対応時は標準 HapticFeedback へフォールバック
    }
    await _fallbackHaptic(pattern);
  }

  Future<void> _fallbackHaptic(PetHapticPattern pattern) async {
    try {
      switch (pattern) {
        case PetHapticPattern.shiver:
          await HapticFeedback.heavyImpact();
        case PetHapticPattern.dance || PetHapticPattern.happyWag:
          await HapticFeedback.mediumImpact();
        case PetHapticPattern.purr ||
            PetHapticPattern.gentlePulse ||
            PetHapticPattern.heartbeat ||
            PetHapticPattern.smileChime:
          await HapticFeedback.lightImpact();
        case PetHapticPattern.synthChirp:
          await HapticFeedback.selectionClick();
      }
    } on Object catch (_) {
      // テスト・非対応端末は無視
    }
  }

  Future<void> stop() async {
    try {
      await _channel.invokeMethod<void>('stop');
    } on MissingPluginException {
      // noop
    } on PlatformException {
      // noop
    }
  }
}
