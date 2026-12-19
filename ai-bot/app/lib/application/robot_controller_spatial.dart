part of 'robot_controller.dart';

/// サーマル適応制御・2x 望遠スポット撮影・ARKit LiDAR SLAM / A* 自律ナビ制御。
extension RobotControllerSpatial on RobotController {
  /// 背面 2x 望遠（または探索時 ARKit 高精細フレーム）をスポット撮影して Live へ送信・プレビュー返却する。
  Future<({Uint8List jpeg, bool opticalTelephoto, String source})?>
  captureInspectDetailPreview({bool autoTurn180 = false}) async {
    if (!_ref.mounted ||
        _ui.hideAndSeek.isAntiCheatBlind ||
        ThermalPolicy.forLevel(_ui.thermalLevel).pauseSpatialExploration) {
      return null;
    }
    if (_ui.spatial.isActive && !_ui.spatial.isDemoSimulated) {
      final jpeg = await _spatial.captureAnnotatedJpeg(
        waypoints: _ui.spatial.candidateWaypoints,
        quality: 0.85,
      );
      if (jpeg == null || !_ref.mounted) {
        return null;
      }
      if (_live.isConnected) {
        _live.sendVideoFrameJpeg(jpeg);
      }
      return (jpeg: jpeg, opticalTelephoto: false, source: 'arkit_spatial');
    }
    if (autoTurn180) {
      await turnByDegrees(180);
      if (!_ref.mounted) {
        return null;
      }
    }
    final res = await _camera.captureTelephotoJpeg();
    if (res == null || !_ref.mounted) {
      return null;
    }
    if (_live.isConnected) {
      _live.sendVideoFrameJpeg(res.jpeg);
    }
    return (
      jpeg: res.jpeg,
      opticalTelephoto: res.opticalTelephoto,
      source: res.opticalTelephoto ? 'telephoto_2x' : 'digital_zoom_2x',
    );
  }

  Future<bool> inspectDetail({bool autoTurn180 = false}) async =>
      (await captureInspectDetailPreview(autoTurn180: autoTurn180)) != null;

  Future<void> _enqueueThermalChange(
    DeviceThermalLevel level, {
    bool allowCameraRestart = true,
  }) {
    _lastQueuedThermalLevel = level;
    final myEpoch = ++_thermalEpoch;
    return _thermalQueue = _thermalQueue.then((_) async {
      if (!_ref.mounted || myEpoch != _thermalEpoch) {
        return;
      }
      await _applyThermalChange(
        level,
        myEpoch: myEpoch,
        allowCameraRestart: allowCameraRestart,
      );
    });
  }

  bool _canRestartDualCamera({required bool allowCameraRestart}) =>
      allowCameraRestart &&
      _cameraStartedOnce &&
      !kIsWeb &&
      !_ui.spatial.isActive &&
      _ui.settings.dualCameraEnabled;

  Future<void> _applyThermalChange(
    DeviceThermalLevel level, {
    required int myEpoch,
    required bool allowCameraRestart,
  }) async {
    if (!_ref.mounted || myEpoch != _thermalEpoch) {
      return;
    }
    final prev = _ui.thermalLevel;
    _ui = _ui.copyWith(thermalLevel: level);
    final profile = ThermalPolicy.forLevel(level);
    if (!kIsWeb) {
      unawaited(
        _camera.setVisionThrottle(
          minIntervalSec: profile.visionMinIntervalSec,
        ),
      );
      unawaited(
        _spatial.setThrottle(
          eventIntervalSec: profile.spatialEventIntervalSec,
          gridIntervalSec: profile.spatialGridIntervalSec,
        ),
      );
      _syncAmbientSoundEnabled();
    }
    if (_ui.liveConnected && prev != level) {
      _restartLiveVideoTimer();
    }

    final shouldForceSingle = profile.forceSingleCamera;
    final wasForcedSingle = _thermalForcedSingleCam;
    if (shouldForceSingle) {
      _thermalForcedSingleCam = true;
    }

    if (profile.pauseSpatialExploration && _ui.hideAndSeek.isActive) {
      _cancelHideAndSeekSync(stopSpatial: false);
      _ui = _ui.copyWith(hideAndSeek: const HideAndSeekState());
    }
    if (profile.pauseSpatialExploration && _ui.playActivity.isActive) {
      _cancelPlayActivityTimers();
      _ui = _ui.copyWith(playActivity: const PlayActivityState());
    }
    var restartedCameraBySpatialStop = false;
    if (profile.pauseSpatialExploration &&
        (_ui.spatial.isActive || _isStartingSpatial)) {
      restartedCameraBySpatialStop = !_ui.spatial.isDemoSimulated && !kIsWeb;
      await stopSpatialExploration();
      if (!_ref.mounted || myEpoch != _thermalEpoch) {
        return;
      }
    }

    if (shouldForceSingle) {
      // 熱保護 critical 時は走行・追従も停止して安全に冷却休止させる
      _cancelQueuedActions();
      _cancelSpatialNavigation();
      await sendMotor(0, 0);
      if (!_ref.mounted || myEpoch != _thermalEpoch) {
        return;
      }
      final charProfile = _ui.settings.faceStyle.profile;
      if (!wasForcedSingle &&
          !restartedCameraBySpatialStop &&
          _canRestartDualCamera(allowCameraRestart: allowCameraRestart)) {
        await _startCameraIfPermitted(_ui.settings);
        if (!_ref.mounted || myEpoch != _thermalEpoch) {
          return;
        }
      }
      _ui = _ui.copyWith(
        followMode: FollowMode.off,
        isSearchingTarget: false,
        mood: _ui.liveConnected ? null : RobotMood.sleepy,
        statusBanner: charProfile.thermalRestBanner,
      );
      if (_live.isConnected && !_thermalCriticalCueSent) {
        _thermalCriticalCueSent = true;
        _live.sendText(charProfile.thermalRestLiveCue);
      }
      unawaited(_syncWakeWordListening());
      return;
    }

    if (level == DeviceThermalLevel.nominal ||
        level == DeviceThermalLevel.fair) {
      _thermalCriticalCueSent = false;
      if (_thermalForcedSingleCam) {
        _thermalForcedSingleCam = false;
        if (_canRestartDualCamera(allowCameraRestart: allowCameraRestart)) {
          await _startCameraIfPermitted(_ui.settings);
          if (!_ref.mounted || myEpoch != _thermalEpoch) {
            return;
          }
        }
        if (!_ui.liveConnected) {
          _ui = _ui.copyWith(
            mood: RobotMood.neutral,
            statusBanner: _defaultBanner(_ui.settings),
          );
        }
      }
    }
    unawaited(_syncWakeWordListening());
  }

  void _onSpatialUpdated(ArkitSpatialUpdate update) {
    if (!_ref.mounted ||
        !_ui.spatial.isActive ||
        _ui.spatial.isDemoSimulated) {
      return;
    }
    final grid = update.grid ?? _latestSpatialGrid;
    if (update.grid != null) {
      _latestSpatialGrid = update.grid;
    }
    final lastWpPose = _lastWaypointCalcPose;
    final poseMovedEnough =
        lastWpPose == null ||
        update.pose.distanceTo(lastWpPose.x, lastWpPose.z) >= 0.08 ||
        PathPlanner.normalizeAngleRad(
              update.pose.rearYawRad - lastWpPose.rearYawRad,
            ).abs() >=
            0.175;
    final shouldRecomputeWaypoints =
        grid != null &&
        update.pose.trackingState != SpatialTrackingState.notAvailable &&
        (update.gridUpdated ||
            poseMovedEnough ||
            _ui.spatial.candidateWaypoints.isEmpty);
    final waypoints = shouldRecomputeWaypoints
        ? () {
            _lastWaypointCalcPose = update.pose;
            return grid.generateCandidateWaypoints(update.pose);
          }()
        : _ui.spatial.candidateWaypoints;
    final landmarks =
        grid != null &&
            (update.gridUpdated || _ui.spatial.semanticLandmarks.isEmpty)
        ? grid.extractLandmarks()
        : _ui.spatial.semanticLandmarks;
    _ui = _ui.copyWith(
      spatial: _ui.spatial.copyWith(
        lidarMeshActive: update.pose.lidarMeshActive,
        meshClassificationActive: update.meshClassificationActive,
        worldMappingStatus: update.worldMappingStatus,
        relocalizedFromSavedMap: update.relocalizedFromSavedMap,
        hasSavedWorldMap: update.hasSavedWorldMap,
        semanticLandmarks: landmarks,
        pose: update.pose,
        grid: grid,
        candidateWaypoints: waypoints,
        meshAnchorCount: update.meshAnchorCount,
      ),
    );
    if (_ui.hideAndSeek.phase == HideAndSeekPhase.searching &&
        (update.faceDetected || update.personDetected)) {
      _handleHideAndSeekVision(
        faceDetected: update.faceDetected,
        personDetected: update.personDetected,
        faceWidth: update.faceWidth > 0 ? update.faceWidth : update.targetWidth,
        personHeight: update.personHeight > 0
            ? update.personHeight
            : update.targetHeight,
        seenFromRear: true,
        recognizedPersonName: update.recognizedPersonName,
      );
    }
  }

  /// ARKit + LiDAR 空間マップ探索モードを開始する（MultiCam とは排他切替）。
  Future<bool> startSpatialExploration({
    bool autoTurn180 = true,
    bool updateStatusBanner = true,
    bool preserveHideAndSeek = false,
  }) async {
    if (!_ref.mounted) {
      return false;
    }
    if (_ui.spatial.isActive) {
      return true;
    }
    if (ThermalPolicy.forLevel(_ui.thermalLevel).pauseSpatialExploration) {
      _ui = _ui.copyWith(
        statusBanner: _ui.settings.faceStyle.profile.thermalRestBanner,
      );
      return false;
    }
    if (_isStartingSpatial) {
      return false;
    }
    _isStartingSpatial = true;
    final mySpatialEpoch = ++_spatialEpoch;
    try {
      _cancelQueuedActions();
      _cancelSpatialNavigation();
      if (!preserveHideAndSeek && _ui.hideAndSeek.isActive) {
        await stopHideAndSeek();
        if (!_ref.mounted || mySpatialEpoch != _spatialEpoch) {
          return false;
        }
      }
      if (_ui.playActivity.isActive) {
        await stopPlayActivity();
        if (!_ref.mounted || mySpatialEpoch != _spatialEpoch) {
          return false;
        }
      }
      if (_ui.followMode != FollowMode.off) {
        _ui = _ui.copyWith(
          followMode: FollowMode.off,
          isSearchingTarget: false,
        );
      }

      final supported = !kIsWeb && await _spatial.isSupported();
      if (!_ref.mounted || mySpatialEpoch != _spatialEpoch) {
        return false;
      }

      if (supported) {
        await _camera.stop();
        if (!_ref.mounted || mySpatialEpoch != _spatialEpoch) {
          if (_ref.mounted && !_ui.spatial.isActive) {
            await _startCameraIfPermitted(_ui.settings);
          }
          return false;
        }
        _ui = _ui.copyWith(face: FaceDetectionResult.none);
        final started = await _spatial.start();
        if (!_ref.mounted || mySpatialEpoch != _spatialEpoch) {
          if (started.started && !kIsWeb) {
            await _spatial.stop();
          }
          if (_ref.mounted && !_ui.spatial.isActive) {
            await _startCameraIfPermitted(_ui.settings);
          }
          return false;
        }
        if (!started.started) {
          await _startCameraIfPermitted(_ui.settings);
          _ui = _ui.copyWith(
            statusBanner: 'ARKit 空間マップの起動に失敗しました',
          );
          return false;
        }
        final initGrid = OccupancyGrid.empty();
        _latestSpatialGrid = initGrid;
        _lastWaypointCalcPose = null;
        _ui = _ui.copyWith(
          mood: RobotMood.curious,
          spatial: _ui.spatial.copyWith(
            isActive: true,
            isSupported: true,
            isDemoSimulated: false,
            lidarMeshActive: started.lidarMeshActive,
            meshClassificationActive: started.meshClassificationActive,
            // 破損バンドル自動削除時に古い true が残留して goToSavedPlace が 4 秒ハングしないよう実状態を反映
            hasSavedWorldMap: started.loadedSavedMap,
            relocalizedFromSavedMap: false,
            semanticLandmarks: const [],
            pose: SpatialPose(
              lidarMeshActive: started.lidarMeshActive,
            ),
            grid: initGrid,
            plannedPath: const [],
            candidateWaypoints: const [],
            clearGoal: true,
            isNavigating: false,
            meshAnchorCount: 0,
          ),
          statusBanner: updateStatusBanner
              ? (started.loadedSavedMap
                    ? '保存済みマップを再ローカライズ中（LiDAR SLAM）...'
                    : (started.meshClassificationActive
                          ? 'LiDAR 家具意味認識 SLAM 稼働中'
                          : (started.lidarMeshActive
                                ? 'ARKit LiDAR 空間探索モード稼働中'
                                : 'ARKit 空間探索モード稼働中')))
              : null,
        );
        _restartLiveVideoTimer();
        if (autoTurn180) {
          unawaited(_enqueueActions([const _TurnAction(180)]));
        }
        return true;
      }

      if (_ui.settings.demoMode) {
        final demoGrid = OccupancyGrid.demoLivingRoom();
        _latestSpatialGrid = demoGrid;
        final frontYaw = autoTurn180 ? math.pi : 0.0;
        final rearYaw = PathPlanner.normalizeAngleRad(frontYaw + math.pi);
        final demoPose = SpatialPose(
          frontYawRad: frontYaw,
          rearYawRad: rearYaw,
          trackingState: SpatialTrackingState.normal,
        );
        final waypoints = demoGrid.generateCandidateWaypoints(demoPose);
        final demoLandmarks = demoGrid.extractLandmarks();
        _ui = _ui.copyWith(
          mood: RobotMood.curious,
          spatial: _ui.spatial.copyWith(
            isActive: true,
            isDemoSimulated: true,
            lidarMeshActive: false,
            meshClassificationActive: true,
            semanticLandmarks: demoLandmarks,
            pose: demoPose,
            grid: demoGrid,
            plannedPath: const [],
            candidateWaypoints: waypoints,
            clearGoal: true,
            isNavigating: false,
            meshAnchorCount: 0,
          ),
          statusBanner: updateStatusBanner
              ? 'デモ空間探索モード稼働中（マップタップで自律移動テスト可）'
              : null,
        );
        _restartLiveVideoTimer();
        return true;
      }

      if (updateStatusBanner) {
        _ui = _ui.copyWith(
          statusBanner: 'この端末は ARKit 空間認識に非対応です（デモモードで試行可）',
        );
      }
      return false;
    } finally {
      _isStartingSpatial = false;
    }
  }

  /// 空間マップ探索モードを終了し、通常の前背面 2 眼カメラへ復帰する。
  Future<void> stopSpatialExploration({
    bool autoTurnBack = false,
    bool updateStatusBanner = true,
    bool preserveHideAndSeek = false,
  }) async {
    final mySpatialEpoch = ++_spatialEpoch;
    if (!preserveHideAndSeek && _ui.hideAndSeek.isActive) {
      _cancelHideAndSeekSync(stopSpatial: false);
      _ui = _ui.copyWith(hideAndSeek: const HideAndSeekState());
    }
    _cancelQueuedActions();
    _cancelSpatialNavigation();
    await sendMotor(0, 0);
    if (!_ref.mounted || mySpatialEpoch != _spatialEpoch) {
      return;
    }
    _latestSpatialGrid = null;
    _lastWaypointCalcPose = null;
    final wasActive = _ui.spatial.isActive || _isStartingSpatial;
    final wasDemoSim = _ui.spatial.isDemoSimulated;
    final mappingStatus = _ui.spatial.worldMappingStatus;
    final hasSavedBefore = _ui.spatial.hasSavedWorldMap;
    final relocalized = _ui.spatial.relocalizedFromSavedMap;
    var autoSavedWorldMap = hasSavedBefore;
    if (wasActive &&
        !wasDemoSim &&
        !kIsWeb &&
        (!hasSavedBefore || relocalized) &&
        (mappingStatus == WorldMappingStatus.mapped ||
            mappingStatus == WorldMappingStatus.extending)) {
      final savedRes = await _spatial.saveWorldMap();
      if (!_ref.mounted || mySpatialEpoch != _spatialEpoch) {
        return;
      }
      if (savedRes.saved) {
        autoSavedWorldMap = true;
      }
    }
    _ui = _ui.copyWith(
      mood: updateStatusBanner
          ? (_ui.liveConnected ? RobotMood.listening : RobotMood.neutral)
          : null,
      face: FaceDetectionResult.none,
      spatial: _ui.spatial.copyWith(
        isActive: false,
        isDemoSimulated: false,
        lidarMeshActive: false,
        meshClassificationActive: false,
        hasSavedWorldMap: autoSavedWorldMap,
        relocalizedFromSavedMap: false,
        worldMappingStatus: WorldMappingStatus.notAvailable,
        semanticLandmarks: const [],
        pose: SpatialPose.origin,
        plannedPath: const [],
        candidateWaypoints: const [],
        clearGoal: true,
        isNavigating: false,
        meshAnchorCount: 0,
      ),
      statusBanner: updateStatusBanner
          ? (_ui.liveConnected
                ? _connectedBanner(_ui.settings)
                : _defaultBanner(_ui.settings))
          : null,
    );
    _restartLiveVideoTimer();
    if (wasActive && !wasDemoSim && !kIsWeb) {
      await _spatial.stop();
      if (!_ref.mounted || mySpatialEpoch != _spatialEpoch) {
        return;
      }
      await _startCameraIfPermitted(_ui.settings);
    }
    if (wasActive &&
        autoTurnBack &&
        _ref.mounted &&
        mySpatialEpoch == _spatialEpoch) {
      unawaited(_enqueueActions([const _TurnAction(180)]));
    }
  }

  /// 映像上に重畳表示されている候補番号 [waypointId] へ A* ナビゲーションする。
  Future<bool> navigateToWaypoint(int waypointId) async {
    if (!_ui.spatial.isActive) {
      return false;
    }
    SpatialWaypoint? match;
    for (final w in _ui.spatial.candidateWaypoints) {
      if (w.id == waypointId) {
        match = w;
        break;
      }
    }
    if (match == null) {
      _ui = _ui.copyWith(
        statusBanner: '経由点 [$waypointId] が現在の視野内に見つかりません',
      );
      return false;
    }
    final ok = await navigateToWorldPoint(
      match.x,
      match.z,
      label: '経由点 [$waypointId]',
    );
    return ok;
  }

  /// 探索開始時のホーム原点 `(0, 0)` へ A* 経路で帰還する。
  Future<bool> returnHome() {
    if (!_ui.spatial.isActive) {
      return Future<bool>.syncValue(false);
    }
    return navigateToWorldPoint(0, 0, label: 'ホーム原点 (0, 0)');
  }

  /// ARKit 空間マップをリセットし、家具移動等で残った古い占有セルをクリアする。
  Future<void> resetSpatialMap() async {
    _cancelSpatialNavigation();
    await sendMotor(0, 0);
    if (!_ui.spatial.isActive) {
      return;
    }
    final nextGrid = _ui.spatial.isDemoSimulated
        ? OccupancyGrid.demoLivingRoom()
        : OccupancyGrid.empty();
    _latestSpatialGrid = nextGrid;
    _lastWaypointCalcPose = null;
    if (!_ui.spatial.isDemoSimulated && !kIsWeb) {
      await _spatial.resetMap();
    }
    if (!_ref.mounted) {
      return;
    }
    _ui = _ui.copyWith(
      spatial: _ui.spatial.copyWith(
        grid: nextGrid,
        semanticLandmarks: _ui.spatial.isDemoSimulated
            ? nextGrid.extractLandmarks()
            : const [],
        plannedPath: const [],
        candidateWaypoints: const [],
        clearGoal: true,
        isNavigating: false,
      ),
      statusBanner: '空間マップをリセットしました',
    );
  }

  /// ワールド XZ 座標 `(x, z)` へ A* 経路を計画し 20Hz P 制御で自律移動する。
  Future<bool> navigateToWorldPoint(
    double x,
    double z, {
    String? label,
    bool manageUiFeedback = true,
    Completer<bool>? completion,
  }) async {
    if (!_ref.mounted ||
        _ui.isPickedUp ||
        _ui.telemetry.isCliffBlocked ||
        _ui.telemetry.isEstopActive) {
      if (completion != null && !completion.isCompleted) {
        completion.complete(false);
      }
      return false;
    }
    if (!_ui.spatial.isActive) {
      final started = await startSpatialExploration(
        autoTurn180: false,
        updateStatusBanner: manageUiFeedback,
      );
      if (!started ||
          !_ref.mounted ||
          _ui.isPickedUp ||
          _ui.telemetry.isCliffBlocked ||
          _ui.telemetry.isEstopActive) {
        if (completion != null && !completion.isCompleted) {
          completion.complete(false);
        }
        return false;
      }
    }
    _cancelQueuedActions();
    final epoch = ++_navEpoch;
    _completeActiveNav(false);
    final grid = _ui.spatial.grid ?? OccupancyGrid.empty();
    final pose = _ui.spatial.pose;
    final goal = SpatialPoint(x, z);
    final path = PathPlanner.findPath(
      grid,
      start: SpatialPoint(pose.x, pose.z),
      goal: goal,
    );
    if (path.isEmpty) {
      _isNavigating = false;
      await sendMotor(0, 0);
      if (!_ref.mounted) {
        if (completion != null && !completion.isCompleted) {
          completion.complete(false);
        }
        return false;
      }
      _ui = _ui.copyWith(
        mood: manageUiFeedback ? RobotMood.surprised : null,
        spatial: _ui.spatial.copyWith(
          isNavigating: false,
          plannedPath: const [],
          clearGoal: true,
        ),
        statusBanner: manageUiFeedback
            ? '${label ?? "指定地点"} への安全な経路が見つかりませんでした'
            : null,
      );
      if (completion != null && !completion.isCompleted) {
        completion.complete(false);
      }
      return false;
    }

    _activeNavCompleter = completion;
    _isNavigating = true;
    _ui = _ui.copyWith(
      mood: manageUiFeedback ? RobotMood.curious : null,
      spatial: _ui.spatial.copyWith(
        plannedPath: path,
        activeGoal: goal,
        isNavigating: true,
      ),
      statusBanner: manageUiFeedback
          ? '${label ?? "目的地"} へ A* ナビ開始 (${path.length}点)...'
          : null,
    );
    unawaited(
      _followPlannedPath(
        epoch,
        goal,
        path,
        label: label,
        manageUiFeedback: manageUiFeedback,
      ),
    );
    return true;
  }

  /// かくれんぼ探索用: A* 経路追従の到着（または中断）を完了まで待機する。
  Future<bool> _navigateToWorldPointAndAwait(
    double x,
    double z, {
    String? label,
  }) async {
    final completer = Completer<bool>();
    final started = await navigateToWorldPoint(
      x,
      z,
      label: label,
      manageUiFeedback: false,
      completion: completer,
    );
    if (!started) {
      return false;
    }
    return await completer.future;
  }

  void _completeActiveNav(bool arrived) {
    final c = _activeNavCompleter;
    _activeNavCompleter = null;
    if (c != null && !c.isCompleted) {
      c.complete(arrived);
    }
  }

  void _cancelSpatialNavigation() {
    _navEpoch++;
    _isNavigating = false;
    _velocityRamper.emergencyStop();
    _completeActiveNav(false);
    if (_ui.spatial.isNavigating ||
        _ui.spatial.plannedPath.isNotEmpty ||
        _ui.spatial.activeGoal != null) {
      _ui = _ui.copyWith(
        spatial: _ui.spatial.copyWith(
          isNavigating: false,
          plannedPath: const [],
          clearGoal: true,
        ),
      );
    }
  }

  Future<void> _followPlannedPath(
    int epoch,
    SpatialPoint goal,
    List<SpatialPoint> initialPath, {
    String? label,
    bool manageUiFeedback = true,
  }) async {
    const stepMs = 50;
    const dt = stepMs / 1000.0;
    const maxNavTicks = 900; // 45 秒上限タイムアウト
    const stallWindowTicks = 60; // 3.0 秒間移動なしならスタック検知
    var path = initialPath;
    var wpIdx = 0;
    var replanCount = 0;
    var blockedTicks = 0;
    var trackingLostTicks = 0;
    var totalTicks = 0;
    var stallTicks = 0;
    var stallRefPose = _ui.spatial.pose;
    var arrived = false;
    var abortReason = '';

    while (epoch == _navEpoch &&
        _isNavigating &&
        _ref.mounted &&
        _ui.spatial.isActive) {
      if (wpIdx >= path.length) {
        arrived = true;
        break;
      }
      totalTicks++;
      if (totalTicks > maxNavTicks) {
        abortReason = 'タイムアウト';
        break;
      }

      if (_ui.spatial.isDemoSimulated && !_ui.settings.demoMode) {
        await sendMotor(0, 0);
        abortReason = '実機モード切替';
        break;
      }
      final pose = _ui.spatial.pose;
      if (!_ui.spatial.isDemoSimulated &&
          pose.trackingState != SpatialTrackingState.normal) {
        await sendMotor(0, 0);
        trackingLostTicks++;
        if (trackingLostTicks >= 40) {
          abortReason = 'トラッキング低下';
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: stepMs));
        continue;
      }
      trackingLostTicks = 0;

      // 持ち上げ・ファーム側の崖・ESTOP 作動時はフェイルクローズで即時停止する
      if (_ui.isPickedUp ||
          _ui.telemetry.isCliffBlocked ||
          _ui.telemetry.isEstopActive) {
        await sendMotor(0, 0);
        abortReason = _ui.isPickedUp ? '持ち上げ検知' : '段差または緊急停止';
        break;
      }

      // Pure Pursuit 曲線追従：経由点ごとの一時停止を避け滑らかなカーブ走行を実現
      final remainingPath = path.sublist(wpIdx);
      final res = PathPlanner.computePurePursuitCommand(
        pose: pose,
        path: remainingPath,
        maxSpeedPct: _ui.settings.maxSpeedPercent,
        rearDistanceMm: _effectiveRearDistanceMm,
        frontDistanceMm: _effectiveFrontDistanceMm,
        rearLeftMm: _ui.face.hasRearLidarDepth
            ? _ui.face.rearDepthLeftMm
            : 0xFFFF,
        rearCenterMm: _ui.face.hasRearLidarDepth
            ? _ui.face.rearDepthCenterMm
            : 0xFFFF,
        rearRightMm: _ui.face.hasRearLidarDepth
            ? _ui.face.rearDepthRightMm
            : 0xFFFF,
        leadingSensorHealthy:
            _ui.spatial.isDemoSimulated || _rearSensorHealthy,
      );

      // 通過済みの中間経由点を線分射影＋到達半径で単調前進させてコーナーでの立ち往生を防ぐ
      wpIdx = PathPlanner.advancePathIndex(
        pose: pose,
        path: path,
        currentIdx: wpIdx,
      );

      if (res.arrived) {
        arrived = true;
        break;
      }

      final firmwareBlocked = _ui.telemetry.isRearBlocked;
      final isLinearDrive = (res.command.leftPct + res.command.rightPct) != 0;
      if (isLinearDrive && !_ui.spatial.isDemoSimulated) {
        if (pose.distanceTo(stallRefPose.x, stallRefPose.z) >= 0.04) {
          stallRefPose = pose;
          stallTicks = 0;
        } else {
          stallTicks++;
        }
      } else {
        stallTicks = 0;
        stallRefPose = pose;
      }

      if (res.command == MotorCommand.stop ||
          firmwareBlocked ||
          stallTicks >= stallWindowTicks) {
        await sendMotor(0, 0);
        blockedTicks = stallTicks >= stallWindowTicks ? 8 : blockedTicks + 1;
        stallTicks = 0;
        stallRefPose = pose;
        if (blockedTicks >= 8) {
          if (replanCount >= 3) {
            abortReason = '障害物・スタック';
            break;
          }
          replanCount++;
          blockedTicks = 0;
          final grid = _ui.spatial.grid ?? OccupancyGrid.empty();
          final replanned = PathPlanner.findPath(
            grid,
            start: SpatialPoint(pose.x, pose.z),
            goal: goal,
          );
          if (replanned.isEmpty) {
            abortReason = '迂回経路なし';
            break;
          }
          path = replanned;
          wpIdx = 0;
          _ui = _ui.copyWith(
            spatial: _ui.spatial.copyWith(plannedPath: path),
            statusBanner: manageUiFeedback
                ? '障害物を回避し経路を再探索中 ($replanCount/3)...'
                : null,
          );
        }
      } else {
        blockedTicks = 0;
        final smoothCmd = _velocityRamper.step(res.command, dtSec: dt);
        await sendMotor(smoothCmd.leftPct, smoothCmd.rightPct);

        if (_ui.spatial.isDemoSimulated && _ref.mounted) {
          final vNorm = (smoothCmd.leftPct + smoothCmd.rightPct) / 200.0;
          final wNorm = (smoothCmd.leftPct - smoothCmd.rightPct) / 200.0;
          final speedMps = vNorm * 0.72;
          final omegaRadPerSec = wNorm * 2.8;
          final nextFrontYaw = PathPlanner.normalizeAngleRad(
            pose.frontYawRad + omegaRadPerSec * dt,
          );
          final nextRearYaw = PathPlanner.normalizeAngleRad(
            nextFrontYaw + math.pi,
          );
          final nextX = pose.x + math.sin(nextFrontYaw) * speedMps * dt;
          final nextZ = pose.z - math.cos(nextFrontYaw) * speedMps * dt;
          final nextPose = SpatialPose(
            x: nextX,
            y: pose.y,
            z: nextZ,
            frontYawRad: nextFrontYaw,
            rearYawRad: nextRearYaw,
            floorY: pose.floorY,
            trackingState: SpatialTrackingState.normal,
          );
          final demoGrid = _ui.spatial.grid;
          final nextWps = demoGrid != null
              ? demoGrid.generateCandidateWaypoints(nextPose)
              : _ui.spatial.candidateWaypoints;
          _ui = _ui.copyWith(
            spatial: _ui.spatial.copyWith(
              pose: nextPose,
              candidateWaypoints: nextWps,
            ),
          );
        }
      }

      await Future<void>.delayed(const Duration(milliseconds: stepMs));
    }

    if (epoch == _navEpoch && _ref.mounted) {
      await sendMotor(0, 0);
      _isNavigating = false;
      _ui = _ui.copyWith(
        mood: manageUiFeedback
            ? (arrived ? RobotMood.happy : RobotMood.surprised)
            : null,
        spatial: _ui.spatial.copyWith(
          isNavigating: false,
          plannedPath: const [],
          clearGoal: true,
        ),
        statusBanner: manageUiFeedback
            ? (arrived
                  ? '${label ?? "目的地"} に到着しました'
                  : '${label ?? "目的地"} への移動を中断しました'
                        '${abortReason.isNotEmpty ? "（$abortReason）" : ""}')
            : null,
      );
      _completeActiveNav(arrived);
    } else if (_activeNavCompleter != null &&
        !_activeNavCompleter!.isCompleted) {
      _completeActiveNav(false);
    }
  }

}
