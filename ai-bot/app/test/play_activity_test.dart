import 'dart:async';

import 'package:ai_bot_app/application/robot_controller.dart';
import 'package:ai_bot_app/data/arkit_spatial_service.dart';
import 'package:ai_bot_app/data/ble_robot_service.dart';
import 'package:ai_bot_app/data/dual_camera_service.dart';
import 'package:ai_bot_app/data/gemini_live_protocol.dart';
import 'package:ai_bot_app/data/gemini_live_service.dart';
import 'package:ai_bot_app/data/live_audio_service.dart';
import 'package:ai_bot_app/data/memory_repository.dart';
import 'package:ai_bot_app/domain/ble_protocol.dart';
import 'package:ai_bot_app/domain/body_sense.dart';
import 'package:ai_bot_app/domain/bot_memory.dart';
import 'package:ai_bot_app/domain/choreography.dart';
import 'package:ai_bot_app/domain/hide_and_seek.dart';
import 'package:ai_bot_app/domain/play_activity.dart';
import 'package:ai_bot_app/domain/robot_state.dart';
import 'package:ai_bot_app/main.dart';
import 'package:ai_bot_app/ui/screens/settings_screen.dart';
import 'package:ai_bot_app/ui/widgets/ambient_aura_overlay.dart';
import 'package:ai_bot_app/ui/widgets/play_activity_overlay.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sensors_plus/sensors_plus.dart';

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  group('PlayActivity domain tests', () {
    test('judges rock-paper-scissors outcomes and maps hand gestures', () {
      expect(RpsHand.fromHandGesture(HandGesture.fist), RpsHand.rock);
      expect(RpsHand.fromHandGesture(HandGesture.peace), RpsHand.scissors);
      expect(RpsHand.fromHandGesture(HandGesture.openPalm), RpsHand.paper);
      expect(RpsHand.fromHandGesture(HandGesture.wave), isNull);

      expect(RpsHand.scissors.judgePlayerOutcome(RpsHand.rock), 1);
      expect(RpsHand.paper.judgePlayerOutcome(RpsHand.rock), -1);
      expect(RpsHand.rock.judgePlayerOutcome(RpsHand.rock), 0);
      expect(PlayActivityType.parse('rock_paper_scissors'),
          PlayActivityType.rockPaperScissors);
      expect(PlayActivityType.parse('red_light_green_light'),
          PlayActivityType.redLightGreenLight);
      expect(PlayActivityType.parse('show_and_tell'),
          PlayActivityType.showAndTell);
      expect(PlayActivityType.parse('dance_party'),
          PlayActivityType.danceParty);
    });

    test('detects stillness violations after reference frame', () {
      final detector = StillnessMotionDetector();
      expect(
        detector.evaluateSample(visible: true, cx: 0.5, cy: 0.5, size: 0.2),
        isFalse,
      );
      expect(
        detector.evaluateSample(visible: true, cx: 0.51, cy: 0.5, size: 0.2),
        isFalse,
      );
      expect(
        detector.evaluateSample(visible: true, cx: 0.65, cy: 0.5, size: 0.2),
        isFalse,
      );
      expect(
        detector.evaluateSample(visible: true, cx: 0.66, cy: 0.5, size: 0.2),
        isTrue,
      );
    });
  });

  group('RobotController 2.0 integration tests', () {
    late _FakePlayBleService fakeBle;
    late _FakePlayCameraService fakeCamera;
    late _FakePlaySpatialService fakeSpatial;
    late _FakePlayAudioService fakeAudio;
    late _FakePlayLiveService fakeLive;
    late StreamController<AccelerometerEvent> accelCtrl;
    late MemoryRepository memRepo;
    late ProviderContainer container;

    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      const sensorsChannel = MethodChannel(
        'dev.fluttercommunity.plus/sensors/method',
      );
      const permChannel = MethodChannel(
        'flutter.baseflow.com/permissions/methods',
      );
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        sensorsChannel,
        (call) async => null,
      );
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        permChannel,
        (call) async => <int, int>{7: 1},
      );

      fakeBle = _FakePlayBleService();
      fakeCamera = _FakePlayCameraService();
      fakeSpatial = _FakePlaySpatialService();
      fakeAudio = _FakePlayAudioService();
      fakeLive = _FakePlayLiveService();
      accelCtrl = StreamController<AccelerometerEvent>.broadcast();
      memRepo = MemoryRepository(InMemoryKeyValueStore());

      container = ProviderContainer(
        overrides: [
          bleServiceProvider.overrideWithValue(fakeBle),
          dualCameraServiceProvider.overrideWithValue(fakeCamera),
          arkitSpatialServiceProvider.overrideWithValue(fakeSpatial),
          liveAudioServiceProvider.overrideWithValue(fakeAudio),
          geminiLiveServiceProvider.overrideWithValue(fakeLive),
          memoryRepositoryProvider.overrideWithValue(memRepo),
          accelerometerStreamProvider.overrideWithValue(accelCtrl.stream),
          hideAndSeekTickDurationProvider.overrideWithValue(
            const Duration(milliseconds: 20),
          ),
          lifeTickDurationProvider.overrideWithValue(
            const Duration(milliseconds: 60),
          ),
        ],
      );
    });

    tearDown(() async {
      await accelCtrl.close();
      await fakeCamera.dispose();
      await fakeSpatial.dispose();
      await fakeAudio.dispose();
      await fakeLive.dispose();
      container.dispose();
    });

    test('triggers expressive behavior, sound effects, and IMU pickup safety',
        () async {
      container.read(robotControllerProvider);
      await Future<void>.delayed(const Duration(milliseconds: 40));
      final ctrl = container.read(robotControllerProvider.notifier);

      await ctrl.performBehavior(ExpressiveBehavior.nodYes);
      expect(fakeAudio.playedEffects, contains('gesture_ack'));
      expect(
        container.read(robotControllerProvider).activeThought?.text,
        contains('うんうん'),
      );

      // 加速度で 3 回傾きを流すと持ち上げ検知してタイヤ緊急停止＋isPickedUp == true
      for (var i = 0; i < 3; i++) {
        accelCtrl.add(AccelerometerEvent(7, 7, 0, DateTime.now()));
        await Future<void>.delayed(Duration.zero);
      }
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(container.read(robotControllerProvider).isPickedUp, isTrue);
      expect(container.read(robotControllerProvider).mood, RobotMood.surprised);
      expect(fakeAudio.playedEffects, contains('surprised'));

      // 戻すと復帰
      for (var i = 0; i < 3; i++) {
        accelCtrl.add(AccelerometerEvent(0, 9.8, 0, DateTime.now()));
        await Future<void>.delayed(Duration.zero);
      }
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(container.read(robotControllerProvider).isPickedUp, isFalse);
    });

    test('handles hand gestures, zone petting, bond XP, and Gemini 2.0 tools',
        () async {
      container.read(robotControllerProvider);
      await Future<void>.delayed(const Duration(milliseconds: 40));
      final ctrl = container.read(robotControllerProvider.notifier);

      await ctrl.onPettedAt(normalizedX: 0.2);
      expect(fakeAudio.playedEffects, contains('tickle'));
      expect(container.read(robotControllerProvider).bond.xp, greaterThan(0));

      await ctrl.startLiveSession();
      fakeLive
        ..emitToolCall(
          id: 'p1',
          name: 'remember_place',
          args: {'name': 'ソファ前', 'note': 'ひなた'},
        )
        ..emitToolCall(
          id: 'p2',
          name: 'perform_behavior',
          args: {'behavior': 'curious_peek'},
        )
        ..emitToolCall(
          id: 'p3',
          name: 'play_sound_effect',
          args: {'effect': 'victory'},
        )
        ..emitToolCall(
          id: 'p4',
          name: 'start_play_activity',
          args: {'activity': 'rock_paper_scissors'},
        );
      await Future<void>.delayed(const Duration(milliseconds: 80));

      expect(container.read(robotControllerProvider).savedPlaces.length, 1);
      expect(
        container.read(robotControllerProvider).playActivity.type,
        PlayActivityType.rockPaperScissors,
      );
      expect(fakeAudio.playedEffects, contains('victory'));

      // カメラがピースサインを出したらじゃんけんの手として決着する
      fakeCamera.emitFace(
        const FaceDetectionResult(
          detected: true,
          centerX: 0.5,
          centerY: 0.5,
          width: 0.2,
          height: 0.2,
          dualCameraActive: true,
          activeCamera: 'front',
          handGesture: HandGesture.peace,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(
        container.read(robotControllerProvider).playActivity.lastPlayerHand,
        RpsHand.scissors,
      );
      expect(
        container.read(robotControllerProvider).playActivity.round,
        greaterThanOrEqualTo(2),
      );

      await ctrl.stopPlayActivity();
      expect(
        container.read(robotControllerProvider).playActivity.isActive,
        isFalse,
      );
    });

    test('supports Hide-and-Seek 2.0 target verification and multi-person',
        () async {
      container.read(robotControllerProvider);
      await Future<void>.delayed(const Duration(milliseconds: 40));
      final ctrl = container.read(robotControllerProvider.notifier);
      await ctrl.startLiveSession();

      final started = await ctrl.startHideAndSeek(
        countdownSec: 5,
        targetDescription: '赤い服の子',
        targetCount: 2,
      );
      expect(started, isTrue);
      await ctrl.startHideAndSeekSearchNow();
      await Future<void>.delayed(const Duration(milliseconds: 60));

      // 人物検出（2フレーム）→ verifyingTarget で停止し Gemini へ確認依頼
      const personFrame = FaceDetectionResult(
        detected: true,
        centerX: 0.5,
        centerY: 0.5,
        width: 0.14,
        height: 0.18,
        dualCameraActive: true,
        activeCamera: 'front',
      );
      fakeCamera.emitFace(personFrame);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      fakeCamera.emitFace(personFrame);
      await Future<void>.delayed(const Duration(milliseconds: 60));

      expect(
        container.read(robotControllerProvider).hideAndSeek.phase,
        HideAndSeekPhase.verifyingTarget,
      );

      // 別人（パパ）だった場合は探索継続へ戻る
      fakeLive.emitToolCall(
        id: 'v1',
        name: 'verify_hide_and_seek_target',
        args: {'is_target': false, 'person_description': 'パパ'},
      );
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(
        container.read(robotControllerProvider).hideAndSeek.phase,
        HideAndSeekPhase.searching,
      );

      // 直接ターゲット発見解決（1人目 → foundCount=1, targetCount=2 なので継続）
      fakeCamera.emitFace(personFrame);
      await ctrl.resolveHideAndSeekTargetVerification(
        isTarget: true,
        locationNote: 'カーテンの後ろ',
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
      // 1人目発見時は foundCount=1 で完了にせず次を探す準備フェーズになる
      expect(
        container.read(robotControllerProvider).hideAndSeek.foundCount,
        1,
      );

      await ctrl.stopHideAndSeek();
    });
  });

  group('UI 2.0 Widgets & Responsive Overflow Check', () {
    testWidgets(
      'RobotHomeScreen displays aura, thought bubble, play HUD, and fits '
      'compact 667x375 landscape without overflow',
      (tester) async {
        tester.view.physicalSize = const Size(667, 375);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(const ProviderScope(child: AiBotApp()));
        await tester.pump(const Duration(milliseconds: 100));

        // 操作ドロワーを開く
        await tester.tap(find.byTooltip('操作パネル表示'));
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.byKey(const Key('play_rps_chip')), findsOneWidget);
        expect(find.byKey(const Key('play_daruma_chip')), findsOneWidget);
        expect(find.byKey(const Key('play_show_chip')), findsOneWidget);
        expect(find.byKey(const Key('play_dance_chip')), findsOneWidget);
        expect(find.byKey(const Key('autonomous_life_chip')), findsOneWidget);
        expect(find.byKey(const Key('remember_place_chip')), findsOneWidget);

        // じゃんけんチップをタップすると PlayActivityOverlay と思考ふきだしが出る
        await tester.tap(find.byKey(const Key('play_rps_chip')));
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.byType(PlayActivityOverlay), findsOneWidget);
        expect(find.byType(AmbientAuraOverlay), findsOneWidget);
        expect(
          find.byKey(const Key('companion_thought_bubble')),
          findsOneWidget,
        );

        // じゃんけんの手ボタンで 1 ラウンド遊べる
        await tester.tap(find.byKey(const Key('rps_btn_rock')));
        await tester.pump(const Duration(seconds: 2));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('SettingsScreen exposes AI Bot 2.0 switches and places',
        (tester) async {
      final memRepo = MemoryRepository(InMemoryKeyValueStore());
      await memRepo.save(
        BotMemorySnapshot.empty.savePlace(
          name: 'キッチン',
          x: 1.2,
          z: -0.5,
          now: DateTime(2026),
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [memoryRepositoryProvider.overrideWithValue(memRepo)],
          child: const MaterialApp(home: SettingsScreen()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 80));

      final sw = find.byKey(const Key('autonomous_life_switch'));
      await tester.scrollUntilVisible(
        sw,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump();
      expect(sw, findsOneWidget);

      final placeFinder = find.text('キッチン');
      await tester.scrollUntilVisible(
        placeFinder,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump();
      expect(placeFinder, findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}

class _FakePlayBleService() extends BleRobotService {
  final _statusCtrl = StreamController<BleConnectionStatus>.broadcast();
  final _telemCtrl = StreamController<BotTelemetry>.broadcast();

  @override
  Stream<BleConnectionStatus> get statusStream => _statusCtrl.stream;

  @override
  Stream<BotTelemetry> get telemetryStream => _telemCtrl.stream;

  @override
  Future<void> sendMotor({
    required int leftPct,
    required int rightPct,
    bool emergencyStop = false,
    bool bypassTofGuard = false,
  }) async {}

  @override
  Future<void> dispose() async {
    await _statusCtrl.close();
    await _telemCtrl.close();
  }
}

class _FakePlayCameraService() extends DualCameraService {
  final _visionCtrl = StreamController<FaceDetectionResult>.broadcast();

  @override
  Stream<FaceDetectionResult> get visionStream => _visionCtrl.stream;

  void emitFace(FaceDetectionResult face) => _visionCtrl.add(face);

  @override
  Future<({bool dualActive, String activeCamera, bool lidarActive})> start({
    required bool dualCamera,
    String preferredCamera = 'front',
  }) async => (
    dualActive: dualCamera,
    activeCamera: preferredCamera,
    lidarActive: true,
  );

  @override
  Future<Uint8List?> captureJpeg({
    CameraCaptureMode mode = CameraCaptureMode.dualComposite,
    int maxWidth = 768,
    double quality = 0.70,
  }) async => Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9]);

  Future<void> dispose() => _visionCtrl.close();
}

class _FakePlaySpatialService() extends ArkitSpatialService {
  final _spatialCtrl = StreamController<ArkitSpatialUpdate>.broadcast();

  @override
  Stream<ArkitSpatialUpdate> get spatialStream => _spatialCtrl.stream;

  @override
  Future<bool> isSupported() async => false;

  @override
  Future<void> stop() async {}

  Future<void> dispose() => _spatialCtrl.close();
}

class _FakePlayAudioService() extends LiveAudioService {
  final _levelCtrl = StreamController<double>.broadcast();
  final List<String> playedEffects = [];

  @override
  Stream<double> get outputLevelStream => _levelCtrl.stream;

  @override
  Stream<Uint8List> get micStream => const Stream.empty();

  @override
  Future<bool> startCapture() async => true;

  @override
  Future<void> stopCapture() async {}

  @override
  Future<void> clearPlayback() async {}

  @override
  Future<void> playSoundEffect({
    required String effect,
    required String persona,
  }) async {
    playedEffects.add(effect);
  }

  Future<void> dispose() => _levelCtrl.close();
}

class _FakePlayLiveService() extends GeminiLiveService {
  final _connCtrl = StreamController<bool>.broadcast();
  final _eventsCtrl = StreamController<GeminiLiveServerEvent>.broadcast();
  final _errCtrl = StreamController<String>.broadcast();
  final List<String> sentTexts = [];
  bool _connected = false;

  @override
  bool get isConnected => _connected;

  @override
  Stream<bool> get connectionStream => _connCtrl.stream;

  @override
  Stream<GeminiLiveServerEvent> get events => _eventsCtrl.stream;

  @override
  Stream<String> get errorStream => _errCtrl.stream;

  void emitToolCall({
    required String id,
    required String name,
    required Map<String, dynamic> args,
  }) {
    _eventsCtrl.add(
      GeminiLiveServerEvent(
        toolCalls: [GeminiToolCall(id: id, name: name, args: args)],
      ),
    );
  }

  @override
  void sendText(String text) => sentTexts.add(text);

  @override
  void sendToolResponse({
    required String id,
    required String name,
    required Map<String, dynamic> result,
  }) {}

  @override
  Future<bool> connect({
    String apiKey = '',
    String ephemeralToken = '',
    String modelName = GeminiLiveProtocol.defaultModelName,
    String? memoryPromptBlock,
    String? resumptionHandle,
    FaceStyle faceStyle = FaceStyle.catRive,
  }) async {
    _connected = true;
    _connCtrl.add(true);
    return true;
  }

  @override
  Future<void> disconnect() async {
    _connected = false;
    _connCtrl.add(false);
  }

  @override
  Future<void> dispose() async {
    await _connCtrl.close();
    await _eventsCtrl.close();
    await _errCtrl.close();
  }
}
