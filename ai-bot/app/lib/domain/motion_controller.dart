import 'dart:math' as math;

import 'package:ai_bot_app/domain/robot_state.dart';

class const MotorCommand(final int leftPct, final int rightPct) {
  static const stop = MotorCommand(0, 0);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MotorCommand &&
          leftPct == other.leftPct &&
          rightPct == other.rightPct;

  @override
  int get hashCode => Object.hash(leftPct, rightPct);

  @override
  String toString() => 'MotorCommand(L=$leftPct, R=$rightPct)';
}

/// 顔追従・ジャイロ旋回・トリム適用などの純粋計算ロジック。
class const MotionController._() {
  static bool _isDistanceUsable({
    required int distanceMm,
    required bool? sensorHealthy,
  }) {
    if (sensorHealthy == false) {
      return false;
    }
    if (distanceMm > 0 && distanceMm < 0xFFFF) {
      return true;
    }
    // 0xFFFF（2m超の開放空間）はセンサー健全性が明示確認できている場合のみ安全とみなす
    return sensorHealthy == true && distanceMm == 0xFFFF;
  }

  static MotorCommand _mixDifferential({
    required double forward,
    required double turn,
    required int maxSpeedPct,
  }) {
    final rawLeft = (forward + turn) * maxSpeedPct;
    final rawRight = (forward - turn) * maxSpeedPct;
    return MotorCommand(
      rawLeft.round().clamp(-maxSpeedPct, maxSpeedPct),
      rawRight.round().clamp(-maxSpeedPct, maxSpeedPct),
    );
  }

  /// 前面カメラの顔バウンディングボックスから左右モーター指令を計算する。
  static MotorCommand computeFollowFace(
    FaceDetectionResult face, {
    required int maxSpeedPct,
    int frontDistanceMm = 0xFFFF,
    int rearDistanceMm = 0xFFFF,
    bool? frontSensorHealthy,
    bool? rearSensorHealthy,
  }) {
    if (!face.detected) {
      return MotorCommand.stop;
    }

    // 画面中心 (0.5) からの横ズレ (-0.5..+0.5)
    final errorX = face.centerX - 0.5;
    final turn = errorX.abs() < 0.08 ? 0.0 : errorX * 1.4;

    final frontUsable = _isDistanceUsable(
      distanceMm: frontDistanceMm,
      sensorHealthy: frontSensorHealthy,
    );
    final rearUsable = _isDistanceUsable(
      distanceMm: rearDistanceMm,
      sensorHealthy: rearSensorHealthy,
    );

    // 顔サイズが大きい（近い）場合は近づきすぎない（センサー異常・無効時は fail-closed で並進禁止）
    var forward = 0.0;
    if (frontUsable && frontDistanceMm > 320) {
      if (face.width < 0.24) {
        forward = 0.55;
      } else if (face.width > 0.42 && rearUsable && rearDistanceMm > 280) {
        forward = -0.35;
      }
    }

    return _mixDifferential(
      forward: forward,
      turn: turn,
      maxSpeedPct: maxSpeedPct,
    );
  }

  /// 全身・後ろ姿（フォールバックで顔）を追い、一定距離を保って追従する。
  static MotorCommand computeFollowPerson(
    FaceDetectionResult vision, {
    required int maxSpeedPct,
    int frontDistanceMm = 0xFFFF,
    int rearDistanceMm = 0xFFFF,
    bool? frontSensorHealthy,
    bool? rearSensorHealthy,
    int targetStopMm = 380,
    int targetSlowMm = 650,
    double lastKnownTargetX = 0.5,
    bool searchWhenLost = false,
  }) {
    final hasPerson = vision.personDetected;
    final hasTarget = hasPerson || vision.detected;

    if (!hasTarget) {
      if (!searchWhenLost) {
        return MotorCommand.stop;
      }
      final spinSpeed = math.min(42, maxSpeedPct);
      return lastKnownTargetX >= 0.5
          ? MotorCommand(spinSpeed, -spinSpeed)
          : MotorCommand(-spinSpeed, spinSpeed);
    }

    final targetX = hasPerson ? vision.personCenterX : vision.centerX;
    final targetWidth = hasPerson ? vision.personWidth : vision.width;
    final targetHeight = hasPerson ? vision.personHeight : vision.height;

    final errorX = targetX - 0.5;
    final turn = errorX.abs() < 0.07 ? 0.0 : errorX * 1.5;

    final frontUsable = _isDistanceUsable(
      distanceMm: frontDistanceMm,
      sensorHealthy: frontSensorHealthy,
    );
    final rearUsable = _isDistanceUsable(
      distanceMm: rearDistanceMm,
      sensorHealthy: rearSensorHealthy,
    );

    var forward = 0.0;
    if (!frontUsable) {
      // 距離センサー無効／陳腐化時は fail-closed で並進を禁止（向き合わせ旋回のみ許可）
      forward = 0.0;
    } else if (frontDistanceMm < 190) {
      if (rearUsable && rearDistanceMm > 280) {
        forward = -0.25;
      }
    } else if (frontDistanceMm < 260) {
      forward = 0.0;
    } else if (frontDistanceMm < targetStopMm ||
        targetWidth > 0.55 ||
        targetHeight > 0.78) {
      forward = 0.0;
    } else if (frontDistanceMm < targetSlowMm || targetWidth > 0.36) {
      forward = 0.40;
    } else {
      forward = 0.78;
    }

    return _mixDifferential(
      forward: forward,
      turn: turn,
      maxSpeedPct: maxSpeedPct,
    );
  }

  /// 移動距離 (cm) と速度 (%) から目安の駆動時間 (ms) を算出する。
  static int estimateDurationMsForDistanceCm(
    int distanceCm, {
    required int speedPct,
    double maxSpeedCmPerSec = 28.0,
  }) {
    final absDist = distanceCm.abs();
    final safePct = speedPct.clamp(30, 100);
    final cmPerSec = maxSpeedCmPerSec * (safePct / 100.0);
    final ms = (absDist / cmPerSec * 1000.0).round();
    return ms.clamp(200, 5000);
  }

  /// 残り旋回角度 (degrees, +右/-左) からその場旋回のモーター指令を計算する。
  static MotorCommand computeTurnVelocity(
    double remainingDegrees, {
    required int maxSpeedPct,
    double toleranceDegrees = 4.0,
    int minSpinPct = 36,
  }) {
    if (remainingDegrees.abs() <= toleranceDegrees) {
      return MotorCommand.stop;
    }
    final cap = maxSpeedPct.clamp(minSpinPct, 100);
    final proportional = (remainingDegrees.abs() * 0.65).round();
    final speed = proportional.clamp(minSpinPct, cap);
    return remainingDegrees > 0
        ? MotorCommand(speed, -speed)
        : MotorCommand(-speed, speed);
  }

  /// `DeviceOrientation.landscapeRight` ＋ 上向き傾斜時のジャイロ角速度から
  /// 床面垂直軸（Yaw）回りの角速度 (deg/s, +で右旋回) を算出する。
  static double computeTiltCompensatedYawDegPerSec({
    required double gyroXRadPerSec,
    required double gyroZRadPerSec,
    double tiltDeg = 18.0,
  }) {
    final rad = tiltDeg * math.pi / 180.0;
    final worldZRadPerSec =
        gyroXRadPerSec * math.cos(rad) + gyroZRadPerSec * math.sin(rad);
    return -worldZRadPerSec * (180.0 / math.pi);
  }

  /// 非反転前面カメラ座標 `cameraCenterX` (0=ロボット左, 1=ロボット右) を
  /// 画面向かいの人から見た左右目線座標 (0=画面左, 1=画面右) へ変換する。
  static double computeScreenGazeX(double cameraCenterX) =>
      (1.0 - cameraCenterX).clamp(0.0, 1.0);

  /// 背面 ToF (mm) と iPhone 12 Pro 背面 LiDAR 最小距離 (mm) を安全側で統合する。
  static int fuseRearDistanceMm({
    required int tofRearMm,
    required int lidarRearMinMm,
  }) {
    final validTof = tofRearMm > 0 && tofRearMm < 0xFFFF;
    final validLidar = lidarRearMinMm > 0 && lidarRearMinMm < 5000;
    if (validTof && validLidar) {
      return math.min(tofRearMm, lidarRearMinMm);
    }
    if (validTof) {
      return tofRearMm;
    }
    if (validLidar) {
      return lidarRearMinMm;
    }
    return 0xFFFF;
  }

  /// 前面 ToF (mm) と前面 TrueDepth 距離 (mm) を安全側で統合する。
  static int fuseFrontDistanceMm({
    required int tofFrontMm,
    required int trueDepthFrontMm,
  }) {
    final validTof = tofFrontMm > 0 && tofFrontMm < 0xFFFF;
    final validDepth = trueDepthFrontMm > 0 && trueDepthFrontMm < 5000;
    if (validTof && validDepth) {
      return math.min(tofFrontMm, trueDepthFrontMm);
    }
    if (validTof) {
      return tofFrontMm;
    }
    if (validDepth) {
      return trueDepthFrontMm;
    }
    return 0xFFFF;
  }

  /// 背面 LiDAR の左/中央/右 3 ゾーン距離から後退・探索時の回避旋回バイアス (-24..+24) を算出する。
  static int computeReactiveRearAvoidanceBias({
    required int leftMm,
    required int centerMm,
    required int rightMm,
    int triggerMm = 450,
  }) {
    final validL = leftMm > 0 && leftMm < 5000;
    final validC = centerMm > 0 && centerMm < 5000;
    final validR = rightMm > 0 && rightMm < 5000;

    final leftBlocked = validL && leftMm < triggerMm;
    final rightBlocked = validR && rightMm < triggerMm;
    final centerBlocked = validC && centerMm < triggerMm;

    if (!leftBlocked && !rightBlocked && !centerBlocked) {
      return 0;
    }
    if (leftBlocked && !rightBlocked) {
      final strength = ((triggerMm - leftMm) / triggerMm * 24.0).round();
      return strength.clamp(6, 24);
    }
    if (rightBlocked && !leftBlocked) {
      final strength = ((triggerMm - rightMm) / triggerMm * 24.0).round();
      return -strength.clamp(6, 24);
    }
    if (centerBlocked || (leftBlocked && rightBlocked)) {
      final effL = validL ? leftMm : 5000;
      final effR = validR ? rightMm : 5000;
      if ((effL - effR).abs() < 60 && !centerBlocked) {
        return 0;
      }
      final closer = math.min(
        validC ? centerMm : 5000,
        math.min(effL, effR),
      );
      final mag = ((triggerMm - closer) / triggerMm * 22.0).round().clamp(
        6,
        22,
      );
      return effR >= effL ? mag : -mag;
    }
    return 0;
  }

  /// 左右トリム係数と速度上限を適用する。
  static MotorCommand applyLimitsAndTrim(
    MotorCommand command, {
    required int maxSpeedPct,
    required double leftTrim,
    required double rightTrim,
  }) {
    final left = (command.leftPct * leftTrim).round().clamp(
      -maxSpeedPct,
      maxSpeedPct,
    );
    final right = (command.rightPct * rightTrim).round().clamp(
      -maxSpeedPct,
      maxSpeedPct,
    );
    return MotorCommand(left, right);
  }
}

/// 2輪差動駆動の急発進・コマ送り感を抑え、生き物らしい加減速プロファイルを実現する
/// スルーレート制限器（並進 v と旋回 w を分離ランプし、加速中も障害物回避操舵を損なわない）。
/// 緊急停止時は 0 遅延で即時ゼロ化する。
class SmoothVelocityRamper({
  final double maxAccelPctPerSec = 240.0,
  final double maxDecelPctPerSec = 360.0,
  final double maxTurnAccelPctPerSec = 480.0,
}) {
  double _currentLinear = 0;
  double _currentAngular = 0;

  MotorCommand get current => MotorCommand(
    (_currentLinear + _currentAngular).round().clamp(-100, 100),
    (_currentLinear - _currentAngular).round().clamp(-100, 100),
  );

  /// 安全停止（崖・障害物・持ち上げ検知時）はランプを通さず即座に 0 へ落とす。
  MotorCommand emergencyStop() {
    _currentLinear = 0;
    _currentAngular = 0;
    return MotorCommand.stop;
  }

  /// 目標 [target] へ [dtSec] 秒だけ滑らかに追従した左右出力を返す。
  MotorCommand step(MotorCommand target, {required double dtSec}) {
    if (!dtSec.isFinite || dtSec <= 0) {
      return current;
    }
    final safeDt = dtSec.clamp(0.005, 0.25);
    final targetLinear = (target.leftPct + target.rightPct) / 2.0;
    final targetAngular = (target.leftPct - target.rightPct) / 2.0;

    _currentLinear = _rampAxis(
      _currentLinear,
      targetLinear,
      safeDt,
      accelRate: maxAccelPctPerSec,
      decelRate: maxDecelPctPerSec,
    );
    _currentAngular = _rampAxis(
      _currentAngular,
      targetAngular,
      safeDt,
      accelRate: maxTurnAccelPctPerSec,
      decelRate: maxTurnAccelPctPerSec,
    );
    return current;
  }

  double _rampAxis(
    double current,
    double target,
    double dtSec, {
    required double accelRate,
    required double decelRate,
  }) {
    final diff = target - current;
    if (diff.abs() < 0.5) {
      return target;
    }
    final isDecelerating =
        target.abs() < current.abs() || (target * current < 0);
    final rate = isDecelerating ? decelRate : accelRate;
    final maxStep = rate * dtSec;
    if (diff.abs() <= maxStep) {
      return target;
    }
    return current + (diff > 0 ? maxStep : -maxStep);
  }
}
