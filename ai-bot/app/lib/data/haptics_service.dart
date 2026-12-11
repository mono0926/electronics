import 'package:ai_bot_app/domain/character_profile.dart';
import 'package:flutter/services.dart';

/// CoreHaptics 向けペットロボット触覚パターン。
enum PetHapticPattern() {
  purr,
  happyWag,
  gentlePulse,
  synthChirp,
  shiver,
  heartbeat,
  dance,
  smileChime;

  String get wireName => switch (this) {
    PetHapticPattern.purr => 'purr',
    PetHapticPattern.happyWag => 'happy_wag',
    PetHapticPattern.gentlePulse => 'gentle_pulse',
    PetHapticPattern.synthChirp => 'synth_chirp',
    PetHapticPattern.shiver => 'shiver',
    PetHapticPattern.heartbeat => 'heartbeat',
    PetHapticPattern.dance => 'dance',
    PetHapticPattern.smileChime => 'smile_chime',
  };

  static PetHapticPattern forPersona(CharacterPersona persona) =>
      switch (persona) {
        CharacterPersona.cat => PetHapticPattern.purr,
        CharacterPersona.dog => PetHapticPattern.happyWag,
        CharacterPersona.oneesan => PetHapticPattern.gentlePulse,
        CharacterPersona.kaomoji => PetHapticPattern.synthChirp,
      };
}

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
