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
  /// 前面カメラの顔バウンディングボックスから左右モーター指令を計算する。
  static MotorCommand computeFollowFace(
    FaceDetectionResult face, {
    required int maxSpeedPct,
    int frontDistanceMm = 0xFFFF,
  }) {
    if (!face.detected) {
      return MotorCommand.stop;
    }

    // 画面中心 (0.5) からの横ズレ (-0.5..+0.5)
    final errorX = face.centerX - 0.5;
    final turn = errorX.abs() < 0.08 ? 0.0 : errorX * 1.4;

    // 顔サイズが大きい（近い）場合は近づきすぎない
    var forward = 0.0;
    if (frontDistanceMm > 320) {
      if (face.width < 0.24) {
        forward = 0.55;
      } else if (face.width > 0.42) {
        forward = -0.35;
      }
    }

    final rawLeft = (forward + turn) * maxSpeedPct;
    final rawRight = (forward - turn) * maxSpeedPct;
    return MotorCommand(
      rawLeft.round().clamp(-maxSpeedPct, maxSpeedPct),
      rawRight.round().clamp(-maxSpeedPct, maxSpeedPct),
    );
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
