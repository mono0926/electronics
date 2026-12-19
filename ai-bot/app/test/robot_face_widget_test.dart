import 'dart:async';

import 'package:ai_bot_app/application/robot_controller.dart';
import 'package:ai_bot_app/data/ble_robot_service.dart';
import 'package:ai_bot_app/data/gemini_live_protocol.dart';
import 'package:ai_bot_app/data/gemini_live_service.dart';
import 'package:ai_bot_app/data/live_audio_service.dart';
import 'package:ai_bot_app/data/memory_repository.dart';
import 'package:ai_bot_app/data/settings_repository.dart';
import 'package:ai_bot_app/domain/ble_protocol.dart';
import 'package:ai_bot_app/domain/bot_memory.dart';
import 'package:ai_bot_app/domain/robot_state.dart';
import 'package:ai_bot_app/main.dart';
import 'package:ai_bot_app/ui/screens/robot_home_screen.dart';
import 'package:ai_bot_app/ui/screens/settings_screen.dart';
import 'package:ai_bot_app/ui/widgets/dog_face_painter.dart';
import 'package:ai_bot_app/ui/widgets/illustrated_face_view.dart';
import 'package:ai_bot_app/ui/widgets/kaomoji_face_view.dart';
import 'package:ai_bot_app/ui/widgets/kawaii_cat_face_view.dart';
import 'package:ai_bot_app/ui/widgets/oneesan_face_view.dart';
import 'package:ai_bot_app/ui/widgets/rive_face_view.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  testWidgets('KaomojiFaceView renders default and happy kaomoji moods', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: KaomojiFaceView(
            mood: RobotMood.neutral,
            gazeX: 0.5,
            gazeY: 0.5,
          ),
        ),
      ),
    );
    expect(
      find.text('(　´･‿･｀)\u200B'.replaceAll('\u200B', '')),
      findsOneWidget,
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: KaomojiFaceView(
            mood: RobotMood.happy,
            gazeX: 0.5,
            gazeY: 0.5,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('(　´＾‿＾｀)'), findsOneWidget);
  });

  testWidgets('IllustratedFaceView switches expression opacities by state', (
    tester,
  ) async {
    Future<double> layerOpacity(String suffix) async {
      final images = tester.widgetList<Image>(find.byType(Image));
      final img = images.firstWhere(
        (w) => (w.image as AssetImage).assetName.endsWith(suffix),
      );
      return img.opacity?.value ?? 1.0;
    }

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: IllustratedFaceView(
            assets: IllustratedCharacterAssets.oneesan,
            mood: RobotMood.speaking,
            gazeOffset: Offset(0.4, -0.2),
            speechLevel: 0.65,
            isBeingPetted: false,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byType(IllustratedFaceView), findsOneWidget);
    expect(await layerOpacity('speaking.png'), closeTo(0.65, 0.01));
    expect(await layerOpacity('sleepy.png'), 0.0);

    // speechLevel == 0 時も speaking モーションのデモ波形で口が動く
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: IllustratedFaceView(
            assets: IllustratedCharacterAssets.oneesan,
            mood: RobotMood.speaking,
            gazeOffset: Offset.zero,
            speechLevel: 0,
            isBeingPetted: false,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    expect(await layerOpacity('speaking.png'), greaterThanOrEqualTo(0.3));

    // sleepy 状態では sleepy.png のみ不透明
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: IllustratedFaceView(
            assets: IllustratedCharacterAssets.oneesan,
            mood: RobotMood.sleepy,
            gazeOffset: Offset.zero,
            speechLevel: 0.8,
            isBeingPetted: false,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    expect(await layerOpacity('sleepy.png'), 1.0);
    expect(await layerOpacity('speaking.png'), 0.0);

    // なでなで / happy 状態では blink.png（にっこり目）になる
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: IllustratedFaceView(
            assets: IllustratedCharacterAssets.cat,
            mood: RobotMood.neutral,
            gazeOffset: Offset.zero,
            speechLevel: 0.5,
            isBeingPetted: true,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    expect(await layerOpacity('blink.png'), 1.0);
    expect(await layerOpacity('speaking.png'), 0.0);
  });

  test('SettingsRepository persists and reloads all 7 FaceStyles', () async {
    final repo = SettingsRepository();
    for (final style in FaceStyle.values) {
      await repo.save(RobotSettings(faceStyle: style));
      final loaded = await repo.load();
      expect(loaded.faceStyle, style);
    }
  });

  testWidgets('OneesanFaceView and DogFaceView render 7 moods and petting', (
    tester,
  ) async {
    for (final mood in RobotMood.values) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OneesanFaceView(
              mood: mood,
              gazeX: 0.7,
              gazeY: 0.3,
              speechLevel: mood == RobotMood.speaking ? 0.8 : 0.0,
              isBeingPetted: mood == RobotMood.happy,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(OneesanFaceView), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DogFaceView(
              mood: mood,
              gazeX: 0.3,
              gazeY: 0.7,
              speechLevel: mood == RobotMood.speaking ? 0.6 : 0.0,
              isBeingPetted: mood == RobotMood.happy,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(DogFaceView), findsOneWidget);
    }
  });

  testWidgets('RobotController tracks outputLevelStream and resets on stop', (
    tester,
  ) async {
    final levelCtrl = StreamController<double>.broadcast();
    final fakeAudio = _FakeLiveAudioService(levelCtrl.stream);
    final container = ProviderContainer(
      overrides: [liveAudioServiceProvider.overrideWithValue(fakeAudio)],
    );
    addTearDown(() async {
      await levelCtrl.close();
      container.dispose();
    });

    container.read(robotControllerProvider);
    await tester.pump(const Duration(milliseconds: 50));

    levelCtrl.add(1.4);
    await tester.pump();
    expect(container.read(robotControllerProvider).speechLevel, 1.0);

    levelCtrl.add(0.42);
    await tester.pump();
    expect(container.read(robotControllerProvider).speechLevel, 0.42);

    await container.read(robotControllerProvider.notifier).stopLiveSession();
    expect(container.read(robotControllerProvider).speechLevel, 0.0);
  });

  test(
    'RobotController reconnects Live session only on persona change',
    timeout: const Timeout(Duration(seconds: 4)),
    () async {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      const permChannel = MethodChannel(
        'flutter.baseflow.com/permissions/methods',
      );
      const sensorsChannel = MethodChannel(
        'dev.fluttercommunity.plus/sensors/method',
      );
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        permChannel,
        (call) async {
          if (call.method == 'requestPermissions') {
            return <int, int>{7: 1};
          }
          return null;
        },
      );
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        sensorsChannel,
        (call) async => null,
      );
      addTearDown(() {
        binding.defaultBinaryMessenger.setMockMethodCallHandler(
          permChannel,
          null,
        );
        binding.defaultBinaryMessenger.setMockMethodCallHandler(
          sensorsChannel,
          null,
        );
      });

      final memRepo = MemoryRepository(InMemoryKeyValueStore());
      await memRepo.save(
        BotMemorySnapshot.empty.appendTurn(role: 'assistant', text: 'こんにちは'),
      );
      final fakeLive = _FakeGeminiLiveService();
      final levelCtrl = StreamController<double>.broadcast();
      final fakeAudio = _FakeLiveAudioService(levelCtrl.stream);
      final container = ProviderContainer(
        overrides: [
          geminiLiveServiceProvider.overrideWithValue(fakeLive),
          liveAudioServiceProvider.overrideWithValue(fakeAudio),
          memoryRepositoryProvider.overrideWithValue(memRepo),
        ],
      );
      addTearDown(() async {
        await levelCtrl.close();
        container.dispose();
      });

      container.read(robotControllerProvider);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final ctrl = container.read(robotControllerProvider.notifier);
      final s0 = container.read(robotControllerProvider).settings;
      await ctrl.updateSettings(s0.copyWith(apiKey: 'dummy-key'));
      await ctrl.startLiveSession(resumptionHandle: 'handle_initial');
      await Future<void>.delayed(Duration.zero);

      expect(fakeLive.connectedStyles, [FaceStyle.catRive]);
      expect(fakeLive.capturedResumptionHandles, ['handle_initial']);
      expect(fakeLive.capturedMemoryBlocks.last, contains('みみちゃん: こんにちは'));

      // Live 会話中なでなででキャラ別 petLiveCue を送信する
      ctrl.onPetted();
      expect(fakeLive.sentTexts.last, contains('みみちゃんらしくゴロゴロ'));

      // catRive -> catIllust は同一ペルソナのため再接続しない
      await ctrl.updateSettings(
        container
            .read(robotControllerProvider)
            .settings
            .copyWith(
              faceStyle: FaceStyle.catIllust,
            ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(fakeLive.connectedStyles, [FaceStyle.catRive]);
      expect(fakeLive.clearResumptionCount, 0);

      // catIllust -> oneesanRive は再開ハンドル破棄＆新キャラ名で再接続
      await ctrl.updateSettings(
        container
            .read(robotControllerProvider)
            .settings
            .copyWith(
              faceStyle: FaceStyle.oneesanRive,
            ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(fakeLive.clearResumptionCount, 1);
      expect(fakeLive.connectedStyles, [
        FaceStyle.catRive,
        FaceStyle.oneesanRive,
      ]);
      expect(fakeLive.capturedResumptionHandles, ['handle_initial', null]);
      expect(fakeLive.capturedMemoryBlocks.last, contains('ここねお姉さん: こんにちは'));
      expect(
        container.read(robotControllerProvider).statusBanner,
        contains('Achernar'),
      );

      // oneesanRive -> oneesanIllust は同一ペルソナのため再接続しない
      await ctrl.updateSettings(
        container
            .read(robotControllerProvider)
            .settings
            .copyWith(
              faceStyle: FaceStyle.oneesanIllust,
            ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(fakeLive.clearResumptionCount, 1);
      expect(fakeLive.connectedStyles, [
        FaceStyle.catRive,
        FaceStyle.oneesanRive,
      ]);

      // 再接続失敗時は録音・タイマー停止し、エラーバナーを保持する
      fakeLive.nextConnectResult = false;
      await ctrl.updateSettings(
        container
            .read(robotControllerProvider)
            .settings
            .copyWith(
              faceStyle: FaceStyle.dogRive,
            ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(container.read(robotControllerProvider).liveConnected, isFalse);
      expect(fakeAudio.stopCaptureCount, greaterThanOrEqualTo(1));
      expect(
        container.read(robotControllerProvider).statusBanner,
        contains('接続エラーテスト'),
      );

      // ハンドシェイク中にペルソナ変更した場合も完了後に新キャラへ自動切替する
      fakeLive
        ..nextConnectResult = true
        ..connectGate = Completer<void>();
      final startFuture = ctrl.startLiveSession();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await ctrl.updateSettings(
        container
            .read(robotControllerProvider)
            .settings
            .copyWith(
              faceStyle: FaceStyle.kaomojiRive,
            ),
      );
      final gate = fakeLive.connectGate!;
      fakeLive.connectGate = null;
      gate.complete();
      await startFuture;
      await Future<void>.delayed(Duration.zero);
      expect(fakeLive.connectedStyles.last, FaceStyle.kaomojiRive);
      expect(
        container.read(robotControllerProvider).statusBanner,
        contains('Zephyr'),
      );

      // startCapture 待機中に stopLiveSession() が割り込んでも liveConnected が false に戻る
      fakeAudio.startCaptureGate = Completer<void>();
      final interruptedStart = ctrl.startLiveSession();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(container.read(robotControllerProvider).liveConnected, isTrue);
      final stopFuture = ctrl.stopLiveSession();
      final audioGate = fakeAudio.startCaptureGate!;
      fakeAudio.startCaptureGate = null;
      audioGate.complete();
      await Future.wait([interruptedStart, stopFuture]);
      await Future<void>.delayed(Duration.zero);
      final afterInterrupted = container.read(robotControllerProvider);
      expect(afterInterrupted.liveConnected, isFalse);
      expect(afterInterrupted.mode, RobotMode.idle);
      expect(afterInterrupted.speechLevel, 0.0);
    },
  );

  test('SettingsRepository migrates legacy faceStyle keys safely', () async {
    FlutterSecureStorage.setMockInitialValues({
      'ai_bot_face_style': 'cat',
      'ai_bot_gemini_model': 'gemini-3.8-live',
    });
    final migrated = await SettingsRepository().load();
    expect(migrated.faceStyle, FaceStyle.catRive);
    expect(migrated.modelName, 'gemini-4-live');

    FlutterSecureStorage.setMockInitialValues({'ai_bot_face_style': 'oneesan'});
    expect(
      (await SettingsRepository().load()).faceStyle,
      FaceStyle.oneesanIllust,
    );

    FlutterSecureStorage.setMockInitialValues({'ai_bot_face_style': 'dog'});
    expect(
      (await SettingsRepository().load()).faceStyle,
      FaceStyle.dogRive,
    );

    FlutterSecureStorage.setMockInitialValues({'ai_bot_face_style': 'kaomoji'});
    expect(
      (await SettingsRepository().load()).faceStyle,
      FaceStyle.kaomojiRive,
    );
  });

  testWidgets(
    'AiBotApp starts in catRive and cycles cleanly through all 7 styles',
    (tester) async {
      await tester.pumpWidget(const ProviderScope(child: AiBotApp()));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byKey(const ValueKey(FaceStyle.catRive)), findsOneWidget);
      expect(find.byType(RiveFaceView), findsOneWidget);
      expect(find.byType(KawaiiCatFaceView), findsOneWidget);
      expect(find.byTooltip('顔デザイン切替'), findsOneWidget);

      await tester.drag(find.byType(RiveFaceView), const Offset(48, 0));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.textContaining('なでなでされてゴロゴロうれしいにゃん'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1700));

      // 2. catIllust
      await tester.tap(find.byTooltip('顔デザイン切替'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey(FaceStyle.catIllust)), findsOneWidget);
      expect(find.byType(IllustratedFaceView), findsOneWidget);

      // 3. oneesanRive
      await tester.tap(find.byTooltip('顔デザイン切替'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey(FaceStyle.oneesanRive)), findsOneWidget);
      expect(find.byType(OneesanFaceView), findsOneWidget);

      // 4. oneesanIllust + petting check
      await tester.tap(find.byTooltip('顔デザイン切替'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        find.byKey(const ValueKey(FaceStyle.oneesanIllust)),
        findsOneWidget,
      );
      expect(find.byType(IllustratedFaceView), findsOneWidget);

      await tester.drag(
        find.byType(IllustratedFaceView),
        const Offset(48, 0),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.textContaining('なでなでありがとう'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1700));

      // 5. dogRive
      await tester.tap(find.byTooltip('顔デザイン切替'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey(FaceStyle.dogRive)), findsOneWidget);
      expect(find.byType(DogFaceView), findsOneWidget);

      // 6. dogIllust
      await tester.tap(find.byTooltip('顔デザイン切替'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey(FaceStyle.dogIllust)), findsOneWidget);
      expect(find.byType(IllustratedFaceView), findsOneWidget);

      // 7. kaomojiRive + kaomoji petting banner
      await tester.tap(find.byTooltip('顔デザイン切替'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey(FaceStyle.kaomojiRive)), findsOneWidget);
      expect(find.byType(KaomojiFaceView), findsOneWidget);

      await tester.drag(find.byType(RiveFaceView), const Offset(48, 0));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.textContaining('ピピッ♪ なでられてぽかぽか'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1700));

      // Loop back to 1. catRive
      await tester.tap(find.byTooltip('顔デザイン切替'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey(FaceStyle.catRive)), findsOneWidget);
    },
  );

  testWidgets('oled_sleep_dimmer activates when mood transitions to sleepy', (
    tester,
  ) async {
    await tester.pumpWidget(const ProviderScope(child: AiBotApp()));
    await tester.pump(const Duration(milliseconds: 100));

    final initialDimmer = tester.widget<AnimatedOpacity>(
      find.byKey(const Key('oled_sleep_dimmer')),
    );
    expect(initialDimmer.opacity, 0.0);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(KawaiiCatFaceView)),
    );
    container.read(robotControllerProvider.notifier).setMood(RobotMood.sleepy);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));

    final sleepyDimmer = tester.widget<AnimatedOpacity>(
      find.byKey(const Key('oled_sleep_dimmer')),
    );
    expect(sleepyDimmer.opacity, greaterThan(0.0));
  });

  testWidgets(
    '10Hz BLE telemetry updates pill without rebuilding Face widget tree',
    (tester) async {
      final telemCtrl = StreamController<BotTelemetry>.broadcast();
      final fakeBle = _FakeTelemetryBleService(telemCtrl.stream);
      addTearDown(() async {
        await telemCtrl.close();
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [bleServiceProvider.overrideWithValue(fakeBle)],
          child: const AiBotApp(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      final faceBefore = tester.widget<KawaiiCatFaceView>(
        find.byType(KawaiiCatFaceView),
      );

      var tick = 1;
      for (final dist in [520, 490, 460, 430, 415]) {
        telemCtrl.add(
          BotTelemetry(
            frontMm: dist,
            rearMm: 610,
            cliffFrontMm: 42,
            cliffRearMm: 46,
            safetyFlags: BleProtocol.flagFrontTofOk | BleProtocol.flagRearTofOk,
            safetyFlags2:
                BleProtocol.flag2CliffFrontOk | BleProtocol.flag2CliffRearOk,
            uptime100ms: tick++,
            receivedAt: DateTime.now(),
          ),
        );
        await tester.pump();
      }

      // 画面上部のテレメトリ表示は最新値へ更新される
      expect(
        find.textContaining('F:415mm  R:610mm  CF:42mm  CR:46mm'),
        findsOneWidget,
      );

      // 一方で Face レイヤーは .select() により一切リビルドされない
      final faceAfterTelemetry = tester.widget<KawaiiCatFaceView>(
        find.byType(KawaiiCatFaceView),
      );
      expect(identical(faceBefore, faceAfterTelemetry), isTrue);

      // 表情変更時は正しくリビルドされることも検証
      final container = ProviderScope.containerOf(
        tester.element(find.byType(KawaiiCatFaceView)),
      );
      container.read(robotControllerProvider.notifier).setMood(RobotMood.happy);
      await tester.pump();
      final faceAfterMood = tester.widget<KawaiiCatFaceView>(
        find.byType(KawaiiCatFaceView),
      );
      expect(identical(faceBefore, faceAfterMood), isFalse);
    },
  );

  test('SettingsRepository persists and reloads custom BLE PIN', () async {
    final repo = SettingsRepository();
    expect((await repo.load()).blePin, BleProtocol.defaultBlePin);
    await repo.save(const RobotSettings(blePin: '987654'));
    expect((await repo.load()).blePin, '987654');
  });

  test(
    'Gemini tool queue survives malformed arg types and fails safe',
    () async {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      const sensorsChannel = MethodChannel(
        'dev.fluttercommunity.plus/sensors/method',
      );
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        sensorsChannel,
        (call) async => null,
      );
      addTearDown(
        () => binding.defaultBinaryMessenger.setMockMethodCallHandler(
          sensorsChannel,
          null,
        ),
      );
      final fakeLive = _FakeGeminiLiveService();
      final levelCtrl = StreamController<double>.broadcast();
      final fakeAudio = _FakeLiveAudioService(levelCtrl.stream);
      final container = ProviderContainer(
        overrides: [
          geminiLiveServiceProvider.overrideWithValue(fakeLive),
          liveAudioServiceProvider.overrideWithValue(fakeAudio),
        ],
      );
      addTearDown(() async {
        await levelCtrl.close();
        container.dispose();
      });

      container.read(robotControllerProvider);
      await Future<void>.delayed(const Duration(milliseconds: 30));

      // 1) 型異常引数 (direction=123, degrees="bad") と欠落引数 (mode=null) を連続投入
      fakeLive.emitEvent(
        const GeminiLiveServerEvent(
          toolCalls: [
            GeminiToolCall(
              id: 't1',
              name: 'move_robot',
              args: {'direction': 123, 'speed': 'fast'},
            ),
            GeminiToolCall(
              id: 't2',
              name: 'turn_angle',
              args: {'degrees': 'ninety'},
            ),
            GeminiToolCall(
              id: 't3',
              name: 'set_follow_mode',
              args: <String, dynamic>{},
            ),
            GeminiToolCall(
              id: 't4',
              name: 'stop_robot',
              args: <String, dynamic>{},
            ),
          ],
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));

      // 全 4 件のレスポンスがキュー停止せずに返ること
      expect(fakeLive.toolResponses.length, 4);
      expect(fakeLive.toolResponses[0]['queued'], isFalse);
      expect(fakeLive.toolResponses[1]['queued'], isFalse);
      expect(fakeLive.toolResponses[2]['follow_mode'], 'off');
      expect(fakeLive.toolResponses[3]['stopped'], isTrue);
      expect(
        container.read(robotControllerProvider).followMode,
        FollowMode.off,
      );
    },
  );

  testWidgets(
    'SettingsScreen toggles secret visibility, confirms memory wipe, and '
    'resets motor trim',
    (tester) async {
      final memRepo = MemoryRepository(InMemoryKeyValueStore());
      await memRepo.save(
        BotMemorySnapshot(
          facts: [
            MemoryFact(
              id: 'm1',
              category: 'pet',
              content: 'ねこが好き',
              createdAt: DateTime(2026),
            ),
          ],
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [memoryRepositoryProvider.overrideWithValue(memRepo)],
          child: const MaterialApp(home: SettingsScreen()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));

      final container = ProviderScope.containerOf(
        tester.element(find.byType(SettingsScreen)),
      );
      final cur = container.read(robotControllerProvider).settings;
      await container
          .read(robotControllerProvider.notifier)
          .updateSettings(cur.copyWith(leftTrim: 0.85, rightTrim: 0.90));
      await tester.pump();

      final resetFinder = find.byKey(const Key('reset_motor_trim_btn'));
      await tester.scrollUntilVisible(
        resetFinder,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(resetFinder);
      await tester.pump();
      final updated = container.read(robotControllerProvider).settings;
      expect(updated.leftTrim, 1);
      expect(updated.rightTrim, 1);

      final keyFinder = find.byKey(const Key('gemini_api_key_field'));
      await tester.scrollUntilVisible(
        keyFinder,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump();
      expect(tester.widget<TextField>(keyFinder).obscureText, isTrue);

      await tester.tap(find.byIcon(Icons.visibility).first);
      await tester.pump();
      expect(tester.widget<TextField>(keyFinder).obscureText, isFalse);

      final clearFinder = find.byKey(const Key('clear_all_memories_btn'));
      await tester.scrollUntilVisible(
        clearFinder,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(clearFinder);
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(find.text('消去する'));
      await tester.pumpAndSettle();
      expect((await memRepo.load()).facts, isEmpty);
    },
  );

  testWidgets(
    'RobotHomeScreen handles compact landscape without overflow errors',
    (tester) async {
      tester.view.physicalSize = const Size(667, 375);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const ProviderScope(child: AiBotApp()));
      await tester.pump(const Duration(milliseconds: 100));

      final ctrlBtn = find.byTooltip('操作パネル表示');
      expect(ctrlBtn, findsOneWidget);
      await tester.tap(ctrlBtn);
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(RobotHomeScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Control drawer chips preserve readable label colors in all states',
    (tester) async {
      tester.view.physicalSize = const Size(844, 390);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const ProviderScope(child: AiBotApp()));
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.byTooltip('操作パネル表示'));
      await tester.pump(const Duration(milliseconds: 100));

      final defaultTextStyle = DefaultTextStyle.of(
        tester.element(find.text('後ろ追従')),
      ).style;
      final selectedTextStyle = DefaultTextStyle.of(
        tester.element(find.text('自律ライフ')),
      ).style;
      final cameraSelectedTextStyle = DefaultTextStyle.of(
        tester.element(find.text('前後合成')),
      ).style;

      expect(defaultTextStyle.color, isNotNull);
      expect(selectedTextStyle.color, isNotNull);
      expect(cameraSelectedTextStyle.color, isNotNull);
      expect(defaultTextStyle.color!.computeLuminance(), lessThan(0.3));
      expect(selectedTextStyle.color!.computeLuminance(), lessThan(0.3));
      expect(cameraSelectedTextStyle.color!.computeLuminance(), lessThan(0.3));

      final chipTheme = Theme.of(
        tester.element(find.text('後ろ追従')),
      ).chipTheme;
      final disabledStyle = WidgetStateProperty.resolveAs(
        chipTheme.labelStyle,
        const <WidgetState>{WidgetState.disabled},
      );
      expect(disabledStyle?.color, isNotNull);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'RiveFaceView uses fallback cleanly in tests and renders no errors',
    (tester) async {
      var fallbackBuilt = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RiveFaceView(
              assetPath: 'assets/rive/cat_face.riv',
              mood: RobotMood.sleepy,
              gazeOffset: Offset.zero,
              speechLevel: 0.9,
              isBeingPetted: false,
              fallbackBuilder: (_) {
                fallbackBuilt = true;
                return const SizedBox.expand();
              },
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(fallbackBuilt, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'targetRiveFrameIntervalSec adapts FPS for idle, sleepy, and active',
    () {
    // 待機・通常時は 24fps
    expect(
      targetRiveFrameIntervalSec(
        mood: RobotMood.neutral,
        speechLevel: 0,
        isBeingPetted: false,
      ),
      closeTo(1 / 24, 1e-6),
    );
    expect(
      targetRiveFrameIntervalSec(
        mood: RobotMood.curious,
        speechLevel: 0,
        isBeingPetted: false,
      ),
      closeTo(1 / 24, 1e-6),
    );
    // 眠いときは 12fps
    expect(
      targetRiveFrameIntervalSec(
        mood: RobotMood.sleepy,
        speechLevel: 0,
        isBeingPetted: false,
      ),
      closeTo(1 / 12, 1e-6),
    );
    // 会話・リアクション時はフルレート (0)
    for (final mood in [
      RobotMood.speaking,
      RobotMood.listening,
      RobotMood.surprised,
      RobotMood.happy,
    ]) {
      expect(
        targetRiveFrameIntervalSec(
          mood: mood,
          speechLevel: 0,
          isBeingPetted: false,
        ),
        0,
      );
    }
    expect(
      targetRiveFrameIntervalSec(
        mood: RobotMood.neutral,
        speechLevel: 0.25,
        isBeingPetted: false,
      ),
      0,
    );
    expect(
      targetRiveFrameIntervalSec(
        mood: RobotMood.neutral,
        speechLevel: 0,
        isBeingPetted: true,
      ),
      0,
    );
  });

  testWidgets('RobotHomeScreen applies black OLED scaffold and vignette', (
    tester,
  ) async {
    await tester.pumpWidget(const ProviderScope(child: AiBotApp()));
    await tester.pump(const Duration(milliseconds: 100));

    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
    expect(scaffold.backgroundColor, Colors.black);
    expect(find.byKey(const Key('oled_ambient_vignette')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

class _FakeTelemetryBleService(final Stream<BotTelemetry> _telemStream)
    extends BleRobotService {
  @override
  Stream<BotTelemetry> get telemetryStream => _telemStream;

  @override
  Stream<BleConnectionStatus> get statusStream =>
      Stream.value(BleConnectionStatus.connected);

  @override
  BleConnectionStatus get status => BleConnectionStatus.connected;

  @override
  void setDemoMode(bool enabled) {}
}

class _FakeLiveAudioService(final Stream<double> _stream)
    extends LiveAudioService {
  int stopCaptureCount = 0;
  Completer<void>? startCaptureGate;

  @override
  Stream<double> get outputLevelStream => _stream;

  @override
  Stream<Uint8List> get micStream => const Stream.empty();

  @override
  Future<void> stopCapture() async {
    stopCaptureCount++;
  }

  @override
  Future<bool> startCapture() async {
    if (startCaptureGate != null) {
      await startCaptureGate!.future;
    }
    return true;
  }

  @override
  Future<void> clearPlayback() async {}
}

class _FakeGeminiLiveService() extends GeminiLiveService {
  final _connCtrl = StreamController<bool>.broadcast();
  final _eventsCtrl = StreamController<GeminiLiveServerEvent>.broadcast();
  final _errCtrl = StreamController<String>.broadcast();
  final List<FaceStyle> connectedStyles = <FaceStyle>[];
  final List<String?> capturedResumptionHandles = <String?>[];
  final List<String?> capturedMemoryBlocks = <String?>[];
  final List<String> sentTexts = <String>[];
  final List<Map<String, dynamic>> toolResponses = <Map<String, dynamic>>[];
  int clearResumptionCount = 0;

  void emitEvent(GeminiLiveServerEvent event) => _eventsCtrl.add(event);

  @override
  void sendToolResponse({
    required String id,
    required String name,
    required Map<String, dynamic> result,
  }) {
    toolResponses.add(result);
  }

  bool nextConnectResult = true;
  Completer<void>? connectGate;
  bool _connected = false;
  String? _handle = 'handle_initial';

  @override
  bool get isConnected => _connected;

  @override
  String? get latestResumptionHandle => _handle;

  @override
  Stream<bool> get connectionStream => _connCtrl.stream;

  @override
  Stream<GeminiLiveServerEvent> get events => _eventsCtrl.stream;

  @override
  Stream<String> get errorStream => _errCtrl.stream;

  @override
  void clearResumptionHandle() {
    clearResumptionCount++;
    _handle = null;
  }

  @override
  void sendText(String text) {
    sentTexts.add(text);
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
    await disconnect();
    if (connectGate != null) {
      await connectGate!.future;
    }
    capturedResumptionHandles.add(resumptionHandle);
    capturedMemoryBlocks.add(memoryPromptBlock);
    if (!nextConnectResult) {
      _errCtrl.add('Live API 接続エラーテスト');
      return false;
    }
    connectedStyles.add(faceStyle);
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
