part of 'robot_controller.dart';

/// インタラクティブ遊び（じゃんけん / だるまさんがころんだ / 見せてクイズ / ダンスパーティー）。
extension RobotControllerPlay on RobotController {
  void _cancelPlayActivityTimers() {
    _playEpoch++;
    _playTimer?.cancel();
    _playTimer = null;
    _darumaMotion.reset();
  }

  /// 指定された遊びアクティビティを開始する。
  Future<bool> startPlayActivity(
    PlayActivityType type, {
    String? focusPrompt,
  }) async {
    if (!_ref.mounted) {
      return false;
    }
    if (type == PlayActivityType.none) {
      await stopPlayActivity();
      return true;
    }
    if (ThermalPolicy.forLevel(_ui.thermalLevel).pauseSpatialExploration) {
      _ui = _ui.copyWith(
        statusBanner: _ui.settings.faceStyle.profile.thermalRestBanner,
      );
      return false;
    }

    _cancelPlayActivityTimers();
    final myEpoch = _playEpoch;
    if (_ui.hideAndSeek.isActive) {
      await stopHideAndSeek();
      if (!_ref.mounted || myEpoch != _playEpoch) {
        return false;
      }
    }
    if (_ui.spatial.isActive) {
      await stopSpatialExploration(updateStatusBanner: false);
      if (!_ref.mounted || myEpoch != _playEpoch) {
        return false;
      }
    }
    _cancelQueuedActions();
    _clearFollowState();
    await sendMotor(0, 0);
    if (!_ref.mounted || myEpoch != _playEpoch) {
      return false;
    }

    final now = DateTime.now();
    _lastActivityAt = now;
    _lastUserInteractionAt = now;
    final trimmedPrompt = focusPrompt?.trim();
    _ui = _ui.copyWith(
      playActivity: PlayActivityState(
        type: type,
        round: 1,
        focusPrompt: (trimmedPrompt?.isNotEmpty ?? false)
            ? trimmedPrompt
            : null,
        waitingForPlayerHand: type == PlayActivityType.rockPaperScissors,
      ),
      drives: _ui.drives.onInteraction(playfulnessDelta: -0.25),
      mood: RobotMood.happy,
      statusBanner: '${type.displayLabel} スタート！',
    );
    _triggerImmediateVisualFrame();

    switch (type) {
      case PlayActivityType.none:
        return true;
      case PlayActivityType.rockPaperScissors:
        unawaited(_playEffect(RobotSoundEffect.greet));
        _showThought('✊', 'じゃんけんしよう！手をかざすか押してね');
        if (_live.isConnected) {
          _live.sendText(
            '[遊び: じゃんけん] 「最初はグー、じゃんけんぽん！」の掛け声で楽しくじゃんけんを始めよう！',
          );
        }
      case PlayActivityType.redLightGreenLight:
        unawaited(_runDarumaLoop(myEpoch));
      case PlayActivityType.showAndTell:
        unawaited(_runShowAndTellPrompt(myEpoch));
      case PlayActivityType.danceParty:
        unawaited(_runDanceParty(myEpoch));
    }
    return true;
  }

  /// 現在の遊びモードを終了する。
  Future<void> stopPlayActivity() async {
    _cancelPlayActivityTimers();
    final stopEpoch = _playEpoch;
    _cancelQueuedActions();
    await sendMotor(0, 0);
    if (!_ref.mounted ||
        stopEpoch != _playEpoch ||
        !_ui.playActivity.isActive) {
      return;
    }
    _ui = _ui.copyWith(
      playActivity: const PlayActivityState(),
      mood: _restingMood(),
      statusBanner: _restingBanner(),
    );
  }

  /// じゃんけんの手を確定して勝敗・リアクション・スコアを処理する。
  Future<void> playRockPaperScissorsMove(RpsHand playerHand) async {
    if (!_ref.mounted ||
        _ui.playActivity.type != PlayActivityType.rockPaperScissors ||
        !_ui.playActivity.waitingForPlayerHand) {
      return;
    }
    final myEpoch = _playEpoch;
    final botHand = RpsHand.values[_playRng.nextInt(RpsHand.values.length)];
    final outcome = botHand.judgePlayerOutcome(playerHand);
    final cur = _ui.playActivity;

    final nextPlayerWins = cur.playerWins + (outcome > 0 ? 1 : 0);
    final nextBotWins = cur.botWins + (outcome < 0 ? 1 : 0);
    final nextDraws = cur.draws + (outcome == 0 ? 1 : 0);
    final summary = switch (outcome) {
      > 0 =>
        'あなた:${playerHand.emoji} vs ロボ:${botHand.emoji} → あなたのかち！',
      < 0 =>
        'あなた:${playerHand.emoji} vs ロボ:${botHand.emoji} → ロボのかち！',
      _ =>
        'あなた:${playerHand.emoji} vs ロボ:${botHand.emoji} → あいこ！',
    };

    final now = DateTime.now();
    _lastActivityAt = now;
    _lastUserInteractionAt = now;
    // リアクション中・クールダウン中の 5Hz Vision フレーム連打を防ぐため即座に入力をロックする
    _ui = _ui.copyWith(
      playActivity: cur.copyWith(
        round: cur.round + 1,
        playerWins: nextPlayerWins,
        botWins: nextBotWins,
        draws: nextDraws,
        botHand: botHand,
        lastPlayerHand: playerHand,
        roundSummary: summary,
        waitingForPlayerHand: false,
      ),
      statusBanner: summary,
    );
    _awardBondXp(xpDelta: 4, playDelta: 1);

    final reaction = switch (outcome) {
      > 0 => ExpressiveBehavior.shyRetreat,
      < 0 => ExpressiveBehavior.excitedSpin,
      _ => ExpressiveBehavior.nodYes,
    };
    await performBehavior(
      reaction,
      customThought: summary,
      fromPlayActivity: true,
    );
    if (!_ref.mounted ||
        myEpoch != _playEpoch ||
        _ui.playActivity.type != PlayActivityType.rockPaperScissors) {
      return;
    }

    if (_live.isConnected) {
      final resultWord = switch (outcome) {
        > 0 => '相手の勝ち',
        < 0 => 'ボットの勝ち',
        _ => 'あいこ',
      };
      _live.sendText(
        '[じゃんけん結果] 相手は${playerHand.label}、ボットは${botHand.label}で'
        '$resultWordでした！楽しく短くリアクションして、また次の一戦を誘ってね。',
      );
    }

    _playTimer?.cancel();
    _playTimer = Timer(_ref.read(rpsCooldownDurationProvider), () {
      if (!_ref.mounted ||
          myEpoch != _playEpoch ||
          _ui.playActivity.type != PlayActivityType.rockPaperScissors) {
        return;
      }
      _ui = _ui.copyWith(
        playActivity: _ui.playActivity.copyWith(waitingForPlayerHand: true),
      );
    });
  }

  Future<void> _runDarumaLoop(int epoch) async {
    while (_ref.mounted &&
        epoch == _playEpoch &&
        _ui.playActivity.type == PlayActivityType.redLightGreenLight) {
      _darumaMotion.reset();
      const countSec = 4;
      _ui = _ui.copyWith(
        mood: RobotMood.sleepy,
        playActivity: _ui.playActivity.copyWith(
          redLightPhase: RedLightPhase.countingBackTurned,
          countdownSec: countSec,
          roundSummary: '後ろを向いて数えるよ…近づいてね！',
        ),
        statusBanner: 'だ・る・ま・さ・ん・が…',
      );
      unawaited(_playEffect(RobotSoundEffect.curious));
      _showThought('🙈', 'だ・る・ま・さ・ん・が…');
      if (_live.isConnected) {
        _live.sendText('[遊び: だるまさんがころんだ] 「だーるまさんがこーろんだ！」と楽しく数え始めてね。');
      }

      final canTurnOut =
          !_ui.isPickedUp &&
          !_ui.telemetry.isCliffBlocked &&
          !_ui.telemetry.isEstopActive;
      if (canTurnOut) {
        _cancelQueuedActions();
        await _performGyroTurn(_sequenceEpoch, 180, updateBanner: false);
        if (!_ref.mounted ||
            epoch != _playEpoch ||
            _ui.playActivity.type != PlayActivityType.redLightGreenLight) {
          return;
        }
      }
      for (var sec = countSec; sec > 0; sec--) {
        if (!_ref.mounted ||
            epoch != _playEpoch ||
            _ui.playActivity.type != PlayActivityType.redLightGreenLight) {
          return;
        }
        _ui = _ui.copyWith(
          playActivity: _ui.playActivity.copyWith(countdownSec: sec),
        );
        await Future<void>.delayed(_ref.read(hideAndSeekTickDurationProvider));
      }
      if (!_ref.mounted ||
          epoch != _playEpoch ||
          _ui.playActivity.type != PlayActivityType.redLightGreenLight) {
        return;
      }

      // カウントダウン中に持ち上げ・崖・ESTOP が発生した可能性があるため直前で再評価する
      final canTurnBack =
          !_ui.isPickedUp &&
          !_ui.telemetry.isCliffBlocked &&
          !_ui.telemetry.isEstopActive;
      if (canTurnOut && canTurnBack) {
        _cancelQueuedActions();
        await _performGyroTurn(_sequenceEpoch, 180, updateBanner: false);
        if (!_ref.mounted ||
            epoch != _playEpoch ||
            _ui.playActivity.type != PlayActivityType.redLightGreenLight) {
          return;
        }
      }

      _darumaMotion.reset();
      _ui = _ui.copyWith(
        mood: RobotMood.curious,
        playActivity: _ui.playActivity.copyWith(
          redLightPhase: RedLightPhase.watchingStillness,
          countdownSec: 0,
          roundSummary: 'ころんだ！ピタッと止まって！',
        ),
        statusBanner: 'ころんだ！じーっ…（動いちゃダメ！）',
      );
      unawaited(_playEffect(RobotSoundEffect.gestureAck));
      _showThought('👀', 'ころんだ！ピタッと止まって！');

      // 静止監視は 100ms 刻みで最大 3.5 秒待機し、動き検知やタッチ勝利時は競合せず同期遷移する
      const watchSliceMs = 100;
      for (var waited = 0; waited < 3500; waited += watchSliceMs) {
        await Future<void>.delayed(const Duration(milliseconds: watchSliceMs));
        if (!_ref.mounted ||
            epoch != _playEpoch ||
            _ui.playActivity.type != PlayActivityType.redLightGreenLight) {
          return;
        }
        if (_ui.playActivity.redLightPhase != RedLightPhase.watchingStillness) {
          break;
        }
      }
      if (!_ref.mounted ||
          epoch != _playEpoch ||
          _ui.playActivity.type != PlayActivityType.redLightGreenLight) {
        return;
      }
      if (_ui.playActivity.redLightPhase == RedLightPhase.playerWon) {
        return;
      }
      if (_ui.playActivity.redLightPhase == RedLightPhase.caughtMoving) {
        // 動き検知時のびっくりリアクション完了と余韻を待ってから次ラウンドへ進む
        for (var waited = 0; waited < 2200; waited += watchSliceMs) {
          await Future<void>.delayed(
            const Duration(milliseconds: watchSliceMs),
          );
          if (!_ref.mounted ||
              epoch != _playEpoch ||
              _ui.playActivity.type != PlayActivityType.redLightGreenLight) {
            return;
          }
          if (!_isDrainingQueue && waited >= 900) {
            break;
          }
        }
      }
      if (!_ref.mounted ||
          epoch != _playEpoch ||
          _ui.playActivity.type != PlayActivityType.redLightGreenLight) {
        return;
      }
      if (_ui.playActivity.redLightPhase == RedLightPhase.watchingStillness ||
          _ui.playActivity.redLightPhase == RedLightPhase.caughtMoving) {
        _ui = _ui.copyWith(
          playActivity: _ui.playActivity.copyWith(
            round: _ui.playActivity.round + 1,
          ),
        );
      }
    }
  }

  void _checkDarumaStillness(FaceDetectionResult face) {
    if (!_ref.mounted ||
        _ui.playActivity.type != PlayActivityType.redLightGreenLight ||
        _ui.playActivity.redLightPhase != RedLightPhase.watchingStillness ||
        !face.sourceIsFront) {
      return;
    }
    if (face.hasFrontTrueDepth && face.frontDepthMm <= 450) {
      unawaited(triggerDarumaPlayerTouch());
      return;
    }
    final visible = face.detected || face.personDetected;
    final cx = face.detected ? face.centerX : face.personCenterX;
    final cy = face.detected ? face.centerY : face.personCenterY;
    final size = face.detected ? face.width : face.personHeight;
    final moved = _darumaMotion.evaluateSample(
      visible: visible,
      cx: cx,
      cy: cy,
      size: size,
    );
    if (!moved) {
      return;
    }
    unawaited(_onDarumaCaughtMoving());
  }

  Future<void> _onDarumaCaughtMoving() async {
    if (!_ref.mounted ||
        _ui.playActivity.type != PlayActivityType.redLightGreenLight ||
        _ui.playActivity.redLightPhase != RedLightPhase.watchingStillness) {
      return;
    }
    final myEpoch = _playEpoch;
    _ui = _ui.copyWith(
      playActivity: _ui.playActivity.copyWith(
        redLightPhase: RedLightPhase.caughtMoving,
        botWins: _ui.playActivity.botWins + 1,
        roundSummary: 'あーっ、いま動いたの見えたよ！',
      ),
      statusBanner: 'みーっけ！いま動いたね！',
    );
    await performBehavior(
      ExpressiveBehavior.startledJump,
      customThought: '見つけた！いま動いたでしょ〜！',
      fromPlayActivity: true,
    );
    if (!_ref.mounted ||
        myEpoch != _playEpoch ||
        _ui.playActivity.type != PlayActivityType.redLightGreenLight) {
      return;
    }
    if (_live.isConnected) {
      _live.sendText('[だるまさんがころんだ] あっ、今動いたの見えちゃった！楽しそうに突っ込んでね！');
    }
  }

  /// だるまさんがころんだでプレイヤーがタッチ成功したときのお祝い処理。
  Future<void> triggerDarumaPlayerTouch() async {
    if (!_ref.mounted ||
        _ui.playActivity.type != PlayActivityType.redLightGreenLight ||
        _ui.playActivity.redLightPhase == RedLightPhase.playerWon) {
      return;
    }
    _cancelPlayActivityTimers();
    // 180° 旋回中であってもジャイロターンを即座に止めてモーター競合を防ぐ
    _cancelQueuedActions();
    final myEpoch = _playEpoch;
    _ui = _ui.copyWith(
      playActivity: _ui.playActivity.copyWith(
        redLightPhase: RedLightPhase.playerWon,
        playerWins: _ui.playActivity.playerWins + 1,
        roundSummary: 'タッチ成功！あなたの大勝利🎉',
      ),
      statusBanner: 'タッチされた〜！お見事！',
    );
    _awardBondXp(xpDelta: 6, playDelta: 1, forcePersist: true);
    await performBehavior(
      ExpressiveBehavior.celebrateParade,
      customThought: 'タッチされた〜！すごい！',
      fromPlayActivity: true,
    );
    if (!_ref.mounted ||
        myEpoch != _playEpoch ||
        _ui.playActivity.type != PlayActivityType.redLightGreenLight) {
      return;
    }
    if (_live.isConnected) {
      _live.sendText('[だるまさんがころんだ] タッチされて負けちゃいました！「すごい、じょうずだったね！」と大喜びで褒めてね！');
    }
  }

  Future<void> _runShowAndTellPrompt(int epoch) async {
    await performBehavior(
      ExpressiveBehavior.curiousPeek,
      customThought: 'なにを見せてくれるの？カメラに見せて！',
      fromPlayActivity: true,
    );
    if (!_ref.mounted || epoch != _playEpoch) {
      return;
    }
    await captureShowAndTellItem();
  }

  /// 「見せて！クイズ」で現在の宝物を撮影し Gemini へ共有する。
  Future<void> captureShowAndTellItem() async {
    if (!_ref.mounted ||
        _ui.playActivity.type != PlayActivityType.showAndTell) {
      return;
    }
    final myEpoch = _playEpoch;
    final now = DateTime.now();
    _lastActivityAt = now;
    _lastUserInteractionAt = now;
    final cur = _ui.playActivity;
    final nextCount = cur.itemsAdmired + 1;
    _ui = _ui.copyWith(
      playActivity: cur.copyWith(
        itemsAdmired: nextCount,
        roundSummary: 'じーっと観察中…（$nextCount 個目）',
      ),
      mood: RobotMood.curious,
      statusBanner: '見せて見せて！すごいね〜',
    );
    unawaited(_playEffect(RobotSoundEffect.curious));
    _awardBondXp(xpDelta: 4, playDelta: 1, showAndTellDelta: 1);

    final jpeg = await _camera.captureJpeg(
      mode: _ui.cameraMode,
      quality: 0.78,
    );
    if (!_ref.mounted ||
        myEpoch != _playEpoch ||
        _ui.playActivity.type != PlayActivityType.showAndTell) {
      return;
    }
    if (jpeg != null && _live.isConnected) {
      _live.sendVideoFrameJpeg(jpeg);
      final topic = cur.focusPrompt?.trim();
      final topicNote = (topic?.isNotEmpty ?? false) ? '（お題: $topic）' : '';
      _live.sendText(
        '[見せて！クイズ$topicNote] 今カメラに見せてくれているものをよく見て、'
        '色や形を当てながらワクワク褒めて、短いクイズや物語を1つ返してね！',
      );
    } else if (_live.isConnected) {
      _live.sendText('[見せて！クイズ] 見せてくれた宝物について楽しく質問してね！');
    }
  }

  Future<void> _runDanceParty(int epoch) async {
    _awardBondXp(xpDelta: 5, playDelta: 1, forcePersist: true);
    const routine = [
      ExpressiveBehavior.greetingWiggle,
      ExpressiveBehavior.excitedSpin,
      ExpressiveBehavior.nodYes,
      ExpressiveBehavior.celebrateParade,
    ];
    for (final stepBehavior in routine) {
      if (!_ref.mounted ||
          epoch != _playEpoch ||
          _ui.playActivity.type != PlayActivityType.danceParty) {
        return;
      }
      await performBehavior(
        stepBehavior,
        customThought: '🎵 いっしょにおどろう！',
        fromPlayActivity: true,
      );
      await Future<void>.delayed(const Duration(milliseconds: 280));
    }
    if (_ref.mounted &&
        epoch == _playEpoch &&
        _ui.playActivity.type == PlayActivityType.danceParty) {
      _ui = _ui.copyWith(
        playActivity: _ui.playActivity.copyWith(
          roundSummary: 'アンコールいつでも待ってるよ♪',
        ),
        statusBanner: 'ダンスパーティー大成功！',
      );
    }
  }
}
