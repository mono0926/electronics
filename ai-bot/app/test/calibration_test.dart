import 'dart:async';

import 'package:ai_bot_app/application/robot_controller.dart';
import 'package:ai_bot_app/data/ble_robot_service.dart';
import 'package:ai_bot_app/data/dual_camera_service.dart';
import 'package:ai_bot_app/data/gemini_live_protocol.dart';
import 'package:ai_bot_app/data/gemini_live_service.dart';
import 'package:ai_bot_app/data/live_audio_service.dart';
import 'package:ai_bot_app/data/memory_repository.dart';
import 'package:ai_bot_app/data/settings_repository.dart';
import 'package:ai_bot_app/domain/ble_protocol.dart';
import 'package:ai_bot_app/domain/calibration.dart';
import 'package:ai_bot_app/domain/robot_state.dart';
import 'package:ai_bot_app/ui/screens/calibration_screen.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sensors_plus/sensors_plus.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  group('BleProtocol calibration codec', () {
    test('round-trips positive and negative offsets accurately', () {
      const calib = BotCalibration(
        cliffFrontStopMm: 78,
        cliffRearStopMm: 112,
        frontOffsetMm: -23,
        rearOffsetMm: 18,
      );
      final encoded = BleProtocol.encodeCalibration(calib);
      expect(encoded.length, BleProtocol.calibrationPayloadLength);
      expect(encoded[0], BleProtocol.calibrationMagic);
      expect(encoded[1] & BleProtocol.calibFlagSave, isNonZero);

      final decoded = BleProtocol.decodeCalibration(encoded);
      expect(decoded, calib);
    });

    test('clamps out-of-range values and rejects invalid frames', () {
      const extreme = BotCalibration(
        cliffFrontStopMm: 10,
        cliffRearStopMm: 999,
        frontOffsetMm: -250,
        rearOffsetMm: 250,
      );
      final decoded = BleProtocol.decodeCalibration(
        BleProtocol.encodeCalibration(extreme),
      );
      expect(decoded?.cliffFrontStopMm, BleProtocol.minCliffStopMm);
      expect(decoded?.cliffRearStopMm, BleProtocol.maxCliffStopMm);
      expect(decoded?.frontOffsetMm, BleProtocol.minTofOffsetMm);
      expect(decoded?.rearOffsetMm, BleProtocol.maxTofOffsetMm);

      expect(BleProtocol.decodeCalibration([0xC1, 0, 0]), isNull);
      expect(
        BleProtocol.decodeCalibration(List<int>.filled(10, 0x00)),
        isNull,
      );

      final resetFrame = BleProtocol.encodeCalibration(
        extreme,
        resetToDefaults: true,
      );
      expect(resetFrame[1] & BleProtocol.calibFlagReset, isNonZero);
      expect(
        BleProtocol.decodeCalibration(resetFrame),
        BotCalibration.defaults,
      );
    });
  });

  group('CalibrationMath domain logic', () {
    test('computeCliffCalibration uses median and handles outliers', () {
      final res = CalibrationMath.computeCliffCalibration(
        frontSamples: [24, 26, 25, 25, 42],
        rearSamples: [300, 310, 320, 305],
        current: BotCalibration.defaults,
      );
      expect(res.ok, isTrue);
      expect(res.frontCalibrated, isTrue);
      expect(res.rearCalibrated, isFalse);
      expect(res.frontMedianMm, 25);
      expect(res.nextCalibration.cliffFrontStopMm, 70);
      expect(
        res.nextCalibration.cliffRearStopMm,
        BotCalibration.defaults.cliffRearStopMm,
      );
    });

    test('computeCliffCalibration rejects airborne or noisy samples', () {
      final res = CalibrationMath.computeCliffCalibration(
        frontSamples: [250, 260, 255],
        rearSamples: [20, 90, 25, 85],
        current: BotCalibration.defaults,
      );
      expect(res.ok, isFalse);
      expect(res.nextCalibration, BotCalibration.defaults);
    });

    test('computeWallOffsetCalibration is idempotent and clamped', () {
      final first = CalibrationMath.computeWallOffsetCalibration(
        isFront: true,
        targetMm: 100,
        samples: [115, 114, 116],
        current: BotCalibration.defaults,
      );
      expect(first.ok, isTrue);
      expect(first.newOffsetMm, -15);

      // 補正後に 100mm が読めている状態で再校正しても -15mm を維持
      final second = CalibrationMath.computeWallOffsetCalibration(
        isFront: true,
        targetMm: 100,
        samples: [100, 99, 101],
        current: first.nextCalibration,
      );
      expect(second.ok, isTrue);
      expect(second.newOffsetMm, -15);

      final clamped = CalibrationMath.computeWallOffsetCalibration(
        isFront: false,
        targetMm: 100,
        samples: [300, 302, 298],
        current: const BotCalibration(rearOffsetMm: -20),
      );
      expect(clamped.ok, isTrue);
      expect(clamped.newOffsetMm, BleProtocol.minTofOffsetMm);
    });

    test('computeNextTrimStep adjusts sign, damps oscillation, converges', () {
      // +10° (右曲がり = 左モーター強) -> leftTrim を下げる
      final s1 = CalibrationMath.computeNextTrimStep(
        currentBias: 0,
        deltaYawDeg: 10,
      );
      expect(s1.converged, isFalse);
      expect(s1.leftTrim, lessThan(1.0));
      expect(s1.rightTrim, 1.0);

      // -5° (左曲がり = 右モーター強) -> bias を減らし、符号反転で gain 半減
      final s2 = CalibrationMath.computeNextTrimStep(
        currentBias: s1.bias,
        deltaYawDeg: -5,
        previousDeltaYawDeg: 10,
      );
      expect(s2.converged, isFalse);
      expect(s2.nextGain, lessThan(0.012));

      // 許容範囲内 (<= 2°) は収束
      final s3 = CalibrationMath.computeNextTrimStep(
        currentBias: s2.bias,
        deltaYawDeg: 1.5,
      );
      expect(s3.converged, isTrue);
      expect(s3.leftTrim, s2.leftTrim);
      expect(s3.rightTrim, s2.rightTrim);
    });
  });

  group('RobotController calibration integration', () {
    late _FakeCalibBle ble;
    late _StubCam cam;
    late _StubAudio audio;
    late _StubLive live;
    late StreamController<GyroscopeEvent> gyroCtrl;
    late StreamController<AccelerometerEvent> accelCtrl;
    late _MemorySettingsRepo settingsRepo;
    late ProviderContainer container;

    setUp(() {
      ble = _FakeCalibBle();
      cam = _StubCam();
      audio = _StubAudio();
      live = _StubLive();
      gyroCtrl = StreamController<GyroscopeEvent>.broadcast();
      accelCtrl = StreamController<AccelerometerEvent>.broadcast();
      settingsRepo = _MemorySettingsRepo();
      container = ProviderContainer(
        overrides: [
          bleServiceProvider.overrideWithValue(ble),
          dualCameraServiceProvider.overrideWithValue(cam),
          liveAudioServiceProvider.overrideWithValue(audio),
          geminiLiveServiceProvider.overrideWithValue(live),
          gyroscopeStreamProvider.overrideWithValue(gyroCtrl.stream),
          accelerometerStreamProvider.overrideWithValue(accelCtrl.stream),
          settingsRepositoryProvider.overrideWithValue(settingsRepo),
          memoryRepositoryProvider.overrideWithValue(
            MemoryRepository(InMemoryKeyValueStore()),
          ),
        ],
      );
    });

    tearDown(() async {
      container.dispose();
      await ble.dispose();
      await cam.dispose();
      await audio.dispose();
      await live.dispose();
      await gyroCtrl.close();
      await accelCtrl.close();
    });

    test(
      'calibrateFloorAndCliff resets pickup and writes thresholds',
      () async {
      final ctrl = container.read(robotControllerProvider.notifier);
      await Future<void>.delayed(const Duration(milliseconds: 30));

      final ts = DateTime(2026, 12, 24);
      accelCtrl.add(AccelerometerEvent(0, 9.8, 0, ts));
      for (var i = 0; i < 4; i++) {
        accelCtrl.add(AccelerometerEvent(9.8, 0, 0, ts));
      }
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final future = ctrl.calibrateFloorAndCliff(
        sampleDuration: const Duration(milliseconds: 120),
      );
      for (var i = 0; i < 4; i++) {
        ble.emitTelemetry(
          BotTelemetry(
            frontMm: 700,
            rearMm: 700,
            cliffFrontMm: 26,
            cliffRearMm: 34,
            safetyFlags: BleProtocol.flagFrontTofOk | BleProtocol.flagRearTofOk,
            safetyFlags2:
                BleProtocol.flag2CliffFrontOk | BleProtocol.flag2CliffRearOk,
            uptime100ms: i,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      final res = await future;
      expect(res.ok, isTrue);
      expect(ble.writtenCalibs.last.cliffFrontStopMm, 71);
      expect(ble.writtenCalibs.last.cliffRearStopMm, 79);
      expect(container.read(robotControllerProvider).isPickedUp, isFalse);
    });

    test('calibrateWallDistance computes and writes front offset', () async {
      final ctrl = container.read(robotControllerProvider.notifier);
      await Future<void>.delayed(const Duration(milliseconds: 30));

      final future = ctrl.calibrateWallDistance(
        isFront: true,
        sampleDuration: const Duration(milliseconds: 120),
      );
      for (var i = 0; i < 4; i++) {
        ble.emitTelemetry(
          BotTelemetry(
            frontMm: 112,
            rearMm: 600,
            safetyFlags: BleProtocol.flagFrontTofOk | BleProtocol.flagRearTofOk,
            uptime100ms: i,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      final res = await future;
      expect(res.ok, isTrue);
      expect(ble.writtenCalibs.last.frontOffsetMm, -12);
    });

    test('calibrateStraightDriveTrim converges via gyro and saves', () async {
      final ctrl = container.read(robotControllerProvider.notifier);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      await ctrl.updateSettings(
        container.read(robotControllerProvider).settings.copyWith(
          demoMode: false,
        ),
      );
      ble.emitTelemetry(
        const BotTelemetry(
          frontMm: 900,
          rearMm: 900,
          safetyFlags: BleProtocol.flagFrontTofOk | BleProtocol.flagRearTofOk,
          uptime100ms: 1,
        ),
      );

      // ジャイロの初期タイムスタンプを確立
      gyroCtrl.add(GyroscopeEvent(0, 0, 0, DateTime.now()));
      final calibFuture = ctrl.calibrateStraightDriveTrim(
        driveDuration: const Duration(milliseconds: 160),
        settleDuration: const Duration(milliseconds: 60),
        biasDuration: const Duration(milliseconds: 60),
      );

      // 静止バイアス計測中は角速度 0
      await Future<void>.delayed(const Duration(milliseconds: 70));
      gyroCtrl.add(GyroscopeEvent(0, 0, 0, DateTime.now()));

      // 1 回目: 右旋回ドリフト (negative gyroX -> positive yaw deg/s)
      await Future<void>.delayed(const Duration(milliseconds: 40));
      gyroCtrl.add(GyroscopeEvent(-0.7, 0, 0, DateTime.now()));
      await Future<void>.delayed(const Duration(milliseconds: 100));
      gyroCtrl.add(GyroscopeEvent(-0.7, 0, 0, DateTime.now()));
      await Future<void>.delayed(const Duration(milliseconds: 40));
      gyroCtrl.add(GyroscopeEvent(0, 0, 0, DateTime.now()));

      // 1 回目の後退＋待機中に残りの期間は 0 を流す -> 2 回目で収束
      final res = await calibFuture;
      expect(res.ok, isTrue);
      expect(res.leftTrim, lessThan(1.0));
      expect(res.rightTrim, 1.0);
      expect(settingsRepo.saved?.leftTrim, res.leftTrim);
      expect(ble.motorLog.any((m) => m.leftPct < 0 && m.rightPct < 0), isTrue);
      expect(ble.motorLog.last.leftPct, 0);
      expect(ble.motorLog.last.rightPct, 0);
    });

    test('calibrateStraightDriveTrim aborts safely on obstacle', () async {
      final ctrl = container.read(robotControllerProvider.notifier);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      await ctrl.updateSettings(
        container.read(robotControllerProvider).settings.copyWith(
          demoMode: false,
        ),
      );
      ble.emitTelemetry(
        const BotTelemetry(
          frontMm: 900,
          rearMm: 900,
          safetyFlags: BleProtocol.flagFrontTofOk | BleProtocol.flagRearTofOk,
          uptime100ms: 1,
        ),
      );

      final calibFuture = ctrl.calibrateStraightDriveTrim(
        driveDuration: const Duration(milliseconds: 250),
        settleDuration: const Duration(milliseconds: 40),
        biasDuration: const Duration(milliseconds: 40),
      );
      await Future<void>.delayed(const Duration(milliseconds: 80));
      ble.emitTelemetry(
        const BotTelemetry(
          frontMm: 180,
          rearMm: 900,
          safetyFlags: BleProtocol.flagFrontTofOk | BleProtocol.flagRearTofOk,
          uptime100ms: 2,
        ),
      );
      final res = await calibFuture;
      expect(res.ok, isFalse);
      expect(res.message, contains('障害物'));
      expect(ble.motorLog.last.leftPct, 0);
      expect(ble.motorLog.last.rightPct, 0);
    });
  });

  group('CalibrationScreen widget test (667x375 landscape)', () {
    testWidgets('renders all calibration cards without overflow', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(667, 375);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final ble = _FakeCalibBle();
      final cam = _StubCam();
      final audio = _StubAudio();
      final live = _StubLive();
      addTearDown(() async {
        await ble.dispose();
        await cam.dispose();
        await audio.dispose();
        await live.dispose();
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            bleServiceProvider.overrideWithValue(ble),
            dualCameraServiceProvider.overrideWithValue(cam),
            liveAudioServiceProvider.overrideWithValue(audio),
            geminiLiveServiceProvider.overrideWithValue(live),
            gyroscopeStreamProvider.overrideWithValue(const Stream.empty()),
            accelerometerStreamProvider.overrideWithValue(const Stream.empty()),
            memoryRepositoryProvider.overrideWithValue(
              MemoryRepository(InMemoryKeyValueStore()),
            ),
          ],
          child: const MaterialApp(home: CalibrationScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('calib_cliff_btn')), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const Key('calib_straight_btn')),
        120,
      );
      expect(find.byKey(const Key('calib_straight_btn')), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const Key('calib_front_wall_btn')),
        120,
      );
      expect(find.byKey(const Key('calib_front_wall_btn')), findsOneWidget);
      expect(find.byKey(const Key('calib_rear_wall_btn')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}

class _FakeCalibBle() extends BleRobotService {
  final _statusCtrl = StreamController<BleConnectionStatus>.broadcast();
  final _errCtrl = StreamController<String>.broadcast();
  final _telemCtrl = StreamController<BotTelemetry>.broadcast();
  final _devCtrl = StreamController<List<DiscoveredBotDevice>>.broadcast();
  final _calibCtrl = StreamController<BotCalibration>.broadcast();

  final List<BotCalibration> writtenCalibs = [];
  final List<({int leftPct, int rightPct, bool estop})> motorLog = [];
  BotCalibration _calib = BotCalibration.defaults;

  void emitTelemetry(BotTelemetry t) => _telemCtrl.add(t);

  @override
  Stream<BleConnectionStatus> get statusStream => _statusCtrl.stream;
  @override
  Stream<String> get errorStream => _errCtrl.stream;
  @override
  Stream<BotTelemetry> get telemetryStream => _telemCtrl.stream;
  @override
  Stream<List<DiscoveredBotDevice>> get devicesStream => _devCtrl.stream;
  @override
  Stream<BotCalibration> get calibrationStream => _calibCtrl.stream;
  @override
  BotCalibration get currentCalibration => _calib;
  @override
  bool get supportsHardwareCalibration => true;
  @override
  void setDemoMode(bool enabled) {}

  @override
  Future<bool> writeCalibration(
    BotCalibration calib, {
    bool resetToDefaults = false,
  }) async {
    _calib = resetToDefaults ? BotCalibration.defaults : calib.clamped();
    writtenCalibs.add(_calib);
    _calibCtrl.add(_calib);
    return true;
  }

  @override
  Future<void> sendMotor({
    required int leftPct,
    required int rightPct,
    bool emergencyStop = false,
    bool bypassTofGuard = false,
  }) async {
    motorLog.add((leftPct: leftPct, rightPct: rightPct, estop: emergencyStop));
  }

  @override
  Future<void> dispose() async {
    await _statusCtrl.close();
    await _errCtrl.close();
    await _telemCtrl.close();
    await _devCtrl.close();
    await _calibCtrl.close();
  }
}

class _MemorySettingsRepo() extends SettingsRepository {
  RobotSettings? saved;

  @override
  Future<RobotSettings> load() async => saved ?? const RobotSettings();

  @override
  Future<void> save(RobotSettings settings) async {
    saved = settings;
  }
}

class _StubCam() extends DualCameraService {
  final _ctrl = StreamController<FaceDetectionResult>.broadcast();
  @override
  Stream<FaceDetectionResult> get visionStream => _ctrl.stream;
  @override
  Future<void> stop() async {}
  Future<void> dispose() => _ctrl.close();
}

class _StubAudio() extends LiveAudioService {
  final _ctrl = StreamController<double>.broadcast();
  @override
  Stream<double> get outputLevelStream => _ctrl.stream;
  @override
  Stream<Uint8List> get micStream => const Stream.empty();
  @override
  Future<void> stopCapture() async {}
  Future<void> dispose() => _ctrl.close();
}

class _StubLive() extends GeminiLiveService {
  final _connCtrl = StreamController<bool>.broadcast();
  final _evCtrl = StreamController<GeminiLiveServerEvent>.broadcast();
  final _errCtrl = StreamController<String>.broadcast();
  @override
  Stream<bool> get connectionStream => _connCtrl.stream;
  @override
  Stream<GeminiLiveServerEvent> get events => _evCtrl.stream;
  @override
  Stream<String> get errorStream => _errCtrl.stream;
  @override
  Future<void> dispose() async {
    await _connCtrl.close();
    await _evCtrl.close();
    await _errCtrl.close();
  }
}
