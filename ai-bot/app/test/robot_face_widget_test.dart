import 'package:ai_bot_app/application/robot_controller.dart';
import 'package:ai_bot_app/domain/robot_state.dart';
import 'package:ai_bot_app/main.dart';
import 'package:ai_bot_app/ui/widgets/dog_face_painter.dart';
import 'package:ai_bot_app/ui/widgets/kaomoji_face_view.dart';
import 'package:ai_bot_app/ui/widgets/kawaii_cat_face_view.dart';
import 'package:ai_bot_app/ui/widgets/kawaii_oneesan_face_view.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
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

  testWidgets(
    'AiBotApp starts in KawaiiCatFaceView and cycles through all 4 styles',
    (tester) async {
      await tester.pumpWidget(const ProviderScope(child: AiBotApp()));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(KawaiiCatFaceView), findsOneWidget);
      expect(find.byTooltip('顔デザイン切替'), findsOneWidget);

      await tester.drag(find.byType(KawaiiCatFaceView), const Offset(48, 0));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.textContaining('なでなでされてゴロゴロうれしいにゃん'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1700));

      await tester.tap(find.byTooltip('顔デザイン切替'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(KawaiiOneesanFaceView), findsOneWidget);

      await tester.drag(
        find.byType(KawaiiOneesanFaceView),
        const Offset(48, 0),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.textContaining('なでなでありがとう'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1700));

      await tester.tap(find.byTooltip('顔デザイン切替'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(DogFaceView), findsOneWidget);

      await tester.tap(find.byTooltip('顔デザイン切替'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(KaomojiFaceView), findsOneWidget);

      await tester.tap(find.byTooltip('顔デザイン切替'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(KawaiiCatFaceView), findsOneWidget);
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
