import 'dart:async';

import 'package:ai_bot_app/application/robot_controller.dart';
import 'package:ai_bot_app/data/arkit_spatial_service.dart';
import 'package:ai_bot_app/data/dual_camera_service.dart';
import 'package:ai_bot_app/data/gemini_live_protocol.dart';
import 'package:ai_bot_app/data/gemini_live_service.dart';
import 'package:ai_bot_app/data/haptics_service.dart';
import 'package:ai_bot_app/data/live_audio_service.dart';
import 'package:ai_bot_app/data/memory_repository.dart';
import 'package:ai_bot_app/data/thermal_monitor_service.dart';
import 'package:ai_bot_app/domain/character_profile.dart';
import 'package:ai_bot_app/domain/motion_controller.dart';
import 'package:ai_bot_app/domain/robot_state.dart';
import 'package:ai_bot_app/domain/spatial_map.dart';
import 'package:ai_bot_app/domain/thermal_policy.dart';
import 'package:ai_bot_app/ui/screens/robot_home_screen.dart';
import 'package:ai_bot_app/ui/screens/vision_monitor_screen.dart';
import 'package:ai_bot_app/ui/widgets/spatial_map_overlay.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  group('ThermalPolicy, fuseFrontDistanceMm, FaceDetectionResult', () {
    test('ThermalPolicy maps all 4 levels and throttles monotonically', () {
      expect(ThermalPolicy.parseLevel('nominal'), DeviceThermalLevel.nominal);
      expect(ThermalPolicy.parseLevel('fair'), DeviceThermalLevel.fair);
      expect(ThermalPolicy.parseLevel('serious'), DeviceThermalLevel.serious);
      expect(ThermalPolicy.parseLevel('critical'), DeviceThermalLevel.critical);
      expect(ThermalPolicy.parseLevel('unknown'), DeviceThermalLevel.nominal);

      final nom = ThermalPolicy.forLevel(DeviceThermalLevel.nominal);
      final fair = ThermalPolicy.forLevel(DeviceThermalLevel.fair);
      final serious = ThermalPolicy.forLevel(DeviceThermalLevel.serious);
      final crit = ThermalPolicy.forLevel(DeviceThermalLevel.critical);

      expect(nom.visionFps, greaterThan(fair.visionFps));
      expect(fair.visionFps, greaterThan(serious.visionFps));
      expect(serious.visionFps, greaterThan(crit.visionFps));
      expect(nom.effectiveLiveVideoIntervalSec(spatialActive: false), 2);
      expect(fair.effectiveLiveVideoIntervalSec(spatialActive: false), 2);
      expect(serious.effectiveLiveVideoIntervalSec(spatialActive: false), 3);
      expect(crit.effectiveLiveVideoIntervalSec(spatialActive: false), 4);
      expect(nom.effectiveLiveVideoIntervalSec(spatialActive: true), 1);
      expect(fair.effectiveLiveVideoIntervalSec(spatialActive: true), 1);
      expect(serious.effectiveLiveVideoIntervalSec(spatialActive: true), 2);
      expect(crit.effectiveLiveVideoIntervalSec(spatialActive: true), 4);
      expect(nom.showThermalPill, isFalse);
      expect(fair.showThermalPill, isFalse);
      expect(serious.showThermalPill, isTrue);
      expect(serious.forceSingleCamera, isFalse);
      expect(crit.showThermalPill, isTrue);
      expect(crit.forceSingleCamera, isTrue);
      expect(crit.pauseSpatialExploration, isTrue);
    });

    test(
      'fuseFrontDistanceMm chooses safer minimum across ToF & TrueDepth',
      () {
        expect(
          MotionController.fuseFrontDistanceMm(
            tofFrontMm: 600,
            trueDepthFrontMm: 420,
          ),
          420,
        );
        expect(
          MotionController.fuseFrontDistanceMm(
            tofFrontMm: 0xFFFF,
            trueDepthFrontMm: 350,
          ),
          350,
        );
        expect(
          MotionController.fuseFrontDistanceMm(
            tofFrontMm: 280,
            trueDepthFrontMm: 0xFFFF,
          ),
          280,
        );
        expect(
          MotionController.fuseFrontDistanceMm(
            tofFrontMm: 0xFFFF,
            trueDepthFrontMm: 6000,
          ),
          0xFFFF,
        );
      },
    );

    test('FaceDetectionResult smile, TrueDepth, and copyWith reset', () {
      const face = FaceDetectionResult(
        detected: true,
        centerX: 0.5,
        centerY: 0.5,
        width: 0.3,
        height: 0.3,
        dualCameraActive: false,
        activeCamera: 'front',
        frontTrueDepthActive: true,
        frontDepthMm: 520,
        smileScore: 0.72,
        isLookingAtRobot: true,
      );
      expect(face.hasFrontTrueDepth, isTrue);
      expect(face.isSmiling, isTrue);
      expect(face.frontDepthDisplay, '52cm');

      final cleared = face.copyWith(frontTrueDepthActive: false);
      expect(cleared.hasFrontTrueDepth, isFalse);
      expect(cleared.frontDepthMm, 0xFFFF);
      expect(cleared.smileScore, 0.72);
    });
  });

  group('HapticsService & ThermalMonitorService channels', () {
    test('HapticsService sends wire patterns & falls back cleanly', () async {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      const ch = MethodChannel('ai_bot/haptics');
      final calls = <MethodCall>[];

      binding.defaultBinaryMessenger.setMockMethodCallHandler(ch, (c) async {
        calls.add(c);
        if (c.method == 'isSupported') {
          return true;
        }
        if (c.method == 'playPattern') {
          return true;
        }
        return null;
      });
      addTearDown(
        () => binding.defaultBinaryMessenger.setMockMethodCallHandler(ch, null),
      );

      final haptics = HapticsService();
      expect(await haptics.isSupported(), isTrue);
      await haptics.play(PetHapticPattern.forPersona(CharacterPersona.cat));
      await haptics.play(PetHapticPattern.forPersona(CharacterPersona.dog));
      await haptics.play(
        PetHapticPattern.forPersona(CharacterPersona.oneesan),
      );
      await haptics.play(
        PetHapticPattern.forPersona(CharacterPersona.kaomoji),
      );
      await haptics.stop();

      final patterns = calls
          .where((c) => c.method == 'playPattern')
          .map((c) => (c.arguments as Map<Object?, Object?>)['pattern'])
          .toList();
      expect(patterns, ['purr', 'happy_wag', 'gentle_pulse', 'synth_chirp']);
      expect(calls.last.method, 'stop');

      // MissingPluginException 時も例外を出さず戻れる
      binding.defaultBinaryMessenger.setMockMethodCallHandler(ch, null);
      expect(await haptics.isSupported(), isFalse);
      await haptics.play(PetHapticPattern.shiver);
    });

    test(
      'ThermalMonitorService parses getThermalState & EventChannel',
      () async {
        final binding = TestWidgetsFlutterBinding.ensureInitialized();
        const methodCh = MethodChannel('ai_bot/thermal');
        const eventChName = 'ai_bot/thermal_events';
        const codec = StandardMethodCodec();

        binding.defaultBinaryMessenger.setMockMethodCallHandler(methodCh, (
          c,
        ) async {
          if (c.method == 'getThermalState') {
            return 'serious';
          }
          return null;
        });
        binding.defaultBinaryMessenger.setMockMessageHandler(eventChName, (
          msg,
        ) async {
          final call = codec.decodeMethodCall(msg);
          if (call.method == 'listen' || call.method == 'cancel') {
            return codec.encodeSuccessEnvelope(null);
          }
          return null;
        });
        addTearDown(() {
          binding.defaultBinaryMessenger.setMockMethodCallHandler(
            methodCh,
            null,
          );
          binding.defaultBinaryMessenger.setMockMessageHandler(
            eventChName,
            null,
          );
        });

        final thermal = ThermalMonitorService();
        expect(await thermal.currentLevel(), DeviceThermalLevel.serious);

        final levels = <DeviceThermalLevel>[];
        final sub = thermal.thermalStream.listen(levels.add);
        await Future<void>.delayed(Duration.zero);
        await binding.defaultBinaryMessenger.handlePlatformMessage(
          eventChName,
          codec.encodeSuccessEnvelope('critical'),
          (_) {},
        );
        await Future<void>.delayed(Duration.zero);
        expect(levels, [DeviceThermalLevel.critical]);
        await sub.cancel();
      },
    );
  });

  group('RobotController A-rank integration', () {
    void installChannelMocks(TestWidgetsFlutterBinding binding) {
      const permCh = MethodChannel(
        'flutter.baseflow.com/permissions/methods',
      );
      const sensorsCh = MethodChannel(
        'dev.fluttercommunity.plus/sensors/method',
      );
      binding.defaultBinaryMessenger.setMockMethodCallHandler(permCh, (
        c,
      ) async {
        if (c.method == 'checkPermissionStatus') {
          return 1;
        }
        if (c.method == 'requestPermissions' && c.arguments is List) {
          return <int, int>{
            for (final id in c.arguments as List<dynamic>) (id as int): 1,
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
      'plays character haptics, auto-starts Live on pet, shows memory banner',
      () async {
        final binding = TestWidgetsFlutterBinding.ensureInitialized();
        installChannelMocks(binding);

        final fakeHaptics = _FakeHapticsService();
        final fakeThermal = _FakeThermalMonitorService();
        final fakeCam = _FakeDualCameraService();
        final fakeSpatial = _FakeArkitSpatialService();
        final fakeAudio = _FakeLiveAudioService();
        final fakeLive = _FakeGeminiLiveService();
        final memRepo = MemoryRepository(InMemoryKeyValueStore());

        final container = ProviderContainer(
          overrides: [
            hapticsServiceProvider.overrideWithValue(fakeHaptics),
            thermalMonitorServiceProvider.overrideWithValue(fakeThermal),
            dualCameraServiceProvider.overrideWithValue(fakeCam),
            arkitSpatialServiceProvider.overrideWithValue(fakeSpatial),
            liveAudioServiceProvider.overrideWithValue(fakeAudio),
            geminiLiveServiceProvider.overrideWithValue(fakeLive),
            memoryRepositoryProvider.overrideWithValue(memRepo),
          ],
        );
        addTearDown(() async {
          await fakeThermal.dispose();
          await fakeCam.dispose();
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
              .copyWith(
                apiKey: 'dummy',
              ),
        );

        // 未接続なでなで -> purr 触覚＋自動 Live 接続＆petLiveCue 送信
        ctrl.onPetted();
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(fakeHaptics.played, contains(PetHapticPattern.purr));
        expect(container.read(robotControllerProvider).liveConnected, isTrue);
        expect(fakeLive.sentTexts.last, contains('ゴロゴロ甘える'));

        // 犬へ切替 & なでなでクールダウン経過後 -> happyWag
        await ctrl.updateSettings(
          container
              .read(robotControllerProvider)
              .settings
              .copyWith(
                faceStyle: FaceStyle.dogRive,
              ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 700));
        ctrl.onPetted();
        expect(fakeHaptics.played, contains(PetHapticPattern.happyWag));

        // ユーザー発話で無会話オート切断タイマー解除
        fakeLive.emitEvent(
          const GeminiLiveServerEvent(inputTranscription: 'みて'),
        );
        await Future<void>.delayed(Duration.zero);

        // save_memory / forget_memory バナー通知
        fakeLive.emitEvent(
          const GeminiLiveServerEvent(
            toolCalls: [
              GeminiToolCall(
                id: 'sm1',
                name: 'save_memory',
                args: {'category': 'hobby', 'content': '恐竜が好き'},
              ),
            ],
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(
          container.read(robotControllerProvider).statusBanner,
          contains('記憶を保存しました: 恐竜が好き'),
        );

        fakeLive.emitEvent(
          const GeminiLiveServerEvent(
            toolCalls: [
              GeminiToolCall(
                id: 'fm1',
                name: 'forget_memory',
                args: {'query': '恐竜'},
              ),
            ],
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(
          container.read(robotControllerProvider).statusBanner,
          contains('記憶を 1 件忘れました'),
        );

        // emergencyStop で shiver、dance で dance 触覚
        await ctrl.emergencyStop();
        expect(fakeHaptics.played, contains(PetHapticPattern.shiver));
        await ctrl.doHappyDance();
        expect(fakeHaptics.played, contains(PetHapticPattern.dance));
      },
    );

    test(
      'adapts thermal states, reacts to smile, and runs inspect_detail tool',
      () async {
        final binding = TestWidgetsFlutterBinding.ensureInitialized();
        installChannelMocks(binding);

        final fakeHaptics = _FakeHapticsService();
        final fakeThermal = _FakeThermalMonitorService();
        final fakeCam = _FakeDualCameraService();
        final fakeSpatial = _FakeArkitSpatialService(supported: true);
        final fakeAudio = _FakeLiveAudioService();
        final fakeLive = _FakeGeminiLiveService();
        final memRepo = MemoryRepository(InMemoryKeyValueStore());

        final container = ProviderContainer(
          overrides: [
            hapticsServiceProvider.overrideWithValue(fakeHaptics),
            thermalMonitorServiceProvider.overrideWithValue(fakeThermal),
            dualCameraServiceProvider.overrideWithValue(fakeCam),
            arkitSpatialServiceProvider.overrideWithValue(fakeSpatial),
            liveAudioServiceProvider.overrideWithValue(fakeAudio),
            geminiLiveServiceProvider.overrideWithValue(fakeLive),
            memoryRepositoryProvider.overrideWithValue(memRepo),
          ],
        );
        addTearDown(() async {
          await fakeThermal.dispose();
          await fakeCam.dispose();
          await fakeSpatial.dispose();
          await fakeAudio.dispose();
          await fakeLive.dispose();
          container.dispose();
        });

        container.read(robotControllerProvider);
        await Future<void>.delayed(const Duration(milliseconds: 40));
        final ctrl = container.read(robotControllerProvider.notifier);

        // 1) 前面笑顔＆アイコンタクトで happy + smileChime
        fakeCam.emitFace(
          const FaceDetectionResult(
            detected: true,
            centerX: 0.5,
            centerY: 0.5,
            width: 0.25,
            height: 0.25,
            dualCameraActive: false,
            activeCamera: 'front',
            smileScore: 0.78,
            isLookingAtRobot: true,
          ),
        );
        await Future<void>.delayed(Duration.zero);
        expect(container.read(robotControllerProvider).mood, RobotMood.happy);
        expect(fakeHaptics.played, contains(PetHapticPattern.smileChime));

        // 2) Live 中の inspect_detail で 2x 望遠撮影＋送信
        await ctrl.updateSettings(
          container
              .read(robotControllerProvider)
              .settings
              .copyWith(
                apiKey: 'dummy',
              ),
        );
        await ctrl.startLiveSession();
        fakeLive.sentVideoFrames.clear();
        fakeLive.emitEvent(
          const GeminiLiveServerEvent(
            toolCalls: [
              GeminiToolCall(
                id: 'id1',
                name: 'inspect_detail',
                args: {'auto_turn_180': false},
              ),
            ],
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(fakeCam.telephotoCalls, 1);
        expect(fakeLive.sentVideoFrames.length, 1);
        expect(fakeLive.toolResponses.last.result['optical_telephoto'], isTrue);

        // 3) serious -> Vision/Spatial スロットル適用
        fakeThermal.emit(DeviceThermalLevel.serious);
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(fakeCam.visionMinIntervals.last, closeTo(0.25, 0.01));
        expect(fakeSpatial.eventThrottles.last, closeTo(0.25, 0.01));

        // 4) 探索開始中の inspect_detail は SLAM を維持したまま注釈画像を送る
        await ctrl.startSpatialExploration(autoTurn180: false);
        expect(
          container.read(robotControllerProvider).spatial.isActive,
          isTrue,
        );
        fakeLive.emitEvent(
          const GeminiLiveServerEvent(
            toolCalls: [
              GeminiToolCall(
                id: 'id2',
                name: 'inspect_detail',
                args: {'auto_turn_180': false},
              ),
            ],
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(fakeLive.toolResponses.last.result['source'], 'arkit_spatial');
        expect(
          container.read(robotControllerProvider).spatial.isActive,
          isTrue,
        );

        // 5) critical -> 空間探索停止 + 単眼降格 + キャラ冷却セリフ（カメラ再起動は1回のみ）
        fakeCam.startDualHistory.clear();
        fakeThermal.emit(DeviceThermalLevel.critical);
        await Future<void>.delayed(const Duration(milliseconds: 60));
        final critState = container.read(robotControllerProvider);
        expect(critState.spatial.isActive, isFalse);
        expect(critState.settings.dualCameraEnabled, isTrue);
        expect(fakeCam.startDualHistory, [false]);
        expect(critState.statusBanner, contains('涼みながら'));
        expect(fakeLive.sentTexts.last, contains('省電力モード'));

        // 6) critical 中は顔検出しても sleepy/冷却バナー解除されず、空間探索も拒否される
        fakeCam.emitFace(
          const FaceDetectionResult(
            detected: true,
            centerX: 0.5,
            centerY: 0.5,
            width: 0.3,
            height: 0.3,
            dualCameraActive: false,
            activeCamera: 'front',
            smileScore: 0.9,
            isLookingAtRobot: true,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(
          await ctrl.startSpatialExploration(autoTurn180: false),
          isFalse,
        );
        expect(
          container.read(robotControllerProvider).spatial.isActive,
          isFalse,
        );

        // 7) nominal 復帰 -> MultiCam 自動復帰
        fakeCam.startDualHistory.clear();
        fakeThermal.emit(DeviceThermalLevel.nominal);
        await Future<void>.delayed(const Duration(milliseconds: 60));
        expect(fakeCam.startDualHistory, [true]);
      },
    );

    test(
      'starts in critical thermal once and keeps sleepy on face wake',
      () async {
        final binding = TestWidgetsFlutterBinding.ensureInitialized();
        installChannelMocks(binding);

        final fakeHaptics = _FakeHapticsService();
        final fakeThermal = _FakeThermalMonitorService()
          ..level = DeviceThermalLevel.critical;
        final fakeCam = _FakeDualCameraService();
        final fakeSpatial = _FakeArkitSpatialService(supported: true);
        final fakeAudio = _FakeLiveAudioService();
        final fakeLive = _FakeGeminiLiveService();
        final memRepo = MemoryRepository(InMemoryKeyValueStore());

        final container = ProviderContainer(
          overrides: [
            hapticsServiceProvider.overrideWithValue(fakeHaptics),
            thermalMonitorServiceProvider.overrideWithValue(fakeThermal),
            dualCameraServiceProvider.overrideWithValue(fakeCam),
            arkitSpatialServiceProvider.overrideWithValue(fakeSpatial),
            liveAudioServiceProvider.overrideWithValue(fakeAudio),
            geminiLiveServiceProvider.overrideWithValue(fakeLive),
            memoryRepositoryProvider.overrideWithValue(memRepo),
          ],
        );
        addTearDown(() async {
          await fakeThermal.dispose();
          await fakeCam.dispose();
          await fakeSpatial.dispose();
          await fakeAudio.dispose();
          await fakeLive.dispose();
          container.dispose();
        });

        container.read(robotControllerProvider);
        await Future<void>.delayed(const Duration(milliseconds: 60));

        expect(fakeCam.startDualHistory, [false]);
        final initState = container.read(robotControllerProvider);
        expect(initState.thermalLevel, DeviceThermalLevel.critical);
        expect(initState.mood, RobotMood.sleepy);
        expect(initState.statusBanner, contains('涼みながら'));

        fakeCam.emitFace(
          const FaceDetectionResult(
            detected: true,
            centerX: 0.5,
            centerY: 0.5,
            width: 0.3,
            height: 0.3,
            dualCameraActive: false,
            activeCamera: 'front',
            smileScore: 0.85,
            isLookingAtRobot: true,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        final afterFace = container.read(robotControllerProvider);
        expect(afterFace.mood, RobotMood.sleepy);
        expect(afterFace.statusBanner, contains('涼みながら'));
      },
    );

    test(
      'pet auto-Live handles idle timeout, repeat pet, speech, & banners',
      () async {
        final binding = TestWidgetsFlutterBinding.ensureInitialized();
        installChannelMocks(binding);

        Future<
          ({
            ProviderContainer container,
            _FakeThermalMonitorService thermal,
            _FakeDualCameraService cam,
            _FakeArkitSpatialService spatial,
            _FakeLiveAudioService audio,
            _FakeGeminiLiveService live,
          })
        >
        createController() async {
          final fakeHaptics = _FakeHapticsService();
          final fakeThermal = _FakeThermalMonitorService();
          final fakeCam = _FakeDualCameraService();
          final fakeSpatial = _FakeArkitSpatialService();
          final fakeAudio = _FakeLiveAudioService();
          final fakeLive = _FakeGeminiLiveService();
          final memRepo = MemoryRepository(InMemoryKeyValueStore());

          final container = ProviderContainer(
            overrides: [
              hapticsServiceProvider.overrideWithValue(fakeHaptics),
              thermalMonitorServiceProvider.overrideWithValue(fakeThermal),
              dualCameraServiceProvider.overrideWithValue(fakeCam),
              arkitSpatialServiceProvider.overrideWithValue(fakeSpatial),
              liveAudioServiceProvider.overrideWithValue(fakeAudio),
              geminiLiveServiceProvider.overrideWithValue(fakeLive),
              memoryRepositoryProvider.overrideWithValue(memRepo),
              petResetDurationProvider.overrideWithValue(
                const Duration(milliseconds: 80),
              ),
              petLiveIdleTimeoutProvider.overrideWithValue(
                const Duration(milliseconds: 120),
              ),
            ],
          )..read(robotControllerProvider);
          await Future<void>.delayed(const Duration(milliseconds: 40));
          await container
              .read(robotControllerProvider.notifier)
              .updateSettings(
                container
                    .read(robotControllerProvider)
                    .settings
                    .copyWith(apiKey: 'dummy'),
              );
          return (
            container: container,
            thermal: fakeThermal,
            cam: fakeCam,
            spatial: fakeSpatial,
            audio: fakeAudio,
            live: fakeLive,
          );
        }

        // A) 無会話のまま放置で自動切断される + 再なでで延長される
        final envA = await createController();
        addTearDown(() async {
          await envA.thermal.dispose();
          await envA.cam.dispose();
          await envA.spatial.dispose();
          await envA.audio.dispose();
          await envA.live.dispose();
          envA.container.dispose();
        });
        final ctrlA = envA.container.read(robotControllerProvider.notifier)
          ..onPetted();
        await Future<void>.delayed(const Duration(milliseconds: 40));
        expect(
          envA.container.read(robotControllerProvider).liveConnected,
          isTrue,
        );

        // 発話中＆記憶保存バナー表示中に petResetTimer が発火しても上書きしない
        envA.live.emitEvent(
          GeminiLiveServerEvent(
            audioChunks: [
              Uint8List.fromList([0, 1]),
            ],
            toolCalls: const [
              GeminiToolCall(
                id: 'm1',
                name: 'save_memory',
                args: {'category': 'hobby', 'content': 'レゴ'},
              ),
            ],
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 70));
        final midState = envA.container.read(robotControllerProvider);
        expect(midState.mood, RobotMood.speaking);
        expect(midState.statusBanner, contains('記憶を保存しました: レゴ'));

        // 70ms 時点で再なでして 120ms タイマーを延長（通算 145ms でも維持、合計 250ms で切断）
        ctrlA.onPetted();
        await Future<void>.delayed(const Duration(milliseconds: 75));
        expect(
          envA.container.read(robotControllerProvider).liveConnected,
          isTrue,
        );
        await Future<void>.delayed(const Duration(milliseconds: 90));
        expect(
          envA.container.read(robotControllerProvider).liveConnected,
          isFalse,
        );

        // B) ユーザー発話が入ったら無会話切断タイマーはキャンセルされ接続維持
        final envB = await createController();
        addTearDown(() async {
          await envB.thermal.dispose();
          await envB.cam.dispose();
          await envB.spatial.dispose();
          await envB.audio.dispose();
          await envB.live.dispose();
          envB.container.dispose();
        });
        envB.container.read(robotControllerProvider.notifier).onPetted();
        await Future<void>.delayed(const Duration(milliseconds: 40));
        envB.live.emitEvent(
          const GeminiLiveServerEvent(inputTranscription: 'こんにちは'),
        );
        await Future<void>.delayed(const Duration(milliseconds: 160));
        expect(
          envB.container.read(robotControllerProvider).liveConnected,
          isTrue,
        );
      },
    );

    test(
      'auto-disconnects idle Live session, extends on speech, '
      'keeps spatial alive',
      () async {
        final binding = TestWidgetsFlutterBinding.ensureInitialized();
        installChannelMocks(binding);

        Future<
          ({
            ProviderContainer container,
            _FakeThermalMonitorService thermal,
            _FakeDualCameraService cam,
            _FakeArkitSpatialService spatial,
            _FakeLiveAudioService audio,
            _FakeGeminiLiveService live,
          })
        >
        createController({bool spatialSupported = false}) async {
          final fakeHaptics = _FakeHapticsService();
          final fakeThermal = _FakeThermalMonitorService();
          final fakeCam = _FakeDualCameraService();
          final fakeSpatial = _FakeArkitSpatialService(
            supported: spatialSupported,
          );
          final fakeAudio = _FakeLiveAudioService();
          final fakeLive = _FakeGeminiLiveService();
          final memRepo = MemoryRepository(InMemoryKeyValueStore());

          final container = ProviderContainer(
            overrides: [
              hapticsServiceProvider.overrideWithValue(fakeHaptics),
              thermalMonitorServiceProvider.overrideWithValue(fakeThermal),
              dualCameraServiceProvider.overrideWithValue(fakeCam),
              arkitSpatialServiceProvider.overrideWithValue(fakeSpatial),
              liveAudioServiceProvider.overrideWithValue(fakeAudio),
              geminiLiveServiceProvider.overrideWithValue(fakeLive),
              memoryRepositoryProvider.overrideWithValue(memRepo),
              liveIdleTimeoutProvider.overrideWithValue(
                const Duration(milliseconds: 120),
              ),
            ],
          )..read(robotControllerProvider);
          await Future<void>.delayed(const Duration(milliseconds: 40));
          await container
              .read(robotControllerProvider.notifier)
              .updateSettings(
                container
                    .read(robotControllerProvider)
                    .settings
                    .copyWith(apiKey: 'dummy'),
              );
          return (
            container: container,
            thermal: fakeThermal,
            cam: fakeCam,
            spatial: fakeSpatial,
            audio: fakeAudio,
            live: fakeLive,
          );
        }

        // 1) 通常 Live 接続後、発話なし放置で自動切断され省エネ待機バナーが出る
        final env1 = await createController();
        addTearDown(() async {
          await env1.thermal.dispose();
          await env1.cam.dispose();
          await env1.spatial.dispose();
          await env1.audio.dispose();
          await env1.live.dispose();
          env1.container.dispose();
        });
        final ctrl1 = env1.container.read(robotControllerProvider.notifier);
        expect(await ctrl1.startLiveSession(), isTrue);
        await Future<void>.delayed(const Duration(milliseconds: 40));
        expect(
          env1.container.read(robotControllerProvider).liveConnected,
          isTrue,
        );
        await Future<void>.delayed(const Duration(milliseconds: 130));
        final idleState = env1.container.read(robotControllerProvider);
        expect(idleState.liveConnected, isFalse);
        expect(idleState.statusBanner, contains('省エネ待機に戻りました'));

        // 2) ユーザー発話があればタイマー延長され、直後には切れない
        final env2 = await createController();
        addTearDown(() async {
          await env2.thermal.dispose();
          await env2.cam.dispose();
          await env2.spatial.dispose();
          await env2.audio.dispose();
          await env2.live.dispose();
          env2.container.dispose();
        });
        final ctrl2 = env2.container.read(robotControllerProvider.notifier);
        expect(await ctrl2.startLiveSession(), isTrue);
        await Future<void>.delayed(const Duration(milliseconds: 70));
        env2.live.emitEvent(
          const GeminiLiveServerEvent(inputTranscription: 'おはよう'),
        );
        await Future<void>.delayed(const Duration(milliseconds: 80));
        expect(
          env2.container.read(robotControllerProvider).liveConnected,
          isTrue,
        );
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect(
          env2.container.read(robotControllerProvider).liveConnected,
          isFalse,
        );

        // 3) 空間探索中は無会話でもタイマー満了時に切断されず再アームされる
        final env3 = await createController(spatialSupported: true);
        addTearDown(() async {
          await env3.thermal.dispose();
          await env3.cam.dispose();
          await env3.spatial.dispose();
          await env3.audio.dispose();
          await env3.live.dispose();
          env3.container.dispose();
        });
        final ctrl3 = env3.container.read(robotControllerProvider.notifier);
        expect(await ctrl3.startLiveSession(), isTrue);
        expect(await ctrl3.startSpatialExploration(autoTurn180: false), isTrue);
        await Future<void>.delayed(const Duration(milliseconds: 170));
        expect(
          env3.container.read(robotControllerProvider).liveConnected,
          isTrue,
        );
        await ctrl3.stopSpatialExploration();
      },
    );
  });

  group('RobotHomeScreen thermal pill & VisionMonitorScreen UI', () {
    testWidgets(
      'RobotHomeScreen shows thermal pill on serious/critical only',
      (tester) async {
        final fakeThermal = _FakeThermalMonitorService();
        final fakeCam = _FakeDualCameraService();
        final fakeSpatial = _FakeArkitSpatialService();
        final fakeHaptics = _FakeHapticsService();
        final fakeAudio = _FakeLiveAudioService();
        final fakeLive = _FakeGeminiLiveService();
        final memRepo = MemoryRepository(InMemoryKeyValueStore());

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              thermalMonitorServiceProvider.overrideWithValue(fakeThermal),
              dualCameraServiceProvider.overrideWithValue(fakeCam),
              arkitSpatialServiceProvider.overrideWithValue(fakeSpatial),
              hapticsServiceProvider.overrideWithValue(fakeHaptics),
              liveAudioServiceProvider.overrideWithValue(fakeAudio),
              geminiLiveServiceProvider.overrideWithValue(fakeLive),
              memoryRepositoryProvider.overrideWithValue(memRepo),
            ],
            child: const MaterialApp(home: RobotHomeScreen()),
          ),
        );
        await tester.pump(const Duration(milliseconds: 80));

        expect(find.text('高温制限'), findsNothing);
        expect(find.text('冷却中'), findsNothing);

        fakeThermal.emit(DeviceThermalLevel.serious);
        await tester.pump(const Duration(milliseconds: 40));
        expect(find.text('高温制限'), findsOneWidget);

        fakeThermal.emit(DeviceThermalLevel.critical);
        await tester.pump(const Duration(milliseconds: 40));
        expect(find.text('冷却中'), findsOneWidget);

        await fakeThermal.dispose();
        await fakeCam.dispose();
        await fakeSpatial.dispose();
        await fakeAudio.dispose();
        await fakeLive.dispose();
      },
    );

    testWidgets(
      'VisionMonitorScreen displays telemetry, telephoto test, & SLAM map',
      (tester) async {
        final fakeThermal = _FakeThermalMonitorService();
        final fakeCam = _FakeDualCameraService();
        final fakeSpatial = _FakeArkitSpatialService();
        final fakeHaptics = _FakeHapticsService();
        final fakeAudio = _FakeLiveAudioService();
        final fakeLive = _FakeGeminiLiveService();
        final memRepo = MemoryRepository(InMemoryKeyValueStore());

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              thermalMonitorServiceProvider.overrideWithValue(fakeThermal),
              dualCameraServiceProvider.overrideWithValue(fakeCam),
              arkitSpatialServiceProvider.overrideWithValue(fakeSpatial),
              hapticsServiceProvider.overrideWithValue(fakeHaptics),
              liveAudioServiceProvider.overrideWithValue(fakeAudio),
              geminiLiveServiceProvider.overrideWithValue(fakeLive),
              memoryRepositoryProvider.overrideWithValue(memRepo),
            ],
            child: const MaterialApp(home: VisionMonitorScreen()),
          ),
        );
        await tester.pump(const Duration(milliseconds: 60));

        expect(find.text('ビジョン ＆ LiDAR モニター'), findsOneWidget);
        expect(find.text('深度＆センサー診断'), findsOneWidget);
        expect(fakeCam.heatmapEnabledHistory, contains(true));

        await tester.tap(find.byKey(const Key('monitor_telephoto_btn')));
        await tester.pump(const Duration(milliseconds: 40));
        expect(fakeCam.telephotoCalls, 1);

        final ctx = tester.element(find.byType(VisionMonitorScreen));
        final container = ProviderScope.containerOf(ctx);
        await container
            .read(robotControllerProvider.notifier)
            .startSpatialExploration(autoTurn180: false);
        await tester.pump();
        expect(find.byType(SpatialMapCanvas), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        expect(fakeCam.heatmapEnabledHistory.last, isFalse);

        await fakeThermal.dispose();
        await fakeCam.dispose();
        await fakeSpatial.dispose();
        await fakeAudio.dispose();
        await fakeLive.dispose();
      },
    );

    test(
      'extractImageAspectRatio & VisionOverlayPainter handle mode/headers',
      () {
        // PNG IHDR (800x300 -> 8:3)
        final pngBytes = Uint8List.fromList([
          0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
          0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
          0x00, 0x00, 0x03, 0x20, // width = 800
          0x00, 0x00, 0x01, 0x2C, // height = 300
        ]);
        expect(extractImageAspectRatio(pngBytes), closeTo(8 / 3, 0.001));

        // JPEG SOF0 (640x480 -> 4:3)
        final jpegBytes = Uint8List.fromList([
          0xFF, 0xD8, // SOI
          0xFF, 0xE0, 0x00, 0x04, 0x00, 0x00, // APP0 dummy
          0xFF, 0xC0, 0x00, 0x0B, 0x08, // SOF0
          0x01, 0xE0, // height = 480
          0x02, 0x80, // width = 640
          0x03, 0x01, 0x22, 0x00,
        ]);
        expect(extractImageAspectRatio(jpegBytes), closeTo(4 / 3, 0.001));

        const frontFace = FaceDetectionResult(
          detected: true,
          centerX: 0.5,
          centerY: 0.5,
          width: 0.3,
          height: 0.3,
          dualCameraActive: true,
          activeCamera: 'front',
        );
        expect(
          const VisionOverlayPainter(
            face: frontFace,
            cameraMode: CameraCaptureMode.rearUltraWide,
          ).shouldDrawFrontOverlay,
          isFalse,
        );
        expect(
          const VisionOverlayPainter(
            face: frontFace,
            cameraMode: CameraCaptureMode.dualComposite,
          ).shouldDrawFrontOverlay,
          isTrue,
        );
      },
    );

    testWidgets(
      'VisionMonitorScreen handles 844x390 landscape, demo SLAM, & reopen',
      (tester) async {
        tester.view.physicalSize = const Size(844, 390);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final fakeThermal = _FakeThermalMonitorService();
        final fakeCam = _FakeDualCameraService()
          ..fakeCameraJpeg = _FakeDualCameraService.valid1x1Png
          ..fakeHeatmapJpeg = _FakeDualCameraService.valid1x1Png;
        final fakeSpatial = _FakeArkitSpatialService();
        final fakeHaptics = _FakeHapticsService();
        final fakeAudio = _FakeLiveAudioService();
        final fakeLive = _FakeGeminiLiveService();
        final memRepo = MemoryRepository(InMemoryKeyValueStore());

        Widget wrapWithIphone12ProSafeArea(Widget child) => ProviderScope(
          overrides: [
            thermalMonitorServiceProvider.overrideWithValue(fakeThermal),
            dualCameraServiceProvider.overrideWithValue(fakeCam),
            arkitSpatialServiceProvider.overrideWithValue(fakeSpatial),
            hapticsServiceProvider.overrideWithValue(fakeHaptics),
            liveAudioServiceProvider.overrideWithValue(fakeAudio),
            geminiLiveServiceProvider.overrideWithValue(fakeLive),
            memoryRepositoryProvider.overrideWithValue(memRepo),
          ],
          child: MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(844, 390),
                padding: EdgeInsets.only(left: 47, right: 47, bottom: 21),
              ),
              child: child,
            ),
          ),
        );

        await tester.pumpWidget(
          wrapWithIphone12ProSafeArea(const VisionMonitorScreen()),
        );
        await tester.pump(const Duration(milliseconds: 60));
        expect(tester.takeException(), isNull);
        expect(find.textContaining('カメラ映像を取得中'), findsNothing);

        // 前面 TrueDepth 有効かつ中央未検出 (frontDepthMm == 0xFFFF) でもヒートマップ取得する
        fakeCam.emitFace(
          const FaceDetectionResult(
            detected: false,
            centerX: 0.5,
            centerY: 0.5,
            width: 0,
            height: 0,
            dualCameraActive: false,
            activeCamera: 'front',
            frontTrueDepthActive: true,
          ),
        );
        await tester.pump(const Duration(milliseconds: 240));
        expect(tester.takeException(), isNull);
        expect(fakeCam.heatmapCaptureCalls, greaterThanOrEqualTo(1));

        // デモ空間探索に入ると旧 _cameraBytes がクリアされプレースホルダー表示＋オーバーフローなし
        final ctx = tester.element(find.byType(VisionMonitorScreen));
        final container = ProviderScope.containerOf(ctx);
        await container
            .read(robotControllerProvider.notifier)
            .startSpatialExploration(autoTurn180: false);
        await tester.pump(const Duration(milliseconds: 240));
        expect(tester.takeException(), isNull);
        expect(find.byType(SpatialMapCanvas), findsOneWidget);
        expect(find.textContaining('デモ空間探索中'), findsOneWidget);

        // 再オープン相当で新画面が存在する間の旧画面 dispose ではヒートマップを OFF にしない
        await tester.pumpWidget(
          wrapWithIphone12ProSafeArea(
            const Stack(
              children: [
                VisionMonitorScreen(key: Key('vm_old')),
                VisionMonitorScreen(key: Key('vm_new')),
              ],
            ),
          ),
        );
        await tester.pump();
        fakeCam.heatmapEnabledHistory.clear();
        await tester.pumpWidget(
          wrapWithIphone12ProSafeArea(
            const VisionMonitorScreen(key: Key('vm_new')),
          ),
        );
        await tester.pump();
        expect(fakeCam.heatmapEnabledHistory, isNot(contains(false)));

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        expect(fakeCam.heatmapEnabledHistory.last, isFalse);

        await fakeThermal.dispose();
        await fakeCam.dispose();
        await fakeSpatial.dispose();
        await fakeAudio.dispose();
        await fakeLive.dispose();
      },
    );

    test(
      'uses character dance emoji, defers turnComplete while speaking, and '
      'survives camera failure',
      () async {
        final binding = TestWidgetsFlutterBinding.ensureInitialized();
        const permCh = MethodChannel(
          'flutter.baseflow.com/permissions/methods',
        );
        const sensorsCh = MethodChannel(
          'dev.fluttercommunity.plus/sensors/method',
        );
        binding.defaultBinaryMessenger
          ..setMockMethodCallHandler(permCh, (c) async {
            if (c.method == 'checkPermissionStatus') {
              return 1;
            }
            if (c.method == 'requestPermissions' && c.arguments is List) {
              return <int, int>{
                for (final id in c.arguments as List<dynamic>) (id as int): 1,
              };
            }
            return null;
          })
          ..setMockMethodCallHandler(sensorsCh, (_) async => null);
        addTearDown(() {
          binding.defaultBinaryMessenger
            ..setMockMethodCallHandler(permCh, null)
            ..setMockMethodCallHandler(sensorsCh, null);
        });

        final fakeHaptics = _FakeHapticsService();
        final fakeThermal = _FakeThermalMonitorService();
        final fakeCam = _ThrowingDualCameraService();
        final fakeSpatial = _FakeArkitSpatialService();
        final fakeAudio = _FakeLiveAudioService();
        final fakeLive = _FakeGeminiLiveService();
        final memRepo = MemoryRepository(InMemoryKeyValueStore());

        final container = ProviderContainer(
          overrides: [
            hapticsServiceProvider.overrideWithValue(fakeHaptics),
            thermalMonitorServiceProvider.overrideWithValue(fakeThermal),
            dualCameraServiceProvider.overrideWithValue(fakeCam),
            arkitSpatialServiceProvider.overrideWithValue(fakeSpatial),
            liveAudioServiceProvider.overrideWithValue(fakeAudio),
            geminiLiveServiceProvider.overrideWithValue(fakeLive),
            memoryRepositoryProvider.overrideWithValue(memRepo),
          ],
        );
        addTearDown(() async {
          await fakeThermal.dispose();
          await fakeCam.dispose();
          await fakeSpatial.dispose();
          await fakeAudio.dispose();
          await fakeLive.dispose();
          container.dispose();
        });

        container.read(robotControllerProvider);
        await Future<void>.delayed(const Duration(milliseconds: 40));
        final ctrl = container.read(robotControllerProvider.notifier);

        final dogSettings = container
            .read(robotControllerProvider)
            .settings
            .copyWith(faceStyle: FaceStyle.dogRive, apiKey: 'test-key');
        await ctrl.updateSettings(dogSettings);
        final danceFuture = ctrl.doHappyDance();
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(
          container.read(robotControllerProvider).statusBanner,
          contains('🐶'),
        );
        await danceFuture;

        expect(await ctrl.startLiveSession(), isTrue);
        fakeAudio.emitLevel(0.45);
        fakeLive.emitEvent(
          GeminiLiveServerEvent(
            audioChunks: [
              Uint8List.fromList([1, 2, 3, 4]),
            ],
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        fakeLive.emitEvent(const GeminiLiveServerEvent(turnComplete: true));
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(
          container.read(robotControllerProvider).mood,
          RobotMood.speaking,
        );

        fakeAudio.emitLevel(0);
        await Future<void>.delayed(const Duration(milliseconds: 320));
        expect(
          container.read(robotControllerProvider).mood,
          RobotMood.listening,
        );
      },
    );
  });
}

class _FakeHapticsService() extends HapticsService {
  final List<PetHapticPattern> played = <PetHapticPattern>[];

  @override
  Future<bool> isSupported() async => true;

  @override
  Future<void> play(PetHapticPattern pattern) async {
    played.add(pattern);
  }

  @override
  Future<void> stop() async {}
}

class _FakeThermalMonitorService() extends ThermalMonitorService {
  final _ctrl = StreamController<DeviceThermalLevel>.broadcast();
  DeviceThermalLevel level = DeviceThermalLevel.nominal;

  void emit(DeviceThermalLevel next) {
    level = next;
    _ctrl.add(next);
  }

  @override
  Stream<DeviceThermalLevel> get thermalStream => _ctrl.stream;

  @override
  Future<DeviceThermalLevel> currentLevel() async => level;

  Future<void> dispose() => _ctrl.close();
}

class _FakeDualCameraService() extends DualCameraService {
  static final Uint8List valid1x1Png = Uint8List.fromList([
    0x89,
    0x50,
    0x4E,
    0x47,
    0x0D,
    0x0A,
    0x1A,
    0x0A,
    0x00,
    0x00,
    0x00,
    0x0D,
    0x49,
    0x48,
    0x44,
    0x52,
    0x00,
    0x00,
    0x00,
    0x01,
    0x00,
    0x00,
    0x00,
    0x01,
    0x08,
    0x06,
    0x00,
    0x00,
    0x00,
    0x1F,
    0x15,
    0xC4,
    0x89,
    0x00,
    0x00,
    0x00,
    0x0A,
    0x49,
    0x44,
    0x41,
    0x54,
    0x78,
    0x9C,
    0x63,
    0x00,
    0x01,
    0x00,
    0x00,
    0x05,
    0x00,
    0x01,
    0x0D,
    0x0A,
    0x2D,
    0xB4,
    0x00,
    0x00,
    0x00,
    0x00,
    0x49,
    0x45,
    0x4E,
    0x44,
    0xAE,
    0x42,
    0x60,
    0x82,
  ]);

  final _visionCtrl = StreamController<FaceDetectionResult>.broadcast();
  final List<bool> startDualHistory = <bool>[];
  final List<double> visionMinIntervals = <double>[];
  final List<bool> heatmapEnabledHistory = <bool>[];
  int telephotoCalls = 0;
  int heatmapCaptureCalls = 0;
  Uint8List? fakeCameraJpeg;
  Uint8List? fakeHeatmapJpeg;

  void emitFace(FaceDetectionResult face) => _visionCtrl.add(face);

  @override
  Stream<FaceDetectionResult> get visionStream => _visionCtrl.stream;

  @override
  Future<({bool dualActive, String activeCamera, bool lidarActive})> start({
    required bool dualCamera,
    String preferredCamera = 'front',
  }) async {
    startDualHistory.add(dualCamera);
    return (
      dualActive: dualCamera,
      activeCamera: preferredCamera,
      lidarActive: false,
    );
  }

  @override
  Future<void> stop() async {}

  @override
  Future<void> setVisionThrottle({required double minIntervalSec}) async {
    visionMinIntervals.add(minIntervalSec);
  }

  @override
  Future<void> setDepthHeatmapEnabled({required bool enabled}) async {
    heatmapEnabledHistory.add(enabled);
  }

  @override
  Future<Uint8List?> captureJpeg({
    required CameraCaptureMode mode,
    int maxWidth = 512,
    double quality = 0.65,
  }) async => fakeCameraJpeg;

  @override
  Future<Uint8List?> captureDepthHeatmapJpeg() async {
    heatmapCaptureCalls++;
    return fakeHeatmapJpeg;
  }

  @override
  Future<({Uint8List jpeg, bool opticalTelephoto})?> captureTelephotoJpeg({
    int maxWidth = 1024,
    double quality = 0.80,
  }) async {
    telephotoCalls++;
    return (
      jpeg: valid1x1Png,
      opticalTelephoto: true,
    );
  }

  Future<void> dispose() => _visionCtrl.close();
}

class _ThrowingDualCameraService() extends _FakeDualCameraService {
  @override
  Future<({bool dualActive, String activeCamera, bool lidarActive})> start({
    required bool dualCamera,
    String preferredCamera = 'front',
  }) => Future.error(
    PlatformException(code: 'NO_CAM', message: 'camera denied'),
  );
}

class _FakeArkitSpatialService({final bool supported = false})
    extends ArkitSpatialService {
  final _ctrl = StreamController<ArkitSpatialUpdate>.broadcast();
  final List<double> eventThrottles = <double>[];

  @override
  Stream<ArkitSpatialUpdate> get spatialStream => _ctrl.stream;

  @override
  Future<bool> isSupported() async => supported;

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
    lidarMeshActive: supported,
    meshClassificationActive: false,
    loadedSavedMap: false,
  );

  @override
  Future<void> stop() async {}

  @override
  Future<void> setThrottle({
    required double eventIntervalSec,
    required double gridIntervalSec,
  }) async {
    eventThrottles.add(eventIntervalSec);
  }

  @override
  Future<Uint8List?> captureAnnotatedJpeg({
    List<SpatialWaypoint> waypoints = const [],
    double quality = 0.70,
  }) async => Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9]);

  Future<void> dispose() => _ctrl.close();
}

class _FakeLiveAudioService() extends LiveAudioService {
  final _levelCtrl = StreamController<double>.broadcast();

  void emitLevel(double level) => _levelCtrl.add(level);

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

class _FakeGeminiLiveService() extends GeminiLiveService {
  final _connCtrl = StreamController<bool>.broadcast();
  final _eventsCtrl = StreamController<GeminiLiveServerEvent>.broadcast();
  final _errCtrl = StreamController<String>.broadcast();
  final List<String> sentTexts = <String>[];
  final List<Uint8List> sentVideoFrames = <Uint8List>[];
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

  void emitEvent(GeminiLiveServerEvent event) => _eventsCtrl.add(event);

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
  void sendVideoFrameJpeg(Uint8List jpeg) {
    sentVideoFrames.add(jpeg);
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
