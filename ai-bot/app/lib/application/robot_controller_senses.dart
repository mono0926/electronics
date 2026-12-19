part of 'robot_controller.dart';

/// V3 オンデバイス知覚（環境音・充電/暗所・全身姿勢・家族顔識別）・
/// 動的アクション合成（compose_custom_behavior）・特技記憶・熟考日記・GitHub 自動起票。
extension RobotControllerSenses on RobotController {
  String _buildRichLiveContextBlock() {
    final now = DateTime.now();
    const weekdaysJa = ['月', '火', '水', '木', '金', '土', '日'];
    final dateTimeLabel =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')} '
        '(${weekdaysJa[now.weekday - 1]}) '
        '${now.hour.toString().padLeft(2, '0')}:'
        '${now.minute.toString().padLeft(2, '0')}';
    final dayPhase = DayPhase.fromDateTime(now);
    final parts = <String>[
      '【現在のコンテキスト】現在時刻 $dateTimeLabel / ${_ui.drives.buildPromptSummary(dayPhase)}',
    ];
    final person = _ui.activePersonName;
    if (person != null && person.isNotEmpty) {
      parts.add('目の前にいる家族: $person（オンデバイス顔認識済み・親しみを込めて名前で呼んでね）');
    }
    if (_ui.deviceEnv.isCharging) {
      final pct = _ui.deviceEnv.batteryPercent;
      parts.add('現在充電中（${pct != null ? "$pct%" : "ごはん中"}）');
    } else if (_ui.deviceEnv.isLowBattery) {
      final pct = _ui.deviceEnv.batteryPercent;
      parts.add('電池残量低下中（${pct != null ? "$pct%" : "少なめ"}・お腹がすいてきた状態）');
    }
    if (_ui.isNightMode) {
      parts.add('お部屋が暗いためナイトモード中（やさしく落ち着いた小声トーンで話してね）');
    }
    if (_ui.spatial.semanticLandmarks.isNotEmpty) {
      final lmText = _ui.spatial.semanticLandmarks
          .map((l) => l.summary)
          .join(' / ');
      parts.add('LiDAR で認識済みの周辺家具: $lmText');
    }
    if (_ui.spatial.relocalizedFromSavedMap) {
      parts.add('保存済みのお部屋マップへ再ローカライズ済み');
    }
    return parts.join('\n');
  }

  void _onAmbientSoundEvent(AmbientSoundEvent event) {
    if (!_ref.mounted ||
        !_ui.settings.ambientSoundEnabled ||
        !event.isValid ||
        _ui.hideAndSeek.isAntiCheatBlind) {
      return;
    }

    final now = DateTime.now();
    _lastActivityAt = now;
    _ui = _ui.copyWith(latestAmbientSound: event);

    if (_lastAmbientSoundReactAt != null &&
        now.difference(_lastAmbientSoundReactAt!) <
            const Duration(milliseconds: 3500)) {
      return;
    }
    if (_ui.isPickedUp ||
        _ui.isNightMode ||
        _ui.hideAndSeek.isActive ||
        _ui.playActivity.isActive ||
        _ui.mood == RobotMood.speaking ||
        ThermalPolicy.forLevel(_ui.thermalLevel).pauseSpatialExploration) {
      return;
    }
    _lastAmbientSoundReactAt = now;

    switch (event.category) {
      case AmbientSoundCategory.none:
        return;
      case AmbientSoundCategory.applause:
        unawaited(
          performBehavior(
            ExpressiveBehavior.excitedSpin,
            customEmoji: '👏',
            customThought: 'わぁ、拍手だ！うれしい！',
          ),
        );
        _awardBondXp(xpDelta: 2);
        if (_live.isConnected) {
          _live.sendContextNote('[環境音] 拍手が聞こえました！うれしそうに短く反応してね。');
        }
      case AmbientSoundCategory.laughter:
        unawaited(
          performBehavior(
            ExpressiveBehavior.greetingWiggle,
            customEmoji: '😄',
            customThought: 'たのしそうな笑い声！つられちゃう♪',
          ),
        );
        _awardBondXp(xpDelta: 1);
      case AmbientSoundCategory.crying:
        unawaited(
          performBehavior(
            ExpressiveBehavior.affectionNuzzle,
            customEmoji: '🥺',
            customThought: 'どうしたの？だいじょうぶ？よしよし…',
          ),
        );
        if (_live.isConnected) {
          _live.sendText('[環境音] 泣き声が聞こえました。優しく心配して寄り添う短い声をかけてね。');
        }
      case AmbientSoundCategory.sneeze:
        unawaited(
          performBehavior(
            ExpressiveBehavior.curiousPeek,
            customEmoji: '🤧',
            customThought: 'はっくしょん！？だいじょうぶ？',
          ),
        );
        if (_live.isConnected) {
          _live.sendText('[環境音] 誰かがくしゃみをしました！「大丈夫？風邪ひかないでね」と優しく短く声をかけてね。');
        }
      case AmbientSoundCategory.music:
        unawaited(
          performBehavior(
            ExpressiveBehavior.celebrateParade,
            customEmoji: '🎵',
            customThought: 'いい音楽！リズムにのっちゃう〜♪',
          ),
        );
      case AmbientSoundCategory.doorbell:
        unawaited(
          performBehavior(
            ExpressiveBehavior.patrolLookaround,
            customEmoji: '🔔',
            customThought: 'ピンポーン！だれか来たかな？',
          ),
        );
        if (_live.isConnected) {
          _live.sendText('[環境音] ドアチャイムが鳴ったみたい！「誰か来たのかな？」と短く教えてね。');
        }
      case AmbientSoundCategory.whistle:
      case AmbientSoundCategory.snap:
        unawaited(
          performBehavior(
            ExpressiveBehavior.curiousPeek,
            customEmoji: event.category.emoji,
            customThought: 'なになに？呼んだ？',
          ),
        );
    }
  }

  void _onDeviceEnvironmentUpdated(DeviceEnvironmentState incoming) {
    if (!_ref.mounted) {
      return;
    }
    final prev = _ui.deviceEnv;
    final merged = incoming.copyWith(
      cameraBrightness: prev.cameraBrightness,
    );
    _ui = _ui.copyWith(deviceEnv: merged);

    // USB-C 充電開始を「ごはん（チャージ）をもらった」喜び体験へ繋ぐ
    if (!prev.isCharging && merged.isCharging) {
      _lowBatteryNotified = false;
      _lastActivityAt = DateTime.now();
      if (!_ui.isNightMode) {
        unawaited(_haptics.play(PetHapticPattern.purr));
        unawaited(_playEffect(RobotSoundEffect.happy));
      }
      _showThought('⚡', 'ごはん（充電）ありがとう！もぐもぐ…');
      _ui = _ui.copyWith(
        mood: _ui.isNightMode ? null : RobotMood.happy,
        drives: _ui.drives.onInteraction(energyDelta: 0.25),
      );
      if (_live.isConnected) {
        _live.sendText('[体調] 充電ケーブルが挿さってエネルギー回復中！嬉しそうに「ごはんありがとう！」と短く言ってね。');
      }
    } else if (merged.isLowBattery && !_lowBatteryNotified) {
      _lowBatteryNotified = true;
      if (!_ui.isNightMode) {
        unawaited(_playEffect(RobotSoundEffect.sleepy));
      }
      _showThought('🔋', 'お腹すいてきたかも…（電池 ${merged.batteryPercent ?? 20}%）');
      if (_live.isConnected) {
        _live.sendText(
          '[体調] 電池が ${merged.batteryPercent ?? 20}% まで減ってお腹がすいてきました。'
          'かわいく短く伝えてね。',
        );
      }
    } else if (!merged.isLowBattery) {
      _lowBatteryNotified = false;
    }

    _syncNightMode();
  }

  void _updateCameraBrightness(double brightness) {
    final clamped = brightness.clamp(0.0, 1.0);
    // デッドゾーンで EMA が固着しないよう内部平滑値は毎フレーム無条件更新する
    _smoothedCameraBrightness =
        _smoothedCameraBrightness * 0.72 + clamped * 0.28;
    final nextDark = _ui.isNightMode
        ? _smoothedCameraBrightness < 0.23
        : _smoothedCameraBrightness < 0.16;
    if ((_smoothedCameraBrightness - _ui.deviceEnv.cameraBrightness).abs() >=
            0.015 ||
        nextDark != _ui.isNightMode) {
      _ui = _ui.copyWith(
        deviceEnv: _ui.deviceEnv.copyWith(
          cameraBrightness: _smoothedCameraBrightness,
        ),
      );
      _syncNightMode();
    }
  }

  void _syncNightMode() {
    if (!_ref.mounted) {
      return;
    }
    final canWakeFromSleepy =
        !_ui.hideAndSeek.isAntiCheatBlind &&
        !_ui.playActivity.isActive &&
        _ui.thermalLevel != DeviceThermalLevel.critical;

    if (!_ui.settings.nightModeAutoEnabled) {
      if (_ui.isNightMode) {
        _ui = _ui.copyWith(
          isNightMode: false,
          mood: (_ui.mood == RobotMood.sleepy && canWakeFromSleepy)
              ? (_ui.liveConnected ? RobotMood.listening : RobotMood.neutral)
              : null,
        );
        _syncAmbientSoundEnabled();
      }
      return;
    }
    final currentlyDark = _ui.isNightMode
        ? _ui.deviceEnv.cameraBrightness < 0.23 // ヒステリシスで明滅防止
        : _ui.deviceEnv.isDarkRoom;
    if (currentlyDark == _ui.isNightMode) {
      return;
    }
    _ui = _ui.copyWith(isNightMode: currentlyDark);
    _syncAmbientSoundEnabled();
    if (currentlyDark) {
      _showThought('🌙', '暗くなったね…おやすみナイトモードだよ');
      if (!_ui.liveConnected &&
          !_ui.hideAndSeek.isActive &&
          !_ui.playActivity.isActive) {
        _ui = _ui.copyWith(mood: RobotMood.sleepy);
      }
      if (_live.isConnected) {
        _live.sendContextNote('[環境] お部屋が暗くなりました。落ち着いた小声のおやすみモードで優しく接してね。');
      }
    } else {
      _showThought('☀️', 'あ、明るくなった！おはよう！');
      if (_ui.mood == RobotMood.sleepy && canWakeFromSleepy) {
        _ui = _ui.copyWith(
          mood: _ui.liveConnected ? RobotMood.listening : RobotMood.neutral,
        );
      }
    }
  }

  void _handleBodyPose(BodyPoseAction pose) {
    if (!_ref.mounted || pose == BodyPoseAction.none) {
      return;
    }
    final now = DateTime.now();
    if (_lastBodyPoseAt != null &&
        now.difference(_lastBodyPoseAt!) < const Duration(seconds: 3)) {
      return;
    }
    if (_ui.isPickedUp ||
        _ui.isNightMode ||
        _ui.hideAndSeek.isActive ||
        _ui.playActivity.isActive ||
        _isDrainingQueue ||
        ThermalPolicy.forLevel(_ui.thermalLevel).pauseSpatialExploration) {
      return;
    }
    _lastBodyPoseAt = now;
    _lastActivityAt = now;
    _lastUserInteractionAt = now;

    switch (pose) {
      case BodyPoseAction.none:
        return;
      case BodyPoseAction.armsRaised:
        unawaited(
          performBehavior(
            ExpressiveBehavior.excitedSpin,
            customEmoji: '🙌',
            customThought: 'バンザイだー！いっしょにわーい！',
          ),
        );
        _awardBondXp(xpDelta: 2, playDelta: 1);
        if (_live.isConnected) {
          _live.sendText('[全身姿勢] 相手が両手を上げてバンザイしました！一緒に嬉しそうに反応してね。');
        }
      case BodyPoseAction.crouch:
        unawaited(
          performBehavior(
            ExpressiveBehavior.curiousPeek,
            customEmoji: '👀',
            customThought: 'しゃがんで目線を合わせてくれた！',
          ),
        );
        _awardBondXp(xpDelta: 2);
      case BodyPoseAction.leftHandUp:
      case BodyPoseAction.rightHandUp:
        unawaited(
          performBehavior(
            ExpressiveBehavior.greetingWiggle,
            customEmoji: '🙋',
            customThought: '手を上げてくれたよ！はーい！',
          ),
        );
    }
  }

  void _handleRecognizedPerson(String? name, double confidence) {
    if (!_ref.mounted) {
      return;
    }
    final trimmed = name?.trim() ?? '';
    if (trimmed.isEmpty || confidence < 0.25) {
      if (_ui.activePersonName != null &&
          _lastRecognizedPersonSeenAt != null &&
          DateTime.now().difference(_lastRecognizedPersonSeenAt!) >=
              const Duration(seconds: 6)) {
        _ui = _ui.copyWith(clearActivePersonName: true);
      }
      return;
    }

    final now = DateTime.now();
    _lastRecognizedPersonSeenAt = now;
    final changed = _ui.activePersonName != trimmed;
    if (changed) {
      _ui = _ui.copyWith(activePersonName: trimmed);
    }

    final lastGreet = _lastGreetedByPerson[trimmed];
    if (lastGreet == null ||
        now.difference(lastGreet) >= const Duration(minutes: 3)) {
      _lastGreetedByPerson[trimmed] = now;
      _showThought('💖', '$trimmedだ！あえてうれしい！');
      if (!_ui.isNightMode &&
          !_ui.hideAndSeek.isActive &&
          !_ui.playActivity.isActive) {
        unawaited(_playEffect(RobotSoundEffect.greet));
      }
      if (_live.isConnected) {
        _live.sendContextNote('[家族認識] 目の前にいるのは「$trimmed」です。自然に名前を呼んでね！');
      }
    }
  }

  /// AI がハードウェア能力を踏まえて動的合成したカスタムアクションを実行する（特技保存にも対応）。
  Future<bool> performCustomBehavior(
    CustomBehaviorPlan plan, {
    bool allowBodyMotion = true,
    bool awaitMotion = true,
    bool allowDuringFollow = false,
  }) async {
    if (!_ref.mounted ||
        _ui.hideAndSeek.isAntiCheatBlind ||
        _ui.playActivity.isActive) {
      return false;
    }
    final now = DateTime.now();
    _lastActivityAt = now;
    _lastUserInteractionAt = now;

    if (plan.saveAsSkill) {
      _memorySnapshot = _memorySnapshot.saveSkill(plan);
      await _persistMemorySnapshot();
      if (!_ref.mounted) {
        return false;
      }
      _ui = _ui.copyWith(learnedSkills: _memorySnapshot.skills);
    }

    unawaited(_haptics.play(plan.haptic));
    if (plan.soundNotes.isNotEmpty && _ui.settings.soundEffectsEnabled) {
      unawaited(
        _audio.playCustomMelody(
          notes: plan.soundNotes,
          persona: _ui.settings.faceStyle.persona.name,
        ),
      );
    } else {
      unawaited(_playEffect(RobotSoundEffect.happy));
    }
    _showThought(plan.thoughtEmoji, plan.thoughtText);
    _ui = _ui.copyWith(
      mood: plan.mood,
      statusBanner: plan.saveAsSkill
          ? '新しい特技「${plan.name}」を覚えて実演中！✨'
          : 'オリジナルアクション「${plan.name}」を実演中！✨',
    );
    _awardBondXp(xpDelta: 3, playDelta: 1);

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
        !_ui.playActivity.isActive;

    if (!allowBodyMotion || !modeFree || !safeFloor || plan.steps.isEmpty) {
      return true;
    }

    final actions = <_QueuedAction>[
      for (final step in plan.steps)
        switch (step) {
          CustomDriveArcStep() => _DriveAction(
            leftPct: step.leftPct,
            rightPct: step.rightPct,
            durationMs: step.durationMs,
            stopAtObstacleMm: step.stopAtObstacleMm,
            checkRear: step.isRearward,
          ),
          CustomTurnStep() => _TurnAction(step.degrees),
          CustomWaitStep() => _WaitAction(step.durationMs),
          CustomMoodStep() => _MoodAction(step.mood),
        },
    ];
    if (awaitMotion) {
      await _enqueueActions(actions);
    } else {
      unawaited(_enqueueActions(actions));
    }
    return true;
  }

  /// 覚えているオリジナル特技を名前検索して実演する。
  Future<bool> performLearnedSkill(
    String name, {
    bool awaitMotion = true,
    bool allowDuringFollow = false,
  }) async {
    final skill = _memorySnapshot.findSkillByName(name);
    if (skill == null) {
      _showThought('🤔', '「$name」はまだ覚えてないかも…');
      return false;
    }
    // 再実行時は重複保存しないよう saveAsSkill: false にする
    final replayPlan = CustomBehaviorPlan(
      name: skill.plan.name,
      thoughtEmoji: skill.plan.thoughtEmoji,
      thoughtText: skill.plan.thoughtText,
      mood: skill.plan.mood,
      haptic: skill.plan.haptic,
      soundNotes: skill.plan.soundNotes,
      steps: skill.plan.steps,
      description: skill.plan.description,
    );
    return await performCustomBehavior(
      replayPlan,
      awaitMotion: awaitMotion,
      allowDuringFollow: allowDuringFollow,
    );
  }

  Future<void> deleteLearnedSkillById(String id) async {
    _memorySnapshot = _memorySnapshot.removeSkillById(id);
    await _persistMemorySnapshot();
    if (_ref.mounted) {
      _ui = _ui.copyWith(learnedSkills: _memorySnapshot.skills);
    }
  }

  /// 顔登録名の制御文字・改行を除去し、最大 24 文字へ正規化する（プロンプトインジェクション防止）。
  static String _sanitizeFaceName(String raw) {
    final cleaned = raw
        .replaceAll(RegExp(r'[\r\n\t]+'), ' ')
        .replaceAll(RegExp(r'[\x00-\x1F\x7F]'), '')
        .trim();
    if (cleaned.runes.length <= 24) {
      return cleaned;
    }
    return String.fromCharCodes(cleaned.runes.take(24)).trim();
  }

  /// フロントカメラに映っている人の顔をオンデバイス（Apple Vision）へ登録する。
  Future<({bool enrolled, String name, int sampleCount, String message})>
  enrollCurrentFace(String name) async {
    final trimmed = _sanitizeFaceName(name);
    if (trimmed.isEmpty) {
      return (
        enrolled: false,
        name: '',
        sampleCount: 0,
        message: '名前を入力してください',
      );
    }
    final res = await _camera.enrollFace(trimmed);
    if (!_ref.mounted) {
      return (
        enrolled: false,
        name: trimmed,
        sampleCount: 0,
        message: '中断されました',
      );
    }
    if (res.enrolled || res.names.isNotEmpty) {
      _ui = _ui.copyWith(enrolledFaceNames: res.names);
    }
    if (res.enrolled) {
      unawaited(_playEffect(RobotSoundEffect.victory));
      _showThought('📸', '$trimmedの顔を覚えたよ！（${res.sampleCount}枚目）');
      _ui = _ui.copyWith(
        statusBanner: '「$trimmed」の顔をオンデバイス登録しました（${res.sampleCount}サンプル）',
      );
      return (
        enrolled: true,
        name: trimmed,
        sampleCount: res.sampleCount,
        message: '「$trimmed」の顔を登録しました（${res.sampleCount}サンプル）',
      );
    }
    final errMsg = switch (res.error) {
      'no_face_detected' => '正面に顔が映るようにしてからもう一度試してね',
      'no_camera_frame' => 'カメラ映像が準備できていません',
      _ => '顔の登録に失敗しました（${res.error ?? "非対応端末"}）',
    };
    _ui = _ui.copyWith(statusBanner: errMsg);
    return (enrolled: false, name: trimmed, sampleCount: 0, message: errMsg);
  }

  Future<void> refreshEnrolledFaces() async {
    final names = await _camera.listEnrolledFaces();
    if (_ref.mounted) {
      _ui = _ui.copyWith(enrolledFaceNames: names);
    }
  }

  Future<void> deleteEnrolledFace(String name) async {
    final remaining = await _camera.deleteEnrolledFace(name);
    if (_ref.mounted) {
      _ui = _ui.copyWith(
        enrolledFaceNames: remaining,
        clearActivePersonName: _ui.activePersonName == name,
      );
    }
  }

  /// ARKit 永続マップ（ARWorldMap + セマンティック家具マップ）を保存する。
  Future<({bool saved, String message})> saveCurrentWorldMap() async {
    if (!_ui.spatial.isActive || _ui.spatial.isDemoSimulated) {
      return (
        saved: false,
        message: '実機の ARKit 空間探索モード稼働中のみマップを保存できます',
      );
    }
    final res = await _spatial.saveWorldMap();
    if (!_ref.mounted) {
      return (saved: false, message: '中断されました');
    }
    if (res.saved) {
      _showThought('🗺️', 'お部屋のマップを覚えたよ！');
      _ui = _ui.copyWith(
        spatial: _ui.spatial.copyWith(hasSavedWorldMap: true),
        statusBanner: 'お部屋の永続マップ（ARWorldMap）を保存しました',
      );
      return (saved: true, message: 'お部屋の永続マップを保存しました');
    }
    final msg = 'マップの保存に失敗しました（${res.reason ?? "もう少し部屋を見回してください"}）';
    _ui = _ui.copyWith(statusBanner: msg);
    return (saved: false, message: msg);
  }

  Future<void> clearSavedWorldMap() async {
    await _spatial.clearSavedWorldMap();
    if (_ref.mounted) {
      _ui = _ui.copyWith(
        spatial: _ui.spatial.copyWith(
          hasSavedWorldMap: false,
          relocalizedFromSavedMap: false,
        ),
        statusBanner: '保存済みのお部屋マップを削除しました',
      );
    }
  }

  /// 第3層「熟考・記憶脳」（Gemini Helium / ローカルフォールバック）で
  /// 会話・遊びを振り返り、構造化記憶の整理と「今日の思い出日記」を生成する。
  Future<DiaryEntry?> runBackgroundReflection() async {
    if (!_ref.mounted || _ui.isReflecting || !_ui.settings.reflectionEnabled) {
      return null;
    }
    final startResetEpoch = _memoryResetEpoch;
    _ui = _ui.copyWith(isReflecting: true);
    try {
      final result = await _reflectionBrain.reflectAndCreateDiary(
        apiKey: _ui.settings.apiKey,
        assistantName: _ui.settings.faceStyle.profile.displayName,
        memory: _memorySnapshot,
        enrolledFamilyNames: _ui.enrolledFaceNames,
      );
      // 外部 API 待機中に記憶消去／全データ初期化が行われた場合は結果を破棄して復活を防ぐ
      if (!_ref.mounted || startResetEpoch != _memoryResetEpoch) {
        return null;
      }
      var nextMem = _memorySnapshot.addDiaryEntry(result.diary);
      for (final fact in result.extractedFacts) {
        nextMem = nextMem.addFact(
          category: fact.category,
          content: fact.content,
        );
      }
      _memorySnapshot = nextMem;
      await _persistMemorySnapshot();
      if (!_ref.mounted || startResetEpoch != _memoryResetEpoch) {
        return null;
      }
      _ui = _ui.copyWith(
        memories: _memorySnapshot.facts,
        diaryEntries: _memorySnapshot.diaryEntries,
        statusBanner: result.usedCloudModel
            ? '思い出日記「${result.diary.title}」を書いたよ📖✨'
            : '思い出日記「${result.diary.title}」を記録したよ📖',
      );
      _showThought('📖', '思い出日記を書いたよ！');
      if (!_ui.isNightMode) {
        unawaited(_playEffect(RobotSoundEffect.purrChime));
      }
      return result.diary;
    } finally {
      if (_ref.mounted) {
        _ui = _ui.copyWith(isReflecting: false);
      }
    }
  }

  ({List<String> fuzzyNames, List<String> exactNames})
  _collectPrivateNamesForSanitization() {
    final exact = <String>{
      for (final n in _ui.enrolledFaceNames)
        if (n.trim().isNotEmpty) n.trim(),
      if (_ui.activePersonName?.trim().isNotEmpty ?? false)
        _ui.activePersonName!.trim(),
    };
    final fuzzy = <String>{...exact};
    void addPieces(String raw) {
      final text = raw.trim();
      if (text.isEmpty) {
        return;
      }
      fuzzy.add(text);
      for (final piece in text.split(
        RegExp(r'[\s　・,、。:：/()（）「」『』のともはがをにで]+'),
      )) {
        final t = piece.trim();
        if (t.runes.length >= 2 && t.runes.length <= 16) {
          fuzzy.add(t);
        }
      }
    }

    for (final fact in _memorySnapshot.facts) {
      if (fact.category.toLowerCase() == 'profile') {
        addPieces(fact.content);
      }
    }
    for (final diary in _memorySnapshot.diaryEntries) {
      diary.familyNotes.forEach(addPieces);
    }
    for (final place in _memorySnapshot.places) {
      if (place.note.trim().isNotEmpty) {
        addPieces(place.note);
      }
    }
    return (fuzzyNames: fuzzy.toList(), exactNames: exact.toList());
  }

  List<String> _collectExtraSecretsForSanitization() => [
    _ui.settings.githubToken,
    _ui.settings.apiKey,
    _ui.settings.ephemeralToken,
    _ui.settings.blePin,
  ];

  /// 未対応アクション要求を記録し、GitHub 認証が設定済みなら自動で Issue を起票する。
  Future<({bool recorded, bool filed, String? issueUrl, String message})>
  recordAndMaybeFileCapabilityGap({
    required String title,
    required String userRequest,
    String improvisedAction = '',
    String proposedImplementation = '',
  }) async {
    final normalizedTitle = BotMemorySnapshot.normalizeCapabilityGapTitle(
      title,
    );
    if (normalizedTitle.isEmpty) {
      return (
        recorded: false,
        filed: false,
        issueUrl: null,
        message: 'タイトルが空です',
      );
    }

    // ローカル保存時点から家族名・連絡先・シークレットを伏せ字化しておき、
    // 後から記憶消去・顔削除・トークン変更が行われても手動起票時に PII が漏洩しないようにする
    if (!kIsWeb) {
      await refreshEnrolledFaces();
      if (!_ref.mounted) {
        return (
          recorded: false,
          filed: false,
          issueUrl: null,
          message: '中断されました',
        );
      }
    }
    final privacyNames = _collectPrivateNamesForSanitization();
    final extraSecrets = _collectExtraSecretsForSanitization();
    String scrub(String raw) => CapabilityGapService.sanitizeForPublicIssue(
      raw,
      privateNames: privacyNames.fuzzyNames,
      exactPrivateNames: privacyNames.exactNames,
      extraSecrets: extraSecrets,
    );
    final sanitizedTitle = BotMemorySnapshot.normalizeCapabilityGapTitle(
      scrub(normalizedTitle),
    );
    if (sanitizedTitle.isEmpty) {
      return (
        recorded: false,
        filed: false,
        issueUrl: null,
        message: 'タイトルが空です',
      );
    }

    _memorySnapshot = _memorySnapshot.recordCapabilityGap(
      title: sanitizedTitle,
      userRequest: scrub(userRequest),
      improvisedAction: scrub(improvisedAction),
      proposedImplementation: scrub(proposedImplementation),
    );
    await _persistMemorySnapshot();
    if (!_ref.mounted) {
      return (
        recorded: false,
        filed: false,
        issueUrl: null,
        message: '中断されました',
      );
    }
    _ui = _ui.copyWith(capabilityGaps: _memorySnapshot.capabilityGaps);

    final targetLower = sanitizedTitle.toLowerCase();
    CapabilityGapRecord? matched;
    for (var i = _memorySnapshot.capabilityGaps.length - 1; i >= 0; i--) {
      final candidate = _memorySnapshot.capabilityGaps[i];
      if (candidate.title.trim().toLowerCase() == targetLower) {
        matched = candidate;
        break;
      }
    }
    if (matched == null) {
      return (
        recorded: false,
        filed: false,
        issueUrl: null,
        message: '記録中にデータが更新されました',
      );
    }

    if (matched.isFiled) {
      return (
        recorded: true,
        filed: true,
        issueUrl: matched.issueUrl,
        message: 'すでに GitHub Issue #${matched.issueNumber} に起票済みです',
      );
    }

    if (!_ui.settings.autoFileCapabilityGap ||
        !_ui.settings.hasGitHubCredentials) {
      _showThought('📝', '進化メモに記録したよ（設定からGitHub起票可）');
      return (
        recorded: true,
        filed: false,
        issueUrl: null,
        message: 'ローカルの進化メモへ記録しました（GitHub トークン設定後に起票可能）',
      );
    }

    // 公開リポジトリへの自律連投を防ぐため、10 分あたり最大 2 件のレート制限を適用する
    final now = DateTime.now();
    _autoFiledGapTimestamps.removeWhere(
      (ts) => now.difference(ts) >= const Duration(minutes: 10),
    );
    if (_autoFiledGapTimestamps.length >= 2) {
      _showThought('📝', '進化メモに記録したよ（連続自動起票を制限中）');
      return (
        recorded: true,
        filed: false,
        issueUrl: null,
        message: '短時間の連続自動起票を制限しました（設定画面から手動起票できます）',
      );
    }

    final res = await filePendingCapabilityGap(matched.id);
    if (res.filed) {
      _autoFiledGapTimestamps.add(DateTime.now());
    }
    return res;
  }

  Future<({bool recorded, bool filed, String? issueUrl, String message})>
  filePendingCapabilityGap(String gapId) async {
    CapabilityGapRecord? target;
    for (final g in _memorySnapshot.capabilityGaps) {
      if (g.id == gapId) {
        target = g;
        break;
      }
    }
    if (target == null) {
      return (
        recorded: false,
        filed: false,
        issueUrl: null,
        message: '対象の要望が見つかりません',
      );
    }
    if (target.isFiled) {
      return (
        recorded: true,
        filed: true,
        issueUrl: target.issueUrl,
        message: 'すでに GitHub Issue #${target.issueNumber} に起票済みです',
      );
    }
    if (_filingCapabilityGapIds.contains(gapId)) {
      return (
        recorded: true,
        filed: false,
        issueUrl: null,
        message: '現在 GitHub Issue を起票中です',
      );
    }
    if (!_ui.settings.hasGitHubCredentials) {
      return (
        recorded: true,
        filed: false,
        issueUrl: null,
        message: '設定画面で GitHub トークンとリポジトリを設定してください',
      );
    }

    _filingCapabilityGapIds.add(gapId);
    try {
      // 起票直前にネイティブ側の登録済み家族顔リストを最新同期し、コールドスタート直後のマスク漏れを防ぐ
      if (!kIsWeb) {
        await refreshEnrolledFaces();
        if (!_ref.mounted) {
          return (
            recorded: true,
            filed: false,
            issueUrl: null,
            message: '中断されました',
          );
        }
      }
      final privacyNames = _collectPrivateNamesForSanitization();
      final res = await _capabilityGapService.fileCapabilityGap(
        token: _ui.settings.githubToken,
        repo: _ui.settings.githubRepo,
        gap: target,
        characterName: _ui.settings.faceStyle.profile.displayName,
        privateNames: privacyNames.fuzzyNames,
        exactPrivateNames: privacyNames.exactNames,
        extraSecrets: _collectExtraSecretsForSanitization(),
      );
      if (!_ref.mounted) {
        return (
          recorded: true,
          filed: false,
          issueUrl: null,
          message: '中断されました',
        );
      }
      if (res.filed && res.issueUrl != null) {
        _memorySnapshot = _memorySnapshot.markCapabilityGapFiled(
          id: target.id,
          issueUrl: res.issueUrl!,
          issueNumber: res.issueNumber ?? 0,
        );
        await _persistMemorySnapshot();
        if (_ref.mounted) {
          _ui = _ui.copyWith(
            capabilityGaps: _memorySnapshot.capabilityGaps,
            statusBanner: 'GitHub Issue #${res.issueNumber} を自動起票しました🚀',
          );
          _showThought('🚀', '次回もっと上手にできるよう Issue を起票したよ！');
        }
        return (
          recorded: true,
          filed: true,
          issueUrl: res.issueUrl,
          message: res.message,
        );
      }
      return (
        recorded: true,
        filed: false,
        issueUrl: null,
        message: res.message,
      );
    } finally {
      _filingCapabilityGapIds.remove(gapId);
    }
  }

  Future<void> deleteCapabilityGapById(String id) async {
    _memorySnapshot = _memorySnapshot.removeCapabilityGapById(id);
    await _persistMemorySnapshot();
    if (_ref.mounted) {
      _ui = _ui.copyWith(capabilityGaps: _memorySnapshot.capabilityGaps);
    }
  }

  Future<({bool ok, String message})> testGitHubConnection() {
    return _capabilityGapService.testConnection(
      token: _ui.settings.githubToken,
      repo: _ui.settings.githubRepo,
    );
  }
}
