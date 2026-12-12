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

    test('computeFollowPerson tracks back of person and protects heels', () {
      const farRightPerson = FaceDetectionResult(
        detected: false,
        centerX: 0.5,
        centerY: 0.5,
        width: 0,
        height: 0,
        personDetected: true,
        personCenterX: 0.72,
        personCenterY: 0.6,
        personWidth: 0.22,
        personHeight: 0.5,
        dualCameraActive: true,
        activeCamera: 'front',
      );
      final followCmd = MotionController.computeFollowPerson(
        farRightPerson,
        maxSpeedPct: 70,
        frontDistanceMm: 900,
      );
      expect(followCmd.leftPct, greaterThan(followCmd.rightPct));
      expect(followCmd.rightPct, greaterThan(0));

      // かかと衝突防止: 380mm 未満で前進ゼロ（操舵のみ / 極近では微後退）
      const centeredPerson = FaceDetectionResult(
        detected: false,
        centerX: 0.5,
        centerY: 0.5,
        width: 0,
        height: 0,
        personDetected: true,
        personWidth: 0.30,
        personHeight: 0.6,
        dualCameraActive: true,
        activeCamera: 'front',
      );
      expect(
        MotionController.computeFollowPerson(
          centeredPerson,
          maxSpeedPct: 70,
          frontDistanceMm: 320,
        ),
        MotorCommand.stop,
      );
      final backOffCmd = MotionController.computeFollowPerson(
        centeredPerson,
        maxSpeedPct: 70,
        frontDistanceMm: 160,
        rearDistanceMm: 500,
      );
      expect(backOffCmd.leftPct, lessThan(0));
      expect(backOffCmd.rightPct, lessThan(0));

      // 見失い時は最後に見た方向へゆっくり探索旋回
      final searchRight = MotionController.computeFollowPerson(
        FaceDetectionResult.none,
        maxSpeedPct: 65,
        lastKnownTargetX: 0.8,
        searchWhenLost: true,
      );
      expect(searchRight.leftPct, greaterThan(0));
      expect(searchRight.rightPct, -searchRight.leftPct);

      final searchLeft = MotionController.computeFollowPerson(
        FaceDetectionResult.none,
        maxSpeedPct: 65,
        lastKnownTargetX: 0.2,
        searchWhenLost: true,
      );
      expect(searchLeft.leftPct, lessThan(0));
      expect(searchLeft.rightPct, -searchLeft.leftPct);
    });

    test('estimateDurationMsForDistanceCm clamps sensibly', () {
      expect(
        MotionController.estimateDurationMsForDistanceCm(50, speedPct: 100),
        closeTo(1786, 30),
      );
      expect(
        MotionController.estimateDurationMsForDistanceCm(1, speedPct: 100),
        200,
      );
      expect(
        MotionController.estimateDurationMsForDistanceCm(500, speedPct: 50),
        5000,
      );
    });

    test('fuseRearDistanceMm chooses safer minimum across ToF and LiDAR', () {
      expect(
        MotionController.fuseRearDistanceMm(
          tofRearMm: 420,
          lidarRearMinMm: 280,
        ),
        280,
      );
      expect(
        MotionController.fuseRearDistanceMm(
          tofRearMm: 250,
          lidarRearMinMm: 600,
        ),
        250,
      );
      expect(
        MotionController.fuseRearDistanceMm(
          tofRearMm: 0xFFFF,
          lidarRearMinMm: 350,
        ),
        350,
      );
      expect(
        MotionController.fuseRearDistanceMm(
          tofRearMm: 400,
          lidarRearMinMm: 0xFFFF,
        ),
        400,
      );
      expect(
        MotionController.fuseRearDistanceMm(
          tofRearMm: 0xFFFF,
          lidarRearMinMm: 5500,
        ),
        0xFFFF,
      );
    });

    test(
      'computeFollowFace & computeFollowPerson fail-closed on invalid/stale distance',
      () {
        const centeredSmallFace = FaceDetectionResult(
          detected: true,
          centerX: 0.5,
          centerY: 0.5,
          width: 0.14,
          height: 0.16,
          dualCameraActive: true,
          activeCamera: 'front',
        );
        // 無効距離 0xFFFF (センサー健全性未確認) は前進せず停止
        expect(
          MotionController.computeFollowFace(
            centeredSmallFace,
            maxSpeedPct: 70,
          ),
          MotorCommand.stop,
        );
        // センサー健全性 false (テレメトリ陳腐化) は過去値 800mm でも前進しない
        expect(
          MotionController.computeFollowFace(
            centeredSmallFace,
            maxSpeedPct: 70,
            frontDistanceMm: 800,
            frontSensorHealthy: false,
          ),
          MotorCommand.stop,
        );
        // センサー健全かつ開放空間 (0xFFFF) なら前進許可
        final openSpaceFaceCmd = MotionController.computeFollowFace(
          centeredSmallFace,
          maxSpeedPct: 70,
          frontSensorHealthy: true,
        );
        expect(openSpaceFaceCmd.leftPct, greaterThan(0));
        expect(openSpaceFaceCmd.rightPct, greaterThan(0));

        const centeredFarPerson = FaceDetectionResult(
          detected: false,
          centerX: 0.5,
          centerY: 0.5,
          width: 0,
          height: 0,
          personDetected: true,
          personWidth: 0.20,
          personHeight: 0.45,
          dualCameraActive: true,
          activeCamera: 'front',
        );
        // 無効距離 0xFFFF で全身追従が盲目的に 0.78 前進しないこと
        expect(
          MotionController.computeFollowPerson(
            centeredFarPerson,
            maxSpeedPct: 70,
          ),
          MotorCommand.stop,
        );
        // 至近距離でも後方センサー無効時は盲目的に後退しないこと
        expect(
          MotionController.computeFollowPerson(
            centeredFarPerson,
            maxSpeedPct: 70,
            frontDistanceMm: 150,
          ),
          MotorCommand.stop,
        );
      },
    );
  });
}
