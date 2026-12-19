import 'dart:async';

import 'package:ai_bot_app/data/dual_camera_service.dart';
import 'package:ai_bot_app/data/settings_repository.dart';
import 'package:ai_bot_app/domain/body_sense.dart';
import 'package:ai_bot_app/domain/bot_memory.dart';
import 'package:ai_bot_app/domain/choreography.dart';
import 'package:ai_bot_app/domain/companion_life.dart';
import 'package:ai_bot_app/domain/robot_state.dart';
import 'package:ai_bot_app/domain/visual_change_gate.dart';
import 'package:ai_bot_app/src/generated/ai_bot_api.g.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  group('ExpressiveChoreography & RobotSoundEffect', () {
    test('defines all 12 expressive behaviors and parses wire/camel names', () {
      expect(ExpressiveBehavior.values.length, 12);
      for (final behavior in ExpressiveBehavior.values) {
        final spec = ExpressiveChoreography.specFor(behavior);
        expect(spec.thoughtEmoji, isNotEmpty);
        expect(spec.thoughtText, isNotEmpty);
        expect(spec.steps, isNotEmpty);
        expect(ExpressiveChoreography.parse(behavior.wireName), behavior);
        expect(ExpressiveChoreography.parse(behavior.name), behavior);
      }
      expect(ExpressiveChoreography.parse('unknown_motion'), isNull);
    });

    test('parses all 10 sound effects and infers co-speech behaviors', () {
      expect(RobotSoundEffect.values.length, 10);
      for (final fx in RobotSoundEffect.values) {
        expect(RobotSoundEffect.parse(fx.wireName), fx);
        expect(RobotSoundEffect.parse(fx.name), fx);
      }
      expect(
        ExpressiveChoreography.inferCoSpeechBehavior('やったー！大成功だよ！'),
        ExpressiveBehavior.excitedSpin,
      );
      expect(
        ExpressiveChoreography.inferCoSpeechBehavior('こんにちは！元気？'),
        ExpressiveBehavior.greetingWiggle,
      );
      expect(
        ExpressiveChoreography.inferCoSpeechBehavior('うんうん、そうだね'),
        ExpressiveBehavior.nodYes,
      );
      expect(
        ExpressiveChoreography.inferCoSpeechBehavior('それはちがうよ'),
        ExpressiveBehavior.shakeNo,
      );
    });
  });

  group('BodySenseDetector & TouchZoneClassifier', () {
    test('detects pickedUp, putDown, and shaken events with debouncing', () {
      final detector = BodySenseDetector();
      final t0 = DateTime(2026, 12, 19, 12);

      // 平常直立 (約 9.81 m/s^2)
      expect(
        detector.updateAccelerometer(x: 0, y: 9.8, z: 0, now: t0),
        BodyPostureEvent.none,
      );

      // 45度傾いた状態が 3 サンプル連続すると pickedUp
      expect(
        detector.updateAccelerometer(x: 7, y: 7, z: 0, now: t0),
        BodyPostureEvent.none,
      );
      expect(
        detector.updateAccelerometer(x: 7, y: 7, z: 0, now: t0),
        BodyPostureEvent.none,
      );
      expect(
        detector.updateAccelerometer(x: 7, y: 7, z: 0, now: t0),
        BodyPostureEvent.pickedUp,
      );
      expect(detector.isPickedUp, isTrue);

      // 逆さま (180°) や横倒し (90°) では putDown を誤発火しないこと
      for (var i = 0; i < 3; i++) {
        expect(
          detector.updateAccelerometer(x: 0, y: -9.8, z: 0, now: t0),
          BodyPostureEvent.none,
        );
      }
      expect(detector.isPickedUp, isTrue);
      for (var i = 0; i < 3; i++) {
        expect(
          detector.updateAccelerometer(x: 0, y: 0, z: 9.8, now: t0),
          BodyPostureEvent.none,
        );
      }
      expect(detector.isPickedUp, isTrue);

      // 水平へ戻って 3 サンプル連続すると putDown
      expect(
        detector.updateAccelerometer(x: 0, y: 9.8, z: 0, now: t0),
        BodyPostureEvent.none,
      );
      expect(
        detector.updateAccelerometer(x: 0, y: 9.8, z: 0, now: t0),
        BodyPostureEvent.none,
      );
      expect(
        detector.updateAccelerometer(x: 0, y: 9.8, z: 0, now: t0),
        BodyPostureEvent.putDown,
      );
      expect(detector.isPickedUp, isFalse);

      // 強い振動ピークが 3 回で shaken（クールダウン内は再発火しない）
      expect(
        detector.updateAccelerometer(x: 0, y: 18, z: 0, now: t0),
        BodyPostureEvent.none,
      );
      expect(
        detector.updateAccelerometer(
          x: 0,
          y: 2,
          z: 0,
          now: t0.add(const Duration(milliseconds: 200)),
        ),
        BodyPostureEvent.none,
      );
      expect(
        detector.updateAccelerometer(
          x: 0,
          y: 19,
          z: 0,
          now: t0.add(const Duration(milliseconds: 400)),
        ),
        BodyPostureEvent.shaken,
      );

      // 4秒クールダウン内の連続ピークは抑制される
      for (var i = 0; i < 3; i++) {
        expect(
          detector.updateAccelerometer(
            x: 0,
            y: 19,
            z: 0,
            now: t0.add(Duration(milliseconds: 1000 + i * 100)),
          ),
          BodyPostureEvent.none,
        );
      }
      // 4秒クールダウン経過後は再び shaken を検出できる
      final afterCooldown = t0.add(const Duration(seconds: 5));
      expect(
        detector.updateAccelerometer(x: 0, y: 19, z: 0, now: afterCooldown),
        BodyPostureEvent.none,
      );
      expect(
        detector.updateAccelerometer(
          x: 0,
          y: 19,
          z: 0,
          now: afterCooldown.add(const Duration(milliseconds: 100)),
        ),
        BodyPostureEvent.none,
      );
      expect(
        detector.updateAccelerometer(
          x: 0,
          y: 19,
          z: 0,
          now: afterCooldown.add(const Duration(milliseconds: 200)),
        ),
        BodyPostureEvent.shaken,
      );

      // minConfirmDuration 指定時は継続時間未満の瞬間衝撃で誤検知しない
      final debounced = BodySenseDetector(
        minConfirmDuration: const Duration(milliseconds: 200),
      )..updateAccelerometer(x: 0, y: 9.8, z: 0, now: t0);
      for (var i = 0; i < 4; i++) {
        expect(
          debounced.updateAccelerometer(
            x: 7,
            y: 7,
            z: 0,
            now: t0.add(Duration(milliseconds: i * 30)),
          ),
          BodyPostureEvent.none,
        );
      }
      expect(
        debounced.updateAccelerometer(
          x: 7,
          y: 7,
          z: 0,
          now: t0.add(const Duration(milliseconds: 250)),
        ),
        BodyPostureEvent.pickedUp,
      );
    });

    test(
      'calibrates tilted cradle and landscape mount without false pickup',
      () {
      final tilted = BodySenseDetector();
      final t0 = DateTime(2026, 12, 19, 12);

      // 起動直後の衝撃・振動中は未キャリブレーションのまま誤発火しない
      for (var i = 0; i < 4; i++) {
        expect(
          tilted.updateAccelerometer(x: 14, y: 0, z: 0, now: t0),
          BodyPostureEvent.none,
        );
      }
      expect(tilted.isPickedUp, isFalse);

      // 45° 傾斜クレードル装着 (≈1g) の静止姿勢を 0° 基準として確定
      expect(
        tilted.updateAccelerometer(x: 7, y: 7, z: 0, now: t0),
        BodyPostureEvent.none,
      );
      for (var i = 0; i < 4; i++) {
        expect(
          tilted.updateAccelerometer(x: 7, y: 7, z: 0, now: t0),
          BodyPostureEvent.none,
        );
      }
      expect(tilted.isPickedUp, isFalse);

      // 基準から 45° 以上傾けて 3 サンプル連続で初めて pickedUp
      expect(
        tilted.updateAccelerometer(x: 0, y: 9.8, z: 0, now: t0),
        BodyPostureEvent.none,
      );
      expect(
        tilted.updateAccelerometer(x: 0, y: 9.8, z: 0, now: t0),
        BodyPostureEvent.none,
      );
      expect(
        tilted.updateAccelerometer(x: 0, y: 9.8, z: 0, now: t0),
        BodyPostureEvent.pickedUp,
      );
      expect(tilted.isPickedUp, isTrue);

      // 横向き装着 (landscapeRight) も誤発火しない
      final landscape = BodySenseDetector();
      for (var i = 0; i < 5; i++) {
        expect(
          landscape.updateAccelerometer(x: -9.8, y: 0, z: 0, now: t0),
          BodyPostureEvent.none,
        );
      }
      expect(landscape.isPickedUp, isFalse);
    });

    test(
      'auto-recalibrates when placed stationary in cradle after flat startup',
      () {
        final detector = BodySenseDetector();
        final t0 = DateTime(2026, 12, 20, 8);

        // 机平置き (0, 0, 9.8) で初期基準を確定
        expect(
          detector.updateAccelerometer(x: 0, y: 0, z: 9.8, now: t0),
          BodyPostureEvent.none,
        );

        // クレードルへ装着 (0, 9.8, 0) -> pickedUp になる
        for (var i = 0; i < 3; i++) {
          final ev = detector.updateAccelerometer(
            x: 0,
            y: 9.8,
            z: 0,
            now: t0.add(Duration(milliseconds: 50 * (i + 1))),
          );
          if (i < 2) {
            expect(ev, BodyPostureEvent.none);
          } else {
            expect(ev, BodyPostureEvent.pickedUp);
          }
        }
        expect(detector.isPickedUp, isTrue);

        // 新姿勢で振動なく 3.5 秒以上静置（6 サンプル以上）すると自動再キャリブレーション
        final settleStart = t0.add(const Duration(milliseconds: 200));
        BodyPostureEvent? recalibrated;
        for (var i = 0; i < 6; i++) {
          final ev = detector.updateAccelerometer(
            x: 0,
            y: 9.8,
            z: 0,
            now: settleStart.add(Duration(milliseconds: i * 800)),
          );
          if (i < 5) {
            expect(ev, BodyPostureEvent.none);
          } else {
            recalibrated = ev;
          }
        }
        expect(recalibrated, BodyPostureEvent.putDown);
        expect(detector.isPickedUp, isFalse);

        // 再キャリブレーション後は新基準からの持ち上げを再検知できる
        for (var i = 0; i < 2; i++) {
          expect(
            detector.updateAccelerometer(
              x: 9.8,
              y: 0,
              z: 0,
              now: settleStart.add(Duration(milliseconds: 5000 + i * 50)),
            ),
            BodyPostureEvent.none,
          );
        }
        expect(
          detector.updateAccelerometer(
            x: 9.8,
            y: 0,
            z: 0,
            now: settleStart.add(const Duration(milliseconds: 5100)),
          ),
          BodyPostureEvent.pickedUp,
        );
        expect(detector.isPickedUp, isTrue);
      },
    );

    test('classifies facial touch zones and hand gesture enums', () {
      expect(
        TouchZoneClassifier.classify(normalizedX: 0.5, normalizedY: 0.2),
        TouchZone.forehead,
      );
      expect(
        TouchZoneClassifier.classify(normalizedX: 0.2, normalizedY: 0.5),
        TouchZone.leftCheek,
      );
      expect(
        TouchZoneClassifier.classify(normalizedX: 0.8, normalizedY: 0.5),
        TouchZone.rightCheek,
      );
      expect(
        TouchZoneClassifier.classify(normalizedX: 0.5, normalizedY: 0.85),
        TouchZone.chin,
      );

      expect(HandGesture.parse('open_palm'), HandGesture.openPalm);
      expect(HandGesture.parse('wave'), HandGesture.wave);
      expect(HandGesture.parse('peace'), HandGesture.peace);
      expect(HandGesture.parse('fist'), HandGesture.fist);
      expect(HandGesture.parse('other'), HandGesture.none);
    });
  });

  group('CompanionDrives & AutonomousLifePlanner', () {
    test('updates drives and selects contextual autonomous actions', () {
      expect(
        DayPhase.fromDateTime(DateTime(2026, 12, 19, 7)),
        DayPhase.morning,
      );
      expect(
        DayPhase.fromDateTime(DateTime(2026, 12, 19, 22)),
        DayPhase.night,
      );

      const drives = CompanionDrives();
      final decayed = drives.decay(
        elapsed: const Duration(seconds: 60),
        dayPhase: DayPhase.night,
        personVisible: false,
      );
      expect(decayed.energy, lessThan(drives.energy));
      expect(decayed.curiosity, greaterThan(drives.curiosity));

      // 人到来 → 即挨拶
      final greet = AutonomousLifePlanner.decideNext(
        drives: drives,
        dayPhase: DayPhase.morning,
        personVisible: true,
        personJustArrived: true,
        isLiveConnected: true,
        canMoveSafely: true,
        sinceLastInteraction: const Duration(seconds: 1),
        sinceLastAutonomousAction: const Duration(seconds: 8),
        sinceLastProactiveCue: const Duration(seconds: 40),
      );
      expect(greet.type, AutonomousIntentType.greetPerson);
      expect(greet.behavior, ExpressiveBehavior.greetingWiggle);
      expect(greet.liveCue, isNotNull);

      // 不在・夜間・低エネルギー → 居眠り
      final nap = AutonomousLifePlanner.decideNext(
        drives: const CompanionDrives(energy: 0.22),
        dayPhase: DayPhase.night,
        personVisible: false,
        personJustArrived: false,
        isLiveConnected: false,
        canMoveSafely: true,
        sinceLastInteraction: const Duration(seconds: 30),
        sinceLastAutonomousAction: const Duration(seconds: 20),
        sinceLastProactiveCue: const Duration(seconds: 40),
      );
      expect(nap.type, AutonomousIntentType.napDoze);

      // 高遊び心＋人あり無操作＋Live接続 → 遊び提案
      final spark = AutonomousLifePlanner.decideNext(
        drives: const CompanionDrives(playfulness: 0.8),
        dayPhase: DayPhase.daytime,
        personVisible: true,
        personJustArrived: false,
        isLiveConnected: true,
        canMoveSafely: true,
        sinceLastInteraction: const Duration(seconds: 20),
        sinceLastAutonomousAction: const Duration(seconds: 20),
        sinceLastProactiveCue: const Duration(seconds: 40),
      );
      expect(spark.type, AutonomousIntentType.proactiveSpark);
      expect(spark.liveCue, contains('じゃんけん'));
    });
  });

  group('VisualChangeGate', () {
    test('throttles static frames and triggers fast on visual events', () {
      final gate = VisualChangeGate();
      final t0 = DateTime(2026, 12, 19, 12);

      // 初回は即送信
      expect(
        gate.shouldSendFrame(
          now: t0,
          baseIntervalSec: 2,
          face: FaceDetectionResult.none,
          spatialActive: false,
          playActive: false,
        ),
        isTrue,
      );

      // 変化のない 2 秒後は間引き
      expect(
        gate.shouldSendFrame(
          now: t0.add(const Duration(seconds: 2)),
          baseIntervalSec: 2,
          face: FaceDetectionResult.none,
          spatialActive: false,
          playActive: false,
        ),
        isFalse,
      );

      // 変化なしでも 6 秒経ったら送信
      final t6 = t0.add(const Duration(seconds: 6));
      expect(
        gate.shouldSendFrame(
          now: t6,
          baseIntervalSec: 2,
          face: FaceDetectionResult.none,
          spatialActive: false,
          playActive: false,
        ),
        isTrue,
      );

      // 笑顔やハンドジェスチャー出現時は最短 1 秒で送信
      const waveFace = FaceDetectionResult(
        detected: true,
        centerX: 0.5,
        centerY: 0.5,
        width: 0.2,
        height: 0.2,
        dualCameraActive: true,
        activeCamera: 'front',
        handGesture: HandGesture.wave,
        frontDepthMm: 900,
      );
      final t7 = t6.add(const Duration(seconds: 1));
      expect(
        gate.shouldSendFrame(
          now: t7,
          baseIntervalSec: 2,
          face: waveFace,
          spatialActive: false,
          playActive: false,
        ),
        isTrue,
      );

      // 距離急変 (distChanged >= 160mm) でも最短間隔で即時送信
      const closerFace = FaceDetectionResult(
        detected: true,
        centerX: 0.5,
        centerY: 0.5,
        width: 0.2,
        height: 0.2,
        dualCameraActive: true,
        activeCamera: 'front',
        handGesture: HandGesture.wave,
        frontDepthMm: 650,
      );
      final t8 = t7.add(const Duration(seconds: 1));
      expect(
        gate.shouldSendFrame(
          now: t8,
          baseIntervalSec: 2,
          face: closerFace,
          spatialActive: false,
          playActive: false,
        ),
        isTrue,
      );

      // spatialActive / playActive 時は 1 秒未満を間引き、1 秒経過で送信
      expect(
        gate.shouldSendFrame(
          now: t8.add(const Duration(milliseconds: 500)),
          baseIntervalSec: 2,
          face: closerFace,
          spatialActive: true,
          playActive: false,
        ),
        isFalse,
      );
      final t9 = t8.add(const Duration(seconds: 1));
      expect(
        gate.shouldSendFrame(
          now: t9,
          baseIntervalSec: 2,
          face: closerFace,
          spatialActive: true,
          playActive: false,
        ),
        isTrue,
      );
      final t10 = t9.add(const Duration(seconds: 1));
      expect(
        gate.shouldSendFrame(
          now: t10,
          baseIntervalSec: 2,
          face: closerFace,
          spatialActive: false,
          playActive: true,
        ),
        isTrue,
      );

      // forceImmediate は 1 秒経過していれば静止シーンでも即時送信、reset() で初回状態へ復帰
      expect(
        gate.shouldSendFrame(
          now: t10.add(const Duration(seconds: 1)),
          baseIntervalSec: 2,
          face: closerFace,
          spatialActive: false,
          playActive: false,
          forceImmediate: true,
        ),
        isTrue,
      );
      gate.reset();
      final t11 = t10.add(const Duration(seconds: 1));
      expect(
        gate.shouldSendFrame(
          now: t11,
          baseIntervalSec: 2,
          face: FaceDetectionResult.none,
          spatialActive: false,
          playActive: false,
        ),
        isTrue,
      );

      // 送信から 200ms 後：forceImmediate はレート制限で false、bypassRateLimit は true
      final t11Plus200ms = t11.add(const Duration(milliseconds: 200));
      expect(
        gate.shouldSendFrame(
          now: t11Plus200ms,
          baseIntervalSec: 2,
          face: closerFace,
          spatialActive: false,
          playActive: false,
          forceImmediate: true,
        ),
        isFalse,
      );
      expect(
        gate.shouldSendFrame(
          now: t11Plus200ms,
          baseIntervalSec: 2,
          face: closerFace,
          spatialActive: false,
          playActive: false,
          bypassRateLimit: true,
        ),
        isTrue,
      );

      // 熱保護用 minActiveIntervalSec: 4.0 では、2 秒時は false・4 秒経過で true
      expect(
        gate.shouldSendFrame(
          now: t11Plus200ms.add(const Duration(seconds: 2)),
          baseIntervalSec: 4,
          face: closerFace,
          spatialActive: true,
          playActive: false,
          forceImmediate: true,
          minActiveIntervalSec: 4,
        ),
        isFalse,
      );
      expect(
        gate.shouldSendFrame(
          now: t11Plus200ms.add(const Duration(seconds: 4)),
          baseIntervalSec: 4,
          face: closerFace,
          spatialActive: true,
          playActive: false,
          forceImmediate: true,
          minActiveIntervalSec: 4,
        ),
        isTrue,
      );
    });
  });

  group('BotMemorySnapshot 2.0 & SettingsRepository & DualCameraService', () {
    test(
      'preserves backward compatibility with legacy JSON and manages '
      'places & bond',
      () {
        const legacyJson = '{"facts":[],"recentTurns":[]}';
        final loaded = BotMemorySnapshot.fromJsonString(legacyJson);
        expect(loaded.places, isEmpty);
        expect(loaded.bond.level, 1);

        final t = DateTime(2026, 12, 19, 13);
        var next = loaded
            .savePlace(name: 'キッチン', x: 1.5, z: -0.8, note: 'ママの場所', now: t)
            .recordInteraction(xpDelta: 45, petDelta: 3, playDelta: 1, now: t);
        expect(next.places.length, 1);
        expect(next.findPlaceByName('キッチン')?.x, 1.5);
        expect(next.bond.level, 2);
        expect(next.bond.petCount, 3);

        final prompt = next.buildPromptMemoryBlock(assistantName: 'みみちゃん');
        expect(prompt, contains('Lv.2'));
        expect(prompt, contains('キッチン'));

        final roundTrip = BotMemorySnapshot.fromJsonString(next.toJsonString());
        expect(roundTrip.places.length, 1);
        expect(roundTrip.bond.xp, 45);

        next = roundTrip.removePlaceById(roundTrip.places.first.id);
        expect(next.places, isEmpty);
      },
    );

    test('persists AI Bot 2.0 toggles and defaults them to true', () async {
      final repo = SettingsRepository();
      final def = await repo.load();
      expect(def.autonomousLifeEnabled, isTrue);
      expect(def.proactiveVideoEnabled, isTrue);
      expect(def.soundEffectsEnabled, isTrue);
      expect(def.showTelemetryHud, isTrue);

      await repo.save(
        const RobotSettings(
          autonomousLifeEnabled: false,
          proactiveVideoEnabled: false,
          soundEffectsEnabled: false,
          showTelemetryHud: false,
        ),
      );
      final loaded = await repo.load();
      expect(loaded.autonomousLifeEnabled, isFalse);
      expect(loaded.proactiveVideoEnabled, isFalse);
      expect(loaded.soundEffectsEnabled, isFalse);
      expect(loaded.showTelemetryHud, isFalse);
    });

    test('parses handGesture fields from DualCameraService stream', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final fakeApi = _FakeVisionHostApi();
      addTearDown(fakeApi.dispose);
      final svc = DualCameraService(api: fakeApi);

      final futureFirst = svc.visionStream.first;
      fakeApi.emit(
        VisionEventDto(
          detected: true,
          cx: 0.5,
          cy: 0.5,
          width: 0.2,
          height: 0.2,
          personDetected: false,
          personCx: 0.5,
          personCy: 0.5,
          personWidth: 0,
          personHeight: 0,
          dualActive: true,
          lidarActive: false,
          rearDepthMinMm: 0xFFFF,
          rearDepthLeftMm: 0xFFFF,
          rearDepthCenterMm: 0xFFFF,
          rearDepthRightMm: 0xFFFF,
          frontTrueDepthActive: false,
          frontDepthMm: 0xFFFF,
          smileScore: 0,
          isLookingAtRobot: false,
          handGesture: 'peace',
          handCx: 0.35,
          handCy: 0.45,
          handConfidence: 0.92,
          bodyPose: 'none',
          ambientBrightness: 0.5,
          recognizedPersonName: '',
          recognizedPersonConfidence: 0,
          activeCamera: 'front',
          sourceIsFront: true,
        ),
      );
      final parsed = await futureFirst;
      expect(parsed.handGesture, HandGesture.peace);
      expect(parsed.handCenterX, 0.35);
      expect(parsed.handCenterY, 0.45);
      expect(parsed.handConfidence, 0.92);
    });
  });
}

class _FakeVisionHostApi() extends DualCameraHostApi {
  final _ctrl = StreamController<VisionEventDto>.broadcast();

  void emit(VisionEventDto dto) => _ctrl.add(dto);

  @override
  Stream<VisionEventDto> visionEvents() => _ctrl.stream;

  Future<void> dispose() => _ctrl.close();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
