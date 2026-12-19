import 'dart:math' as math;

import 'package:ai_bot_app/domain/body_sense.dart';

/// 子どもと遊べるインタラクティブ・ミニゲーム / アクティビティ種別。
enum PlayActivityType() {
  none,
  rockPaperScissors,
  redLightGreenLight,
  showAndTell,
  danceParty;

  String get displayLabel => switch (this) {
    PlayActivityType.none => '',
    PlayActivityType.rockPaperScissors => 'じゃんけん',
    PlayActivityType.redLightGreenLight => 'だるまさんがころんだ',
    PlayActivityType.showAndTell => '見せて！クイズ',
    PlayActivityType.danceParty => 'ダンスパーティー',
  };

  static PlayActivityType parse(String? raw) => switch ((raw ?? '').trim()) {
    'rock_paper_scissors' ||
    'rockPaperScissors' ||
    'rps' => PlayActivityType.rockPaperScissors,
    'red_light_green_light' ||
    'redLightGreenLight' ||
    'daruma' => PlayActivityType.redLightGreenLight,
    'show_and_tell' || 'showAndTell' => PlayActivityType.showAndTell,
    'dance_party' || 'danceParty' => PlayActivityType.danceParty,
    _ => PlayActivityType.none,
  };
}

/// じゃんけんの手。
enum RpsHand() {
  rock,
  scissors,
  paper;

  String get emoji => switch (this) {
    RpsHand.rock => '✊',
    RpsHand.scissors => '✌️',
    RpsHand.paper => '🖐️',
  };

  String get label => switch (this) {
    RpsHand.rock => 'グー',
    RpsHand.scissors => 'チョキ',
    RpsHand.paper => 'パー',
  };

  static RpsHand? fromHandGesture(HandGesture gesture) => switch (gesture) {
    HandGesture.fist => RpsHand.rock,
    HandGesture.peace => RpsHand.scissors,
    HandGesture.openPalm => RpsHand.paper,
    HandGesture.none || HandGesture.wave => null,
  };

  /// ボット側の手 (`this`) に対してプレイヤーが勝った(1)・負けた(-1)・あいこ(0)を返す。
  int judgePlayerOutcome(RpsHand player) {
    if (this == player) {
      return 0;
    }
    final playerWins =
        (player == RpsHand.rock && this == RpsHand.scissors) ||
        (player == RpsHand.scissors && this == RpsHand.paper) ||
        (player == RpsHand.paper && this == RpsHand.rock);
    return playerWins ? 1 : -1;
  }
}

/// だるまさんがころんだの進行状態。
enum RedLightPhase() {
  none,
  countingBackTurned,
  watchingStillness,
  caughtMoving,
  playerWon,
}

/// 遊びモードの現在の状態。
class const PlayActivityState({
  final PlayActivityType type = PlayActivityType.none,
  final int round = 0,
  final int playerWins = 0,
  final int botWins = 0,
  final int draws = 0,
  final RpsHand? botHand,
  final RpsHand? lastPlayerHand,
  final String? roundSummary,
  final bool waitingForPlayerHand = false,
  final RedLightPhase redLightPhase = RedLightPhase.none,
  final int countdownSec = 0,
  final String? focusPrompt,
  final int itemsAdmired = 0,
}) {
  bool get isActive => type != PlayActivityType.none;

  PlayActivityState copyWith({
    PlayActivityType? type,
    int? round,
    int? playerWins,
    int? botWins,
    int? draws,
    RpsHand? botHand,
    bool clearBotHand = false,
    RpsHand? lastPlayerHand,
    bool clearLastPlayerHand = false,
    String? roundSummary,
    bool clearRoundSummary = false,
    bool? waitingForPlayerHand,
    RedLightPhase? redLightPhase,
    int? countdownSec,
    String? focusPrompt,
    bool clearFocusPrompt = false,
    int? itemsAdmired,
  }) {
    return PlayActivityState(
      type: type ?? this.type,
      round: round ?? this.round,
      playerWins: playerWins ?? this.playerWins,
      botWins: botWins ?? this.botWins,
      draws: draws ?? this.draws,
      botHand: clearBotHand ? null : (botHand ?? this.botHand),
      lastPlayerHand: clearLastPlayerHand
          ? null
          : (lastPlayerHand ?? this.lastPlayerHand),
      roundSummary: clearRoundSummary
          ? null
          : (roundSummary ?? this.roundSummary),
      waitingForPlayerHand: waitingForPlayerHand ?? this.waitingForPlayerHand,
      redLightPhase: redLightPhase ?? this.redLightPhase,
      countdownSec: countdownSec ?? this.countdownSec,
      focusPrompt: clearFocusPrompt ? null : (focusPrompt ?? this.focusPrompt),
      itemsAdmired: itemsAdmired ?? this.itemsAdmired,
    );
  }
}

/// だるまさんがころんだ「だるまさんがころんだ！」後の静止監視判定。
class StillnessMotionDetector({
  final double motionThreshold = 0.065,
  final int requiredConsecutiveMoved = 2,
}) {
  double? _refCx;
  double? _refCy;
  double? _refScale;
  int _movedStreak = 0;

  void reset() {
    _refCx = null;
    _refCy = null;
    _refScale = null;
    _movedStreak = 0;
  }

  /// 人物/顔の正規化位置・大きさを比較し、静止違反で `true` を返す。
  bool evaluateSample({
    required bool visible,
    required double cx,
    required double cy,
    required double size,
  }) {
    if (!visible) {
      return false;
    }
    if (_refCx == null || _refCy == null || _refScale == null) {
      _refCx = cx;
      _refCy = cy;
      _refScale = size;
      _movedStreak = 0;
      return false;
    }
    final dx = cx - _refCx!;
    final dy = cy - _refCy!;
    final ds = size - _refScale!;
    final delta = math.sqrt(dx * dx + dy * dy + ds * ds);
    if (delta >= motionThreshold) {
      _movedStreak++;
      return _movedStreak >= requiredConsecutiveMoved;
    }
    _movedStreak = 0;
    return false;
  }
}
