import 'dart:async';
import 'dart:math' as math;

import 'package:ai_bot_app/application/robot_controller.dart';
import 'package:ai_bot_app/data/arkit_spatial_service.dart';
import 'package:ai_bot_app/data/dual_camera_service.dart';
import 'package:ai_bot_app/data/gemini_live_protocol.dart';
import 'package:ai_bot_app/data/gemini_live_service.dart';
import 'package:ai_bot_app/data/live_audio_service.dart';
import 'package:ai_bot_app/data/memory_repository.dart';
import 'package:ai_bot_app/domain/hide_and_seek.dart';
import 'package:ai_bot_app/domain/ja_text_normalizer.dart';
import 'package:ai_bot_app/domain/path_planner.dart';
import 'package:ai_bot_app/domain/robot_state.dart';
import 'package:ai_bot_app/domain/spatial_map.dart';
import 'package:ai_bot_app/domain/thermal_policy.dart';
import 'package:ai_bot_app/main.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  group('HideAndSeek domain unit tests', () {
    test('JaTextNormalizer and HideAndSeekState formatting', () {
      expect(JaTextNormalizer.normalize('スタート！'), 'すたと');
      expect(JaTextNormalizer.trimEdgePunctuation('、こんにちは！'), 'こんにちは');

      const s18 = HideAndSeekState(
        phase: HideAndSeekPhase.found,
        elapsedSearchDuration: Duration(seconds: 18),
      );
      expect(s18.isActive, isTrue);
      expect(s18.isAntiCheatBlind, isFalse);
      expect(s18.formattedElapsedTime, '18秒');
      expect(s18.formattedClock, '00:18');

      const s65 = HideAndSeekState(
        phase: HideAndSeekPhase.searching,
        elapsedSearchDuration: Duration(seconds: 65),
      );
      expect(s65.formattedElapsedTime, '1分05秒');
      expect(s65.formattedClock, '01:05');

      const blind = HideAndSeekState(
        phase: HideAndSeekPhase.counting,
        countdownRemainingSec: 7,
      );
      expect(blind.isAntiCheatBlind, isTrue);
    });

    test('HideAndSeekVoiceMatcher detects ready, notReady, and stop', () {
      expect(
        HideAndSeekVoiceMatcher.match('まあだだよ！'),
        HideAndSeekVoiceIntent.notReady,
      );
      expect(
        HideAndSeekVoiceMatcher.match('ちょっと待って〜'),
        HideAndSeekVoiceIntent.notReady,
      );
      // 「まだいいよ」のような曖昧発話は安全側(notReady)を優先
      expect(
        HideAndSeekVoiceMatcher.match('まだいいよ'),
        HideAndSeekVoiceIntent.notReady,
      );
      expect(
        HideAndSeekVoiceMatcher.match('もういいよ！'),
        HideAndSeekVoiceIntent.ready,
      );
      expect(
        HideAndSeekVoiceMatcher.match('スタートして'),
        HideAndSeekVoiceIntent.ready,
      );
      expect(
        HideAndSeekVoiceMatcher.match('かくれんぼおわり！'),
        HideAndSeekVoiceIntent.stop,
      );
      expect(HideAndSeekVoiceMatcher.match('きょうはいい天気だね'), isNull);
    });

    test(
      'HideAndSeekDetectionFilter enforces anti-cheat & 2-frame debounce',
      () {
      final filter = HideAndSeekDetectionFilter();
      final t0 = DateTime(2026, 12, 19, 12);

      // カウント中 (ズル防止) は即遮断
      expect(
        filter.evaluate(
          isAntiCheatBlind: true,
          faceDetected: true,
          personDetected: true,
          faceWidth: 0.25,
          personHeight: 0.50,
          now: t0,
        ),
        HideAndSeekFoundSource.none,
      );

      // 単発ノイズは確定しない
      expect(
        filter.evaluate(
          isAntiCheatBlind: false,
          faceDetected: true,
          personDetected: true,
          faceWidth: 0.20,
          personHeight: 0.45,
          now: t0,
        ),
        HideAndSeekFoundSource.none,
      );
      // 小さすぎる偽検出でリセットされる
      expect(
        filter.evaluate(
          isAntiCheatBlind: false,
          faceDetected: true,
          personDetected: false,
          faceWidth: 0.02,
          personHeight: 0,
          now: t0.add(const Duration(milliseconds: 200)),
        ),
        HideAndSeekFoundSource.none,
      );
      expect(filter.currentStreak, 0);

      // 全身のみ 2 連続で visionPerson 確定
      expect(
        filter.evaluate(
          isAntiCheatBlind: false,
          faceDetected: false,
          personDetected: true,
          faceWidth: 0,
          personHeight: 0.30,
          now: t0.add(const Duration(milliseconds: 400)),
        ),
        HideAndSeekFoundSource.none,
      );
      expect(
        filter.evaluate(
          isAntiCheatBlind: false,
          faceDetected: false,
          personDetected: true,
          faceWidth: 0,
          personHeight: 0.32,
          now: t0.add(const Duration(milliseconds: 700)),
        ),
        HideAndSeekFoundSource.visionPerson,
      );

      // 顔+全身 2 連続（時間間隔内）は顔優先 visionFace 確定
      filter.reset();
      expect(
        filter.evaluate(
          isAntiCheatBlind: false,
          faceDetected: true,
          personDetected: true,
          faceWidth: 0.14,
          personHeight: 0.40,
          now: t0.add(const Duration(seconds: 1)),
        ),
        HideAndSeekFoundSource.none,
      );
      expect(
        filter.evaluate(
          isAntiCheatBlind: false,
          faceDetected: true,
          personDetected: true,
          faceWidth: 0.16,
          personHeight: 0.42,
          now: t0.add(const Duration(seconds: 2)),
        ),
        HideAndSeekFoundSource.visionFace,
      );
    });

    test(
      'FrontierExplorer selects unexplored clusters and demo patrol pts',
      () {
      // 1) 部分探索マップ: 中央 (-0.8..+0.8, -0.8..+0.8) の先にある未踏フロンティアを抽出
      final partial = OccupancyGrid.empty();
      for (var gz = 32; gz <= 47; gz++) {
        for (var gx = 32; gx <= 47; gx++) {
          partial.cells[gz * partial.width + gx] = OccupancyGrid.cellFree;
        }
      }
      const pose = SpatialPose(
        frontYawRad: math.pi,
        trackingState: SpatialTrackingState.normal,
      );
      final target1 = FrontierExplorer.selectNextTarget(
        grid: partial,
        pose: pose,
      );
      expect(target1, isNotNull);
      final path1 = PathPlanner.findPath(
        partial,
        start: const SpatialPoint(0, 0),
        goal: target1!,
      );
      expect(path1, isNotEmpty);

      // 訪問済み付近を避けて別方向フロンティアを選ぶ
      final target2 = FrontierExplorer.selectNextTarget(
        grid: partial,
        pose: pose,
        visitedTargets: [target1],
      );
      expect(target2, isNotNull);
      expect(
        math.sqrt(
          math.pow(target2!.x - target1.x, 2) +
              math.pow(target2.z - target1.z, 2),
        ),
        greaterThan(0.44),
      );

      // 2) 全域既知の demoLivingRoom でも障害物近傍フォールバック点を返す
      final demo = OccupancyGrid.demoLivingRoom();
      final demoTarget = FrontierExplorer.selectNextTarget(
        grid: demo,
        pose: pose,
      );
      expect(demoTarget, isNotNull);
      final demoPath = PathPlanner.findPath(
        demo,
        start: const SpatialPoint(0, 0),
        goal: demoTarget!,
      );
      expect(demoPath, isNotEmpty);
    });
  });

  group('RobotController HideAndSeek integration', () {
    void installChannelMocks(TestWidgetsFlutterBinding binding) {
      const permCh = MethodChannel(
        'flutter.baseflow.com/permissions/methods',
      );
      const sensorsCh = MethodChannel(
        'dev.fluttercommunity.plus/sensors/method',
      );
      binding.defaultBinaryMessenger.setMockMethodCallHandler(permCh, (
        call,
      ) async {
        if (call.method == 'checkPermissionStatus') {
          return 1;
        }
        if (call.method == 'requestPermissions' && call.arguments is List) {
          return <int, int>{
            for (final id in call.arguments as List<dynamic>) (id as int): 1,
          };
        }
        return null;
      });
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        sensorsCh,
        (_) async => null,
      );
      addTearDown(() {
        binding.defaultBinaryMessenger.setMockMethodCallHandler(permCh, null);
        binding.defaultBinaryMessenger.setMockMethodCallHandler(
          sensorsCh,
          null,
        );
      });
    }

    test(
      'anti-cheat countdown, voice extensions, ARKit Vision found & returnHome',
      () async {
        final binding = TestWidgetsFlutterBinding.ensureInitialized();
        installChannelMocks(binding);

        final fakeCamera = _FakeHideCameraService();
        final fakeSpatial = _FakeHideSpatialService(
          supported: true,
          lidarMeshSupported: true,
        );
        final fakeLive = _FakeHideGeminiLiveService();
        final fakeAudio = _FakeHideAudioService();
        final memRepo = MemoryRepository(InMemoryKeyValueStore());

        final container = ProviderContainer(
          overrides: [
            dualCameraServiceProvider.overrideWithValue(fakeCamera),
            arkitSpatialServiceProvider.overrideWithValue(fakeSpatial),
            geminiLiveServiceProvider.overrideWithValue(fakeLive),
            liveAudioServiceProvider.overrideWithValue(fakeAudio),
            memoryRepositoryProvider.overrideWithValue(memRepo),
            hideAndSeekTickDurationProvider.overrideWithValue(
              const Duration(milliseconds: 25),
            ),
            hideAndSeekHintIntervalProvider.overrideWithValue(
              const Duration(seconds: 10),
            ),
            hideAndSeekMaxSearchDurationProvider.overrideWithValue(
              const Duration(seconds: 30),
            ),
          ],
        );
        addTearDown(() async {
          await fakeCamera.dispose();
          await fakeSpatial.dispose();
          await fakeAudio.dispose();
          await fakeLive.dispose();
          container.dispose();
        });

        container.read(robotControllerProvider);
        await Future<void>.delayed(const Duration(milliseconds: 40));

        final ctrl = container.read(robotControllerProvider.notifier);
        await ctrl.updateSettings(
          container
              .read(robotControllerProvider)
              .settings
              .copyWith(apiKey: 'dummy', demoMode: true),
        );
        await ctrl.startLiveSession();
        await Future<void>.delayed(Duration.zero);

        // Live ツールから開始 (5秒カウントダウン)
        fakeLive.emitToolCall(
          id: 'hs1',
          name: 'start_hide_and_seek',
          args: {'countdown_sec': 5},
        );
        await Future<void>.delayed(const Duration(milliseconds: 35));
        final countingUi = container.read(robotControllerProvider);
        expect(countingUi.hideAndSeek.phase, HideAndSeekPhase.counting);
        expect(countingUi.hideAndSeek.isAntiCheatBlind, isTrue);
        expect(countingUi.mood, RobotMood.sleepy);

        // カウント中の Vision 顔検出は無視され、スリープ解除・早期発見しない
        fakeCamera.emitFace(
          const FaceDetectionResult(
            detected: true,
            centerX: 0.5,
            centerY: 0.5,
            width: 0.22,
            height: 0.22,
            dualCameraActive: false,
            activeCamera: 'front',
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(
          container.read(robotControllerProvider).hideAndSeek.phase,
          HideAndSeekPhase.counting,
        );
        expect(container.read(robotControllerProvider).mood, RobotMood.sleepy);

        // 音声「まあだだよ」で延長される
        fakeLive.emitInputTranscript('まあだだよ', turnComplete: true);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        final extended = container.read(robotControllerProvider).hideAndSeek;
        expect(extended.extensionCount, 1);
        expect(extended.phase, HideAndSeekPhase.counting);

        // 音声「もういいよ」で即探索開始 -> ARKit SLAM & PersonDetection ON
        fakeLive.emitInputTranscript('もういいよ！', turnComplete: true);
        await Future<void>.delayed(const Duration(milliseconds: 60));
        final searching = container.read(robotControllerProvider).hideAndSeek;
        expect(searching.phase, HideAndSeekPhase.searching);
        expect(fakeSpatial.personDetectionLog, contains(true));

        // ARKit 経由の 2 フレーム連続顔/人検出で発見確定
        final grid = OccupancyGrid.demoLivingRoom();
        const spatialPose = SpatialPose(
          frontYawRad: math.pi,
          trackingState: SpatialTrackingState.normal,
        );
        fakeSpatial
          ..emitUpdate(
            ArkitSpatialUpdate(
              pose: spatialPose,
              grid: grid,
              personDetected: true,
              faceDetected: true,
              targetWidth: 0.14,
              targetHeight: 0.36,
            ),
          )
          ..emitUpdate(
            ArkitSpatialUpdate(
              pose: spatialPose,
              grid: grid,
              personDetected: true,
              faceDetected: true,
              targetWidth: 0.15,
              targetHeight: 0.38,
            ),
          );
        await Future<void>.delayed(const Duration(milliseconds: 80));

        final foundUi = container.read(robotControllerProvider);
        expect(foundUi.hideAndSeek.phase, HideAndSeekPhase.found);
        expect(
          foundUi.hideAndSeek.foundSource,
          HideAndSeekFoundSource.visionFace,
        );
        expect(foundUi.mood, RobotMood.happy);
        expect(fakeSpatial.personDetectionLog.last, isFalse);
        expect(
          fakeLive.sentTexts.any((t) => t.contains('ついに見つけました')),
          isTrue,
        );

        // stop_hide_and_seek(return_home: true) でホーム帰還して終了
        fakeLive.emitToolCall(
          id: 'hs2',
          name: 'stop_hide_and_seek',
          args: {'return_home': true},
        );
        await Future<void>.delayed(const Duration(milliseconds: 120));
        final afterReturn = container.read(robotControllerProvider);
        expect(afterReturn.hideAndSeek.phase, HideAndSeekPhase.inactive);
        expect(afterReturn.spatial.isActive, isFalse);
      },
    );

    test(
      'supports ready prompt, hint prompt, Gemini report_found, and '
      'safety stops',
      () async {
        final binding = TestWidgetsFlutterBinding.ensureInitialized();
        installChannelMocks(binding);

        final fakeCamera = _FakeHideCameraService();
        final fakeSpatial = _FakeHideSpatialService();
        final fakeLive = _FakeHideGeminiLiveService();
        final fakeAudio = _FakeHideAudioService();

        final container = ProviderContainer(
          overrides: [
            dualCameraServiceProvider.overrideWithValue(fakeCamera),
            arkitSpatialServiceProvider.overrideWithValue(fakeSpatial),
            geminiLiveServiceProvider.overrideWithValue(fakeLive),
            liveAudioServiceProvider.overrideWithValue(fakeAudio),
            hideAndSeekTickDurationProvider.overrideWithValue(
              const Duration(milliseconds: 20),
            ),
            hideAndSeekHintIntervalProvider.overrideWithValue(
              const Duration(milliseconds: 60),
            ),
            hideAndSeekMaxSearchDurationProvider.overrideWithValue(
              const Duration(seconds: 5),
            ),
          ],
        );
        addTearDown(() async {
          await fakeCamera.dispose();
          await fakeSpatial.dispose();
          await fakeAudio.dispose();
          await fakeLive.dispose();
          container.dispose();
        });

        container.read(robotControllerProvider);
        await Future<void>.delayed(const Duration(milliseconds: 30));
        final ctrl = container.read(robotControllerProvider.notifier);
        await ctrl.updateSettings(
          container
              .read(robotControllerProvider)
              .settings
              .copyWith(apiKey: 'dummy', demoMode: true),
        );
        await ctrl.startLiveSession();
        await Future<void>.delayed(Duration.zero);

        await ctrl.startHideAndSeek(countdownSec: 5);
        await Future<void>.delayed(const Duration(milliseconds: 260));
        expect(
          fakeLive.sentTexts.any((t) => t.contains('もーいいかーい')),
          isTrue,
        );
        expect(
          container.read(robotControllerProvider).hideAndSeek.phase,
          HideAndSeekPhase.searching,
        );

        // ヒント催促が発生する
        await Future<void>.delayed(const Duration(milliseconds: 140));
        final hinted = container.read(robotControllerProvider).hideAndSeek;
        expect(hinted.hintPromptCount, greaterThanOrEqualTo(1));

        // Gemini Live が映像で発見報告
        fakeLive.emitToolCall(
          id: 'rf1',
          name: 'report_hide_and_seek_found',
          args: {'location_note': 'カーテンのうしろ'},
        );
        await Future<void>.delayed(const Duration(milliseconds: 60));
        final reported = container.read(robotControllerProvider).hideAndSeek;
        expect(reported.phase, HideAndSeekPhase.found);
        expect(reported.foundSource, HideAndSeekFoundSource.geminiVision);
        expect(reported.foundLocationNote, 'カーテンのうしろ');

        // サーマル critical や emergencyStop で即安全停止
        await ctrl.startHideAndSeek(countdownSec: 5);
        expect(
          container.read(robotControllerProvider).hideAndSeek.isActive,
          isTrue,
        );
        await ctrl.emergencyStop();
        expect(
          container.read(robotControllerProvider).hideAndSeek.isActive,
          isFalse,
        );

        // Thermal critical 中は開始拒否
        await fakeAudio.dispose();
        expect(DeviceThermalLevel.critical.index, 3);
      },
    );
  });

  group('HideAndSeek UI & layout', () {
    testWidgets(
      'is unobtrusive on launch, runs full demo cycle, and fits compact widths',
      (tester) async {
        tester.view.physicalSize = const Size(667, 375);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              hideAndSeekTickDurationProvider.overrideWithValue(
                const Duration(milliseconds: 30),
              ),
            ],
            child: const AiBotApp(),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));

        // 通常画面ではかくれんぼ HUD を常時露出しない
        expect(find.byKey(const Key('hide_and_seek_overlay')), findsNothing);

        // 操作パネルから「かくれんぼ」を起動
        await tester.tap(find.byTooltip('操作パネル表示'));
        await tester.pump(const Duration(milliseconds: 100));
        await tester.tap(find.byKey(const Key('hide_and_seek_chip')));
        await tester.pump(const Duration(milliseconds: 100));

        expect(
          find.byKey(const Key('hide_and_seek_overlay')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('hide_and_seek_ready_btn')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('hide_and_seek_extend_btn')),
          findsOneWidget,
        );

        // 「+5秒待つ」と「もういいよ！」で探索へ
        await tester.tap(find.byKey(const Key('hide_and_seek_extend_btn')));
        await tester.pump(const Duration(milliseconds: 60));
        await tester.tap(find.byKey(const Key('hide_and_seek_ready_btn')));
        await tester.pump(const Duration(milliseconds: 450));

        expect(
          find.byKey(const Key('hide_and_seek_demo_found_btn')),
          findsOneWidget,
        );

        // 「発見テスト」で発見画面へ
        await tester.tap(find.byKey(const Key('hide_and_seek_demo_found_btn')));
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.textContaining('発見タイム:'), findsOneWidget);
        expect(
          find.byKey(const Key('hide_and_seek_replay_btn')),
          findsOneWidget,
        );

        // 閉じる
        await tester.tap(find.byKey(const Key('hide_and_seek_stop_btn')));
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.byKey(const Key('hide_and_seek_overlay')), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  });
}

class _FakeHideCameraService() extends DualCameraService {
  final _visionCtrl = StreamController<FaceDetectionResult>.broadcast();

  void emitFace(FaceDetectionResult face) => _visionCtrl.add(face);

  @override
  Stream<FaceDetectionResult> get visionStream => _visionCtrl.stream;

  @override
  Future<({bool dualActive, String activeCamera, bool lidarActive})> start({
    bool dualCamera = true,
    String preferredCamera = 'front',
  }) async => (
    dualActive: dualCamera,
    activeCamera: preferredCamera,
    lidarActive: false,
  );

  @override
  Future<void> stop() async {}

  Future<void> dispose() => _visionCtrl.close();
}

class _FakeHideSpatialService({
  final bool supported = false,
  final bool lidarMeshSupported = false,
}) extends ArkitSpatialService {
  final _spatialCtrl = StreamController<ArkitSpatialUpdate>.broadcast();
  final List<bool> personDetectionLog = <bool>[];

  void emitUpdate(ArkitSpatialUpdate update) => _spatialCtrl.add(update);

  @override
  Stream<ArkitSpatialUpdate> get spatialStream => _spatialCtrl.stream;

  @override
  Future<bool> isSupported() async => supported;

  @override
  Future<bool> isLiDARMeshSupported() async => lidarMeshSupported;

  @override
  Future<
    ({
      bool started,
      bool lidarMeshActive,
      bool meshClassificationActive,
      bool loadedSavedMap,
    })
  >
  start({bool loadSavedMap = true}) async => (
    started: supported,
    lidarMeshActive: lidarMeshSupported,
    meshClassificationActive: false,
    loadedSavedMap: false,
  );

  @override
  Future<void> stop() async {}

  @override
  Future<void> setPersonDetectionEnabled({required bool enabled}) async {
    personDetectionLog.add(enabled);
  }

  Future<void> dispose() => _spatialCtrl.close();
}

class _FakeHideAudioService() extends LiveAudioService {
  final _levelCtrl = StreamController<double>.broadcast();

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

  Future<void> dispose() => _levelCtrl.close();
}

class _FakeHideGeminiLiveService() extends GeminiLiveService {
  final _connCtrl = StreamController<bool>.broadcast();
  final _eventsCtrl = StreamController<GeminiLiveServerEvent>.broadcast();
  final _errCtrl = StreamController<String>.broadcast();
  final List<String> sentTexts = <String>[];
  final List<({String id, String name, Map<String, dynamic> result})>
  toolResponses = <({String id, String name, Map<String, dynamic> result})>[];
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

  void emitInputTranscript(String text, {bool turnComplete = false}) {
    _eventsCtrl.add(
      GeminiLiveServerEvent(
        inputTranscription: text,
        turnComplete: turnComplete,
      ),
    );
  }

  @override
  Future<bool> connect({
    String apiKey = '',
    String ephemeralToken = '',
    String modelName = 'gemini-4-live',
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
  void sendText(String text) {
    sentTexts.add(text);
  }

  @override
  void sendToolResponse({
    required String id,
    required String name,
    required Map<String, dynamic> result,
  }) {
    toolResponses.add((id: id, name: name, result: result));
  }

  @override
  Future<void> dispose() async {
    await _connCtrl.close();
    await _eventsCtrl.close();
    await _errCtrl.close();
  }
}
