import 'package:ai_bot_app/domain/robot_state.dart';
import 'package:ai_bot_app/main.dart';
import 'package:ai_bot_app/ui/widgets/dog_face_painter.dart';
import 'package:ai_bot_app/ui/widgets/kaomoji_face_view.dart';
import 'package:ai_bot_app/ui/widgets/kawaii_face_view.dart';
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
    'AiBotApp starts in KawaiiFaceView and cycles through all 3 styles',
    (tester) async {
      await tester.pumpWidget(const ProviderScope(child: AiBotApp()));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(KawaiiFaceView), findsOneWidget);
      expect(find.byTooltip('顔デザイン切替'), findsOneWidget);

      await tester.tap(find.byTooltip('顔デザイン切替'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(DogFaceView), findsOneWidget);

      await tester.tap(find.byTooltip('顔デザイン切替'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(KaomojiFaceView), findsOneWidget);

      await tester.tap(find.byTooltip('顔デザイン切替'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(KawaiiFaceView), findsOneWidget);

      // なでなで（ドラッグ）すると喜び状態＆ハート演出が起動し、タイマー終了後に落ち着く
      await tester.drag(find.byType(KawaiiFaceView), const Offset(48, 0));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.textContaining('なでなでされてうれしいぴょん'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1700));
    },
  );
}
