import 'package:ai_bot_app/domain/motion_controller.dart';
import 'package:ai_bot_app/domain/robot_state.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('MotionController', () {
    test('stops when no face is detected', () {
      final cmd = MotionController.computeFollowFace(
        FaceDetectionResult.none,
        maxSpeedPct: 65,
      );
      expect(cmd, MotorCommand.stop);
    });

    test('approaches and steers right when small face is on the right', () {
      const face = FaceDetectionResult(
        detected: true,
        centerX: 0.78,
        centerY: 0.5,
        width: 0.16,
        height: 0.18,
        dualCameraActive: true,
        activeCamera: 'front',
      );
      final cmd = MotionController.computeFollowFace(
        face,
        maxSpeedPct: 70,
        frontDistanceMm: 600,
      );
      expect(cmd.leftPct, greaterThan(cmd.rightPct));
      expect(cmd.leftPct, lessThanOrEqualTo(70));
    });

    test('does not move forward when obstacle is close', () {
      const face = FaceDetectionResult(
        detected: true,
        centerX: 0.5,
        centerY: 0.5,
        width: 0.12,
        height: 0.14,
        dualCameraActive: false,
        activeCamera: 'front',
      );
      final cmd = MotionController.computeFollowFace(
        face,
        maxSpeedPct: 70,
        frontDistanceMm: 220,
      );
      expect(cmd, MotorCommand.stop);
    });

    test('computeTurnVelocity spins in place and stops in tolerance', () {
      final spinRight = MotionController.computeTurnVelocity(
        180,
        maxSpeedPct: 65,
      );
      expect(spinRight.leftPct, greaterThan(0));
      expect(spinRight.rightPct, -spinRight.leftPct);

      final spinLeft = MotionController.computeTurnVelocity(
        -90,
        maxSpeedPct: 65,
      );
      expect(spinLeft.leftPct, lessThan(0));
      expect(spinLeft.rightPct, -spinLeft.leftPct);

      expect(
        MotionController.computeTurnVelocity(2.5, maxSpeedPct: 65),
        MotorCommand.stop,
      );
    });

    test('applyLimitsAndTrim scales and clamps outputs', () {
      final res = MotionController.applyLimitsAndTrim(
        const MotorCommand(90, 90),
        maxSpeedPct: 60,
        leftTrim: 0.9,
        rightTrim: 1,
      );
      expect(res.leftPct, 60);
      expect(res.rightPct, 60);
    });

    test('computeTiltCompensatedYawDegPerSec handles sign and 18deg tilt', () {
      // landscapeRight + 18°上向き傾斜では、右旋回(正)で gyroX/Z とも負値になる
      final turnRightDeg = MotionController.computeTiltCompensatedYawDegPerSec(
        gyroXRadPerSec: -0.9510565, // -cos(18°)
        gyroZRadPerSec: -0.3090170, // -sin(18°)
      );
      expect(turnRightDeg, closeTo(57.2958, 0.05));

      final turnLeftDeg = MotionController.computeTiltCompensatedYawDegPerSec(
        gyroXRadPerSec: 0.9510565,
        gyroZRadPerSec: 0.3090170,
      );
      expect(turnLeftDeg, closeTo(-57.2958, 0.05));
    });

    test('computeScreenGazeX mirrors non-mirrored camera X for viewer', () {
      expect(MotionController.computeScreenGazeX(0.78), closeTo(0.22, 1e-6));
      expect(MotionController.computeScreenGazeX(0.20), closeTo(0.80, 1e-6));
      expect(MotionController.computeScreenGazeX(1.5), 0.0);
      expect(MotionController.computeScreenGazeX(-0.3), 1.0);
    });
  });
}
