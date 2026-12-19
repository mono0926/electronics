part of 'robot_controller.dart';

/// 専用「かくれんぼモード」（AI Bot＝鬼 / 自律フロンティア探索・カウントダウン・発見リアクション）。
extension RobotControllerHideAndSeek on RobotController {
  /// かくれんぼモードを開始し、ズル防止カウントダウンへ入る。
  Future<bool> startHideAndSeek({
    int countdownSec = 10,
    String? targetDescription,
    int targetCount = 1,
  }) async {
    if (!_ref.mounted) {
      return false;
    }
    if (ThermalPolicy.forLevel(_ui.thermalLevel).pauseSpatialExploration) {
      _ui = _ui.copyWith(
        statusBanner: _ui.settings.faceStyle.profile.thermalRestBanner,
      );
      return false;
    }

    _cancelHideAndSeekSync(stopSpatial: false);
    final myEpoch = _hideAndSeekEpoch;
    _cancelQueuedActions();
    _cancelSpatialNavigation();
    if (_ui.playActivity.isActive) {
      await stopPlayActivity();
      if (!_ref.mounted || myEpoch != _hideAndSeekEpoch) {
        return false;
      }
    }
    if (_ui.spatial.isActive) {
      await stopSpatialExploration(
        updateStatusBanner: false,
        preserveHideAndSeek: true,
      );
      if (!_ref.mounted || myEpoch != _hideAndSeekEpoch) {
        return false;
      }
    }
    await sendMotor(0, 0);
    if (!_ref.mounted || myEpoch != _hideAndSeekEpoch) {
      return false;
    }

    final now = DateTime.now();
    _lastActivityAt = now;
    _lastUserInteractionAt = now;
    final clampedSec = countdownSec.clamp(5, 20);
    final clampedCount = targetCount.clamp(1, 3);
    final trimmedTarget = targetDescription?.trim();
    final effectiveTarget =
        (trimmedTarget?.isNotEmpty ?? false) ? trimmedTarget : null;
    final profile = _ui.settings.faceStyle.profile;
    final copy = profile.hideAndSeek;

    _hideAndSeekDetectionFilter.reset();
    _hideAndSeekVisited.clear();
    _hideAndSeekFailed.clear();
    _hideAndSeekVoiceBuffer.clear();
    _hideAndSeekLastHintAt = null;
    _hideAndSeekVerifyIgnoreUntil = null;
    _hideAndSeekReadyGraceTicks = 2;
    _hideAndSeekUsesSpatial = false;

    _ui = _ui.copyWith(
      mood: RobotMood.sleepy,
      followMode: FollowMode.off,
      isSearchingTarget: false,
      mode: _ui.liveConnected ? RobotMode.liveAi : RobotMode.idle,
      hideAndSeek: HideAndSeekState(
        phase: HideAndSeekPhase.counting,
        countdownRemainingSec: clampedSec,
        countdownTotalSec: clampedSec,
        targetDescription: effectiveTarget,
        targetCount: clampedCount,
      ),
      statusBanner: effectiveTarget != null
          ? '${copy.countdownStartBanner}（ターゲット: $effectiveTarget）'
          : copy.countdownStartBanner,
    );

    if (_live.isConnected) {
      _armLiveIdleTimer();
      final targetPart = effectiveTarget == null
          ? ''
          : ' 今回探す人は「$effectiveTarget」だよ！';
      final countPart = clampedCount > 1 ? '（全部で $clampedCount 人探すよ）' : '';
      _live.sendText(
        '${copy.countdownStartLiveCue(clampedSec)}$targetPart$countPart',
      );
    }

    _hideAndSeekTimer = Timer.periodic(
      _ref.read(hideAndSeekTickDurationProvider),
      (_) => _onHideAndSeekTick(myEpoch),
    );
    return true;
  }

  /// 「まあだだよ」を受けてカウントダウンを延長する（最大 3 回）。
  void extendHideAndSeekCountdown({int addSec = 5}) {
    if (!_ref.mounted ||
        _ui.hideAndSeek.phase != HideAndSeekPhase.counting) {
      return;
    }
    final cur = _ui.hideAndSeek;
    if (cur.extensionCount >= HideAndSeekState.maxExtensions) {
      unawaited(startHideAndSeekSearchNow());
      return;
    }
    final added = addSec.clamp(3, 15);
    final copy = _ui.settings.faceStyle.profile.hideAndSeek;
    _hideAndSeekReadyGraceTicks = 2;
    _ui = _ui.copyWith(
      mood: RobotMood.sleepy,
      hideAndSeek: cur.copyWith(
        countdownRemainingSec: added,
        extensionCount: cur.extensionCount + 1,
        waitingForReadyReply: false,
      ),
      statusBanner: copy.extendBanner(added),
    );
    if (_live.isConnected) {
      _live.sendText(copy.extendLiveCue(added));
    }
  }

  /// カウントダウンを完了（または「もういいよ」応答）して探索を開始する。
  Future<void> startHideAndSeekSearchNow() async {
    if (!_ref.mounted ||
        _ui.hideAndSeek.phase != HideAndSeekPhase.counting) {
      return;
    }
    final myEpoch = _hideAndSeekEpoch;
    await _enterSearchingPhase(myEpoch);
  }

  /// デモモード用のテスト発見トリガー。
  Future<void> simulateHideAndSeekFound() async {
    if (!_ref.mounted ||
        _ui.hideAndSeek.phase != HideAndSeekPhase.searching) {
      return;
    }
    await _onHideAndSeekTargetFound(
      source: HideAndSeekFoundSource.demoSimulated,
      seenFromRear: _ui.spatial.isActive,
      locationNote: 'デモ空間テーブルのうしろ',
    );
  }

  /// Gemini Live の視覚認識から発見報告を受けたときに確定処理を行う。
  Future<bool> reportHideAndSeekFoundByAi({String? locationNote}) async {
    if (!_ref.mounted ||
        (_ui.hideAndSeek.phase != HideAndSeekPhase.searching &&
            _ui.hideAndSeek.phase != HideAndSeekPhase.verifyingTarget)) {
      return false;
    }
    final seenFromRear =
        _ui.spatial.isActive ||
        _ui.cameraMode == CameraCaptureMode.rearUltraWide;
    await _onHideAndSeekTargetFound(
      source: HideAndSeekFoundSource.geminiVision,
      seenFromRear: seenFromRear,
      locationNote: locationNote,
    );
    return true;
  }

  /// かくれんぼ 2.0：見つけた人物が指定ターゲット本人かを確定する。
  Future<bool> resolveHideAndSeekTargetVerification({
    required bool isTarget,
    String? personDescription,
    String? locationNote,
  }) async {
    if (!_ref.mounted ||
        _ui.hideAndSeek.phase != HideAndSeekPhase.verifyingTarget) {
      return false;
    }
    _hideVerifyTimeoutTimer?.cancel();
    _hideVerifyTimeoutTimer = null;
    final epoch = _hideAndSeekEpoch;

    if (!isTarget) {
      _hideAndSeekVerifyIgnoreUntil = DateTime.now().add(
        const Duration(seconds: 6),
      );
      _hideAndSeekDetectionFilter.reset();
      final who = personDescription?.trim() ?? '';
      final noteText = who.isNotEmpty ? '（$who だ！）' : '';
      _showThought('🙈', 'あ、違う人だった$noteText！次を探そう');
      _ui = _ui.copyWith(
        mood: RobotMood.curious,
        hideAndSeek: _ui.hideAndSeek.copyWith(
          phase: HideAndSeekPhase.searching,
        ),
        statusBanner: '別の人だったので探索を続けます$noteText',
      );
      unawaited(_runHideAndSeekPatrolLoop(epoch, initialTurn: false));
      return true;
    }

    final seenFromRear =
        _ui.spatial.isActive ||
        _ui.cameraMode == CameraCaptureMode.rearUltraWide;
    await _onHideAndSeekTargetFound(
      source: HideAndSeekFoundSource.geminiVision,
      seenFromRear: seenFromRear,
      locationNote: locationNote ?? personDescription,
    );
    return true;
  }

  /// ラウンド終了後にスタート地点へ A* 自動帰還し、前向きに戻って待機へ遷移する。
  Future<bool> returnHomeFromHideAndSeek({bool awaitNavigation = true}) async {
    if (!_ref.mounted || !_ui.hideAndSeek.isActive) {
      return false;
    }
    final copy = _ui.settings.faceStyle.profile.hideAndSeek;
    _hideAndSeekEpoch++;
    _hidePatrolEpoch++;
    final myEpoch = _hideAndSeekEpoch;
    _hideAndSeekTimer?.cancel();
    _hideAndSeekTimer = null;
    _hideNextSearchTimer?.cancel();
    _hideNextSearchTimer = null;
    _cancelQueuedActions();
    _cancelSpatialNavigation();

    if (!_ui.spatial.isActive) {
      _ui = _ui.copyWith(
        mood: _ui.liveConnected ? RobotMood.listening : RobotMood.neutral,
        hideAndSeek: const HideAndSeekState(),
        statusBanner: copy.returnHomeDoneBanner,
      );
      return false;
    }

    _ui = _ui.copyWith(
      mood: RobotMood.curious,
      hideAndSeek: _ui.hideAndSeek.copyWith(
        phase: HideAndSeekPhase.returningHome,
        clearActiveFrontier: true,
      ),
      statusBanner: copy.returnHomeBanner,
    );

    final completer = Completer<bool>();
    final started = await navigateToWorldPoint(
      0,
      0,
      label: 'ホーム原点 (0, 0)',
      manageUiFeedback: false,
      completion: completer,
    );
    if (!started) {
      if (!_ref.mounted || myEpoch != _hideAndSeekEpoch) {
        return false;
      }
      if (!kIsWeb && !_ui.spatial.isDemoSimulated) {
        unawaited(_spatial.setPersonDetectionEnabled(enabled: false));
      }
      await stopSpatialExploration(
        updateStatusBanner: false,
        preserveHideAndSeek: true,
      );
      if (!_ref.mounted || myEpoch != _hideAndSeekEpoch) {
        return false;
      }
      _ui = _ui.copyWith(
        mood: _ui.liveConnected ? RobotMood.listening : RobotMood.neutral,
        hideAndSeek: const HideAndSeekState(),
        statusBanner: 'ホームへの帰還を中断しました',
      );
      return false;
    }

    Future<bool> finishReturnHome() async {
      final arrived = await completer.future;
      if (!_ref.mounted || myEpoch != _hideAndSeekEpoch) {
        return false;
      }
      if (!kIsWeb && !_ui.spatial.isDemoSimulated) {
        unawaited(_spatial.setPersonDetectionEnabled(enabled: false));
      }
      await stopSpatialExploration(
        updateStatusBanner: false,
        preserveHideAndSeek: true,
      );
      if (!_ref.mounted || myEpoch != _hideAndSeekEpoch) {
        return false;
      }
      _ui = _ui.copyWith(
        mood: _ui.liveConnected ? RobotMood.listening : RobotMood.neutral,
        hideAndSeek: const HideAndSeekState(),
        statusBanner: arrived ? copy.returnHomeDoneBanner : 'ホームへの帰還を中断しました',
      );
      if (arrived && _ref.mounted) {
        unawaited(_performGyroTurn(_sequenceEpoch, 180, updateBanner: false));
      }
      return arrived;
    }

    if (!awaitNavigation) {
      unawaited(finishReturnHome());
      return true;
    }
    return await finishReturnHome();
  }

  /// かくれんぼモードを終了し、必要であればホーム原点へ帰還する。
  Future<void> stopHideAndSeek({
    bool returnHomeFirst = false,
    bool awaitReturnHome = true,
  }) async {
    if (returnHomeFirst && _ui.spatial.isActive) {
      await returnHomeFromHideAndSeek(awaitNavigation: awaitReturnHome);
      return;
    }
    _cancelHideAndSeekSync(stopSpatial: false);
    final stopEpoch = _hideAndSeekEpoch;
    _cancelQueuedActions();
    _cancelSpatialNavigation();
    await sendMotor(0, 0);
    if (!_ref.mounted || stopEpoch != _hideAndSeekEpoch) {
      return;
    }
    if (_ui.spatial.isActive) {
      await stopSpatialExploration(
        updateStatusBanner: false,
        preserveHideAndSeek: true,
      );
    }
    if (!_ref.mounted || stopEpoch != _hideAndSeekEpoch) {
      return;
    }
    _ui = _ui.copyWith(
      mood: _restingMood(),
      hideAndSeek: const HideAndSeekState(),
      statusBanner: _restingBanner(),
    );
  }

  void _cancelHideAndSeekSync({required bool stopSpatial}) {
    _hideAndSeekEpoch++;
    _hidePatrolEpoch++;
    _hideAndSeekTimer?.cancel();
    _hideAndSeekTimer = null;
    _hideVerifyTimeoutTimer?.cancel();
    _hideVerifyTimeoutTimer = null;
    _hideNextSearchTimer?.cancel();
    _hideNextSearchTimer = null;
    _hideAndSeekVerifyIgnoreUntil = null;
    _hideAndSeekDetectionFilter.reset();
    _hideAndSeekVoiceBuffer.clear();
    _hideAndSeekVisited.clear();
    _hideAndSeekFailed.clear();
    if (!kIsWeb && (_hideAndSeekUsesSpatial || _ui.spatial.isActive)) {
      unawaited(_spatial.setPersonDetectionEnabled(enabled: false));
    }
    _hideAndSeekUsesSpatial = false;
    if (stopSpatial && _ui.spatial.isActive) {
      unawaited(
        stopSpatialExploration(
          updateStatusBanner: false,
          preserveHideAndSeek: true,
        ),
      );
    }
  }

  void _onHideAndSeekTick(int epoch) {
    if (!_ref.mounted || epoch != _hideAndSeekEpoch) {
      return;
    }
    final cur = _ui.hideAndSeek;
    final copy = _ui.settings.faceStyle.profile.hideAndSeek;

    if (cur.phase == HideAndSeekPhase.counting) {
      if (cur.countdownRemainingSec > 1) {
        _ui = _ui.copyWith(
          hideAndSeek: cur.copyWith(
            countdownRemainingSec: cur.countdownRemainingSec - 1,
          ),
        );
        return;
      }
      if (!cur.waitingForReadyReply) {
        _hideAndSeekReadyGraceTicks = 2;
        _ui = _ui.copyWith(
          hideAndSeek: cur.copyWith(
            countdownRemainingSec: 0,
            waitingForReadyReply: true,
          ),
          statusBanner: copy.readyCheckBanner,
        );
        if (_live.isConnected) {
          _live.sendText(copy.readyCheckLiveCue);
        }
        return;
      }
      if (_hideAndSeekReadyGraceTicks > 1) {
        _hideAndSeekReadyGraceTicks--;
        return;
      }
      unawaited(_enterSearchingPhase(epoch));
      return;
    }

    if (cur.phase == HideAndSeekPhase.searching) {
      final now = DateTime.now();
      final startedAt = cur.searchStartedAt ?? now;
      final elapsed = now.difference(startedAt);
      _ui = _ui.copyWith(
        hideAndSeek: cur.copyWith(elapsedSearchDuration: elapsed),
      );

      final maxDuration = _ref.read(hideAndSeekMaxSearchDurationProvider);
      if (elapsed >= maxDuration) {
        unawaited(_onHideAndSeekTimedOut(epoch));
        return;
      }

      final hintAnchor = _hideAndSeekLastHintAt ?? startedAt;
      if (now.difference(hintAnchor) >=
          _ref.read(hideAndSeekHintIntervalProvider)) {
        _hideAndSeekLastHintAt = now;
        _ui = _ui.copyWith(
          hideAndSeek: _ui.hideAndSeek.copyWith(
            hintPromptCount: _ui.hideAndSeek.hintPromptCount + 1,
          ),
          statusBanner: copy.hintBanner,
        );
        if (_live.isConnected) {
          _live.sendText(copy.hintLiveCue);
        }
      }
    }
  }

  Future<void> _enterSearchingPhase(int epoch) async {
    if (!_ref.mounted ||
        epoch != _hideAndSeekEpoch ||
        _ui.hideAndSeek.phase != HideAndSeekPhase.counting) {
      return;
    }
    final copy = _ui.settings.faceStyle.profile.hideAndSeek;
    final now = DateTime.now();
    _hideAndSeekLastHintAt = now;
    _hideAndSeekDetectionFilter.reset();

    _ui = _ui.copyWith(
      mood: RobotMood.curious,
      hideAndSeek: _ui.hideAndSeek.copyWith(
        phase: HideAndSeekPhase.searching,
        countdownRemainingSec: 0,
        waitingForReadyReply: false,
        searchStartedAt: now,
        elapsedSearchDuration: Duration.zero,
        visitedFrontierCount: 0,
        clearActiveFrontier: true,
        foundSource: HideAndSeekFoundSource.none,
        clearFoundLocationNote: true,
      ),
      statusBanner: copy.searchStartBanner,
    );

    if (_live.isConnected) {
      _armLiveIdleTimer();
      _live.sendText(copy.searchStartLiveCue);
    }

    unawaited(_runHideAndSeekPatrolLoop(epoch));
  }

  Future<void> _runHideAndSeekPatrolLoop(
    int epoch, {
    bool initialTurn = true,
  }) async {
    if (!_ref.mounted ||
        epoch != _hideAndSeekEpoch ||
        _ui.hideAndSeek.phase != HideAndSeekPhase.searching) {
      return;
    }
    final patrolEpoch = ++_hidePatrolEpoch;
    _cancelQueuedActions();

    final spatialOk = await startSpatialExploration(
      autoTurn180: false,
      updateStatusBanner: false,
      preserveHideAndSeek: true,
    );
    if (!_ref.mounted ||
        epoch != _hideAndSeekEpoch ||
        patrolEpoch != _hidePatrolEpoch ||
        _ui.hideAndSeek.phase != HideAndSeekPhase.searching) {
      return;
    }
    _hideAndSeekUsesSpatial = spatialOk;
    if (spatialOk && !kIsWeb && !_ui.spatial.isDemoSimulated) {
      await _spatial.setPersonDetectionEnabled(enabled: true);
    }

    if (initialTurn) {
      // 開始時の壁向き/待機姿勢から 180° 反転して探索方向を向く
      await _performGyroTurn(_sequenceEpoch, 180, updateBanner: false);
      if (!_ref.mounted ||
          epoch != _hideAndSeekEpoch ||
          patrolEpoch != _hidePatrolEpoch ||
          _ui.hideAndSeek.phase != HideAndSeekPhase.searching) {
        return;
      }
    }

    while (_ref.mounted &&
        epoch == _hideAndSeekEpoch &&
        patrolEpoch == _hidePatrolEpoch &&
        _ui.hideAndSeek.phase == HideAndSeekPhase.searching) {
      if (_hideAndSeekUsesSpatial && _ui.spatial.isActive) {
        final grid = _ui.spatial.grid ?? OccupancyGrid.empty();
        final target = FrontierExplorer.selectNextTarget(
          grid: grid,
          pose: _ui.spatial.pose,
          visitedTargets: _hideAndSeekVisited,
          failedTargets: _hideAndSeekFailed,
        );
        if (target == null) {
          if (_hideAndSeekVisited.isNotEmpty || _hideAndSeekFailed.isNotEmpty) {
            _hideAndSeekVisited.clear();
            _hideAndSeekFailed.clear();
            await Future<void>.delayed(const Duration(milliseconds: 180));
            continue;
          }
          await _performGyroTurn(_sequenceEpoch, 45, updateBanner: false);
          await Future<void>.delayed(const Duration(milliseconds: 220));
          continue;
        }

        _ui = _ui.copyWith(
          hideAndSeek: _ui.hideAndSeek.copyWith(activeFrontierTarget: target),
        );
        final arrived = await _navigateToWorldPointAndAwait(
          target.x,
          target.z,
          label: '未探索エリア',
        );
        if (!_ref.mounted ||
            epoch != _hideAndSeekEpoch ||
            patrolEpoch != _hidePatrolEpoch ||
            _ui.hideAndSeek.phase != HideAndSeekPhase.searching) {
          break;
        }
        if (arrived) {
          _hideAndSeekVisited.add(target);
          _ui = _ui.copyWith(
            hideAndSeek: _ui.hideAndSeek.copyWith(
              visitedFrontierCount: _hideAndSeekVisited.length,
              clearActiveFrontier: true,
            ),
          );
          await _peekAroundHideAndSeekCorner(epoch, patrolEpoch);
        } else {
          _hideAndSeekFailed.add(target);
          _ui = _ui.copyWith(
            hideAndSeek: _ui.hideAndSeek.copyWith(clearActiveFrontier: true),
          );
          await Future<void>.delayed(const Duration(milliseconds: 180));
        }
      } else {
        // ARKit 非対応環境向けフォールバック：ToF 保護付きの見回し探索
        await _peekAroundHideAndSeekCorner(epoch, patrolEpoch);
        if (!_ref.mounted ||
            epoch != _hideAndSeekEpoch ||
            patrolEpoch != _hidePatrolEpoch ||
            _ui.hideAndSeek.phase != HideAndSeekPhase.searching) {
          break;
        }
        await _performTimedDrive(
          _sequenceEpoch,
          const _DriveAction(
            leftPct: -45,
            rightPct: -45,
            durationMs: 700,
            stopAtObstacleMm: 280,
            checkRear: true,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 180));
      }
    }
  }

  Future<void> _peekAroundHideAndSeekCorner(int epoch, int patrolEpoch) async {
    for (final deg in <double>[55, -110, 55]) {
      if (!_ref.mounted ||
          epoch != _hideAndSeekEpoch ||
          patrolEpoch != _hidePatrolEpoch ||
          _ui.hideAndSeek.phase != HideAndSeekPhase.searching) {
        return;
      }
      await _performGyroTurn(_sequenceEpoch, deg, updateBanner: false);
      if (!_ref.mounted ||
          epoch != _hideAndSeekEpoch ||
          patrolEpoch != _hidePatrolEpoch ||
          _ui.hideAndSeek.phase != HideAndSeekPhase.searching) {
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 160));
    }
  }

  void _handleHideAndSeekVision({
    required bool faceDetected,
    required bool personDetected,
    required double faceWidth,
    required double personHeight,
    required bool seenFromRear,
    String? recognizedPersonName,
  }) {
    if (!_ref.mounted ||
        _ui.hideAndSeek.phase != HideAndSeekPhase.searching) {
      return;
    }
    final ignoreUntil = _hideAndSeekVerifyIgnoreUntil;
    if (ignoreUntil != null && DateTime.now().isBefore(ignoreUntil)) {
      return;
    }
    final source = _hideAndSeekDetectionFilter.evaluate(
      isAntiCheatBlind: _ui.hideAndSeek.isAntiCheatBlind,
      faceDetected: faceDetected,
      personDetected: personDetected,
      faceWidth: faceWidth,
      personHeight: personHeight,
    );
    if (source == HideAndSeekFoundSource.none) {
      return;
    }
    if (_ui.hideAndSeek.requiresTargetVerification) {
      final recognized =
          (recognizedPersonName ?? _ui.face.recognizedPersonName)?.trim() ?? '';
      final targetDesc = _ui.hideAndSeek.targetDescription?.trim() ?? '';
      if (recognized.isNotEmpty && targetDesc.isNotEmpty) {
        final recLower = recognized.toLowerCase();
        final tgtLower = targetDesc.toLowerCase();
        if (tgtLower.contains(recLower) || recLower.contains(tgtLower)) {
          unawaited(
            _onHideAndSeekTargetFound(
              source: source,
              seenFromRear: seenFromRear,
              locationNote: '$recognized（オンデバイス顔認識）',
            ),
          );
          return;
        }
        // 指定ターゲットが別の登録済み家族名である場合、オフラインでも誤確定せず探索を継続する
        final targetIsAnotherEnrolledMember = _ui.enrolledFaceNames.any((n) {
          final nl = n.trim().toLowerCase();
          return nl.isNotEmpty &&
              nl != recLower &&
              (tgtLower.contains(nl) || nl.contains(tgtLower));
        });
        if (targetIsAnotherEnrolledMember) {
          _hideAndSeekVerifyIgnoreUntil = DateTime.now().add(
            const Duration(seconds: 5),
          );
          _hideAndSeekDetectionFilter.reset();
          _showThought('🙈', '$recognizedだった！$targetDescを探そう');
          return;
        }
      }
      if (_live.isConnected) {
        unawaited(
          _beginHideAndSeekTargetVerification(seenFromRear: seenFromRear),
        );
        return;
      }
    }
    unawaited(
      _onHideAndSeekTargetFound(source: source, seenFromRear: seenFromRear),
    );
  }

  Future<void> _beginHideAndSeekTargetVerification({
    required bool seenFromRear,
  }) async {
    if (!_ref.mounted ||
        _ui.hideAndSeek.phase != HideAndSeekPhase.searching) {
      return;
    }
    final epoch = _hideAndSeekEpoch;
    final targetDesc = _ui.hideAndSeek.targetDescription ?? '';
    // await 前にフェーズを同期遷移させて 15Hz フレームからの再入を防止する
    _hidePatrolEpoch++;
    _ui = _ui.copyWith(
      mood: RobotMood.curious,
      hideAndSeek: _ui.hideAndSeek.copyWith(
        phase: HideAndSeekPhase.verifyingTarget,
      ),
      statusBanner: '人物を確認中…（ターゲット: $targetDesc）',
    );
    _cancelQueuedActions();
    _cancelSpatialNavigation();
    await sendMotor(0, 0);
    if (!_ref.mounted ||
        epoch != _hideAndSeekEpoch ||
        _ui.hideAndSeek.phase != HideAndSeekPhase.verifyingTarget) {
      return;
    }
    unawaited(_playEffect(RobotSoundEffect.curious));
    _showThought('🔎', '「$targetDesc」かな…確認中');

    // 本人確認の静止画は VisualChangeGate の 1 秒間引きをバイパスして確実に最新フレームを送る
    await _sendVisualFrameNow(forceImmediate: true, bypassGate: true);
    if (!_ref.mounted ||
        epoch != _hideAndSeekEpoch ||
        _ui.hideAndSeek.phase != HideAndSeekPhase.verifyingTarget) {
      return;
    }
    if (_live.isConnected) {
      _live.sendText(
        '[かくれんぼ本人確認] 目の前に人が見つかりました。今映っている人が探している'
        '「$targetDesc」本人か見極めて、必ず verify_hide_and_seek_target ツールを'
        '（is_target: true または false で）呼んでください。',
      );
    }
    _hideVerifyTimeoutTimer?.cancel();
    _hideVerifyTimeoutTimer = Timer(const Duration(seconds: 6), () {
      if (_ref.mounted &&
          epoch == _hideAndSeekEpoch &&
          _ui.hideAndSeek.phase == HideAndSeekPhase.verifyingTarget) {
        unawaited(
          _onHideAndSeekTargetFound(
            source: HideAndSeekFoundSource.visionPerson,
            seenFromRear: seenFromRear,
            locationNote: targetDesc,
          ),
        );
      }
    });
  }

  Future<void> _onHideAndSeekTargetFound({
    required HideAndSeekFoundSource source,
    required bool seenFromRear,
    String? locationNote,
  }) async {
    if (!_ref.mounted ||
        (_ui.hideAndSeek.phase != HideAndSeekPhase.searching &&
            _ui.hideAndSeek.phase != HideAndSeekPhase.verifyingTarget)) {
      return;
    }
    final cur = _ui.hideAndSeek;
    final nextFoundCount = cur.foundCount + 1;
    final needsMoreTargets = nextFoundCount < cur.targetCount;

    _hideVerifyTimeoutTimer?.cancel();
    _hideVerifyTimeoutTimer = null;
    _hideNextSearchTimer?.cancel();
    _hideNextSearchTimer = null;
    _hidePatrolEpoch++;
    if (!needsMoreTargets) {
      _hideAndSeekEpoch++;
      _hideAndSeekTimer?.cancel();
      _hideAndSeekTimer = null;
      if (!kIsWeb && !_ui.spatial.isDemoSimulated) {
        unawaited(_spatial.setPersonDetectionEnabled(enabled: false));
      }
    }
    final myEpoch = _hideAndSeekEpoch;

    final profile = _ui.settings.faceStyle.profile;
    final copy = profile.hideAndSeek;
    final startedAt = cur.searchStartedAt;
    final elapsed = startedAt != null
        ? DateTime.now().difference(startedAt)
        : cur.elapsedSearchDuration;
    final trimmedNote = locationNote?.trim();
    final nextHideState = cur.copyWith(
      phase: needsMoreTargets
          ? HideAndSeekPhase.celebratingNext
          : HideAndSeekPhase.found,
      elapsedSearchDuration: elapsed,
      foundSource: source,
      foundCount: nextFoundCount,
      foundLocationNote:
          (trimmedNote?.isNotEmpty ?? false) ? trimmedNote : null,
      clearActiveFrontier: true,
    );

    // await 前にフェーズを同期確定し、連続フレームからの二重カウントを防止する
    _ui = _ui.copyWith(
      mood: RobotMood.happy,
      hideAndSeek: nextHideState,
      statusBanner: needsMoreTargets
          ? '$nextFoundCount人目みーつけた！あと${cur.targetCount - nextFoundCount}人探すよ！'
          : copy.foundBanner(
              nextHideState.formattedElapsedTime,
              nextHideState.foundLocationNote,
            ),
    );
    _cancelQueuedActions();
    _cancelSpatialNavigation();
    await sendMotor(0, 0);
    if (!_ref.mounted || myEpoch != _hideAndSeekEpoch) {
      return;
    }

    unawaited(_haptics.play(PetHapticPattern.forPersona(profile.persona)));
    unawaited(_playEffect(RobotSoundEffect.victory));
    _awardBondXp(xpDelta: 6, playDelta: 1, forcePersist: true);
    _showThought(
      '🎉',
      needsMoreTargets
          ? '$nextFoundCount人目発見！次も探すよ'
          : 'みーつけた！（${nextHideState.formattedElapsedTime}）',
    );
    if (_live.isConnected) {
      if (needsMoreTargets) {
        _live.sendText(
          '[かくれんぼ] $nextFoundCount人目を見つけたよ！大きく褒めてから'
          '「あと${cur.targetCount - nextFoundCount}人探すね！」と言って探索を続けよう！',
        );
      } else {
        _live.sendText(
          copy.foundLiveCue(
            nextHideState.formattedElapsedTime,
            nextHideState.foundLocationNote,
          ),
        );
      }
    }

    final celebrationFuture = _enqueueActions([
      if (seenFromRear) const _TurnAction(180),
      const _DanceAction(),
    ]);
    unawaited(celebrationFuture);

    if (needsMoreTargets) {
      // お祝い演出（180°旋回＋ダンス）の完了を待ってから次ターゲット探索へ戻る
      unawaited(
        celebrationFuture.whenComplete(() {
          if (!_ref.mounted ||
              myEpoch != _hideAndSeekEpoch ||
              _ui.hideAndSeek.phase != HideAndSeekPhase.celebratingNext) {
            return;
          }
          _hideNextSearchTimer?.cancel();
          _hideNextSearchTimer = Timer(const Duration(milliseconds: 800), () {
            _hideNextSearchTimer = null;
            if (!_ref.mounted ||
                myEpoch != _hideAndSeekEpoch ||
                _ui.hideAndSeek.phase != HideAndSeekPhase.celebratingNext) {
              return;
            }
            _hideAndSeekVerifyIgnoreUntil = DateTime.now().add(
              const Duration(seconds: 5),
            );
            _hideAndSeekDetectionFilter.reset();
            _ui = _ui.copyWith(
              mood: RobotMood.curious,
              hideAndSeek: _ui.hideAndSeek.copyWith(
                phase: HideAndSeekPhase.searching,
              ),
            );
            unawaited(_runHideAndSeekPatrolLoop(myEpoch, initialTurn: false));
          });
        }),
      );
    }
  }

  Future<void> _onHideAndSeekTimedOut(int epoch) async {
    if (!_ref.mounted ||
        epoch != _hideAndSeekEpoch ||
        _ui.hideAndSeek.phase != HideAndSeekPhase.searching) {
      return;
    }
    _hideAndSeekEpoch++;
    _hideAndSeekTimer?.cancel();
    _hideAndSeekTimer = null;
    _cancelQueuedActions();
    _cancelSpatialNavigation();
    await sendMotor(0, 0);
    if (!kIsWeb && !_ui.spatial.isDemoSimulated) {
      unawaited(_spatial.setPersonDetectionEnabled(enabled: false));
    }
    if (!_ref.mounted) {
      return;
    }
    final copy = _ui.settings.faceStyle.profile.hideAndSeek;
    _ui = _ui.copyWith(
      mood: RobotMood.curious,
      hideAndSeek: _ui.hideAndSeek.copyWith(
        phase: HideAndSeekPhase.found,
        foundSource: HideAndSeekFoundSource.none,
        clearActiveFrontier: true,
      ),
      statusBanner: copy.giveUpBanner,
    );
    if (_live.isConnected) {
      _live.sendText(copy.giveUpLiveCue);
    }
  }

  void _onHideAndSeekVoiceTranscript(String transcript) {
    if (!_ref.mounted || !_ui.hideAndSeek.isActive) {
      return;
    }
    final intent = HideAndSeekVoiceMatcher.match(transcript);
    if (intent == null) {
      return;
    }
    _hideAndSeekVoiceBuffer.clear();
    switch (intent) {
      case HideAndSeekVoiceIntent.stop:
        unawaited(stopHideAndSeek());
      case HideAndSeekVoiceIntent.notReady:
        if (_ui.hideAndSeek.phase == HideAndSeekPhase.counting) {
          extendHideAndSeekCountdown();
        }
      case HideAndSeekVoiceIntent.ready:
        if (_ui.hideAndSeek.phase == HideAndSeekPhase.counting) {
          unawaited(startHideAndSeekSearchNow());
        }
    }
  }
}
