part of 'robot_controller.dart';

/// ジャイロ旋回・ダンス・タイムドライブ・アクションキュー制御。
extension RobotControllerMotion on RobotController {
  void _onGyroEvent(GyroscopeEvent event) {
    final now = DateTime.now();
    final prev = _lastGyroTime;
    _lastGyroTime = now;
    if (prev == null) {
      return;
    }
    final dtSec = now.difference(prev).inMicroseconds / 1000000.0;
    if (dtSec <= 0 || dtSec > 0.25) {
      return;
    }
    final yawDegPerSec = MotionController.computeTiltCompensatedYawDegPerSec(
      gyroXRadPerSec: event.x,
      gyroZRadPerSec: event.z,
    );
    _integratedYawDeg += yawDegPerSec * dtSec;

    final target = _targetYawDeg;
    if (target != null && _ui.isTurning) {
      if (_ui.telemetry.isCliffBlocked ||
          _ui.telemetry.isEstopActive ||
          _ui.isPickedUp) {
        _finishGyroTurn();
        return;
      }
      final remaining = target - _integratedYawDeg;
      final cmd = MotionController.computeTurnVelocity(
        remaining,
        maxSpeedPct: _ui.settings.maxSpeedPercent,
      );
      if (cmd == MotorCommand.stop) {
        _finishGyroTurn();
      } else {
        unawaited(sendMotor(cmd.leftPct, cmd.rightPct));
      }
    }
  }

  void _cancelQueuedActions() {
    _sequenceEpoch++;
    _actionQueue.clear();
    _isDrainingQueue = false;
    _velocityRamper.emergencyStop();
    _finishGyroTurn();
    _ui = _ui.copyWith(queuedActionCount: 0);
  }

  /// 会話接続を切らずに追従モード（off / face / person）だけを独立切替する。
  Future<void> setCameraMode(CameraCaptureMode mode) async {
    if (_ui.hideAndSeek.isActive) {
      await stopHideAndSeek();
    }
    if (_ui.spatial.isActive) {
      await stopSpatialExploration();
    }
    _ui = _ui.copyWith(cameraMode: mode);
    if (mode == CameraCaptureMode.rearUltraWide) {
      await _camera.switchCamera('rear');
    } else if (mode == CameraCaptureMode.frontOnly) {
      await _camera.switchCamera('front');
    }
  }

  /// ジャイロを使って指定角度（例: +180° / -90°）だけその場旋回する（外部API）。
  Future<void> turnByDegrees(double degrees) async {
    _cancelQueuedActions();
    _cancelSpatialNavigation();
    await _performGyroTurn(_sequenceEpoch, degrees);
  }

  Future<void> _performGyroTurn(
    int epoch,
    double degrees, {
    bool updateBanner = true,
  }) async {
    if (epoch != _sequenceEpoch ||
        _ui.telemetry.isCliffBlocked ||
        _ui.telemetry.isEstopActive ||
        _ui.isPickedUp ||
        ThermalPolicy.forLevel(_ui.thermalLevel).pauseSpatialExploration) {
      return;
    }
    _finishGyroTurn();

    final allowBanner = updateBanner && !_ui.hideAndSeek.isActive;
    _ui = _ui.copyWith(
      isTurning: true,
      mood: _ui.hideAndSeek.phase == HideAndSeekPhase.found
          ? RobotMood.happy
          : RobotMood.curious,
      statusBanner: allowBanner ? '${degrees.round()}° ターン中...' : null,
    );

    if (_ui.settings.demoMode) {
      final cmd = degrees >= 0
          ? const MotorCommand(45, -45)
          : const MotorCommand(-45, 45);
      await sendMotor(cmd.leftPct, cmd.rightPct);
      await Future<void>.delayed(
        Duration(milliseconds: (degrees.abs() * 5).round().clamp(300, 1400)),
      );
      if (epoch == _sequenceEpoch && _ref.mounted) {
        await sendMotor(0, 0);
        if (!_ref.mounted || epoch != _sequenceEpoch) {
          return;
        }
        _ui = _ui.copyWith(
          isTurning: false,
          statusBanner: allowBanner ? _defaultBanner(_ui.settings) : null,
        );
      }
      return;
    }

    _integratedYawDeg = 0;
    _targetYawDeg = degrees;
    _turnTimedOut = false;
    final completer = Completer<void>();
    _turnCompleter = completer;

    final initCmd = MotionController.computeTurnVelocity(
      degrees,
      maxSpeedPct: _ui.settings.maxSpeedPercent,
    );
    await sendMotor(initCmd.leftPct, initCmd.rightPct);

    // 目標角度に応じたタイムアウト（小角度は 600ms 下限 / 90°≈2.0s / 180°≈4.0s / 360°≈6.5s）
    final timeoutMs = (degrees.abs() * 22).round().clamp(600, 6500);
    _turnTimeoutTimer?.cancel();
    _turnTimeoutTimer = Timer(
      Duration(milliseconds: timeoutMs),
      () => _finishGyroTurn(timedOut: true),
    );

    await completer.future;
    if (_turnTimedOut &&
        epoch == _sequenceEpoch &&
        _ref.mounted &&
        allowBanner) {
      _ui = _ui.copyWith(
        statusBanner:
            '${degrees.round()}° 旋回がタイムアウトしました'
            '（実測 ${_integratedYawDeg.round()}°）',
      );
    }
  }

  void _finishGyroTurn({bool timedOut = false}) {
    _turnTimeoutTimer?.cancel();
    _turnTimeoutTimer = null;
    _targetYawDeg = null;
    if (timedOut) {
      _turnTimedOut = true;
    }
    if (_ui.isTurning) {
      _ui = _ui.copyWith(isTurning: false);
      unawaited(sendMotor(0, 0));
    }
    if (_turnCompleter != null && !_turnCompleter!.isCompleted) {
      _turnCompleter!.complete();
    }
    _turnCompleter = null;
  }

  Future<void> doHappyDance() async {
    _cancelQueuedActions();
    _cancelSpatialNavigation();
    await _performHappyDance(_sequenceEpoch);
  }

  Future<void> _performHappyDance(int epoch) async {
    final thermalPause =
        ThermalPolicy.forLevel(_ui.thermalLevel).pauseSpatialExploration;
    if (_ui.isPickedUp ||
        _ui.telemetry.isCliffBlocked ||
        _ui.telemetry.isEstopActive ||
        thermalPause) {
      return;
    }
    final profile = _ui.settings.faceStyle.profile;
    final preserveBanner = _ui.hideAndSeek.isActive;
    unawaited(_haptics.play(PetHapticPattern.dance));
    _ui = _ui.copyWith(
      mood: RobotMood.happy,
      statusBanner: preserveBanner
          ? null
          : 'わーい！うれしいダンス中 ${profile.avatarEmoji}✨',
    );
    const steps = <(int, int, int)>[
      (50, -50, 220),
      (-50, 50, 260),
      (50, -50, 260),
      (-50, 50, 220),
      (0, 0, 50),
    ];
    for (final (l, r, ms) in steps) {
      if (epoch != _sequenceEpoch ||
          !_ref.mounted ||
          _ui.isPickedUp ||
          _ui.telemetry.isCliffBlocked ||
          _ui.telemetry.isEstopActive) {
        if (_ref.mounted && epoch == _sequenceEpoch) {
          await sendMotor(0, 0);
        }
        return;
      }
      await sendMotor(l, r);
      await Future<void>.delayed(Duration(milliseconds: ms));
    }
    if (epoch == _sequenceEpoch && _ref.mounted && !preserveBanner) {
      _ui = _ui.copyWith(statusBanner: _defaultBanner(_ui.settings));
    }
  }

  Future<void> _enqueueActions(List<_QueuedAction> actions) async {
    if (actions.isEmpty) {
      return;
    }
    _cancelSpatialNavigation();
    const maxQueuedActions = 24;
    final capacity = maxQueuedActions - _actionQueue.length;
    if (capacity > 0) {
      _actionQueue.addAll(actions.take(capacity));
    }
    _ui = _ui.copyWith(queuedActionCount: _actionQueue.length);
    if (_isDrainingQueue) {
      return;
    }
    _isDrainingQueue = true;
    final epoch = _sequenceEpoch;

    try {
      while (_actionQueue.isNotEmpty &&
          epoch == _sequenceEpoch &&
          _ref.mounted) {
        final action = _actionQueue.removeFirst();
        _ui = _ui.copyWith(queuedActionCount: _actionQueue.length);
        switch (action) {
          case _DriveAction():
            await _performTimedDrive(epoch, action);
          case _TurnAction():
            await _performGyroTurn(epoch, action.degrees);
          case _DanceAction():
            await _performHappyDance(epoch);
          case _WaitAction():
            await Future<void>.delayed(
              Duration(milliseconds: action.durationMs),
            );
          case _MoodAction():
            _ui = _ui.copyWith(mood: action.mood);
        }
      }
    } finally {
      if (epoch == _sequenceEpoch && _ref.mounted) {
        _isDrainingQueue = false;
        _ui = _ui.copyWith(queuedActionCount: 0);
      }
    }
  }

  Future<void> _performTimedDrive(int epoch, _DriveAction drive) async {
    final useSpatialDist =
        drive.distanceCm != null &&
        drive.distanceCm! > 0 &&
        _ui.spatial.isActive &&
        _ui.spatial.pose.trackingState == SpatialTrackingState.normal;
    final startX = _ui.spatial.pose.x;
    final startZ = _ui.spatial.pose.z;
    final targetDistM = (drive.distanceCm ?? 0) / 100.0;

    const pollMs = 50;
    const dtSec = pollMs / 1000.0;
    var sentAny = false;
    var lastLeft = 0;
    var lastRight = 0;
    var elapsedMs = 0;
    var lastRefreshMs = 0;
    while (elapsedMs < drive.durationMs &&
        epoch == _sequenceEpoch &&
        _ref.mounted) {
      // 全安全ガード（熱保護・持ち上げ・段差・ESTOP・衝突・目標距離・障害物距離）を初回モーター送信前に評価する
      if (_ui.isPickedUp ||
          ThermalPolicy.forLevel(_ui.thermalLevel).pauseSpatialExploration ||
          _ui.telemetry.isCliffBlocked ||
          _ui.telemetry.isEstopActive ||
          (!drive.checkRear && _ui.telemetry.isFrontBlocked) ||
          (drive.checkRear && _ui.telemetry.isRearBlocked)) {
        _velocityRamper.emergencyStop();
        break;
      }
      if (useSpatialDist &&
          _ui.spatial.pose.distanceTo(startX, startZ) >= targetDistM) {
        break;
      }
      final stopMm = drive.stopAtObstacleMm;
      if (stopMm != null) {
        final sensorOk = drive.checkRear
            ? _rearSensorHealthy
            : _frontSensorHealthy;
        final dist = drive.checkRear
            ? _effectiveRearDistanceMm
            : _effectiveFrontDistanceMm;
        if (!sensorOk || dist <= stopMm) {
          _velocityRamper.emergencyStop();
          break;
        }
      }
      var desiredL = drive.leftPct;
      var desiredR = drive.rightPct;
      if (drive.checkRear && _ui.face.hasRearLidarDepth) {
        final bias = MotionController.computeReactiveRearAvoidanceBias(
          leftMm: _ui.face.rearDepthLeftMm,
          centerMm: _ui.face.rearDepthCenterMm,
          rightMm: _ui.face.rearDepthRightMm,
        );
        desiredL = (drive.leftPct + bias).clamp(-100, 100);
        desiredR = (drive.rightPct - bias).clamp(-100, 100);
      }
      final remainingMs = drive.durationMs - elapsedMs;
      // 終了直前 120ms は穏やかに減速してガクッと止まらない生き物らしい停止へ
      final goalCmd = (drive.durationMs > 240 && remainingMs <= 120)
          ? MotorCommand((desiredL * 0.4).round(), (desiredR * 0.4).round())
          : MotorCommand(desiredL, desiredR);
      final ramped = drive.durationMs <= 160
          ? goalCmd
          : _velocityRamper.step(goalCmd, dtSec: dtSec);
      var refreshedThisTick = false;
      if (!sentAny ||
          ramped.leftPct != lastLeft ||
          ramped.rightPct != lastRight) {
        sentAny = true;
        lastLeft = ramped.leftPct;
        lastRight = ramped.rightPct;
        await sendMotor(lastLeft, lastRight);
        lastRefreshMs = elapsedMs;
        refreshedThisTick = true;
      }
      // BLE 350ms コマンドリース期限を更新するため 100ms 毎に明示送信する
      if (!refreshedThisTick && elapsedMs - lastRefreshMs >= 100) {
        await sendMotor(lastLeft, lastRight);
        lastRefreshMs = elapsedMs;
      }
      final slice = remainingMs.clamp(1, pollMs);
      await Future<void>.delayed(Duration(milliseconds: slice));
      elapsedMs += slice;
    }
    if (epoch == _sequenceEpoch && _ref.mounted) {
      _velocityRamper.emergencyStop();
      if (sentAny) {
        await sendMotor(0, 0);
      }
    }
  }

}
