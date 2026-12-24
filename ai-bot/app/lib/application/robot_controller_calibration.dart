part of 'robot_controller.dart';

/// センサー（崖閾値・壁距離オフセット）＆ジャイロ直進トリム自動校正。
extension RobotControllerCalibration on RobotController {
  /// 実行中のキャリブレーションを即時中断し、モーターを緊急停止する。
  void cancelCalibration() {
    _calibrationCancelRequested = true;
    _calibrationEpoch++;
    if (_ui.calibrationRunning) {
      unawaited(emergencyStop());
      _ui = _ui.copyWith(
        calibrationRunning: false,
        calibrationStatusText: 'キャリブレーションをキャンセルしました',
      );
    }
  }

  Future<void> _prepareForCalibration(String statusText) async {
    _calibrationCancelRequested = false;
    _calibrationEpoch++;
    if (_ui.hideAndSeek.isActive) {
      await stopHideAndSeek();
    }
    if (_ui.playActivity.isActive) {
      await stopPlayActivity();
    }
    _cancelQueuedActions();
    _cancelSpatialNavigation();
    _clearFollowState();
    await sendMotor(0, 0);
    _ui = _ui.copyWith(
      calibrationRunning: true,
      calibrationStatusText: statusText,
    );
  }

  Future<List<BotTelemetry>> _collectTelemetrySamples(
    Duration duration,
    int epoch,
  ) async {
    final samples = <BotTelemetry>[];
    if (_ui.settings.demoMode || _isTelemetryFresh) {
      samples.add(_ui.telemetry);
    }
    final sub = _ble.telemetryStream.listen(samples.add);
    try {
      const stepMs = 50;
      var waitedMs = 0;
      final totalMs = duration.inMilliseconds;
      while (waitedMs < totalMs) {
        if (!_ref.mounted ||
            _calibrationCancelRequested ||
            epoch != _calibrationEpoch) {
          break;
        }
        final waitMs = math.min(stepMs, totalMs - waitedMs);
        await Future<void>.delayed(Duration(milliseconds: waitMs));
        waitedMs += waitMs;
      }
    } finally {
      await sub.cancel();
    }
    return samples;
  }

  /// 平らな床に置いた状態で下向き崖センサー閾値と設置姿勢ゼロ点を校正する。
  Future<({bool ok, String message})> calibrateFloorAndCliff({
    Duration sampleDuration = const Duration(milliseconds: 1200),
  }) async {
    if (_ui.calibrationRunning) {
      return (ok: false, message: '別のキャリブレーションが実行中です');
    }
    await _prepareForCalibration('平坦な床で崖センサーを計測中...');
    final epoch = _calibrationEpoch;
    try {
      recalibrateBodyPosture();
      final samples = await _collectTelemetrySamples(sampleDuration, epoch);
      if (!_ref.mounted ||
          _calibrationCancelRequested ||
          epoch != _calibrationEpoch) {
        return (ok: false, message: 'キャリブレーションをキャンセルしました');
      }
      final outcome = CalibrationMath.computeCliffCalibration(
        frontSamples: [for (final s in samples) s.cliffFrontMm],
        rearSamples: [for (final s in samples) s.cliffRearMm],
        current: _ui.calibration,
      );
      if (!outcome.ok) {
        _ui = _ui.copyWith(calibrationStatusText: outcome.message);
        return (ok: false, message: outcome.message);
      }
      final written = await _ble.writeCalibration(outcome.nextCalibration);
      final msg = written
          ? outcome.message
          : '${outcome.message}（ESP32 未対応ファームまたは未接続のため未保存）';
      _ui = _ui.copyWith(
        calibration: written ? outcome.nextCalibration : _ui.calibration,
        supportsHardwareCalibration: _ble.supportsHardwareCalibration,
        calibrationStatusText: msg,
        calibrationLog: [..._ui.calibrationLog, msg],
      );
      return (ok: written, message: msg);
    } finally {
      if (_ref.mounted && epoch == _calibrationEpoch) {
        _ui = _ui.copyWith(calibrationRunning: false);
      }
    }
  }

  /// 前面または後面を壁から [targetMm] 離して水平 ToF オフセットを校正する。
  Future<({bool ok, String message})> calibrateWallDistance({
    required bool isFront,
    int targetMm = 100,
    Duration sampleDuration = const Duration(milliseconds: 1200),
  }) async {
    if (_ui.calibrationRunning) {
      return (ok: false, message: '別のキャリブレーションが実行中です');
    }
    final sideLabel = isFront ? '前面' : '後面';
    await _prepareForCalibration(
      '$sideLabel ToF を壁 ${targetMm ~/ 10}cm で計測中...',
    );
    final epoch = _calibrationEpoch;
    try {
      final samples = await _collectTelemetrySamples(sampleDuration, epoch);
      if (!_ref.mounted ||
          _calibrationCancelRequested ||
          epoch != _calibrationEpoch) {
        return (ok: false, message: 'キャリブレーションをキャンセルしました');
      }
      final outcome = CalibrationMath.computeWallOffsetCalibration(
        isFront: isFront,
        targetMm: targetMm,
        samples: [for (final s in samples) isFront ? s.frontMm : s.rearMm],
        current: _ui.calibration,
      );
      if (!outcome.ok) {
        _ui = _ui.copyWith(calibrationStatusText: outcome.message);
        return (ok: false, message: outcome.message);
      }
      final written = await _ble.writeCalibration(outcome.nextCalibration);
      final msg = written
          ? outcome.message
          : '${outcome.message}（ESP32 未対応ファームまたは未接続のため未保存）';
      _ui = _ui.copyWith(
        calibration: written ? outcome.nextCalibration : _ui.calibration,
        supportsHardwareCalibration: _ble.supportsHardwareCalibration,
        calibrationStatusText: msg,
        calibrationLog: [..._ui.calibrationLog, msg],
      );
      return (ok: written, message: msg);
    } finally {
      if (_ref.mounted && epoch == _calibrationEpoch) {
        _ui = _ui.copyWith(calibrationRunning: false);
      }
    }
  }

  /// ESP32 NVS のセンサー校正値を初期値へリセットする。
  Future<({bool ok, String message})> resetHardwareCalibration() async {
    if (_ui.calibrationRunning) {
      return (ok: false, message: 'キャリブレーション実行中はリセットできません');
    }
    final written = await _ble.writeCalibration(
      BotCalibration.defaults,
      resetToDefaults: true,
    );
    final msg = written
        ? 'センサー校正値を初期値（崖90mm / 補正0mm）へ戻しました'
        : 'ESP32 未接続または旧ファームのためリセットできませんでした';
    _ui = _ui.copyWith(
      calibration: written ? BotCalibration.defaults : _ui.calibration,
      supportsHardwareCalibration: _ble.supportsHardwareCalibration,
      calibrationStatusText: msg,
      calibrationLog: [..._ui.calibrationLog, msg],
    );
    return (ok: written, message: msg);
  }

  /// ジャイロで直進時のヨー角ドリフトを測り、左右モータートリムを自動収束させる。
  Future<({bool ok, double leftTrim, double rightTrim, String message})>
  calibrateStraightDriveTrim({
    int maxIterations = 3,
    Duration driveDuration = const Duration(milliseconds: 800),
    Duration settleDuration = const Duration(milliseconds: 200),
    Duration biasDuration = const Duration(milliseconds: 150),
  }) async {
    final cur = _ui.settings;
    if (_ui.calibrationRunning) {
      return (
        ok: false,
        leftTrim: cur.leftTrim,
        rightTrim: cur.rightTrim,
        message: '別のキャリブレーションが実行中です',
      );
    }
    if (_ui.isPickedUp ||
        _ui.telemetry.isEstopActive ||
        _ui.telemetry.isCliffBlocked) {
      const msg = '抱っこ中・崖検知・緊急停止中は直進校正できません。平らな床に置いてください';
      _ui = _ui.copyWith(calibrationStatusText: msg);
      return (
        ok: false,
        leftTrim: cur.leftTrim,
        rightTrim: cur.rightTrim,
        message: msg,
      );
    }
    if (!_ui.settings.demoMode &&
        _ui.telemetry.isFrontTofAvailable &&
        _ui.telemetry.frontMm < 450) {
      final msg = '前方に障害物があります（${_ui.telemetry.frontMm}mm）。50cm 以上空けてください';
      _ui = _ui.copyWith(calibrationStatusText: msg);
      return (
        ok: false,
        leftTrim: cur.leftTrim,
        rightTrim: cur.rightTrim,
        message: msg,
      );
    }

    await _prepareForCalibration('ジャイロの静止バイアスを計測中...');
    final epoch = _calibrationEpoch;
    final logs = <String>[];
    var workBias = 0.0;
    var gain = 0.012;
    double? prevDeltaYaw;
    var converged = false;
    var currentTrims = CalibrationMath.trimsFromBias(workBias);
    var lastLeft = currentTrims.leftTrim;
    var lastRight = currentTrims.rightTrim;
    final speed = math.min(50, _ui.settings.maxSpeedPercent);

    Future<String?> runTimedDrive({
      required bool forward,
      required int leftPct,
      required int rightPct,
    }) async {
      const tickMs = 50;
      var elapsed = 0;
      final totalMs = driveDuration.inMilliseconds;
      while (elapsed < totalMs) {
        if (!_ref.mounted ||
            _calibrationCancelRequested ||
            epoch != _calibrationEpoch) {
          return 'キャリブレーションをキャンセルしました';
        }
        if (_ui.isPickedUp || _ui.telemetry.isEstopActive) {
          return '安全停止（抱っこ中または緊急停止）により中断しました';
        }
        if (forward &&
            (_ui.telemetry.isCliffFrontBlocked ||
                (_ui.telemetry.isFrontTofAvailable &&
                    _ui.telemetry.frontMm < 220))) {
          return '前方障害物または段差を検知したため中断しました';
        }
        if (!forward &&
            (_ui.telemetry.isCliffRearBlocked ||
                (_ui.telemetry.isRearTofAvailable &&
                    _ui.telemetry.rearMm < 220))) {
          return '後方障害物または段差を検知したため中断しました';
        }
        await _ble.sendMotor(leftPct: leftPct, rightPct: rightPct);
        final waitMs = math.min(tickMs, totalMs - elapsed);
        await Future<void>.delayed(Duration(milliseconds: waitMs));
        elapsed += waitMs;
      }
      await _ble.sendMotor(leftPct: 0, rightPct: 0);
      return null;
    }

    try {
      // 1. 静止時ジャイロドリフト計測
      final yawBiasStart = _integratedYawDeg;
      final biasStartAt = DateTime.now();
      await Future<void>.delayed(biasDuration);
      if (!_ref.mounted ||
          _calibrationCancelRequested ||
          epoch != _calibrationEpoch) {
        return (
          ok: false,
          leftTrim: cur.leftTrim,
          rightTrim: cur.rightTrim,
          message: 'キャリブレーションをキャンセルしました',
        );
      }
      final biasElapsedSec =
          DateTime.now().difference(biasStartAt).inMicroseconds / 1000000.0;
      final biasDegPerSec = biasElapsedSec > 0.05
          ? (_integratedYawDeg - yawBiasStart) / biasElapsedSec
          : 0.0;

      // 2. 前進→ヨー角計測→後退復帰を最大 maxIterations 回繰り返す
      for (var i = 1; i <= maxIterations; i++) {
        currentTrims = CalibrationMath.trimsFromBias(workBias);
        lastLeft = currentTrims.leftTrim;
        lastRight = currentTrims.rightTrim;
        final cmdL = (speed * lastLeft).round();
        final cmdR = (speed * lastRight).round();

        _ui = _ui.copyWith(
          calibrationStatusText:
              '直進校正 $i/$maxIterations 回目: 前進計測中 '
              '(L:${lastLeft.toStringAsFixed(2)} '
              'R:${lastRight.toStringAsFixed(2)})',
          calibrationLog: List<String>.unmodifiable(logs),
        );

        final startYaw = _integratedYawDeg;
        final runStartAt = DateTime.now();
        final fwdAbort = await runTimedDrive(
          forward: true,
          leftPct: cmdL,
          rightPct: cmdR,
        );
        if (fwdAbort != null) {
          await _ble.sendMotor(leftPct: 0, rightPct: 0);
          _ui = _ui.copyWith(
            calibrationStatusText: fwdAbort,
            calibrationLog: List<String>.unmodifiable([...logs, fwdAbort]),
          );
          return (
            ok: false,
            leftTrim: cur.leftTrim,
            rightTrim: cur.rightTrim,
            message: fwdAbort,
          );
        }

        await Future<void>.delayed(settleDuration);
        final runElapsedSec =
            DateTime.now().difference(runStartAt).inMicroseconds / 1000000.0;
        final deltaYawDeg =
            (_integratedYawDeg - startYaw) - biasDegPerSec * runElapsedSec;

        final step = CalibrationMath.computeNextTrimStep(
          currentBias: workBias,
          deltaYawDeg: deltaYawDeg,
          previousDeltaYawDeg: prevDeltaYaw,
          currentGain: gain,
        );
        final yawSign = deltaYawDeg >= 0 ? '+' : '';
        logs.add(
          '#$i ズレ $yawSign${deltaYawDeg.toStringAsFixed(1)}° → '
          'L:${step.leftTrim.toStringAsFixed(2)} '
          'R:${step.rightTrim.toStringAsFixed(2)}'
          '${step.converged ? ' (収束✓)' : ''}',
        );
        prevDeltaYaw = deltaYawDeg;
        gain = step.nextGain;
        workBias = step.bias;
        lastLeft = step.leftTrim;
        lastRight = step.rightTrim;

        _ui = _ui.copyWith(
          calibrationStatusText: '直進校正 $i/$maxIterations 回目: 元の位置へ戻り中...',
          calibrationLog: List<String>.unmodifiable(logs),
        );

        final backAbort = await runTimedDrive(
          forward: false,
          leftPct: -cmdL,
          rightPct: -cmdR,
        );
        if (backAbort != null) {
          await _ble.sendMotor(leftPct: 0, rightPct: 0);
          _ui = _ui.copyWith(
            calibrationStatusText: backAbort,
            calibrationLog: List<String>.unmodifiable([...logs, backAbort]),
          );
          return (
            ok: false,
            leftTrim: cur.leftTrim,
            rightTrim: cur.rightTrim,
            message: backAbort,
          );
        }
        await Future<void>.delayed(settleDuration);

        if (step.converged) {
          converged = true;
          break;
        }
      }

      await updateSettings(
        _ui.settings.copyWith(leftTrim: lastLeft, rightTrim: lastRight),
      );
      final summary = converged
          ? '直進トリム自動校正完了（収束）: '
                'L=${lastLeft.toStringAsFixed(2)} / '
                'R=${lastRight.toStringAsFixed(2)}'
          : '直進トリム更新（$maxIterations回）: '
                'L=${lastLeft.toStringAsFixed(2)} / '
                'R=${lastRight.toStringAsFixed(2)}';
      _ui = _ui.copyWith(
        calibrationStatusText: summary,
        calibrationLog: List<String>.unmodifiable(logs),
      );
      return (
        ok: true,
        leftTrim: lastLeft,
        rightTrim: lastRight,
        message: summary,
      );
    } finally {
      await _ble.sendMotor(leftPct: 0, rightPct: 0);
      if (_ref.mounted && epoch == _calibrationEpoch) {
        _ui = _ui.copyWith(calibrationRunning: false);
      }
    }
  }
}
