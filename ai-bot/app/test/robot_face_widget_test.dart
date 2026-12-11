import 'dart:async';

import 'package:ai_bot_app/application/robot_controller.dart';
import 'package:ai_bot_app/data/live_audio_service.dart';
import 'package:ai_bot_app/data/settings_repository.dart';
import 'package:ai_bot_app/domain/robot_state.dart';
import 'package:ai_bot_app/main.dart';
import 'package:ai_bot_app/ui/widgets/dog_face_painter.dart';
import 'package:ai_bot_app/ui/widgets/illustrated_face_view.dart';
import 'package:ai_bot_app/ui/widgets/kaomoji_face_view.dart';
import 'package:ai_bot_app/ui/widgets/kawaii_cat_face_view.dart';
import 'package:ai_bot_app/ui/widgets/rive_face_view.dart';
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

  test('SettingsRepository persists and reloads all 6 FaceStyles', () async {
    final repo = SettingsRepository();
    for (final style in FaceStyle.values) {
      await repo.save(RobotSettings(faceStyle: style));
      final loaded = await repo.load();
      expect(loaded.faceStyle, style);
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

  test('SettingsRepository migrates legacy faceStyle keys safely', () async {
    FlutterSecureStorage.setMockInitialValues({'ai_bot_face_style': 'cat'});
    expect(
      (await SettingsRepository().load()).faceStyle,
      FaceStyle.catRive,
    );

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
    'AiBotApp starts in catRive and cycles cleanly through all 6 styles',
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

      // 3. oneesanIllust + petting check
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

      // 4. dogRive
      await tester.tap(find.byTooltip('顔デザイン切替'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey(FaceStyle.dogRive)), findsOneWidget);
      expect(find.byType(DogFaceView), findsOneWidget);

      // 5. dogIllust
      await tester.tap(find.byTooltip('顔デザイン切替'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey(FaceStyle.dogIllust)), findsOneWidget);
      expect(find.byType(IllustratedFaceView), findsOneWidget);

      // 6. kaomojiRive
      await tester.tap(find.byTooltip('顔デザイン切替'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey(FaceStyle.kaomojiRive)), findsOneWidget);
      expect(find.byType(KaomojiFaceView), findsOneWidget);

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
}

class _FakeLiveAudioService(final Stream<double> _stream)
    extends LiveAudioService {
  @override
  Stream<double> get outputLevelStream => _stream;

  @override
  Future<void> stopCapture() async {}
}
