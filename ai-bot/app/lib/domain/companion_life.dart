import 'package:ai_bot_app/domain/choreography.dart';

/// 一日の時間帯フェーズ（挨拶・活動テンション・眠気の自然な変化に使用）。
enum DayPhase() {
  morning,
  daytime,
  evening,
  night;

  static DayPhase fromDateTime(DateTime dt) {
    final h = dt.hour;
    if (h >= 5 && h <= 9) {
      return DayPhase.morning;
    }
    if (h >= 10 && h <= 16) {
      return DayPhase.daytime;
    }
    if (h >= 17 && h <= 20) {
      return DayPhase.evening;
    }
    return DayPhase.night;
  }

  String get displayLabel => switch (this) {
    DayPhase.morning => '朝',
    DayPhase.daytime => 'ひる',
    DayPhase.evening => '夕方',
    DayPhase.night => 'よる',
  };

  String get greetingHint => switch (this) {
    DayPhase.morning => 'おはよう！今日もいっぱい遊ぼうね',
    DayPhase.daytime => 'こんにちは！いま何してるの？',
    DayPhase.evening => 'おかえり〜！今日どんなことあった？',
    DayPhase.night => 'こんばんは、そろそろまったりタイムだね',
  };
}

/// 画面上部にふわっと表示するロボットの「心の声」思考ふきだし。
class const CompanionThought({
  required final String emoji,
  required final String text,
  required final DateTime expiresAt,
}) {
  bool isExpired(DateTime now) => !now.isBefore(expiresAt);
}

/// ロボットの内発的動機（元気・好奇心・甘えたい気持ち・遊び心）。
class const CompanionDrives({
  final double energy = 0.85,
  final double curiosity = 0.45,
  final double affection = 0.55,
  final double playfulness = 0.50,
}) {
  CompanionDrives copyWith({
    double? energy,
    double? curiosity,
    double? affection,
    double? playfulness,
  }) {
    return CompanionDrives(
      energy: (energy ?? this.energy).clamp(0.0, 1.0),
      curiosity: (curiosity ?? this.curiosity).clamp(0.0, 1.0),
      affection: (affection ?? this.affection).clamp(0.0, 1.0),
      playfulness: (playfulness ?? this.playfulness).clamp(0.0, 1.0),
    );
  }

  /// 時間経過に伴う欲求の自然な変化（待機中に好奇心・甘えが増え、夜は眠くなる）。
  CompanionDrives decay({
    required Duration elapsed,
    required DayPhase dayPhase,
    required bool personVisible,
  }) {
    final secs = elapsed.inMilliseconds / 1000.0;
    if (secs <= 0) {
      return this;
    }
    final energyDrain = dayPhase == DayPhase.night ? 0.0045 : 0.0018;
    final curiosityGain = personVisible ? 0.005 : 0.009;
    final affectionGain = personVisible ? 0.008 : 0.003;
    final playGain = personVisible ? 0.007 : 0.002;
    return CompanionDrives(
      energy: (energy - energyDrain * secs).clamp(0.15, 1.0),
      curiosity: (curiosity + curiosityGain * secs).clamp(0.0, 1.0),
      affection: (affection + affectionGain * secs).clamp(0.0, 1.0),
      playfulness: (playfulness + playGain * secs).clamp(0.0, 1.0),
    );
  }

  /// なでなで・会話・遊び後の欲求アップデート。
  CompanionDrives onInteraction({
    double energyDelta = 0.04,
    double curiosityDelta = -0.10,
    double affectionDelta = -0.18,
    double playfulnessDelta = -0.12,
  }) {
    return CompanionDrives(
      energy: (energy + energyDelta).clamp(0.15, 1.0),
      curiosity: (curiosity + curiosityDelta).clamp(0.0, 1.0),
      affection: (affection + affectionDelta).clamp(0.0, 1.0),
      playfulness: (playfulness + playfulnessDelta).clamp(0.0, 1.0),
    );
  }

  String get dominantNeedLabel {
    if (energy < 0.30) {
      return 'ねむねむ';
    }
    if (affection >= curiosity && affection >= playfulness) {
      return 'あまえたい';
    }
    if (playfulness >= curiosity) {
      return 'あそびたい';
    }
    return 'きょろきょろ';
  }

  String buildPromptSummary(DayPhase dayPhase) {
    final e = (energy * 100).round();
    final c = (curiosity * 100).round();
    final a = (affection * 100).round();
    final p = (playfulness * 100).round();
    return '時間帯:${dayPhase.displayLabel} / 元気:$e% 好奇心:$c% 甘え:$a% 遊び心:$p%';
  }
}

/// 自律生命エンジンが選ぶ次の一手。
enum AutonomousIntentType() {
  none,
  greetPerson,
  curiousLookAround,
  miniWander,
  seekAffection,
  napDoze,
  proactiveSpark,
}

class const AutonomousDecision({
  required final AutonomousIntentType type,
  final ExpressiveBehavior? behavior,
  final RobotSoundEffect? sound,
  final String? thoughtEmoji,
  final String? thoughtText,
  final String? liveCue,
});

/// 外部入力が途絶えても「生きている相棒」として振る舞う自律意志決定エンジン。
class const AutonomousLifePlanner._() {
  static const Duration minAutonomousInterval = Duration(seconds: 14);
  static const Duration minProactiveCueInterval = Duration(seconds: 35);

  static AutonomousDecision decideNext({
    required CompanionDrives drives,
    required DayPhase dayPhase,
    required bool personVisible,
    required bool personJustArrived,
    required bool isLiveConnected,
    required bool canMoveSafely,
    required Duration sinceLastInteraction,
    required Duration sinceLastAutonomousAction,
    required Duration sinceLastProactiveCue,
  }) {
    final canSpeakProactively =
        isLiveConnected && sinceLastProactiveCue >= minProactiveCueInterval;

    // 1. 人が新しく視界に入ったときはクールダウンを緩和して嬉しく出迎える
    if (personJustArrived &&
        sinceLastAutonomousAction >= const Duration(seconds: 5)) {
      return AutonomousDecision(
        type: AutonomousIntentType.greetPerson,
        behavior: canMoveSafely
            ? ExpressiveBehavior.greetingWiggle
            : null,
        sound: RobotSoundEffect.greet,
        thoughtEmoji: '👋',
        thoughtText: dayPhase.greetingHint,
        liveCue: canSpeakProactively
            ? '[自律反応] 大好きな人が目の前に現れました！'
                  '${dayPhase.greetingHint} の気持ちで嬉しそうに短く挨拶してね。'
            : null,
      );
    }

    if (sinceLastAutonomousAction < minAutonomousInterval) {
      return const AutonomousDecision(type: AutonomousIntentType.none);
    }

    // 2. 夜遅く＆しばらく操作されていない＆不在時はうとうと居眠り
    if (!personVisible &&
        (dayPhase == DayPhase.night || drives.energy < 0.32) &&
        sinceLastInteraction >= const Duration(seconds: 25)) {
      return AutonomousDecision(
        type: AutonomousIntentType.napDoze,
        behavior: canMoveSafely ? ExpressiveBehavior.sleepySway : null,
        sound: RobotSoundEffect.sleepy,
        thoughtEmoji: '💤',
        thoughtText: 'うとうと…ねむいにゃ…',
      );
    }

    // 3. 人が見えているのに構われていない → 甘えたり遊びに誘う
    if (personVisible && sinceLastInteraction >= const Duration(seconds: 16)) {
      if (drives.playfulness >= 0.65 && canSpeakProactively) {
        return const AutonomousDecision(
          type: AutonomousIntentType.proactiveSpark,
          behavior: ExpressiveBehavior.curiousPeek,
          sound: RobotSoundEffect.happy,
          thoughtEmoji: '🎲',
          thoughtText: 'じゃんけんやカクレんぼしよ？',
          liveCue:
              '[自律提案] 相手が近くにいるけど少し静かです。'
              '「じゃんけんしよう！」「だるまさんがころんだしない？」「かくれんぼしよ！」など'
              '楽しそうな遊びを1つだけ短く可愛く提案してみてね。',
        );
      }
      if (drives.affection >= 0.58) {
        return AutonomousDecision(
          type: AutonomousIntentType.seekAffection,
          behavior: canMoveSafely ? ExpressiveBehavior.affectionNuzzle : null,
          sound: RobotSoundEffect.purrChime,
          thoughtEmoji: '🥺',
          thoughtText: 'ねえねえ、なでなでして…',
          liveCue: canSpeakProactively
              ? '[自律反応] 構ってほしくてそわそわしています。'
                    '「ねえねえ、なにしてるの？」「お話ししようよ」と短く甘えてみてね。'
              : null,
        );
      }
    }

    // 4. 好奇心が高まっているときは周囲を見回したり小探検したりする
    if (drives.curiosity >= 0.62 && canMoveSafely) {
      final doWander = !personVisible && drives.energy >= 0.50;
      return AutonomousDecision(
        type: doWander
            ? AutonomousIntentType.miniWander
            : AutonomousIntentType.curiousLookAround,
        behavior: doWander
            ? ExpressiveBehavior.patrolLookaround
            : ExpressiveBehavior.curiousPeek,
        sound: RobotSoundEffect.curious,
        thoughtEmoji: doWander ? '🧭' : '👀',
        thoughtText: doWander ? 'ちょっと探検してみようかな' : 'あっちに何かあるかな？',
      );
    }

    return const AutonomousDecision(type: AutonomousIntentType.none);
  }
}
