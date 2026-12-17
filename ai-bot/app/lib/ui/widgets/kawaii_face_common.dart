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

void drawKawaiiForegroundBokeh(
  Canvas canvas,
  Size size, {
  required double phase,
  required double gazeX,
  required double gazeY,
  required Color tint,
}) {
  final minDim = math.min(size.width, size.height);
  const anchors = [
    Offset(0.10, 0.24),
    Offset(0.89, 0.28),
    Offset(0.16, 0.80),
    Offset(0.84, 0.78),
  ];
  for (var i = 0; i < anchors.length; i++) {
    final depth = 1.0 + (i % 2) * 0.55;
    final drift = Offset(
      math.sin(phase * 0.8 + i * 1.3) * minDim * 0.015 -
          gazeX * minDim * 0.04 * depth,
      math.cos(phase * 0.7 + i * 1.1) * minDim * 0.012 -
          gazeY * minDim * 0.03 * depth,
    );
    final center =
        Offset(
          anchors[i].dx * size.width,
          anchors[i].dy * size.height,
        ) +
        drift;
    final radius = minDim * (0.045 + (i % 3) * 0.02);
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = tint.withValues(alpha: 0.16)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, radius * 0.65),
    );
  }
}

double computeKawaiiHeadTilt({
  required RobotMood mood,
  required bool isBeingPetted,
  required double phase,
  required double gx,
  double curiousBase = 0.09,
  double petFreq = 4.5,
  double petAmp = 0.04,
  double happyAmp = 0,
}) {
  if (isBeingPetted) {
    return math.sin(phase * petFreq) * petAmp;
  }
  return switch (mood) {
    RobotMood.curious => curiousBase + math.sin(phase * 1.5) * 0.02,
    RobotMood.sleepy => -0.04 + math.sin(phase) * 0.015,
    RobotMood.happy =>
      happyAmp > 0 ? math.sin(phase * 3) * happyAmp : gx * 0.035,
    _ => gx * 0.035,
  };
}

void drawKawaiiHappyEyeArch(
  Canvas canvas, {
  required Offset center,
  required double halfWidth,
  required double rise,
  required double dipY,
  required Color color,
  required double strokeWidth,
  double? wingLashStrokeWidth,
}) {
  final archPaint = Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = strokeWidth
    ..strokeCap = StrokeCap.round;
  final archPath = Path()
    ..moveTo(center.dx - halfWidth, center.dy + dipY)
    ..quadraticBezierTo(
      center.dx,
      center.dy - rise,
      center.dx + halfWidth,
      center.dy + dipY,
    );
  canvas.drawPath(archPath, archPaint);
  if (wingLashStrokeWidth != null) {
    canvas.drawLine(
      Offset(center.dx + halfWidth * 0.95, center.dy + dipY * 0.25),
      Offset(center.dx + halfWidth * 1.26, center.dy - rise * 0.25),
      archPaint..strokeWidth = wingLashStrokeWidth,
    );
  }
}

void drawKawaiiClosedEyeLid(
  Canvas canvas, {
  required Offset center,
  required double halfWidth,
  required double dip,
  required Color color,
  required double strokeWidth,
}) {
  final lidPath = Path()
    ..moveTo(center.dx - halfWidth, center.dy)
    ..quadraticBezierTo(
      center.dx,
      center.dy + dip,
      center.dx + halfWidth,
      center.dy,
    );
  canvas.drawPath(
    lidPath,
    Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round,
  );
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
    return;
  }

  switch (mood) {
    case RobotMood.happy:
      _drawHappySparkles(canvas, t, phase, headCenter, headRadius);
    case RobotMood.curious:
      _drawCuriousMark(canvas, t, phase, headCenter, headRadius);
    case RobotMood.listening:
      _drawListeningSonar(canvas, t, headCenter, headRadius);
    case RobotMood.speaking:
      _drawSpeakingNotes(canvas, t, phase, headCenter, headRadius);
    case RobotMood.surprised:
      _drawSurprisedMark(canvas, t, headCenter, headRadius);
    case RobotMood.sleepy:
      _drawSleepyZzz(canvas, t, headCenter, headRadius);
    case RobotMood.neutral:
      _drawAmbientTwinkle(canvas, phase, headCenter, headRadius);
  }
}

void _drawHappySparkles(
  Canvas canvas,
  double t,
  double phase,
  Offset headCenter,
  double headRadius,
) {
  for (var i = 0; i < 3; i++) {
    final drift = (t * 1.4 + i * 0.34) % 1.0;
    final angle = -2.2 + i * 1.1;
    final center =
        headCenter +
        Offset(
          math.cos(angle) * headRadius * (0.95 + drift * 0.25),
          math.sin(angle) * headRadius * 0.85 - drift * headRadius * 0.22,
        );
    final alpha = (1.0 - (drift - 0.5).abs() * 1.8).clamp(0.0, 1.0);
    if (i == 1) {
      drawKawaiiHeart(
        canvas,
        center: center,
        size: headRadius * 0.17,
        color: const Color(0xFFFF70A6).withValues(alpha: alpha),
      );
    } else {
      drawKawaiiStar(
        canvas,
        center: center,
        radius: headRadius * (0.14 + 0.04 * math.sin(phase * 2 + i)),
        color: const Color(0xFFFFD86B).withValues(alpha: alpha),
      );
    }
  }
}

void _drawCuriousMark(
  Canvas canvas,
  double t,
  double phase,
  Offset headCenter,
  double headRadius,
) {
  final bob = math.sin(phase * 2.0) * headRadius * 0.06;
  final anchor =
      headCenter + Offset(headRadius * 0.88, -headRadius * 0.85 + bob);
  TextPainter(
      text: TextSpan(
        text: '?',
        style: TextStyle(
          fontSize: headRadius * 0.38,
          fontWeight: FontWeight.w900,
          color: const Color(0xFFFF924C),
        ),
      ),
      textDirection: TextDirection.ltr,
    )
    ..layout()
    ..paint(canvas, anchor);
  drawKawaiiStar(
    canvas,
    center: anchor + Offset(headRadius * 0.28, headRadius * 0.06),
    radius: headRadius * (0.09 + 0.03 * math.sin(t * 2 * math.pi)),
    color: const Color(0xFFFFCE5C),
  );
}

void _drawListeningSonar(
  Canvas canvas,
  double t,
  Offset headCenter,
  double headRadius,
) {
  for (final side in [-1.0, 1.0]) {
    for (var ring = 0; ring < 2; ring++) {
      final p = (t * 1.5 + ring * 0.45) % 1.0;
      final r = headRadius * (0.95 + p * 0.28);
      const sweep = math.pi * 0.34;
      final start = side > 0 ? -sweep / 2 : math.pi - sweep / 2;
      canvas.drawArc(
        Rect.fromCircle(center: headCenter, radius: r),
        start,
        sweep,
        false,
        Paint()
          ..color = const Color(0xFF4CD6D2)
              .withValues(alpha: (1.0 - p).clamp(0.0, 0.85))
          ..style = PaintingStyle.stroke
          ..strokeWidth = headRadius * 0.045
          ..strokeCap = StrokeCap.round,
      );
    }
  }
}

void _drawSurprisedMark(
  Canvas canvas,
  double t,
  Offset headCenter,
  double headRadius,
) {
  final bounce = 1 + 0.08 * math.sin(t * 4 * math.pi);
  final anchor = headCenter + Offset(headRadius * 0.82, -headRadius * 0.92);
  TextPainter(
      text: TextSpan(
        text: '!',
        style: TextStyle(
          fontSize: headRadius * 0.44 * bounce,
          fontWeight: FontWeight.w900,
          color: const Color(0xFFFF5964),
        ),
      ),
      textDirection: TextDirection.ltr,
    )
    ..layout()
    ..paint(canvas, anchor);
  drawKawaiiStar(
    canvas,
    center: anchor + Offset(headRadius * 0.24, headRadius * 0.08),
    radius: headRadius * (0.09 + 0.03 * bounce),
    color: const Color(0xFFFFD86B),
  );
}

void _drawAmbientTwinkle(
  Canvas canvas,
  double phase,
  Offset headCenter,
  double headRadius,
) {
  final pulse = 0.45 + 0.35 * math.sin(phase * 1.4);
  drawKawaiiStar(
    canvas,
    center: headCenter + Offset(-headRadius * 1.02, -headRadius * 0.62),
    radius: headRadius * 0.11 * (0.85 + 0.2 * pulse),
    color: const Color(0xFFFFE08A).withValues(alpha: pulse),
  );
  drawKawaiiStar(
    canvas,
    center: headCenter + Offset(headRadius * 1.05, -headRadius * 0.48),
    radius: headRadius * 0.08 * (1.05 - 0.15 * pulse),
    color: const Color(0xFFFFC4E0).withValues(alpha: pulse * 0.8),
  );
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

void _drawSpeakingNotes(
  Canvas canvas,
  double t,
  double phase,
  Offset headCenter,
  double headRadius,
) {
  final glowPaint = Paint()
    ..color = const Color(0xFFFF9BBF)
        .withValues(alpha: 0.16 + 0.08 * math.sin(phase * 3.0))
    ..maskFilter = MaskFilter.blur(BlurStyle.normal, headRadius * 0.12);
  canvas
    ..drawCircle(
      headCenter + Offset(-headRadius * 0.54, headRadius * 0.18),
      headRadius * 0.16,
      glowPaint,
    )
    ..drawCircle(
      headCenter + Offset(headRadius * 0.54, headRadius * 0.18),
      headRadius * 0.16,
      glowPaint,
    );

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
  final bubblePos = headCenter + Offset(headRadius * 0.24, headRadius * 0.44);
  final bubbleRadius = headRadius * (0.10 + 0.025 * math.sin(t * 2 * math.pi));
  canvas
    ..drawCircle(
      bubblePos,
      bubbleRadius,
      Paint()..color = const Color(0xAAE2EEFF),
    )
    ..drawCircle(
      bubblePos,
      bubbleRadius,
      Paint()
        ..color = const Color(0xAA8BB2E8)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );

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
