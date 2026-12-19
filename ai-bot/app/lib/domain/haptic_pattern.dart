import 'package:ai_bot_app/domain/character_profile.dart';

/// CoreHaptics 向けペットロボット触覚パターン（純粋ドメイン値型）。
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
