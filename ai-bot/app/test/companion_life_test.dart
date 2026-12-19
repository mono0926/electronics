import 'package:ai_bot_app/data/dual_camera_service.dart';
import 'package:ai_bot_app/data/settings_repository.dart';
import 'package:ai_bot_app/domain/body_sense.dart';
import 'package:ai_bot_app/domain/bot_memory.dart';
import 'package:ai_bot_app/domain/choreography.dart';
import 'package:ai_bot_app/domain/companion_life.dart';
import 'package:ai_bot_app/domain/robot_state.dart';
import 'package:ai_bot_app/domain/visual_change_gate.dart';
import 'package:flutter/services.dart';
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
    });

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
      final faceWithWave = FaceDetectionResult.none.copyWith();
      const waveFace = FaceDetectionResult(
        detected: true,
        centerX: 0.5,
        centerY: 0.5,
        width: 0.2,
        height: 0.2,
        dualCameraActive: true,
        activeCamera: 'front',
        handGesture: HandGesture.wave,
      );
      expect(faceWithWave.handGesture, HandGesture.none);
      expect(
        gate.shouldSendFrame(
          now: t6.add(const Duration(seconds: 1)),
          baseIntervalSec: 2,
          face: waveFace,
          spatialActive: false,
          playActive: false,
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
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      const eventChannelName = 'ai_bot/vision_events';
      final svc = DualCameraService();

      final futureFirst = svc.visionStream.first;
      await binding.defaultBinaryMessenger.handlePlatformMessage(
        eventChannelName,
        const StandardMethodCodec().encodeSuccessEnvelope(<String, dynamic>{
          'detected': true,
          'cx': 0.5,
          'cy': 0.5,
          'width': 0.2,
          'height': 0.2,
          'dualActive': true,
          'activeCamera': 'front',
          'handGesture': 'peace',
          'handCx': 0.35,
          'handCy': 0.45,
          'handConfidence': 0.92,
        }),
        (_) {},
      );
      final parsed = await futureFirst;
      expect(parsed.handGesture, HandGesture.peace);
      expect(parsed.handCenterX, 0.35);
      expect(parsed.handCenterY, 0.45);
      expect(parsed.handConfidence, 0.92);
      expect(Uint8List(0), isEmpty);
    });
  });
}
