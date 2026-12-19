part of 'robot_controller.dart';

/// 自律生命エンジン・12種表現モーション・触覚/IMU身体知覚・ハンドジェスチャー・スポット記憶。
extension RobotControllerCompanion on RobotController {
  Future<void> _playEffect(RobotSoundEffect effect) async {
    if (!_ref.mounted || !_ui.settings.soundEffectsEnabled) {
      return;
    }
    await _audio.playSoundEffect(
      effect: effect.wireName,
      persona: _ui.settings.faceStyle.persona.name,
    );
  }

  void _showThought(
    String emoji,
    String text, {
    Duration duration = const Duration(seconds: 4),
  }) {
    if (!_ref.mounted) {
      return;
    }
    final expiresAt = DateTime.now().add(duration);
    final thought = CompanionThought(
      emoji: emoji,
      text: text,
      expiresAt: expiresAt,
    );
    _thoughtClearTimer?.cancel();
    _ui = _ui.copyWith(activeThought: thought);
    _thoughtClearTimer = Timer(duration, () {
      if (!_ref.mounted) {
        return;
      }
      if (identical(_ui.activeThought, thought)) {
        _ui = _ui.copyWith(clearActiveThought: true);
      }
    });
  }

  void _triggerImmediateVisualFrame() {
    _forceNextLiveFrame = true;
    if (_live.isConnected && !_ui.hideAndSeek.isAntiCheatBlind) {
      unawaited(_sendVisualFrameNow(forceImmediate: true));
    }
  }

  /// 表現モーション（表情＋Haptics＋効果音＋思考ふきだし＋安全時身体ステップ）を実行する。
  Future<void> performBehavior(
    ExpressiveBehavior behavior, {
    String? customEmoji,
    String? customThought,
    bool allowBodyMotion = true,
    bool fromPlayActivity = false,
    bool allowDuringFollow = false,
  }) async {
    if (!_ref.mounted) {
      return;
    }
    if (!fromPlayActivity && _ui.hideAndSeek.isAntiCheatBlind) {
      return;
    }
    final spec = ExpressiveChoreography.specFor(behavior);
    _lastActivityAt = DateTime.now();

    unawaited(_haptics.play(spec.haptic));
    unawaited(_playEffect(spec.sound));
    _showThought(
      customEmoji ?? spec.thoughtEmoji,
      customThought ?? spec.thoughtText,
    );

    if (!_ui.isTurning) {
      _ui = _ui.copyWith(mood: spec.mood);
    }

    final thermalPause =
        ThermalPolicy.forLevel(_ui.thermalLevel).pauseSpatialExploration;
    final safeFloor =
        !_ui.isPickedUp &&
        !_ui.telemetry.isCliffBlocked &&
        !_ui.telemetry.isEstopActive &&
        !thermalPause;
    final modeFree =
        (allowDuringFollow || _ui.followMode == FollowMode.off) &&
        !_ui.spatial.isActive &&
        !_ui.hideAndSeek.isActive &&
        (fromPlayActivity || !_ui.playActivity.isActive);

    if (!allowBodyMotion ||
        !modeFree ||
        (spec.requiresSafeFloor && !safeFloor)) {
      return;
    }

    final actions = <_QueuedAction>[
      for (final step in spec.steps)
        switch (step) {
          DriveStep() => _DriveAction(
            leftPct: step.leftPct,
            rightPct: step.rightPct,
            durationMs: step.durationMs,
            stopAtObstacleMm: step.stopAtObstacleMm,
            checkRear: step.checkRear,
          ),
          TurnStep() => _TurnAction(step.degrees),
          WaitStep() => _WaitAction(step.durationMs),
        },
    ];
    await _enqueueActions(actions);
  }

  Future<void> _maybeAnnounceUpcomingEvent(DateTime now) async {
    final last = _lastUpcomingEventCheckAt;
    if (last != null && now.difference(last) < const Duration(minutes: 2)) {
      return;
    }
    _lastUpcomingEventCheckAt = now;
    if (kIsWeb) {
      return;
    }
    if (!await _calendar.isEventsAuthorized()) {
      return;
    }
    final res = await _calendar.getEvents(
      start: now,
      end: now.add(const Duration(minutes: 16)),
      maxEvents: 5,
    );
    if (!res.authorized || !_ref.mounted || _ui.isNightMode) {
      return;
    }
    for (final ev in res.events) {
      if (ev.isAllDay || ev.startIso.isEmpty) {
        continue;
      }
      final start = DateTime.tryParse(ev.startIso)?.toLocal();
      if (start == null) {
        continue;
      }
      final diffMin = start.difference(now).inMinutes;
      if (diffMin < 0 || diffMin > 15) {
        continue;
      }
      final key = '${ev.id.isNotEmpty ? ev.id : ev.title}_${ev.startIso}';
      if (_announcedEventKeys.contains(key)) {
        continue;
      }
      _announcedEventKeys.add(key);
      if (_announcedEventKeys.length > 64) {
        _announcedEventKeys.remove(_announcedEventKeys.first);
      }
      final label = diffMin <= 1 ? 'もうすぐ' : 'あと約$diffMin分で';
      _showThought('📅', '$label「${ev.title}」の時間だよ');
      if (_live.isConnected) {
        _live.sendText(
          '[予定リマインダー] $labelカレンダーの予定「${ev.title}」が始まります。'
          'やさしく短くひとこと教えてあげてね。',
        );
      }
      break;
    }
  }

  void _startLifeTimer() {
    _lifeTimer?.cancel();
    _lastLifeTickAt = DateTime.now();
    _lifeTimer = Timer.periodic(
      _ref.read(lifeTickDurationProvider),
      (_) => _onLifeTick(),
    );
  }

  void _onLifeTick() {
    if (!_ref.mounted) {
      return;
    }
    final now = DateTime.now();
    final elapsed = now.difference(_lastLifeTickAt);
    _lastLifeTickAt = now;

    final personVisible =
        _ui.face.detected || _ui.face.personDetected;
    final dayPhase = DayPhase.fromDateTime(now);
    final nextDrives = _ui.drives.decay(
      elapsed: elapsed,
      dayPhase: dayPhase,
      personVisible: personVisible,
    );
    _ui = _ui.copyWith(drives: nextDrives);

    if (!_ui.settings.autonomousLifeEnabled ||
        _ui.isNightMode ||
        _ui.isPickedUp ||
        _ui.followMode != FollowMode.off ||
        _ui.spatial.isActive ||
        _ui.hideAndSeek.isActive ||
        _ui.playActivity.isActive ||
        _isDrainingQueue ||
        _ui.isTurning ||
        _ui.mood == RobotMood.speaking ||
        _ui.isBeingPetted ||
        ThermalPolicy.forLevel(_ui.thermalLevel).pauseSpatialExploration) {
      return;
    }

    unawaited(_maybeAnnounceUpcomingEvent(now));

    final canMoveSafely =
        !_ui.telemetry.isCliffBlocked && !_ui.telemetry.isEstopActive;
    final decision = AutonomousLifePlanner.decideNext(
      drives: nextDrives,
      dayPhase: dayPhase,
      personVisible: personVisible,
      personJustArrived: false,
      isLiveConnected: _live.isConnected,
      canMoveSafely: canMoveSafely,
      sinceLastInteraction: now.difference(_lastUserInteractionAt),
      sinceLastAutonomousAction: _lastAutonomousActionAt != null
          ? now.difference(_lastAutonomousActionAt!)
          : const Duration(minutes: 5),
      sinceLastProactiveCue: _lastProactiveCueAt != null
          ? now.difference(_lastProactiveCueAt!)
          : const Duration(minutes: 5),
    );
    _applyAutonomousDecision(decision, now);
  }

  void _applyAutonomousDecision(AutonomousDecision decision, DateTime now) {
    if (decision.type == AutonomousIntentType.none) {
      return;
    }
    // 既におひるね中（sleepy）の場合は 14 秒周期で napDoze の揺れ・チャイムを繰り返さない
    if (decision.type == AutonomousIntentType.napDoze &&
        _ui.mood == RobotMood.sleepy) {
      return;
    }
    _lastAutonomousActionAt = now;
    final isNap = decision.type == AutonomousIntentType.napDoze;
    _ui = _ui.copyWith(
      drives: _ui.drives.onInteraction(
        energyDelta: isNap ? 0.0 : 0.04,
        curiosityDelta: -0.14,
        affectionDelta: -0.06,
        playfulnessDelta: -0.06,
      ),
    );

    if (decision.behavior != null && !isNap) {
      unawaited(
        performBehavior(
          decision.behavior!,
          customThought: decision.thoughtText,
        ),
      );
    } else if (isNap) {
      _ui = _ui.copyWith(mood: RobotMood.sleepy);
      if (decision.thoughtEmoji != null && decision.thoughtText != null) {
        _showThought(decision.thoughtEmoji!, decision.thoughtText!);
      }
      if (decision.sound != null && !_ui.isNightMode) {
        unawaited(_playEffect(decision.sound!));
      }
    } else {
      if (decision.sound != null) {
        unawaited(_playEffect(decision.sound!));
      }
      if (decision.thoughtEmoji != null && decision.thoughtText != null) {
        _showThought(decision.thoughtEmoji!, decision.thoughtText!);
      }
    }

    if (decision.liveCue != null && _live.isConnected) {
      _lastProactiveCueAt = now;
      _live.sendText(decision.liveCue!);
    }
  }

  /// 部位別なでなで反応（おでこ / ほっぺ / あご下で異なる効果音・ふきだし・絆加算）。
  Future<void> onPettedAt({
    double normalizedX = 0.5,
    double normalizedY = 0.5,
  }) async {
    final now = DateTime.now();
    _lastActivityAt = now;
    _lastUserInteractionAt = now;
    final profile = _ui.settings.faceStyle.profile;
    final zone = TouchZoneClassifier.classify(
      normalizedX: normalizedX,
      normalizedY: normalizedY,
    );

    if (_lastHapticAt == null ||
        now.difference(_lastHapticAt!) >= const Duration(milliseconds: 650)) {
      _lastHapticAt = now;
      unawaited(_haptics.play(PetHapticPattern.forPersona(profile.persona)));
      final zoneSound = switch (zone) {
        TouchZone.forehead => RobotSoundEffect.purrChime,
        TouchZone.leftCheek || TouchZone.rightCheek => RobotSoundEffect.tickle,
        TouchZone.chin => RobotSoundEffect.happy,
      };
      unawaited(_playEffect(zoneSound));
      final (emoji, thought) = switch (zone) {
        TouchZone.forehead => ('😌', 'おでこなでなで、うれしい…'),
        TouchZone.leftCheek ||
        TouchZone.rightCheek => ('😆', 'ほっぺくすぐったいよ〜！'),
        TouchZone.chin => ('🥰', 'あごの下ゴロゴロしちゃう♪'),
      };
      _showThought(emoji, thought, duration: const Duration(seconds: 3));
      _awardBondXp(xpDelta: 2, petDelta: 1);
    }

    final petBanner = profile.petBanner;
    _petResetTimer?.cancel();
    _ui = _ui.copyWith(
      isBeingPetted: true,
      mood: RobotMood.happy,
      statusBanner: petBanner,
      drives: _ui.drives.onInteraction(
        energyDelta: 0.03,
        affectionDelta: -0.22,
      ),
    );
    _petResetTimer = Timer(_ref.read(petResetDurationProvider), () {
      if (!_ref.mounted) {
        return;
      }
      final isCritical = _ui.thermalLevel == DeviceThermalLevel.critical;
      final keepSleepy =
          isCritical ||
          _ui.isNightMode ||
          _ui.hideAndSeek.isAntiCheatBlind;
      final canResetMood = _ui.mood == RobotMood.happy;
      final canResetBanner =
          _ui.statusBanner == petBanner &&
          !_isReconnectingLive &&
          !_isStartingLive;
      _ui = _ui.copyWith(
        isBeingPetted: false,
        mood: canResetMood
            ? (_ui.liveConnected && !keepSleepy
                  ? RobotMood.listening
                  : (keepSleepy ? RobotMood.sleepy : RobotMood.neutral))
            : null,
        statusBanner: canResetBanner
            ? (isCritical
                  ? _ui.settings.faceStyle.profile.thermalRestBanner
                  : (_ui.liveConnected
                        ? _connectedBanner(_ui.settings)
                        : _defaultBanner(_ui.settings)))
            : null,
      );
    });

    if (_live.isConnected) {
      if (_petTriggeredLive) {
        _armPetLiveIdleTimer();
      }
      _armLiveIdleTimer();
      if (_lastPetCueSentAt == null ||
          now.difference(_lastPetCueSentAt!) >= const Duration(seconds: 4)) {
        _lastPetCueSentAt = now;
        _live.sendText('${profile.petLiveCue}（なでられた場所: ${zone.displayLabel}）');
      }
      return;
    }

    if (!_settingsLoaded) {
      _pendingPetLiveCueAfterInit = profile.petLiveCue;
      return;
    }

    if (_ui.settings.hasGeminiCredentials &&
        !_isStartingLive &&
        !_isReconnectingLive &&
        !_wantsLiveSession) {
      unawaited(_startPetTriggeredLiveSession(profile.petLiveCue));
    }
  }

  /// ダブルタップ（ほっぺやおでこをツンツン）への愛嬌反応。
  Future<void> onDoubleTapAt({
    double normalizedX = 0.5,
    double normalizedY = 0.5,
  }) async {
    if (!_ref.mounted ||
        _ui.playActivity.isActive ||
        _ui.hideAndSeek.isAntiCheatBlind ||
        _ui.isNightMode) {
      return;
    }
    final now = DateTime.now();
    _lastActivityAt = now;
    _lastUserInteractionAt = now;
    final zone = TouchZoneClassifier.classify(
      normalizedX: normalizedX,
      normalizedY: normalizedY,
    );
    _awardBondXp(xpDelta: 1, petDelta: 1);
    if (zone == TouchZone.leftCheek || zone == TouchZone.rightCheek) {
      await performBehavior(
        ExpressiveBehavior.shyRetreat,
        customThought: 'つんつんされた！てれるよ〜',
      );
    } else {
      await performBehavior(
        ExpressiveBehavior.curiousPeek,
        customThought: 'なあに？呼んだ？',
      );
    }
    if (_live.isConnected) {
      _live.sendText('[イベント] ${zone.displayLabel}をやさしくツンツンされました。可愛く反応してね！');
    }
  }

  void _onAccelerometerEvent(AccelerometerEvent event) {
    if (!_ref.mounted) {
      return;
    }
    final posture = _bodySense.updateAccelerometer(
      x: event.x,
      y: event.y,
      z: event.z,
    );
    switch (posture) {
      case BodyPostureEvent.none:
        return;
      case BodyPostureEvent.pickedUp:
        _haltAllSafeForPickup();
        _ui = _ui.copyWith(
          isPickedUp: true,
          mood: RobotMood.surprised,
          statusBanner: 'わっ！持ち上げられたよ！（安全のためタイヤ停止）',
        );
        unawaited(_haptics.play(PetHapticPattern.shiver));
        unawaited(_playEffect(RobotSoundEffect.surprised));
        _showThought('🙌', 'わっ！抱っこされた！');
        if (_live.isConnected) {
          _live.sendText('[身体感覚] 今、人に抱っこされて持ち上げられました！びっくり嬉しそうに短く言ってね。');
        }
      case BodyPostureEvent.putDown:
        final isQuietOrHot =
            _ui.isNightMode ||
            _ui.thermalLevel == DeviceThermalLevel.critical;
        _ui = _ui.copyWith(
          isPickedUp: false,
          mood: isQuietOrHot
              ? _restingMood()
              : (_ui.liveConnected ? RobotMood.listening : RobotMood.happy),
          statusBanner: _restingBanner(),
        );
        if (!isQuietOrHot) {
          unawaited(_playEffect(RobotSoundEffect.happy));
        }
        _showThought('🐾', '着地したよ、安心〜');
      case BodyPostureEvent.shaken:
        _lastActivityAt = DateTime.now();
        unawaited(_haptics.play(PetHapticPattern.synthChirp));
        unawaited(_playEffect(RobotSoundEffect.tickle));
        _showThought('🌀', 'わわっ！ゆらゆらたのしい〜');
        if (_live.isConnected) {
          _live.sendText('[身体感覚] くすぐるように少し揺らされました！楽しそうに短く反応してね。');
        }
    }
  }

  void _haltAllSafeForPickup() {
    _spatialEpoch++;
    if (_ui.hideAndSeek.isActive) {
      _cancelHideAndSeekSync(stopSpatial: false);
    }
    if (_ui.playActivity.isActive) {
      _cancelPlayActivityTimers();
    }
    _cancelQueuedActions();
    _cancelSpatialNavigation();
    _clearFollowState(clearModeToIdle: true);
    if (_ui.spatial.isActive || _isStartingSpatial) {
      unawaited(
        stopSpatialExploration(
          updateStatusBanner: false,
          preserveHideAndSeek: true,
        ),
      );
    }
    if (_ui.hideAndSeek.isActive || _ui.playActivity.isActive) {
      _ui = _ui.copyWith(
        hideAndSeek: const HideAndSeekState(),
        playActivity: const PlayActivityState(),
      );
    }
    unawaited(sendMotor(0, 0, emergencyStop: true));
  }

  void _handleHandGesture(HandGesture gesture) {
    if (!_ref.mounted || gesture == HandGesture.none) {
      return;
    }
    if (_ui.latestHandGesture != gesture) {
      _ui = _ui.copyWith(latestHandGesture: gesture);
    }
    _handGestureClearTimer?.cancel();
    _handGestureClearTimer = Timer(const Duration(seconds: 2), () {
      if (_ref.mounted && _ui.latestHandGesture != HandGesture.none) {
        _ui = _ui.copyWith(latestHandGesture: HandGesture.none);
      }
    });

    // じゃんけん待機中は Vision ジェスチャーをプレイヤーの手として即採用
    if (_ui.playActivity.type == PlayActivityType.rockPaperScissors &&
        _ui.playActivity.waitingForPlayerHand) {
      final rpsHand = RpsHand.fromHandGesture(gesture);
      if (rpsHand != null) {
        unawaited(playRockPaperScissorsMove(rpsHand));
        return;
      }
    }

    if (_ui.hideAndSeek.isActive ||
        _ui.playActivity.isActive ||
        _ui.isPickedUp ||
        _ui.isNightMode ||
        ThermalPolicy.forLevel(_ui.thermalLevel).pauseSpatialExploration) {
      return;
    }

    final now = DateTime.now();
    final sameGestureTooSoon =
        _lastProcessedHandGesture == gesture &&
        _lastHandGestureAt != null &&
        now.difference(_lastHandGestureAt!) <
            const Duration(milliseconds: 2500);
    final anyGestureTooSoon =
        _lastHandGestureAt != null &&
        now.difference(_lastHandGestureAt!) <
            const Duration(milliseconds: 1400);
    if (sameGestureTooSoon || anyGestureTooSoon) {
      return;
    }
    _lastHandGestureAt = now;
    _lastProcessedHandGesture = gesture;
    _lastActivityAt = now;
    _lastUserInteractionAt = now;
    _triggerImmediateVisualFrame();

    switch (gesture) {
      case HandGesture.none:
        return;
      case HandGesture.openPalm:
        final wasActiveMotion =
            _ui.followMode != FollowMode.off ||
            _ui.spatial.isNavigating ||
            _isDrainingQueue;
        if (!wasActiveMotion) {
          // 停止中に偶発的な手のひら検出で会話コンテキストへストップ命令を注入しない
          return;
        }
        _cancelQueuedActions();
        _cancelSpatialNavigation();
        _clearFollowState(clearModeToIdle: true);
        unawaited(sendMotor(0, 0));
        unawaited(_playEffect(RobotSoundEffect.gestureAck));
        _showThought('✋', 'ストップ了解！ピタッ');
        if (_live.isConnected) {
          _live.sendText(
            '[ハンドジェスチャー] 相手が手のひら（✋ストップ）を見せてくれました。'
            '短く「了解！」と返してね。',
          );
        }
      case HandGesture.wave:
        unawaited(
          performBehavior(
            ExpressiveBehavior.greetingWiggle,
            customThought: '👋 わぁ！バイバイ／おいで！',
          ),
        );
        if (_live.isConnected) {
          _live.sendText(
            '[ハンドジェスチャー] 相手が笑顔で手を振ってくれました！'
            '嬉しく手を振り返す気持ちで挨拶してね。',
          );
        }
      case HandGesture.peace:
        unawaited(
          performBehavior(
            ExpressiveBehavior.excitedSpin,
            customThought: '✌️ ピース！イェーイ！',
          ),
        );
        if (_live.isConnected) {
          _live.sendText('[ハンドジェスチャー] 相手がピースサイン（✌️）をしてくれました！一緒に喜んでね。');
        }
      case HandGesture.fist:
        unawaited(
          performBehavior(
            ExpressiveBehavior.nodYes,
            customThought: '✊ グーだね！じゃんけんしよ？',
          ),
        );
    }
  }

  /// 現在地（ARKit 正常トラッキング座標またはデモ空間座標）をお気に入りスポットとして保存する。
  Future<bool> rememberCurrentPlace(String name, {String note = ''}) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty || !_ref.mounted) {
      return false;
    }
    final hasValidPose =
        _ui.spatial.isActive &&
        (_ui.spatial.isDemoSimulated ||
            _ui.spatial.pose.trackingState == SpatialTrackingState.normal);
    if (!hasValidPose) {
      _ui = _ui.copyWith(
        statusBanner: '空間探索モードを開始して位置が安定してからスポットを登録してね',
      );
      _showThought('🧭', 'まず空間マップを開いてから場所を覚えるね！');
      return false;
    }
    final x = _ui.spatial.pose.x;
    final z = _ui.spatial.pose.z;
    _memorySnapshot = _memorySnapshot.savePlace(
      name: trimmed,
      x: x,
      z: z,
      note: note,
    );
    await _persistMemorySnapshot();
    if (!_ref.mounted) {
      return false;
    }
    _ui = _ui.copyWith(
      savedPlaces: _memorySnapshot.places,
      statusBanner: 'スポット「$trimmed」を覚えました！',
    );
    unawaited(_playEffect(RobotSoundEffect.gestureAck));
    _showThought('📍', '「$trimmed」覚えたよ！');
    return true;
  }

  /// 覚えているお気に入りスポットへ A* ナビで移動する。
  Future<bool> goToSavedPlace(String name) async {
    if (!_ref.mounted ||
        _ui.isPickedUp ||
        _ui.telemetry.isCliffBlocked ||
        _ui.telemetry.isEstopActive) {
      return false;
    }
    final place = _memorySnapshot.findPlaceByName(name);
    if (place == null) {
      _showThought('❓', '「$name」まだ知らない場所かも…');
      return false;
    }
    if (!_ui.spatial.isActive) {
      final ok = await startSpatialExploration(
        autoTurn180: false,
        updateStatusBanner: false,
      );
      if (!ok ||
          !_ref.mounted ||
          !_ui.spatial.isActive ||
          _ui.isPickedUp ||
          _ui.telemetry.isCliffBlocked ||
          _ui.telemetry.isEstopActive) {
        return false;
      }
    }
    // 既存起動中も含め、保存済みマップ使用時は座標系一致（再ローカライズ）を必ず待機し、
    // 未整列のままタイムアウトした場合は安全側（fail-closed）で走行を中止する
    if (!_ui.spatial.isDemoSimulated &&
        _ui.spatial.hasSavedWorldMap &&
        !_ui.spatial.relocalizedFromSavedMap) {
      final spatialEpoch = _spatialEpoch;
      final navEpoch = _navEpoch;
      final deadline = DateTime.now().add(
        _ref.read(relocalizeTimeoutProvider),
      );
      while (_ref.mounted &&
          _ui.spatial.isActive &&
          spatialEpoch == _spatialEpoch &&
          navEpoch == _navEpoch &&
          !_ui.isPickedUp &&
          !_ui.telemetry.isCliffBlocked &&
          !_ui.telemetry.isEstopActive &&
          !_ui.spatial.relocalizedFromSavedMap &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      if (!_ref.mounted ||
          !_ui.spatial.isActive ||
          spatialEpoch != _spatialEpoch ||
          navEpoch != _navEpoch ||
          _ui.isPickedUp ||
          _ui.telemetry.isCliffBlocked ||
          _ui.telemetry.isEstopActive) {
        return false;
      }
      if (!_ui.spatial.relocalizedFromSavedMap) {
        _ui = _ui.copyWith(
          statusBanner:
              '保存済みマップの位置合わせが完了しなかったため「${place.name}」への移動を中止しました',
        );
        _showThought('🧭', 'お部屋の位置合わせがまだみたい…もう少し見回すね');
        return false;
      }
    }
    if (!_ref.mounted ||
        !_ui.spatial.isActive ||
        _ui.isPickedUp ||
        _ui.telemetry.isCliffBlocked ||
        _ui.telemetry.isEstopActive) {
      return false;
    }
    _showThought('🧭', '「${place.name}」へ出発！');
    return await navigateToWorldPoint(place.x, place.z, label: place.name);
  }

  Future<void> deleteSavedPlaceById(String id) async {
    _memorySnapshot = _memorySnapshot.removePlaceById(id);
    await _persistMemorySnapshot();
    if (_ref.mounted) {
      _ui = _ui.copyWith(savedPlaces: _memorySnapshot.places);
    }
  }

  void _awardBondXp({
    int xpDelta = 0,
    int petDelta = 0,
    int playDelta = 0,
    int conversationDelta = 0,
    int showAndTellDelta = 0,
    bool forcePersist = false,
  }) {
    if (!_ref.mounted) {
      return;
    }
    // 初期メモリロード完了前のイベントは空スナップショットで既存データを上書きしないよう仮蓄積する
    if (!_memoryLoaded) {
      _pendingPreloadBondXp += xpDelta;
      _pendingPreloadPetCount += petDelta;
      return;
    }
    final now = DateTime.now();
    _memorySnapshot = _memorySnapshot.recordInteraction(
      xpDelta: xpDelta,
      petDelta: petDelta,
      playDelta: playDelta,
      conversationDelta: conversationDelta,
      showAndTellDelta: showAndTellDelta,
      now: now,
    );
    _ui = _ui.copyWith(bond: _memorySnapshot.bond);

    final shouldPersist =
        forcePersist ||
        _lastBondPersistAt == null ||
        now.difference(_lastBondPersistAt!) >= const Duration(seconds: 3);
    if (shouldPersist) {
      _lastBondPersistAt = now;
      unawaited(_persistMemorySnapshot());
    }
  }

  void _triggerCoSpeechBehaviorIfAppropriate(String aiText) {
    if (!_ref.mounted ||
        _ui.isNightMode ||
        _ui.isPickedUp ||
        _ui.followMode != FollowMode.off ||
        _ui.spatial.isActive ||
        _ui.hideAndSeek.isActive ||
        _ui.playActivity.isActive ||
        _isDrainingQueue ||
        _ui.isTurning ||
        ThermalPolicy.forLevel(_ui.thermalLevel).pauseSpatialExploration) {
      return;
    }
    final now = DateTime.now();
    if (_lastCoSpeechAt != null &&
        now.difference(_lastCoSpeechAt!) < const Duration(seconds: 6)) {
      return;
    }
    final inferred = ExpressiveChoreography.inferCoSpeechBehavior(aiText);
    if (inferred == null) {
      return;
    }
    _lastCoSpeechAt = now;
    unawaited(performBehavior(inferred));
  }
}
