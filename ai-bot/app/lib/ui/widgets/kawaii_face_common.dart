import 'dart:math' as math;

import 'package:ai_bot_app/domain/robot_state.dart';
import 'package:material_ui/material_ui.dart';

/// 60fps アニメーション顔ウィジェット向けの共通キャンバス（TickerMode 自動連動）。
class const KawaiiAnimatedFaceCanvas({
  required final CustomPainter Function(double t) painterBuilder,
  super.key,
}) extends StatefulWidget {
  @override
  State<KawaiiAnimatedFaceCanvas> createState() =>
      _KawaiiAnimatedFaceCanvasState();
}

class _KawaiiAnimatedFaceCanvasState()
    extends State<KawaiiAnimatedFaceCanvas>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3600),
    )..repeat();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!TickerMode.valuesOf(context).enabled && _controller.isAnimating) {
      _controller.stop();
    } else if (TickerMode.valuesOf(context).enabled &&
        !_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: ClipRect(
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final angle = _controller.value * 2 * math.pi;
            // OLED 焼き付き防止用の微小ドリフト（±2.5px、1.02倍で端の隙間露出を防止）
            return Transform.scale(
              scale: 1.02,
              child: Transform.translate(
                offset: Offset(math.sin(angle) * 2.5, math.cos(angle) * 2.0),
                child: CustomPaint(
                  painter: widget.painterBuilder(_controller.value),
                  child: const SizedBox.expand(),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

double kawaiiBlinkOpenness(double t, {required bool isSleepy}) {
  if (isSleepy) {
    return 0.12;
  }
  if (t < 0.92) {
    return 1;
  }
  final local = (t - 0.92) / 0.08;
  return 1.0 - math.sin(local * math.pi);
}

void drawKawaiiSparkleBackground(
  Canvas canvas,
  Size size,
  double minDim,
  double phase, {
  List<Color> gradientColors = const [
    Color(0xFFFFE5F1),
    Color(0xFFFFF8E3),
    Color(0xFFE7F2FF),
  ],
}) {
  final bgPaint = Paint()
    ..shader = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: gradientColors,
    ).createShader(Offset.zero & size);
  canvas.drawRect(Offset.zero & size, bgPaint);

  const spots = [
    Offset(0.14, 0.20),
    Offset(0.86, 0.22),
    Offset(0.12, 0.78),
    Offset(0.88, 0.74),
    Offset(0.24, 0.48),
    Offset(0.78, 0.46),
  ];
  const colors = [
    Color(0xFFFFB3D9),
    Color(0xFFC5B4FF),
    Color(0xFFFFDF80),
    Color(0xFFA0E7E5),
    Color(0xFFFFC8DD),
    Color(0xFFBDE0FE),
  ];
  for (var i = 0; i < spots.length; i++) {
    final pulse = 0.72 + 0.28 * math.sin(phase * 1.5 + i * 1.1);
    final p = Offset(spots[i].dx * size.width, spots[i].dy * size.height);
    final r = minDim * 0.020 * pulse;
    drawKawaiiStar(
      canvas,
      center: p,
      radius: r,
      color: colors[i].withValues(alpha: 0.65),
    );
  }
}

void drawKawaiiStar(
  Canvas canvas, {
  required Offset center,
  required double radius,
  required Color color,
}) {
  final rIn = radius * 0.34;
  final path = Path()
    ..moveTo(center.dx, center.dy - radius)
    ..lineTo(center.dx + rIn, center.dy - rIn)
    ..lineTo(center.dx + radius, center.dy)
    ..lineTo(center.dx + rIn, center.dy + rIn)
    ..lineTo(center.dx, center.dy + radius)
    ..lineTo(center.dx - rIn, center.dy + rIn)
    ..lineTo(center.dx - radius, center.dy)
    ..lineTo(center.dx - rIn, center.dy - rIn)
    ..close();
  canvas.drawPath(path, Paint()..color = color);
}

void drawKawaiiHeart(
  Canvas canvas, {
  required Offset center,
  required double size,
  required Color color,
}) {
  final path = Path()
    ..moveTo(center.dx, center.dy + size * 0.38)
    ..cubicTo(
      center.dx - size * 0.72,
      center.dy - size * 0.12,
      center.dx - size * 0.42,
      center.dy - size * 0.72,
      center.dx,
      center.dy - size * 0.25,
    )
    ..cubicTo(
      center.dx + size * 0.42,
      center.dy - size * 0.72,
      center.dx + size * 0.72,
      center.dy - size * 0.12,
      center.dx,
      center.dy + size * 0.38,
    )
    ..close();
  canvas.drawPath(path, Paint()..color = color);
}

void drawKawaiiMoodEffects(
  Canvas canvas, {
  required Size size,
  required double t,
  required double phase,
  required Offset headCenter,
  required double headRadius,
  required RobotMood mood,
  required bool isBeingPetted,
  required Offset? petFocalPoint,
}) {
  if (isBeingPetted) {
    _drawPettingHearts(
      canvas,
      size: size,
      t: t,
      phase: phase,
      headCenter: headCenter,
      headRadius: headRadius,
      focalPoint: petFocalPoint,
    );
  } else if (mood == RobotMood.speaking) {
    _drawMusicNotes(canvas, t, headCenter, headRadius);
  } else if (mood == RobotMood.sleepy) {
    _drawSleepyZzz(canvas, t, headCenter, headRadius);
  }
}

void _drawPettingHearts(
  Canvas canvas, {
  required Size size,
  required double t,
  required double phase,
  required Offset headCenter,
  required double headRadius,
  required Offset? focalPoint,
}) {
  final anchor =
      focalPoint ?? Offset(headCenter.dx, headCenter.dy - headRadius);
  for (var i = 0; i < 5; i++) {
    final drift = (t * 2.0 + i * 0.21) % 1.0;
    final x = anchor.dx + math.sin(phase * 2.0 + i * 1.4) * headRadius * 0.65;
    final y =
        anchor.dy.clamp(size.height * 0.18, size.height * 0.85) -
        drift * headRadius * 0.95;
    final alpha = (1.0 - drift).clamp(0.0, 1.0);
    drawKawaiiHeart(
      canvas,
      center: Offset(x, y),
      size: headRadius * (0.20 + (i % 2) * 0.07),
      color: (i.isEven ? const Color(0xFFFF5C9B) : const Color(0xFFFF9EC7))
          .withValues(alpha: alpha),
    );
  }
}

void _drawMusicNotes(
  Canvas canvas,
  double t,
  Offset headCenter,
  double headRadius,
) {
  final tp = TextPainter(textDirection: TextDirection.ltr);
  for (var i = 0; i < 2; i++) {
    final drift = (t * 1.6 + i * 0.5) % 1.0;
    final dx = (i == 0 ? 1.0 : -1.0) * headRadius * (0.85 + drift * 0.25);
    final dy = -headRadius * (0.35 + drift * 0.55);
    tp
      ..text = TextSpan(
        text: i == 0 ? '♪' : '♫',
        style: TextStyle(
          fontSize: headRadius * 0.26,
          fontWeight: FontWeight.bold,
          color: const Color(0xFFFF6BA8).withValues(alpha: 1.0 - drift),
        ),
      )
      ..layout()
      ..paint(canvas, headCenter + Offset(dx, dy));
  }
}

void _drawSleepyZzz(
  Canvas canvas,
  double t,
  Offset headCenter,
  double headRadius,
) {
  final tp = TextPainter(textDirection: TextDirection.ltr);
  const labels = ['z', 'Z', 'z'];
  for (var i = 0; i < labels.length; i++) {
    final drift = (t + i * 0.33) % 1.0;
    final dx = headRadius * (0.65 + drift * 0.35);
    final dy = -headRadius * (0.45 + drift * 0.70);
    tp
      ..text = TextSpan(
        text: labels[i],
        style: TextStyle(
          fontSize: headRadius * (0.18 + i * 0.04),
          fontWeight: FontWeight.w700,
          color: const Color(0xFF9C7CB8).withValues(alpha: 1.0 - drift),
        ),
      )
      ..layout()
      ..paint(canvas, headCenter + Offset(dx, dy));
  }
}
