part of 'robot_controller.dart';

/// 専用「かくれんぼモード」（AI Bot＝鬼 / 自律フロンティア探索・カウントダウン・発見リアクション）。
extension RobotControllerHideAndSeek on RobotController {
  /// かくれんぼモードを開始し、ズル防止カウントダウンへ入る。
  Future<bool> startHideAndSeek({int countdownSec = 10}) async {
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
    if (_ui.spatial.isActive) {
      await stopSpatialExploration(updateStatusBanner: false);
      if (!_ref.mounted || myEpoch != _hideAndSeekEpoch) {
        return false;
      }
    }
    await sendMotor(0, 0);
    if (!_ref.mounted || myEpoch != _hideAndSeekEpoch) {
      return false;
    }

    final clampedSec = countdownSec.clamp(5, 20);
    final profile = _ui.settings.faceStyle.profile;
    final copy = profile.hideAndSeek;

    _hideAndSeekDetectionFilter.reset();
    _hideAndSeekVisited.clear();
    _hideAndSeekFailed.clear();
    _hideAndSeekVoiceBuffer.clear();
    _hideAndSeekLastHintAt = null;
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
      ),
      statusBanner: copy.countdownStartBanner,
    );

    if (_live.isConnected) {
      _armLiveIdleTimer();
      _live.sendText(copy.countdownStartLiveCue(clampedSec));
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
        _ui.hideAndSeek.phase != HideAndSeekPhase.searching) {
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

  /// ラウンド終了後にスタート地点へ A* 自動帰還し、前向きに戻って待機へ遷移する。
  Future<bool> returnHomeFromHideAndSeek() async {
    if (!_ref.mounted || !_ui.hideAndSeek.isActive) {
      return false;
    }
    final copy = _ui.settings.faceStyle.profile.hideAndSeek;
    _hideAndSeekEpoch++;
    final myEpoch = _hideAndSeekEpoch;
    _hideAndSeekTimer?.cancel();
    _hideAndSeekTimer = null;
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

    final arrived = await _navigateToWorldPointAndAwait(
      0,
      0,
      label: 'ホーム原点 (0, 0)',
    );
    if (!_ref.mounted || myEpoch != _hideAndSeekEpoch) {
      return false;
    }
    if (!kIsWeb && !_ui.spatial.isDemoSimulated) {
      unawaited(_spatial.setPersonDetectionEnabled(enabled: false));
    }
    await stopSpatialExploration(
      updateStatusBanner: false,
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

  /// かくれんぼモードを終了し、必要であればホーム原点へ帰還する。
  Future<void> stopHideAndSeek({bool returnHomeFirst = false}) async {
    if (returnHomeFirst && _ui.spatial.isActive) {
      await returnHomeFromHideAndSeek();
      return;
    }
    _cancelHideAndSeekSync(stopSpatial: false);
    _cancelQueuedActions();
    _cancelSpatialNavigation();
    await sendMotor(0, 0);
    if (_ui.spatial.isActive) {
      await stopSpatialExploration(updateStatusBanner: false);
    }
    if (!_ref.mounted) {
      return;
    }
    _ui = _ui.copyWith(
      mood: _ui.liveConnected ? RobotMood.listening : RobotMood.neutral,
      hideAndSeek: const HideAndSeekState(),
      statusBanner: _ui.liveConnected
          ? _connectedBanner(_ui.settings)
          : _defaultBanner(_ui.settings),
    );
  }

  void _cancelHideAndSeekSync({required bool stopSpatial}) {
    _hideAndSeekEpoch++;
    _hideAndSeekTimer?.cancel();
    _hideAndSeekTimer = null;
    _hideAndSeekDetectionFilter.reset();
    _hideAndSeekVoiceBuffer.clear();
    _hideAndSeekVisited.clear();
    _hideAndSeekFailed.clear();
    if (!kIsWeb && (_hideAndSeekUsesSpatial || _ui.spatial.isActive)) {
      unawaited(_spatial.setPersonDetectionEnabled(enabled: false));
    }
    _hideAndSeekUsesSpatial = false;
    if (stopSpatial && _ui.spatial.isActive) {
      unawaited(stopSpatialExploration(updateStatusBanner: false));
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

  Future<void> _runHideAndSeekPatrolLoop(int epoch) async {
    if (!_ref.mounted ||
        epoch != _hideAndSeekEpoch ||
        _ui.hideAndSeek.phase != HideAndSeekPhase.searching) {
      return;
    }

    final spatialOk = await startSpatialExploration(
      autoTurn180: false,
      updateStatusBanner: false,
    );
    if (!_ref.mounted ||
        epoch != _hideAndSeekEpoch ||
        _ui.hideAndSeek.phase != HideAndSeekPhase.searching) {
      return;
    }
    _hideAndSeekUsesSpatial = spatialOk;
    if (spatialOk && !kIsWeb && !_ui.spatial.isDemoSimulated) {
      await _spatial.setPersonDetectionEnabled(enabled: true);
    }

    // 開始時の壁向き/待機姿勢から 180° 反転して探索方向を向く
    await _performGyroTurn(_sequenceEpoch, 180, updateBanner: false);
    if (!_ref.mounted ||
        epoch != _hideAndSeekEpoch ||
        _ui.hideAndSeek.phase != HideAndSeekPhase.searching) {
      return;
    }

    while (_ref.mounted &&
        epoch == _hideAndSeekEpoch &&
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
          await _peekAroundHideAndSeekCorner(epoch);
        } else {
          _hideAndSeekFailed.add(target);
          _ui = _ui.copyWith(
            hideAndSeek: _ui.hideAndSeek.copyWith(clearActiveFrontier: true),
          );
          await Future<void>.delayed(const Duration(milliseconds: 180));
        }
      } else {
        // ARKit 非対応環境向けフォールバック：ToF 保護付きの見回し探索
        await _peekAroundHideAndSeekCorner(epoch);
        if (!_ref.mounted ||
            epoch != _hideAndSeekEpoch ||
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

  Future<void> _peekAroundHideAndSeekCorner(int epoch) async {
    for (final deg in <double>[55, -110, 55]) {
      if (!_ref.mounted ||
          epoch != _hideAndSeekEpoch ||
          _ui.hideAndSeek.phase != HideAndSeekPhase.searching) {
        return;
      }
      await _performGyroTurn(_sequenceEpoch, deg, updateBanner: false);
      if (!_ref.mounted ||
          epoch != _hideAndSeekEpoch ||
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
  }) {
    if (!_ref.mounted ||
        _ui.hideAndSeek.phase != HideAndSeekPhase.searching) {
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
    unawaited(
      _onHideAndSeekTargetFound(source: source, seenFromRear: seenFromRear),
    );
  }

  Future<void> _onHideAndSeekTargetFound({
    required HideAndSeekFoundSource source,
    required bool seenFromRear,
    String? locationNote,
  }) async {
    if (!_ref.mounted ||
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

    final profile = _ui.settings.faceStyle.profile;
    final copy = profile.hideAndSeek;
    final startedAt = _ui.hideAndSeek.searchStartedAt;
    final elapsed = startedAt != null
        ? DateTime.now().difference(startedAt)
        : _ui.hideAndSeek.elapsedSearchDuration;
    final trimmedNote = locationNote?.trim();
    final nextHideState = _ui.hideAndSeek.copyWith(
      phase: HideAndSeekPhase.found,
      elapsedSearchDuration: elapsed,
      foundSource: source,
      foundLocationNote:
          (trimmedNote?.isNotEmpty ?? false) ? trimmedNote : null,
      clearActiveFrontier: true,
    );

    _ui = _ui.copyWith(
      mood: RobotMood.happy,
      hideAndSeek: nextHideState,
      statusBanner: copy.foundBanner(
        nextHideState.formattedElapsedTime,
        nextHideState.foundLocationNote,
      ),
    );

    unawaited(_haptics.play(PetHapticPattern.forPersona(profile.persona)));
    if (_live.isConnected) {
      _live.sendText(
        copy.foundLiveCue(
          nextHideState.formattedElapsedTime,
          nextHideState.foundLocationNote,
        ),
      );
    }

    unawaited(
      _enqueueActions([
        if (seenFromRear) const _TurnAction(180),
        const _DanceAction(),
      ]),
    );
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
