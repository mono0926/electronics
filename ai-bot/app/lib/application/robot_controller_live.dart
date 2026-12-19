part of 'robot_controller.dart';

/// Gemini Live セッション・音声/映像ストリーム・ウェイクワード・長期記憶・ツール実行。
extension RobotControllerLive on RobotController {
  /// 画面をなでなでしたときの喜び反応（部位別触覚＋サウンド＋未接続時オートLive）。
  void onPetted() => unawaited(onPettedAt());

  void _armPetLiveIdleTimer() {
    _petLiveIdleTimer?.cancel();
    _petLiveIdleTimer = Timer(_ref.read(petLiveIdleTimeoutProvider), () {
      if (_ref.mounted && _petTriggeredLive && _live.isConnected) {
        unawaited(stopLiveSession());
      }
    });
  }

  void _armLiveIdleTimer() {
    _liveIdleTimer?.cancel();
    _liveIdleTimer = Timer(_ref.read(liveIdleTimeoutProvider), () {
      unawaited(_disconnectLiveForIdle());
    });
  }

  void _cancelLiveIdleTimer() {
    _liveIdleTimer?.cancel();
    _liveIdleTimer = null;
  }

  Future<void> _disconnectLiveForIdle() async {
    if (!_ref.mounted || !_live.isConnected || !_wantsLiveSession) {
      return;
    }
    if (_ui.spatial.isActive ||
        _ui.hideAndSeek.isActive ||
        _ui.playActivity.isActive ||
        _isDrainingQueue ||
        _isNavigating) {
      _armLiveIdleTimer();
      return;
    }
    await stopLiveSession();
    await Future<void>.delayed(Duration.zero);
    if (_ref.mounted &&
        !_ui.liveConnected &&
        !_wantsLiveSession &&
        !_isStartingLive) {
      _ui = _ui.copyWith(
        statusBanner: 'しばらく会話がなかったため省エネ待機に戻りました',
      );
    }
  }

  Future<void> _startPetTriggeredLiveSession(String cue) async {
    if (_isStartingLive ||
        _isReconnectingLive ||
        _wantsLiveSession ||
        _live.isConnected) {
      return;
    }
    _petTriggeredLive = true;
    _lastPetCueSentAt = DateTime.now();
    final ok = await startLiveSession();
    if (!_ref.mounted || !ok || !_live.isConnected || !_petTriggeredLive) {
      _petTriggeredLive = false;
      return;
    }
    _live.sendText(cue);
    _armPetLiveIdleTimer();
  }

  Future<void> _stopWakeWordListening({bool deactivateSession = true}) async {
    _wakeWordEpoch++;
    final wasActive =
        _ui.wakeWordListening ||
        _activeWakePersona != null ||
        _wakeWord.isListening ||
        _isStartingWakeWord;
    _activeWakePersona = null;
    if (_ui.wakeWordListening) {
      _ui = _ui.copyWith(wakeWordListening: false);
    }
    if (wasActive) {
      await _wakeWord.stopListening(deactivateSession: deactivateSession);
    }
  }

  Future<void> _syncWakeWordListening() async {
    if (!_ref.mounted) {
      return;
    }
    final shouldListen =
        !kIsWeb &&
        _ui.settings.wakeWordEnabled &&
        _ui.settings.hasGeminiCredentials &&
        !_ui.liveConnected &&
        !_isStartingLive &&
        !_isReconnectingLive &&
        !_wantsLiveSession &&
        !_live.isConnected &&
        _ui.thermalLevel != DeviceThermalLevel.critical;
    if (!shouldListen) {
      final liveTakingOver =
          _ui.liveConnected ||
          _isStartingLive ||
          _isReconnectingLive ||
          _wantsLiveSession ||
          _live.isConnected;
      await _stopWakeWordListening(deactivateSession: !liveTakingOver);
      return;
    }

    final persona = _ui.settings.faceStyle.persona;
    if (_ui.wakeWordListening &&
        _activeWakePersona == persona &&
        _wakeWord.isListening) {
      return;
    }

    final epoch = ++_wakeWordEpoch;
    _isStartingWakeWord = true;
    final bool started;
    try {
      started = await _wakeWord.startListening(
        keywords: _ui.settings.faceStyle.profile.wakeWords,
      );
    } finally {
      _isStartingWakeWord = false;
    }
    if (!_ref.mounted || epoch != _wakeWordEpoch) {
      if (started) {
        final liveTakingOver =
            _ui.liveConnected ||
            _isStartingLive ||
            _isReconnectingLive ||
            _wantsLiveSession ||
            _live.isConnected;
        await _wakeWord.stopListening(deactivateSession: !liveTakingOver);
      }
      return;
    }
    _activeWakePersona = started ? persona : null;
    if (_ui.wakeWordListening != started) {
      _ui = _ui.copyWith(wakeWordListening: started);
    }
  }

  Future<void> _onWakeWordHit(WakeWordHit hit) async {
    if (!_ref.mounted ||
        !_ui.settings.wakeWordEnabled ||
        !_ui.settings.hasGeminiCredentials ||
        _ui.liveConnected ||
        _isStartingLive ||
        _isReconnectingLive ||
        _wantsLiveSession ||
        _live.isConnected ||
        _ui.thermalLevel == DeviceThermalLevel.critical) {
      return;
    }
    final now = DateTime.now();
    if (_lastWakeTriggerAt != null &&
        now.difference(_lastWakeTriggerAt!) < const Duration(seconds: 2)) {
      return;
    }
    _lastWakeTriggerAt = now;
    _lastActivityAt = now;
    _lastUserInteractionAt = now;

    final profile = _ui.settings.faceStyle.profile;
    await _stopWakeWordListening(deactivateSession: false);
    if (!_ref.mounted) {
      return;
    }

    unawaited(_haptics.play(PetHapticPattern.smileChime));
    _ui = _ui.copyWith(
      mood: RobotMood.curious,
      statusBanner: '「${hit.keyword}」を検知！会話の準備をしています...',
    );

    final ok = await startLiveSession();
    if (!_ref.mounted) {
      return;
    }
    if (!ok || !_live.isConnected) {
      unawaited(_syncWakeWordListening());
      return;
    }

    final trailing = hit.trailingText.trim();
    if (trailing.isNotEmpty) {
      _live.sendText(hit.transcript.trim());
    } else {
      _live.sendText(profile.wakeLiveCue);
    }
  }

  Future<void> toggleLiveSession() async {
    if (_ui.liveConnected || _wantsLiveSession || _isStartingLive) {
      await stopLiveSession();
    } else {
      await startLiveSession();
    }
  }

  Future<bool> startLiveSession({String? resumptionHandle}) async {
    if (_isStartingLive || _isReconnectingLive) {
      return false;
    }
    _wantsLiveSession = true;
    _autoResumedThisSession = false;
    _liveConnectionHadError = false;
    _clearPendingTurnComplete();
    final ok = await _startLiveSessionOnce(resumptionHandle: resumptionHandle);
    if (!ok) {
      if (!_isReconnectingLive && _ref.mounted) {
        await _resetLiveDisconnectedState();
      }
      return false;
    }
    if (_ref.mounted &&
        _wantsLiveSession &&
        _ui.settings.faceStyle.persona != _connectedLivePersona) {
      _live.clearResumptionHandle();
      await _ensureDesiredLivePersona();
    }
    return _ref.mounted && _wantsLiveSession && _live.isConnected;
  }

  Future<bool> _startLiveSessionOnce({String? resumptionHandle}) async {
    if (!_ui.settings.hasGeminiCredentials) {
      _wantsLiveSession = false;
      _liveConnectionHadError = true;
      _ui = _ui.copyWith(
        mood: RobotMood.curious,
        statusBanner: '設定画面から Gemini API キーを設定すると音声会話できます！',
      );
      return false;
    }

    final myEpoch = ++_liveSessionEpoch;
    _isStartingLive = true;
    try {
      await _stopWakeWordListening(deactivateSession: false);
      if (!_ref.mounted || myEpoch != _liveSessionEpoch || !_wantsLiveSession) {
        return false;
      }
      final micPerm = await Permission.microphone.request();
      if (!_ref.mounted || myEpoch != _liveSessionEpoch || !_wantsLiveSession) {
        return false;
      }
      if (!micPerm.isGranted) {
        _wantsLiveSession = false;
        _liveConnectionHadError = true;
        _ui = _ui.copyWith(statusBanner: 'マイク権限を許可してください');
        return false;
      }

      final targetStyle = _ui.settings.faceStyle;
      _ui = _ui.copyWith(
        statusBanner: resumptionHandle != null
            ? 'Gemini Live セッション引き継ぎ再接続中...'
            : 'Gemini Live API に接続中...',
        userTranscript: '',
        aiTranscript: '',
      );

      _live.configureSessionOptions(
        proactiveVideoEnabled: _ui.settings.proactiveVideoEnabled,
        liveContextBlock: _buildRichLiveContextBlock(),
      );
      _visualGate.reset();

      // WebSocket ハンドシェイクと VoiceProcessingIO オーディオエンジン初期化を並列実行し、
      // 会話開始時の立ち上がり待ち時間を短縮する
      final connectFuture = _live.connect(
        apiKey: _ui.settings.apiKey,
        ephemeralToken: _ui.settings.ephemeralToken,
        modelName: _ui.settings.modelName,
        memoryPromptBlock: _memorySnapshot.buildPromptMemoryBlock(
          assistantName: targetStyle.profile.displayName,
        ),
        resumptionHandle: resumptionHandle,
        faceStyle: targetStyle,
      );
      Object? audioError;
      final audioFuture = _audio.startCapture().catchError((Object err) {
        audioError = err;
        return false;
      });

      final ok = await connectFuture;
      final audioOk = await audioFuture;
      if (!_ref.mounted ||
          !ok ||
          !audioOk ||
          audioError != null ||
          myEpoch != _liveSessionEpoch ||
          !_wantsLiveSession ||
          !_live.isConnected) {
        await _stopLiveMediaStreams();
        if (_live.isConnected &&
            (!ok ||
                !audioOk ||
                audioError != null ||
                !_wantsLiveSession ||
                !_ref.mounted ||
                myEpoch != _liveSessionEpoch)) {
          await _live.disconnect();
        }
        if (!ok || !audioOk || audioError != null) {
          _wantsLiveSession = false;
          if (ok && (audioError != null || !audioOk) && _ref.mounted) {
            _liveConnectionHadError = true;
            _ui = _ui.copyWith(
              statusBanner: 'マイク/音声エンジンの初期化に失敗しました（再試行してください）',
            );
          }
        }
        return false;
      }

      _connectedLivePersona = targetStyle.persona;

      await _micSub?.cancel();
      _micSub = null;
      try {
        _micSub = _audio.micStream.listen(
          (pcmBytes) {
            _live.sendAudioPcm16k(pcmBytes);
          },
          onError: (Object err, StackTrace _) {
            debugPrint('[RobotController] Mic stream error: $err');
          },
        );
      } on Object catch (err) {
        debugPrint('[RobotController] Failed to subscribe mic stream: $err');
        await _stopLiveMediaStreams();
        if (_live.isConnected) {
          await _live.disconnect();
        }
        _wantsLiveSession = false;
        _liveConnectionHadError = true;
        if (_ref.mounted) {
          _ui = _ui.copyWith(
            statusBanner: 'マイク音声ストリームの開始に失敗しました（再試行してください）',
          );
        }
        return false;
      }

      _restartLiveVideoTimer();
      _armLiveIdleTimer();
      return true;
    } finally {
      _isStartingLive = false;
    }
  }

  void _restartLiveVideoTimer() {
    _videoFrameTimer?.cancel();
    if (!_live.isConnected) {
      _videoFrameTimer = null;
      return;
    }
    final profile = ThermalPolicy.forLevel(_ui.thermalLevel);
    final baseIntervalSec = profile.effectiveLiveVideoIntervalSec(
      spatialActive: _ui.spatial.isActive,
    );
    final tickSec = _ui.settings.proactiveVideoEnabled ? 1 : baseIntervalSec;
    _videoFrameTimer = Timer.periodic(
      Duration(seconds: tickSec),
      (_) => unawaited(_sendVisualFrameNow(baseIntervalSec: baseIntervalSec)),
    );
  }

  Future<void> _sendVisualFrameNow({
    int? baseIntervalSec,
    bool forceImmediate = false,
    bool bypassGate = false,
  }) async {
    if (!_ref.mounted || !_live.isConnected) {
      return;
    }
    // かくれんぼカウントダウン中（ズル防止）は映像フレームを撮影・送信しない
    if (_ui.hideAndSeek.isAntiCheatBlind) {
      return;
    }
    final profile = ThermalPolicy.forLevel(_ui.thermalLevel);
    final effectiveBase =
        baseIntervalSec ??
        profile.effectiveLiveVideoIntervalSec(
          spatialActive: _ui.spatial.isActive,
        );
    final forced = forceImmediate || _forceNextLiveFrame;
    // 熱保護（serious / critical）時は VisualChangeGate の最短間隔も ThermalPolicy に揃える
    final minActiveSec =
        (_ui.thermalLevel == DeviceThermalLevel.serious ||
            _ui.thermalLevel == DeviceThermalLevel.critical)
        ? effectiveBase.toDouble()
        : 1.0;
    if (_ui.settings.proactiveVideoEnabled) {
      final shouldSend = _visualGate.shouldSendFrame(
        now: DateTime.now(),
        baseIntervalSec: effectiveBase,
        face: _ui.face,
        spatialActive: _ui.spatial.isActive,
        playActive:
            _ui.playActivity.isActive || _ui.hideAndSeek.isActive,
        forceImmediate: forced,
        bypassRateLimit: bypassGate,
        minActiveIntervalSec: minActiveSec,
      );
      if (!shouldSend) {
        return;
      }
    }
    _forceNextLiveFrame = false;
    final jpeg = _ui.spatial.isActive && !_ui.spatial.isDemoSimulated
        ? await _spatial.captureAnnotatedJpeg(
            waypoints: _ui.spatial.candidateWaypoints,
            quality: profile.liveJpegQuality,
          )
        : await _camera.captureJpeg(
            mode: _ui.cameraMode,
            maxWidth: profile.liveJpegMaxWidth,
            quality: profile.liveJpegQuality,
          );
    if (jpeg != null && _ref.mounted && _live.isConnected) {
      _live.sendVideoFrameJpeg(jpeg);
    }
  }

  Future<void> _stopLiveMediaStreams() async {
    _videoFrameTimer?.cancel();
    _videoFrameTimer = null;
    await _micSub?.cancel();
    _micSub = null;
    await _audio.stopCapture();
  }

  Future<void> stopLiveSession() async {
    _liveSessionEpoch++;
    _wantsLiveSession = false;
    _autoResumedThisSession = false;
    _petTriggeredLive = false;
    _petLiveIdleTimer?.cancel();
    _petLiveIdleTimer = null;
    _cancelLiveIdleTimer();
    _clearPendingTurnComplete();
    _liveConnectionHadError = false;
    _connectedLivePersona = null;
    _pendingResumptionHandle = null;
    await _flushPendingTranscripts();
    await _stopLiveMediaStreams();
    await _live.disconnect();
    if (!_ref.mounted) {
      return;
    }
    _ui = _ui.copyWith(speechLevel: 0);
    unawaited(_syncWakeWordListening());
  }

  void _clearPendingTurnComplete() {
    _pendingTurnComplete = false;
    _turnCompleteGraceTimer?.cancel();
    _turnCompleteGraceTimer = null;
  }

  void _scheduleTurnCompleteRelease(Duration delay) {
    _turnCompleteGraceTimer?.cancel();
    _turnCompleteGraceTimer = Timer(delay, () {
      _turnCompleteGraceTimer = null;
      if (!_ref.mounted || !_pendingTurnComplete) {
        return;
      }
      _pendingTurnComplete = false;
      if (_ui.liveConnected && _ui.mood == RobotMood.speaking) {
        _ui = _ui.copyWith(mood: RobotMood.listening);
      }
    });
  }

  void _onLiveEvent(GeminiLiveServerEvent event) {
    if (event.interrupted) {
      _clearPendingTurnComplete();
      unawaited(_audio.clearPlayback());
      unawaited(_flushPendingTranscripts());
      _ui = _ui.copyWith(mood: RobotMood.listening, speechLevel: 0);
    }

    if (event.audioChunks.isNotEmpty) {
      _clearPendingTurnComplete();
      if (_ui.mood != RobotMood.speaking) {
        _ui = _ui.copyWith(mood: RobotMood.speaking);
      }
      for (final chunk in event.audioChunks) {
        unawaited(_audio.playPcm24k(chunk));
      }
    }

    var hasConversationActivity =
        event.audioChunks.isNotEmpty ||
        event.turnComplete ||
        event.toolCalls.isNotEmpty;

    if (event.inputTranscription != null) {
      final hasUserText = event.inputTranscription!.trim().isNotEmpty;
      if (_petTriggeredLive && hasUserText) {
        _petTriggeredLive = false;
        _petLiveIdleTimer?.cancel();
        _petLiveIdleTimer = null;
      }
      if (hasUserText) {
        hasConversationActivity = true;
        final now = DateTime.now();
        _lastActivityAt = now;
        _lastUserInteractionAt = now;
      }
      _pendingUserTranscript.write(event.inputTranscription);
      final currentUserTx = _pendingUserTranscript.toString();
      _ui = _ui.copyWith(userTranscript: currentUserTx);
      if (_ui.hideAndSeek.isActive) {
        _hideAndSeekVoiceBuffer.write(event.inputTranscription);
        _onHideAndSeekVoiceTranscript(_hideAndSeekVoiceBuffer.toString());
      }
    }
    if (event.outputTranscription != null) {
      _pendingAiTranscript.write(event.outputTranscription);
      _ui = _ui.copyWith(aiTranscript: _pendingAiTranscript.toString());
    }
    if (event.cachedContentTokens != null &&
        event.cachedContentTokens! != _ui.cachedLiveTokens) {
      _ui = _ui.copyWith(cachedLiveTokens: event.cachedContentTokens);
    }

    if (hasConversationActivity && _live.isConnected && _wantsLiveSession) {
      _armLiveIdleTimer();
    }

    if (event.turnComplete && !event.interrupted) {
      _hideAndSeekVoiceBuffer.clear();
      final completedAiText = _pendingAiTranscript.toString().trim();
      final completedUserText = _pendingUserTranscript.toString().trim();
      unawaited(_flushPendingTranscripts());
      if (completedAiText.isNotEmpty) {
        _triggerCoSpeechBehaviorIfAppropriate(completedAiText);
      }
      if (completedUserText.isNotEmpty || completedAiText.isNotEmpty) {
        _awardBondXp(xpDelta: 2, conversationDelta: 1);
      }
      if (_ui.speechLevel > 0.01) {
        _pendingTurnComplete = true;
        _scheduleTurnCompleteRelease(const Duration(seconds: 3));
      } else {
        _clearPendingTurnComplete();
        _ui = _ui.copyWith(mood: RobotMood.listening);
      }
    }

    if (event.goAwayTimeLeft != null && !_isReconnectingLive) {
      unawaited(_reconnectLiveWithResumption());
    }

    // stop_robot が単発／先頭で到着した場合は進行中の重いツールを待たず即時非常停止する。
    // 同一イベント内の後続（例: [move_robot, stop_robot]）は宣言順を保ちつつ、
    // すでに別ツールが実行中ならハードウェア停止のみ先行実行する。
    for (var i = 0; i < event.toolCalls.length; i++) {
      final call = event.toolCalls[i];
      if (call.name == 'stop_robot' && i == 0) {
        _toolStopEpoch++;
        unawaited(
          _executeToolCall(call).catchError((Object err, StackTrace _) {
            debugPrint('[RobotController] Emergency stop_robot failed: $err');
            if (_ref.mounted) {
              _live.sendToolResponse(
                id: call.id,
                name: call.name,
                result: {'error': 'tool_execution_failed: $err'},
              );
            }
          }),
        );
        continue;
      }
      if (call.name == 'stop_robot' && _inFlightToolCalls > 0) {
        unawaited(emergencyStop());
      }
      final queuedStopEpoch = _toolStopEpoch;
      _inFlightToolCalls++;
      _toolCallQueue = _toolCallQueue
          .then((_) async {
            if (!_ref.mounted) {
              return;
            }
            if (queuedStopEpoch != _toolStopEpoch &&
                _isMotionInitiatingTool(call.name)) {
              _live.sendToolResponse(
                id: call.id,
                name: call.name,
                result: {
                  'queued': false,
                  'aborted': 'preempted_by_stop_robot',
                },
              );
              return;
            }
            await _executeToolCall(call);
          })
          .catchError((Object err, StackTrace _) {
            debugPrint('[RobotController] Tool call ${call.name} failed: $err');
            if (_ref.mounted) {
              _live.sendToolResponse(
                id: call.id,
                name: call.name,
                result: {'error': 'tool_execution_failed: $err'},
              );
            }
          })
          .whenComplete(() {
            if (_inFlightToolCalls > 0) {
              _inFlightToolCalls--;
            }
          });
    }
  }

  Future<void> _flushPendingTranscripts() async {
    final userText = _pendingUserTranscript.toString().trim();
    final aiText = _pendingAiTranscript.toString().trim();
    _pendingUserTranscript.clear();
    _pendingAiTranscript.clear();
    if (userText.isEmpty && aiText.isEmpty) {
      return;
    }
    var next = _memorySnapshot;
    if (userText.isNotEmpty) {
      next = next.appendTurn(role: 'user', text: userText);
    }
    if (aiText.isNotEmpty) {
      next = next.appendTurn(role: 'assistant', text: aiText);
    }
    _memorySnapshot = next;
    await _persistMemorySnapshot();
  }

  Future<void> _reconnectLiveWithResumption() async {
    if (!_ui.liveConnected || !_wantsLiveSession) {
      return;
    }
    _pendingResumptionHandle = _live.latestResumptionHandle;
    await _ensureDesiredLivePersona(hasPendingResumption: true);
  }

  Future<void> _attemptUnexpectedDropResume() async {
    if (!_ref.mounted ||
        !_wantsLiveSession ||
        _isStartingLive ||
        _isReconnectingLive ||
        _live.isConnected) {
      return;
    }
    await _ensureDesiredLivePersona(hasPendingResumption: true);
  }

  static const _validMoveDirections = <String>{
    'forward',
    'backward',
    'left',
    'right',
  };

  static const _motionInitiatingTools = <String>{
    'move_robot',
    'turn_angle',
    'run_action_sequence',
    'do_happy_dance',
    'perform_behavior',
    'compose_custom_behavior',
    'perform_learned_skill',
    'set_follow_mode',
    'inspect_detail',
    'start_spatial_exploration',
    'navigate_to_waypoint',
    'return_home',
    'go_to_place',
    'start_hide_and_seek',
    'start_play_activity',
  };

  static bool _isMotionInitiatingTool(String name) =>
      _motionInitiatingTools.contains(name);

  _DriveAction _buildDriveAction({
    required String direction,
    int? durationMs,
    int? distanceCm,
    int? speed,
    int? stopAtObstacleCm,
  }) {
    final clampedSpeed = (speed ?? 55).clamp(30, 100);
    final effectiveDuration = distanceCm != null && distanceCm > 0
        ? MotionController.estimateDurationMsForDistanceCm(
            distanceCm,
            speedPct: clampedSpeed,
          )
        : (durationMs ?? 800).clamp(200, 5000);
    // 未知の direction は安全側（停止）へ倒す（前進フォールバック禁止）
    final (l, r) = switch (direction) {
      'forward' => (clampedSpeed, clampedSpeed),
      'backward' => (-clampedSpeed, -clampedSpeed),
      'left' => (clampedSpeed ~/ 2, clampedSpeed),
      'right' => (clampedSpeed, clampedSpeed ~/ 2),
      _ => (0, 0),
    };
    return _DriveAction(
      leftPct: l,
      rightPct: r,
      durationMs: effectiveDuration,
      distanceCm: distanceCm,
      stopAtObstacleMm: stopAtObstacleCm != null ? stopAtObstacleCm * 10 : null,
      checkRear: direction == 'backward',
    );
  }

  static String? _asString(Object? v) => v is String ? v : null;
  static num? _asNum(Object? v) => v is num ? v : null;
  static bool? _asBool(Object? v) => v is bool ? v : null;

  ({String code, String message})? _checkMotionSafetyBlock({bool? checkRear}) {
    if (_ui.isPickedUp) {
      return (
        code: 'picked_up',
        message: '抱っこ中（持ち上げ検知中）のためタイヤ停止中です。'
            '床に置いた状態なら上部「抱っこ中」バッジをタップすると解除できます。',
      );
    }
    if (_ui.telemetry.isEstopActive) {
      return (
        code: 'estop_active',
        message: '緊急停止状態のためタイヤ停止中です。',
      );
    }
    if (_ui.telemetry.isCliffBlocked) {
      return (
        code: 'cliff_detected',
        message: '底面の段差センサーが反応しているためタイヤ停止中です。',
      );
    }
    if (checkRear == false && _ui.telemetry.isFrontBlocked) {
      return (
        code: 'front_obstacle',
        message: '前方に障害物があるため前進できません。',
      );
    }
    if (checkRear == true && _ui.telemetry.isRearBlocked) {
      return (
        code: 'rear_obstacle',
        message: '後方に障害物があるため後退できません。',
      );
    }
    return null;
  }

  Future<void> _executeToolCall(GeminiToolCall call) async {
    var result = <String, dynamic>{'status': 'ok'};
    switch (call.name) {
      case 'move_robot':
        if (_ui.hideAndSeek.isActive || _ui.playActivity.isActive) {
          result = {
            'queued': false,
            'error': _ui.hideAndSeek.isAntiCheatBlind
                ? 'blocked_during_hide_and_seek_countdown'
                : 'blocked_during_active_game',
          };
          break;
        }
        if (ThermalPolicy.forLevel(_ui.thermalLevel).pauseSpatialExploration) {
          result = {'queued': false, 'error': 'thermal_rest'};
          break;
        }
        final rawDir = _asString(call.args['direction'])?.trim();
        if (rawDir == null || !_validMoveDirections.contains(rawDir)) {
          result = {
            'queued': false,
            'error': 'invalid direction: ${call.args['direction']}',
          };
          break;
        }
        final moveBlock = _checkMotionSafetyBlock(
          checkRear: rawDir == 'backward',
        );
        if (moveBlock != null) {
          result = {
            'queued': false,
            'error': moveBlock.code,
            'message': moveBlock.message,
          };
          break;
        }
        final dir = rawDir;
        final durationMs = _asNum(call.args['duration_ms'])?.toInt();
        final distanceCm = _asNum(call.args['distance_cm'])?.toInt();
        final stopAtCm = _asNum(call.args['stop_at_obstacle_cm'])?.toInt();
        final speed = _asNum(call.args['speed'])?.toInt();
        final action = _buildDriveAction(
          direction: dir,
          durationMs: durationMs,
          distanceCm: distanceCm,
          speed: speed,
          stopAtObstacleCm: stopAtCm,
        );
        unawaited(_enqueueActions([action]));
        result = {
          'queued': true,
          'moved': dir,
          'duration_ms': action.durationMs,
          if (_ui.face.hasRearLidarDepth) ...{
            'rear_lidar_mm': _ui.face.rearDepthMinMm,
            'rear_lidar_left_mm': _ui.face.rearDepthLeftMm,
            'rear_lidar_center_mm': _ui.face.rearDepthCenterMm,
            'rear_lidar_right_mm': _ui.face.rearDepthRightMm,
          },
        };
      case 'turn_angle':
        if (_ui.hideAndSeek.isActive || _ui.playActivity.isActive) {
          result = {
            'queued': false,
            'error': _ui.hideAndSeek.isAntiCheatBlind
                ? 'blocked_during_hide_and_seek_countdown'
                : 'blocked_during_active_game',
          };
          break;
        }
        if (ThermalPolicy.forLevel(_ui.thermalLevel).pauseSpatialExploration) {
          result = {'queued': false, 'error': 'thermal_rest'};
          break;
        }
        final turnBlock = _checkMotionSafetyBlock();
        if (turnBlock != null) {
          result = {
            'queued': false,
            'error': turnBlock.code,
            'message': turnBlock.message,
          };
          break;
        }
        final rawDeg = _asNum(call.args['degrees'])?.toDouble();
        if (rawDeg == null || !rawDeg.isFinite) {
          result = {
            'queued': false,
            'error': 'missing or invalid degrees: ${call.args['degrees']}',
          };
          break;
        }
        final deg = rawDeg.clamp(-360.0, 360.0);
        unawaited(_enqueueActions([_TurnAction(deg)]));
        result = {'queued': true, 'turned_degrees': deg};
      case 'run_action_sequence':
        if (_ui.hideAndSeek.isActive || _ui.playActivity.isActive) {
          result = {
            'queued_steps': 0,
            'error': _ui.hideAndSeek.isAntiCheatBlind
                ? 'blocked_during_hide_and_seek_countdown'
                : 'blocked_during_active_game',
          };
          break;
        }
        if (ThermalPolicy.forLevel(_ui.thermalLevel).pauseSpatialExploration) {
          result = {'queued_steps': 0, 'error': 'thermal_rest'};
          break;
        }
        final seqBlock = _checkMotionSafetyBlock();
        if (seqBlock != null) {
          result = {
            'queued_steps': 0,
            'error': seqBlock.code,
            'message': seqBlock.message,
          };
          break;
        }
        final rawSteps = call.args['steps'];
        final actions = <_QueuedAction>[];
        if (rawSteps is List) {
          for (final item in rawSteps.take(12)) {
            if (item is! Map) {
              continue;
            }
            final act = _asString(item['action'])?.trim() ?? '';
            switch (act) {
              case 'forward':
              case 'backward':
              case 'left':
              case 'right':
                actions.add(
                  _buildDriveAction(
                    direction: act,
                    durationMs: _asNum(item['duration_ms'])?.toInt(),
                    distanceCm: _asNum(item['distance_cm'])?.toInt(),
                    speed: _asNum(item['speed'])?.toInt(),
                  ),
                );
              case 'turn':
                final rawDeg = _asNum(item['degrees'])?.toDouble();
                if (rawDeg != null && rawDeg.isFinite) {
                  actions.add(_TurnAction(rawDeg.clamp(-360.0, 360.0)));
                }
              case 'dance':
                actions.add(const _DanceAction());
              case 'wait':
                final ms = (_asNum(item['duration_ms'])?.toInt() ?? 500).clamp(
                  100,
                  3000,
                );
                actions.add(_WaitAction(ms));
            }
          }
        }
        unawaited(_enqueueActions(actions));
        result = {'queued_steps': actions.length};
      case 'set_follow_mode':
        final modeStr = _asString(call.args['mode'])?.trim();
        final followMode = switch (modeStr) {
          'face' => FollowMode.face,
          'person' => FollowMode.person,
          _ => FollowMode.off,
        };
        if (followMode != FollowMode.off &&
            ThermalPolicy.forLevel(_ui.thermalLevel).pauseSpatialExploration) {
          result = {
            'follow_mode': _ui.followMode.name,
            'error': 'thermal_rest',
          };
          break;
        }
        await setFollowMode(followMode);
        result = {'follow_mode': _ui.followMode.name};
      case 'save_memory':
        final category = _asString(call.args['category'])?.trim() ?? 'episode';
        final content = _asString(call.args['content']) ?? '';
        final prevCount = _memorySnapshot.facts.length;
        _memorySnapshot = _memorySnapshot.addFact(
          category: category,
          content: content,
        );
        await _persistMemorySnapshot();
        final latestFact = _memorySnapshot.facts.length > prevCount
            ? _memorySnapshot.facts.last.content
            : content.trim();
        _ui = _ui.copyWith(
          memories: _memorySnapshot.facts,
          statusBanner: latestFact.isNotEmpty
              ? '記憶を保存しました: $latestFact'
              : null,
        );
        result = {
          'saved': true,
          'total_memories': _memorySnapshot.facts.length,
        };
      case 'forget_memory':
        final query = _asString(call.args['query']) ?? '';
        final res = _memorySnapshot.forgetFacts(query);
        _memorySnapshot = res.snapshot;
        await _persistMemorySnapshot();
        _ui = _ui.copyWith(
          memories: _memorySnapshot.facts,
          statusBanner: res.removedCount > 0
              ? '記憶を ${res.removedCount} 件忘れました'
              : null,
        );
        result = {'removed_count': res.removedCount};
      case 'switch_camera_view':
        final modeStr =
            _asString(call.args['mode'])?.trim() ?? 'dual_composite';
        final camMode = switch (modeStr) {
          'front' => CameraCaptureMode.frontOnly,
          'rear' => CameraCaptureMode.rearUltraWide,
          _ => CameraCaptureMode.dualComposite,
        };
        await setCameraMode(camMode);
        result = {'camera_mode': modeStr};
      case 'set_expression':
        final moodStr = _asString(call.args['mood'])?.trim() ?? 'happy';
        final mood = RobotMood.values.firstWhere(
          (m) => m.name == moodStr,
          orElse: () => RobotMood.happy,
        );
        setMood(mood);
        result = {'mood': mood.name};
      case 'do_happy_dance':
        if (_ui.hideAndSeek.isActive || _ui.playActivity.isActive) {
          result = {
            'queued': false,
            'error': _ui.hideAndSeek.isAntiCheatBlind
                ? 'blocked_during_hide_and_seek_countdown'
                : 'blocked_during_active_game',
          };
          break;
        }
        if (ThermalPolicy.forLevel(_ui.thermalLevel).pauseSpatialExploration) {
          result = {'queued': false, 'error': 'thermal_rest'};
          break;
        }
        final danceBlock = _checkMotionSafetyBlock();
        if (danceBlock != null) {
          result = {
            'queued': false,
            'error': danceBlock.code,
            'message': danceBlock.message,
          };
          break;
        }
        unawaited(_enqueueActions([const _DanceAction()]));
        result = {'queued': true, 'dance': true};
      case 'stop_robot':
        await emergencyStop();
        result = {'stopped': true};
      case 'start_spatial_exploration':
        final autoTurn180 = _asBool(call.args['auto_turn_180']) ?? true;
        final ok = await startSpatialExploration(autoTurn180: autoTurn180);
        result = {
          'started': ok,
          'lidar_mesh_active': _ui.spatial.lidarMeshActive,
          'demo_simulated': _ui.spatial.isDemoSimulated,
          'waypoints': [
            for (final w in _ui.spatial.candidateWaypoints)
              {
                'id': w.id,
                'x_m': double.parse(w.x.toStringAsFixed(2)),
                'z_m': double.parse(w.z.toStringAsFixed(2)),
                'distance_m': double.parse(w.distanceM.toStringAsFixed(2)),
                'bearing_deg': w.bearingDeg.round(),
              },
          ],
        };
      case 'stop_spatial_exploration':
        final autoTurnBack = _asBool(call.args['auto_turn_back']) ?? false;
        await stopSpatialExploration(autoTurnBack: autoTurnBack);
        result = {'stopped': true};
      case 'navigate_to_waypoint':
        if (_ui.hideAndSeek.isActive || _ui.playActivity.isActive) {
          result = {
            'navigating': false,
            'error': 'blocked_during_active_game',
          };
          break;
        }
        final wpId = _asNum(call.args['waypoint_id'])?.toInt();
        final xM = _asNum(call.args['x_m'])?.toDouble();
        final zM = _asNum(call.args['z_m'])?.toDouble();
        var ok = false;
        if (wpId != null) {
          ok = await navigateToWaypoint(wpId);
        } else if (xM != null && zM != null && xM.isFinite && zM.isFinite) {
          ok = await navigateToWorldPoint(xM, zM);
        }
        result = {
          'navigating': ok,
          'waypoint_count': _ui.spatial.plannedPath.length,
          if (_ui.spatial.activeGoal != null) ...{
            'goal_x_m': _ui.spatial.activeGoal!.x,
            'goal_z_m': _ui.spatial.activeGoal!.z,
          },
        };
      case 'return_home':
        if (_ui.hideAndSeek.phase == HideAndSeekPhase.found) {
          final ok = await returnHomeFromHideAndSeek(awaitNavigation: false);
          result = {
            'returning_home': ok,
            'waypoint_count': _ui.spatial.plannedPath.length,
          };
          break;
        }
        if (_ui.hideAndSeek.isActive || _ui.playActivity.isActive) {
          result = {
            'returning_home': false,
            'error': 'blocked_during_active_game',
          };
          break;
        }
        final ok = await returnHome();
        result = {
          'returning_home': ok,
          'waypoint_count': _ui.spatial.plannedPath.length,
        };
      case 'inspect_detail':
        if (_ui.hideAndSeek.isAntiCheatBlind) {
          result = {
            'captured': false,
            'error': 'blocked_during_hide_and_seek_countdown',
          };
          break;
        }
        if (ThermalPolicy.forLevel(_ui.thermalLevel).pauseSpatialExploration) {
          result = {'captured': false, 'error': 'thermal_rest'};
          break;
        }
        final autoTurn180 = _asBool(call.args['auto_turn_180']) ?? false;
        final res = await captureInspectDetailPreview(
          autoTurn180: autoTurn180,
        );
        result = {
          'captured': res != null,
          'optical_telephoto': res?.opticalTelephoto ?? false,
          'source': res?.source ?? 'none',
        };
      case 'start_hide_and_seek':
        final sec = _asNum(call.args['countdown_sec'])?.toInt() ?? 10;
        final targetDesc = _asString(call.args['target_description'])?.trim();
        final targetCount =
            _asNum(call.args['target_count'])?.toInt() ?? 1;
        final started = await startHideAndSeek(
          countdownSec: sec,
          targetDescription: targetDesc,
          targetCount: targetCount,
        );
        result = {
          'started': started,
          'countdown_sec': _ui.hideAndSeek.countdownTotalSec,
          'anti_cheat_blind': _ui.hideAndSeek.isAntiCheatBlind,
          if (_ui.hideAndSeek.targetDescription != null)
            'target_description': _ui.hideAndSeek.targetDescription,
          'target_count': _ui.hideAndSeek.targetCount,
        };
      case 'report_hide_and_seek_found':
        final note = _asString(call.args['location_note'])?.trim();
        final confirmed = await reportHideAndSeekFoundByAi(locationNote: note);
        result = {
          'found_confirmed': confirmed,
          'elapsed_time': _ui.hideAndSeek.formattedElapsedTime,
        };
      case 'stop_hide_and_seek':
        final returnHomeFirst = _asBool(call.args['return_home']) ?? false;
        await stopHideAndSeek(
          returnHomeFirst: returnHomeFirst,
          awaitReturnHome: false,
        );
        result = {'stopped': true, 'returned_home': returnHomeFirst};
      case 'perform_behavior':
        if (_ui.hideAndSeek.isAntiCheatBlind || _ui.playActivity.isActive) {
          result = {
            'queued': false,
            'error': 'blocked_during_active_game',
          };
          break;
        }
        final rawBehavior = _asString(call.args['behavior']);
        final behavior = ExpressiveChoreography.parse(rawBehavior);
        if (behavior == null) {
          result = {
            'queued': false,
            'error': 'unknown behavior: ${call.args['behavior']}',
          };
          break;
        }
        unawaited(performBehavior(behavior, allowDuringFollow: true));
        final behaviorBlock = _checkMotionSafetyBlock();
        final behaviorModeBlock =
            behaviorBlock == null &&
            (_ui.spatial.isActive || _ui.hideAndSeek.isActive);
        result = {
          'queued': true,
          'behavior': behavior.wireName,
          if (behaviorBlock != null) ...{
            'motion_blocked_reason': behaviorBlock.code,
            'motion_blocked_message': behaviorBlock.message,
          } else if (behaviorModeBlock) ...{
            'motion_blocked_reason': 'mode_active',
            'motion_blocked_message': '空間探索またはかくれんぼ実行中のためタイヤ動作をスキップしました。',
          },
        };
      case 'play_sound_effect':
        final rawEffect = _asString(call.args['effect']);
        final fx = RobotSoundEffect.parse(rawEffect);
        if (fx == null) {
          result = {
            'played': false,
            'error': 'unknown effect: ${call.args['effect']}',
          };
          break;
        }
        unawaited(_playEffect(fx));
        result = {'played': true, 'effect': fx.wireName};
      case 'start_play_activity':
        final rawAct = _asString(call.args['activity']);
        final actType = PlayActivityType.parse(rawAct);
        if (actType == PlayActivityType.none) {
          result = {
            'started': false,
            'error': 'unknown activity: ${call.args['activity']}',
          };
          break;
        }
        final prompt = _asString(call.args['prompt'])?.trim();
        final started = await startPlayActivity(actType, focusPrompt: prompt);
        result = {'started': started, 'activity': actType.name};
      case 'stop_play_activity':
        await stopPlayActivity();
        result = {'stopped': true};
      case 'remember_place':
        final name = _asString(call.args['name'])?.trim() ?? '';
        if (name.isEmpty) {
          result = {'saved': false, 'error': 'missing place name'};
          break;
        }
        final note = _asString(call.args['note'])?.trim() ?? '';
        final saved = await rememberCurrentPlace(name, note: note);
        result = {
          'saved': saved,
          'name': name,
          'total_places': _ui.savedPlaces.length,
        };
      case 'go_to_place':
        final name = _asString(call.args['name'])?.trim() ?? '';
        if (name.isEmpty) {
          result = {'navigating': false, 'error': 'missing place name'};
          break;
        }
        final ok = await goToSavedPlace(name);
        result = {'navigating': ok, 'name': name};
      case 'verify_hide_and_seek_target':
        final isTarget = _asBool(call.args['is_target']);
        if (isTarget == null) {
          result = {
            'resolved': false,
            'error': 'missing boolean is_target',
          };
          break;
        }
        final desc = _asString(call.args['person_description'])?.trim();
        final loc = _asString(call.args['location_note'])?.trim();
        final resolved = await resolveHideAndSeekTargetVerification(
          isTarget: isTarget,
          personDescription: desc,
          locationNote: loc,
        );
        result = {'resolved': resolved, 'is_target': isTarget};
      case 'compose_custom_behavior':
        if (_ui.hideAndSeek.isAntiCheatBlind || _ui.playActivity.isActive) {
          result = {
            'performed': false,
            'error': _ui.hideAndSeek.isAntiCheatBlind
                ? 'blocked_during_hide_and_seek_countdown'
                : 'blocked_during_active_game',
          };
          break;
        }
        final plan = CustomBehaviorPlan.fromMap(call.args);
        final ok = await performCustomBehavior(
          plan,
          awaitMotion: false,
          allowDuringFollow: true,
        );
        final customBlock = _checkMotionSafetyBlock();
        final customModeBlock =
            customBlock == null &&
            (_ui.spatial.isActive || _ui.hideAndSeek.isActive);
        result = {
          'performed': ok,
          'name': plan.name,
          'step_count': plan.steps.length,
          'note_count': plan.soundNotes.length,
          'saved_as_skill': plan.saveAsSkill,
          if (customBlock != null) ...{
            'motion_blocked_reason': customBlock.code,
            'motion_blocked_message': customBlock.message,
          } else if (customModeBlock) ...{
            'motion_blocked_reason': 'mode_active',
            'motion_blocked_message': '空間探索またはかくれんぼ実行中のためタイヤ動作をスキップしました。',
          },
        };
      case 'perform_learned_skill':
        if (_ui.hideAndSeek.isAntiCheatBlind || _ui.playActivity.isActive) {
          result = {
            'performed': false,
            'error': _ui.hideAndSeek.isAntiCheatBlind
                ? 'blocked_during_hide_and_seek_countdown'
                : 'blocked_during_active_game',
          };
          break;
        }
        final name = _asString(call.args['name'])?.trim() ?? '';
        if (name.isEmpty) {
          result = {'performed': false, 'error': 'missing skill name'};
          break;
        }
        final ok = await performLearnedSkill(
          name,
          awaitMotion: false,
          allowDuringFollow: true,
        );
        final skillBlock = _checkMotionSafetyBlock();
        final skillModeBlock =
            skillBlock == null &&
            (_ui.spatial.isActive || _ui.hideAndSeek.isActive);
        result = {
          'performed': ok,
          'name': name,
          'available_skills': [for (final s in _ui.learnedSkills) s.name],
          if (skillBlock != null) ...{
            'motion_blocked_reason': skillBlock.code,
            'motion_blocked_message': skillBlock.message,
          } else if (skillModeBlock) ...{
            'motion_blocked_reason': 'mode_active',
            'motion_blocked_message': '空間探索またはかくれんぼ実行中のためタイヤ動作をスキップしました。',
          },
        };
      case 'save_world_map':
        final savedRes = await saveCurrentWorldMap();
        result = {'saved': savedRes.saved, 'message': savedRes.message};
      case 'enroll_family_face':
        final name = _asString(call.args['name'])?.trim() ?? '';
        final enrollRes = await enrollCurrentFace(name);
        result = {
          'enrolled': enrollRes.enrolled,
          'name': enrollRes.name,
          'sample_count': enrollRes.sampleCount,
          'message': enrollRes.message,
        };
      case 'generate_daily_diary':
        if (!_ui.settings.reflectionEnabled) {
          result = {
            'generated': false,
            'disabled': true,
            'message': '設定で熟考日記が無効になっています',
          };
          break;
        }
        final entry = await runBackgroundReflection();
        result = {
          'generated': entry != null,
          if (entry != null) ...{
            'title': entry.title,
            'summary': entry.summary,
            'date_key': entry.dateKey,
          },
        };
      case 'get_current_time':
        final now = DateTime.now();
        const weekdaysJa = ['月', '火', '水', '木', '金', '土', '日'];
        final weekdayJa = weekdaysJa[now.weekday - 1];
        final hour = now.hour;
        final timeOfDay = switch (hour) {
          >= 5 && < 11 => '朝',
          >= 11 && < 17 => '昼',
          >= 17 && < 21 => '夕方・夜',
          _ => '深夜',
        };
        result = {
          'iso8601': now.toIso8601String(),
          'date':
              '${now.year}-${now.month.toString().padLeft(2, '0')}-'
              '${now.day.toString().padLeft(2, '0')}',
          'time':
              '${now.hour.toString().padLeft(2, '0')}:'
              '${now.minute.toString().padLeft(2, '0')}',
          'weekday_ja': '$weekdayJa曜日',
          'time_of_day': timeOfDay,
          'time_zone': now.timeZoneName,
        };
      case 'get_current_location':
        final forceRefresh = call.args['force_refresh'] == true;
        final locRes = await _location.getCurrentLocation(
          forceRefresh: forceRefresh,
        );
        result = locRes.toToolJson();
      case 'get_calendar_events':
        final now = DateTime.now();
        final todayStart = DateTime(now.year, now.month, now.day);
        final dayOffset = (_asNum(call.args['day_offset'])?.round() ?? 0).clamp(
          -7,
          30,
        );
        final days = (_asNum(call.args['days'])?.round() ?? 2).clamp(1, 14);
        final start = todayStart.add(Duration(days: dayOffset));
        final end = start.add(Duration(days: days));
        final calRes = await _calendar.getEvents(start: start, end: end);
        result = {
          'authorized': calRes.authorized,
          if (calRes.status != null) 'status': calRes.status,
          'range_start':
              '${start.year}-${start.month.toString().padLeft(2, '0')}-'
              '${start.day.toString().padLeft(2, '0')}',
          'range_days': days,
          'event_count': calRes.events.length,
          'events': [for (final ev in calRes.events) ev.toToolJson()],
          if (!calRes.authorized)
            'message': 'iPhone の「設定」→「プライバシーとセキュリティ」→「カレンダー」で許可してください。',
        };
      case 'get_reminders':
        final includeCompleted = call.args['include_completed'] == true;
        final maxItems = (_asNum(call.args['max_items'])?.round() ?? 20).clamp(
          1,
          30,
        );
        final remRes = await _calendar.getReminders(
          includeCompleted: includeCompleted,
          maxItems: maxItems,
        );
        result = {
          'authorized': remRes.authorized,
          if (remRes.status != null) 'status': remRes.status,
          'count': remRes.reminders.length,
          'reminders': [for (final r in remRes.reminders) r.toToolJson()],
          if (!remRes.authorized)
            'message': 'iPhone の「設定」→「プライバシーとセキュリティ」→「リマインダー」で許可してください。',
        };
      case 'add_reminder':
        final title = _asString(call.args['title'])?.trim() ?? '';
        final dueIso = _asString(call.args['due_iso'])?.trim();
        final listTitle = _asString(call.args['list_title'])?.trim();
        final due = (dueIso != null && dueIso.isNotEmpty)
            ? DateTime.tryParse(dueIso)
            : null;
        result = await _calendar.addReminder(
          title: title,
          due: due,
          listTitle: listTitle,
        );
      case 'complete_reminder':
        result = await _calendar.completeReminder(
          id: _asString(call.args['id']),
          title: _asString(call.args['title']),
        );
      case 'set_timer':
        final seconds = (_asNum(call.args['seconds'])?.round() ?? 0).clamp(
          1,
          604800,
        );
        final label = _asString(call.args['label'])?.trim();
        final effectiveLabel =
            (label == null || label.isEmpty) ? 'タイマー' : label;
        final timerId = 't_${DateTime.now().microsecondsSinceEpoch}';
        final schedRes = await _notifications.scheduleTimer(
          id: timerId,
          label: effectiveLabel,
          seconds: seconds,
        );
        if (seconds <= 7200) {
          _activeForegroundTimers[timerId]?.cancel();
          _activeForegroundTimers[timerId] = Timer(
            Duration(seconds: seconds),
            () {
              _activeForegroundTimers.remove(timerId);
              if (!_ref.mounted) {
                return;
              }
              _showThought('⏰', '$effectiveLabel の時間だよ！');
              if (!_ui.isNightMode) {
                unawaited(_playEffect(RobotSoundEffect.happy));
              }
              if (_live.isConnected) {
                _live.sendText(
                  '[タイマー完了] 「$effectiveLabel」の時間になりました！明るく短く教えてあげてね。',
                );
              }
            },
          );
        }
        result = {
          ...schedRes,
          'foreground_timer_armed': seconds <= 7200,
          'id': timerId,
          'label': effectiveLabel,
          'seconds': seconds,
        };
      case 'cancel_timer':
        final id = _asString(call.args['id'])?.trim();
        final cancelAll = call.args['all'] == true;
        if (cancelAll) {
          for (final t in _activeForegroundTimers.values) {
            t.cancel();
          }
          _activeForegroundTimers.clear();
        } else if (id != null && id.isNotEmpty) {
          _activeForegroundTimers.remove(id)?.cancel();
        }
        result = await _notifications.cancelTimer(id: id, all: cancelAll);
      case 'list_timers':
        result = {'timers': await _notifications.listTimers()};
      case 'read_visible_text':
        final source = _asString(call.args['source'])?.toLowerCase() ?? 'rear';
        result = await _camera.recognizeText(
          source: source == 'front' ? 'front' : 'rear',
        );
      case 'get_weather':
        var lat = _asNum(call.args['latitude'])?.toDouble();
        var lon = _asNum(call.args['longitude'])?.toDouble();
        var areaName = _asString(call.args['area_name'])?.trim() ?? '';
        if (lat == null || lon == null) {
          final loc = await _location.getCurrentLocation();
          if (!loc.authorized || !loc.hasCoordinates) {
            result = {
              'ok': false,
              ...loc.toToolJson(),
              'message': '位置情報が取得できなかったため、地域名を教えてもらうか設定で許可してください。',
            };
            break;
          }
          lat = loc.latitude!;
          lon = loc.longitude!;
          if (areaName.isEmpty) {
            areaName = loc.areaName;
          }
        }
        result = await _weather.fetchWeather(
          latitude: lat,
          longitude: lon,
          areaName: areaName,
        );
      case 'control_music':
        final action =
            _asString(call.args['action'])?.toLowerCase() ?? 'status';
        result = await _music.control(action);
      case 'report_capability_gap':
        final title = _asString(call.args['title'])?.trim() ?? '';
        final userReq = _asString(call.args['user_request'])?.trim() ?? '';
        final improvised =
            _asString(call.args['improvised_action'])?.trim() ?? '';
        final proposed =
            _asString(call.args['proposed_implementation'])?.trim() ?? '';
        final gapRes = await recordAndMaybeFileCapabilityGap(
          title: title,
          userRequest: userReq,
          improvisedAction: improvised,
          proposedImplementation: proposed,
        );
        result = {
          'recorded': gapRes.recorded,
          'filed_to_github': gapRes.filed,
          if (gapRes.issueUrl != null) 'issue_url': gapRes.issueUrl,
          'message': gapRes.message,
        };
      default:
        result = {'error': 'unknown tool ${call.name}'};
    }

    _live.sendToolResponse(id: call.id, name: call.name, result: result);
  }

  Future<void> deleteMemoryById(String id) async {
    _memorySnapshot = _memorySnapshot.removeFactById(id);
    await _persistMemorySnapshot();
    if (_ref.mounted) {
      _ui = _ui.copyWith(memories: _memorySnapshot.facts);
    }
  }

  /// 保存済みの長期記憶（facts）と直近会話のみを消去し、特技・スポット・日記・絆・顔登録は保持する。
  Future<void> clearFactsOnly() async {
    _memoryResetEpoch++;
    _pendingUserTranscript.clear();
    _pendingAiTranscript.clear();
    _memorySnapshot = _memorySnapshot.clearFactsAndTurns();
    await _persistMemorySnapshot();
    if (_ref.mounted) {
      _ui = _ui.copyWith(
        memories: const [],
        userTranscript: '',
        aiTranscript: '',
      );
    }
  }

  /// 全データ（長期記憶・スポット・特技・日記・進化メモ・絆・オンデバイス顔登録）を完全に消去する。
  Future<void> clearAllMemories() async {
    _memoryResetEpoch++;
    _pendingUserTranscript.clear();
    _pendingAiTranscript.clear();
    _lastGreetedByPerson.clear();
    _lastRecognizedPersonSeenAt = null;
    _memorySnapshot = BotMemorySnapshot.empty;
    await _clearMemoryStorage();
    if (!kIsWeb) {
      await _camera.clearEnrolledFaces();
    }
    if (!_ref.mounted) {
      return;
    }
    _ui = _ui.copyWith(
      memories: const [],
      savedPlaces: const [],
      learnedSkills: const [],
      diaryEntries: const [],
      capabilityGaps: const [],
      bond: const CompanionBondProfile(),
      enrolledFaceNames: const [],
      clearActivePersonName: true,
      userTranscript: '',
      aiTranscript: '',
    );
  }

  Future<void> _ensureDesiredLivePersona({
    bool hasPendingResumption = false,
  }) async {
    if (_isReconnectingLive || _isStartingLive) {
      return;
    }
    _isReconnectingLive = true;
    var resumeOnce = hasPendingResumption;
    try {
      while (_ref.mounted &&
          _wantsLiveSession &&
          (resumeOnce ||
              _ui.settings.faceStyle.persona != _connectedLivePersona)) {
        final targetProfile = _ui.settings.faceStyle.profile;
        final isPersonaMismatch =
            _ui.settings.faceStyle.persona != _connectedLivePersona;
        final handle = isPersonaMismatch ? null : _pendingResumptionHandle;
        _pendingResumptionHandle = null;
        resumeOnce = false;
        _liveConnectionHadError = false;

        await _stopLiveMediaStreams();
        await _audio.clearPlayback();
        await _flushPendingTranscripts();
        if (!_ref.mounted || !_wantsLiveSession) {
          break;
        }
        _ui = _ui.copyWith(
          speechLevel: 0,
          statusBanner:
              '${targetProfile.displayName}（声: ${targetProfile.voiceName}）'
              'に切り替え中...',
        );
        final ok = await _startLiveSessionOnce(resumptionHandle: handle);
        if (!ok) {
          break;
        }
      }
    } finally {
      _isReconnectingLive = false;
      if (_ref.mounted && (!_wantsLiveSession || !_live.isConnected)) {
        await _resetLiveDisconnectedState();
      }
    }
  }

  Future<void> _resetLiveDisconnectedState() async {
    _wantsLiveSession = false;
    _autoResumedThisSession = false;
    _petTriggeredLive = false;
    _petLiveIdleTimer?.cancel();
    _petLiveIdleTimer = null;
    _cancelLiveIdleTimer();
    _clearPendingTurnComplete();
    _connectedLivePersona = null;
    await _stopLiveMediaStreams();
    if (_live.isConnected) {
      await _live.disconnect();
    }
    if (!_ref.mounted) {
      return;
    }
    final wasLive = _ui.liveConnected || _ui.mode == RobotMode.liveAi;
    _ui = _ui.copyWith(
      liveConnected: false,
      mood: wasLive ? RobotMood.neutral : null,
      mode: _ui.followMode != FollowMode.off
          ? RobotMode.followFace
          : RobotMode.idle,
      speechLevel: 0,
      statusBanner: _liveConnectionHadError
          ? null
          : _defaultBanner(_ui.settings),
    );
    unawaited(_syncWakeWordListening());
  }

}
