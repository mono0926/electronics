import 'package:ai_bot_app/domain/haptic_pattern.dart';
import 'package:ai_bot_app/domain/robot_mood.dart';

/// ロボットが自発的・会話連動で演じる 12 種類の表現モーション。
enum ExpressiveBehavior() {
  greetingWiggle,
  curiousPeek,
  shyRetreat,
  excitedSpin,
  startledJump,
  nodYes,
  shakeNo,
  sleepySway,
  affectionNuzzle,
  patrolLookaround,
  thinkingPace,
  celebrateParade;

  String get wireName => switch (this) {
    ExpressiveBehavior.greetingWiggle => 'greeting_wiggle',
    ExpressiveBehavior.curiousPeek => 'curious_peek',
    ExpressiveBehavior.shyRetreat => 'shy_retreat',
    ExpressiveBehavior.excitedSpin => 'excited_spin',
    ExpressiveBehavior.startledJump => 'startled_jump',
    ExpressiveBehavior.nodYes => 'nod_yes',
    ExpressiveBehavior.shakeNo => 'shake_no',
    ExpressiveBehavior.sleepySway => 'sleepy_sway',
    ExpressiveBehavior.affectionNuzzle => 'affection_nuzzle',
    ExpressiveBehavior.patrolLookaround => 'patrol_lookaround',
    ExpressiveBehavior.thinkingPace => 'thinking_pace',
    ExpressiveBehavior.celebrateParade => 'celebrate_parade',
  };

  String get displayLabel => switch (this) {
    ExpressiveBehavior.greetingWiggle => 'ごあいさつフリフリ',
    ExpressiveBehavior.curiousPeek => 'きょろきょろ観察',
    ExpressiveBehavior.shyRetreat => 'てれてれ後ずさり',
    ExpressiveBehavior.excitedSpin => 'わくわく回転',
    ExpressiveBehavior.startledJump => 'びっくりステップ',
    ExpressiveBehavior.nodYes => 'うんうんうなずき',
    ExpressiveBehavior.shakeNo => 'いやいや首振り',
    ExpressiveBehavior.sleepySway => 'ねむねむゆらゆら',
    ExpressiveBehavior.affectionNuzzle => 'あまえんぼスリスリ',
    ExpressiveBehavior.patrolLookaround => 'パトロール見回し',
    ExpressiveBehavior.thinkingPace => 'うーんと考え中',
    ExpressiveBehavior.celebrateParade => 'お祝いパレード',
  };
}

/// VoiceProcessingIO と共存可能な非言語・音楽的チャープ効果音。
enum RobotSoundEffect() {
  greet,
  happy,
  curious,
  purrChime,
  surprised,
  shy,
  sleepy,
  gestureAck,
  victory,
  tickle;

  String get wireName => switch (this) {
    RobotSoundEffect.greet => 'greet',
    RobotSoundEffect.happy => 'happy',
    RobotSoundEffect.curious => 'curious',
    RobotSoundEffect.purrChime => 'purr_chime',
    RobotSoundEffect.surprised => 'surprised',
    RobotSoundEffect.shy => 'shy',
    RobotSoundEffect.sleepy => 'sleepy',
    RobotSoundEffect.gestureAck => 'gesture_ack',
    RobotSoundEffect.victory => 'victory',
    RobotSoundEffect.tickle => 'tickle',
  };

  static RobotSoundEffect? parse(String? raw) {
    final norm = _normalizeKey(raw);
    for (final fx in values) {
      if (_normalizeKey(fx.wireName) == norm ||
          _normalizeKey(fx.name) == norm) {
        return fx;
      }
    }
    return null;
  }
}

/// 表現モーションを構成するプリミティブ動作ステップ。
sealed class const ChoreographyStep();

final class const DriveStep({
  required final int leftPct,
  required final int rightPct,
  required final int durationMs,
  final int? stopAtObstacleMm,
  final bool checkRear = false,
}) extends ChoreographyStep;

final class const TurnStep(final double degrees) extends ChoreographyStep;

final class const WaitStep(final int durationMs) extends ChoreographyStep;

/// 1 回の表現モーション（表情・触覚・効果音・思考ふきだし・身体ステップ）の定義。
class const BehaviorSpec({
  required final ExpressiveBehavior behavior,
  required final RobotMood mood,
  required final PetHapticPattern haptic,
  required final RobotSoundEffect sound,
  required final String thoughtEmoji,
  required final String thoughtText,
  required final List<ChoreographyStep> steps,
  required final bool requiresSafeFloor,
});

/// 12 種類の表現モーション定義と発話連動推論を提供する純粋ロジック。
class const ExpressiveChoreography._() {
  static ExpressiveBehavior? parse(String? raw) {
    final norm = _normalizeKey(raw);
    if (norm.isEmpty) {
      return null;
    }
    for (final b in ExpressiveBehavior.values) {
      if (_normalizeKey(b.wireName) == norm ||
          _normalizeKey(b.name) == norm) {
        return b;
      }
    }
    return null;
  }

  static BehaviorSpec specFor(ExpressiveBehavior behavior) =>
      switch (behavior) {
    ExpressiveBehavior.greetingWiggle => const BehaviorSpec(
      behavior: ExpressiveBehavior.greetingWiggle,
      mood: RobotMood.happy,
      haptic: PetHapticPattern.smileChime,
      sound: RobotSoundEffect.greet,
      thoughtEmoji: '👋',
      thoughtText: 'あ、こんにちは！',
      requiresSafeFloor: true,
      steps: [
        // HRI 原則: 2サイクル以上の明瞭な往復＋休止＋基準姿勢復帰
        DriveStep(leftPct: 45, rightPct: -45, durationMs: 180),
        DriveStep(leftPct: -45, rightPct: 45, durationMs: 180),
        WaitStep(90),
        DriveStep(leftPct: 45, rightPct: -45, durationMs: 180),
        DriveStep(leftPct: -45, rightPct: 45, durationMs: 180),
        WaitStep(120),
        DriveStep(
          leftPct: 38,
          rightPct: 38,
          durationMs: 180,
          stopAtObstacleMm: 220,
        ),
        DriveStep(
          leftPct: -38,
          rightPct: -38,
          durationMs: 180,
          stopAtObstacleMm: 220,
          checkRear: true,
        ),
      ],
    ),
    ExpressiveBehavior.curiousPeek => const BehaviorSpec(
      behavior: ExpressiveBehavior.curiousPeek,
      mood: RobotMood.curious,
      haptic: PetHapticPattern.gentlePulse,
      sound: RobotSoundEffect.curious,
      thoughtEmoji: '👀',
      thoughtText: 'なにかな？じーっ…',
      requiresSafeFloor: true,
      steps: [
        TurnStep(24),
        WaitStep(260),
        TurnStep(-48),
        WaitStep(260),
        TurnStep(24),
      ],
    ),
    ExpressiveBehavior.shyRetreat => const BehaviorSpec(
      behavior: ExpressiveBehavior.shyRetreat,
      mood: RobotMood.happy,
      haptic: PetHapticPattern.purr,
      sound: RobotSoundEffect.shy,
      thoughtEmoji: '💕',
      thoughtText: 'てれちゃうなぁ…',
      requiresSafeFloor: true,
      steps: [
        DriveStep(
          leftPct: -36,
          rightPct: -36,
          durationMs: 240,
          stopAtObstacleMm: 220,
          checkRear: true,
        ),
        DriveStep(leftPct: 35, rightPct: -35, durationMs: 140),
        DriveStep(leftPct: -35, rightPct: 35, durationMs: 140),
      ],
    ),
    ExpressiveBehavior.excitedSpin => const BehaviorSpec(
      behavior: ExpressiveBehavior.excitedSpin,
      mood: RobotMood.happy,
      haptic: PetHapticPattern.dance,
      sound: RobotSoundEffect.happy,
      thoughtEmoji: '✨',
      thoughtText: 'わーい！たのしい！',
      requiresSafeFloor: true,
      steps: [
        TurnStep(360),
        DriveStep(leftPct: 50, rightPct: -50, durationMs: 160),
        DriveStep(leftPct: -50, rightPct: 50, durationMs: 160),
      ],
    ),
    ExpressiveBehavior.startledJump => const BehaviorSpec(
      behavior: ExpressiveBehavior.startledJump,
      mood: RobotMood.surprised,
      haptic: PetHapticPattern.shiver,
      sound: RobotSoundEffect.surprised,
      thoughtEmoji: '😲',
      thoughtText: 'わっ、びっくりした！',
      requiresSafeFloor: true,
      steps: [
        DriveStep(
          leftPct: -50,
          rightPct: -50,
          durationMs: 180,
          stopAtObstacleMm: 240,
          checkRear: true,
        ),
        WaitStep(160),
      ],
    ),
    ExpressiveBehavior.nodYes => const BehaviorSpec(
      behavior: ExpressiveBehavior.nodYes,
      mood: RobotMood.happy,
      haptic: PetHapticPattern.smileChime,
      sound: RobotSoundEffect.gestureAck,
      thoughtEmoji: '😊',
      thoughtText: 'うんうん！そうだね！',
      requiresSafeFloor: true,
      steps: [
        DriveStep(
          leftPct: 42,
          rightPct: 42,
          durationMs: 140,
          stopAtObstacleMm: 220,
        ),
        DriveStep(
          leftPct: -42,
          rightPct: -42,
          durationMs: 140,
          stopAtObstacleMm: 220,
          checkRear: true,
        ),
        WaitStep(90),
        DriveStep(
          leftPct: 42,
          rightPct: 42,
          durationMs: 140,
          stopAtObstacleMm: 220,
        ),
        DriveStep(
          leftPct: -42,
          rightPct: -42,
          durationMs: 140,
          stopAtObstacleMm: 220,
          checkRear: true,
        ),
        WaitStep(100),
      ],
    ),
    ExpressiveBehavior.shakeNo => const BehaviorSpec(
      behavior: ExpressiveBehavior.shakeNo,
      mood: RobotMood.curious,
      haptic: PetHapticPattern.synthChirp,
      sound: RobotSoundEffect.curious,
      thoughtEmoji: '🙅',
      thoughtText: 'ううん、ちがうよ〜',
      requiresSafeFloor: true,
      steps: [
        TurnStep(-25),
        TurnStep(50),
        WaitStep(80),
        TurnStep(-50),
        TurnStep(50),
        WaitStep(80),
        TurnStep(-25),
      ],
    ),
    ExpressiveBehavior.sleepySway => const BehaviorSpec(
      behavior: ExpressiveBehavior.sleepySway,
      mood: RobotMood.sleepy,
      haptic: PetHapticPattern.heartbeat,
      sound: RobotSoundEffect.sleepy,
      thoughtEmoji: '💤',
      thoughtText: 'ふぁ…ねむくなってきた…',
      requiresSafeFloor: true,
      steps: [
        DriveStep(leftPct: 28, rightPct: -28, durationMs: 260),
        WaitStep(220),
        DriveStep(leftPct: -28, rightPct: 28, durationMs: 260),
      ],
    ),
    ExpressiveBehavior.affectionNuzzle => const BehaviorSpec(
      behavior: ExpressiveBehavior.affectionNuzzle,
      mood: RobotMood.happy,
      haptic: PetHapticPattern.purr,
      sound: RobotSoundEffect.purrChime,
      thoughtEmoji: '🥰',
      thoughtText: 'なでなでだいすき…',
      requiresSafeFloor: true,
      steps: [
        DriveStep(
          leftPct: 38,
          rightPct: 38,
          durationMs: 180,
          stopAtObstacleMm: 200,
        ),
        DriveStep(leftPct: 38, rightPct: -38, durationMs: 140),
        DriveStep(leftPct: -38, rightPct: 38, durationMs: 140),
      ],
    ),
    ExpressiveBehavior.patrolLookaround => const BehaviorSpec(
      behavior: ExpressiveBehavior.patrolLookaround,
      mood: RobotMood.curious,
      haptic: PetHapticPattern.gentlePulse,
      sound: RobotSoundEffect.curious,
      thoughtEmoji: '🔭',
      thoughtText: 'おへやを見まわってるよ',
      requiresSafeFloor: true,
      steps: [
        TurnStep(48),
        WaitStep(280),
        TurnStep(-96),
        WaitStep(280),
        TurnStep(48),
      ],
    ),
    ExpressiveBehavior.thinkingPace => const BehaviorSpec(
      behavior: ExpressiveBehavior.thinkingPace,
      mood: RobotMood.curious,
      haptic: PetHapticPattern.gentlePulse,
      sound: RobotSoundEffect.curious,
      thoughtEmoji: '💭',
      thoughtText: 'えーっと、なんだろう？',
      requiresSafeFloor: true,
      steps: [
        TurnStep(18),
        WaitStep(250),
        TurnStep(-36),
        WaitStep(250),
        TurnStep(18),
      ],
    ),
    ExpressiveBehavior.celebrateParade => const BehaviorSpec(
      behavior: ExpressiveBehavior.celebrateParade,
      mood: RobotMood.happy,
      haptic: PetHapticPattern.dance,
      sound: RobotSoundEffect.victory,
      thoughtEmoji: '🎉',
      thoughtText: 'やったー！大成功！',
      requiresSafeFloor: true,
      steps: [
        DriveStep(leftPct: 55, rightPct: -55, durationMs: 200),
        DriveStep(leftPct: -55, rightPct: 55, durationMs: 240),
        TurnStep(360),
        DriveStep(leftPct: 55, rightPct: -55, durationMs: 200),
      ],
    ),
  };

  /// 会話の返答テキストから自然な共感ジェスチャー（Co-speech Gesture）を推論する。
  static ExpressiveBehavior? inferCoSpeechBehavior(String aiText) {
    final text = aiText.trim();
    if (text.isEmpty) {
      return null;
    }
    if (text.contains('やった') ||
        text.contains('すごい') ||
        text.contains('おめでとう') ||
        text.contains('大成功')) {
      return ExpressiveBehavior.excitedSpin;
    }
    if (text.contains('おはよう') ||
        text.contains('こんにちは') ||
        text.contains('バイバイ') ||
        text.contains('またね')) {
      return ExpressiveBehavior.greetingWiggle;
    }
    if (text.contains('びっくり') || text.contains('わっ') || text.contains('えっ！')) {
      return ExpressiveBehavior.startledJump;
    }
    if (text.contains('うんうん') ||
        text.contains('そうだね') ||
        text.contains('わかる') ||
        text.contains('いいね') ||
        text.contains('了解')) {
      return ExpressiveBehavior.nodYes;
    }
    if (text.contains('ちがう') ||
        text.contains('だめだよ') ||
        text.contains('あぶない')) {
      return ExpressiveBehavior.shakeNo;
    }
    if (text.contains('なにかな') ||
        text.contains('なんだろう') ||
        text.contains('見せて')) {
      return ExpressiveBehavior.curiousPeek;
    }
    return null;
  }
}

String _normalizeKey(String? raw) =>
    (raw ?? '').trim().toLowerCase().replaceAll('_', '');
