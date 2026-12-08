import 'dart:math' as math;

import 'package:ai_bot_app/domain/robot_state.dart';
import 'package:material_ui/material_ui.dart';

/// 4歳の女の子向けのゆめかわ全画面フェイス（うさぎ耳・リボン・きらきら瞳・なでなで演出）。
class const KawaiiFaceView({
  required final RobotMood mood,
  final double gazeX = 0.5,
  final double gazeY = 0.5,
  final bool isBeingPetted = false,
  final Offset? petFocalPoint,
  super.key,
}) extends StatefulWidget {
  @override
  State<KawaiiFaceView> createState() => _KawaiiFaceViewState();
}

class _KawaiiFaceViewState()
    extends State<KawaiiFaceView>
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
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          return CustomPaint(
            painter: _KawaiiFacePainter(
              t: _controller.value,
              mood: widget.mood,
              gazeX: widget.gazeX,
              gazeY: widget.gazeY,
              isBeingPetted: widget.isBeingPetted,
              petFocalPoint: widget.petFocalPoint,
            ),
            child: const SizedBox.expand(),
          );
        },
      ),
    );
  }
}

class _KawaiiFacePainter({
  required final double t,
  required final RobotMood mood,
  required final double gazeX,
  required final double gazeY,
  required final bool isBeingPetted,
  required final Offset? petFocalPoint,
}) extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final minDim = math.min(size.width, size.height);
    final phase = t * 2 * math.pi;

    // 1. ゆめかわパステルグラデーション背景
    final bgPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color(0xFFFFE5F1), // いちごミルクピンク
          Color(0xFFFFF8E3), // バニラクリーム
          Color(0xFFE7F2FF), // そらいろパステル
        ],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, bgPaint);

    // 背景のふわふわ星・きらきら
    _drawBackgroundSparkles(canvas, size, minDim, phase);

    // 2. アニメーション量
    final isHappy = mood == RobotMood.happy || isBeingPetted;
    final isSpeaking = mood == RobotMood.speaking;
    final isSleepy = mood == RobotMood.sleepy;
    final bobSpeed = isHappy ? 3.0 : (isSleepy ? 0.6 : 1.0);
    final bobAmp = isHappy ? minDim * 0.022 : minDim * 0.011;
    final headBob = math.sin(phase * bobSpeed) * bobAmp;
    final wiggleRad = isBeingPetted
        ? math.sin(phase * 5.0) * 0.045
        : (isHappy ? math.sin(phase * 3.0) * 0.022 : 0.0);

    final headRadius = minDim * 0.34;
    final headCenter = Offset(cx, cy + minDim * 0.045 + headBob);

    canvas
      ..save()
      ..translate(headCenter.dx, headCenter.dy)
      ..rotate(wiggleRad);

    // 3. うさ耳（左右・パステルピンク外耳 + クリーム内耳）
    final earBounce = isBeingPetted || isHappy
        ? math.sin(phase * 4.0) * 0.08
        : math.sin(phase * 1.0) * 0.025;
    _drawBunnyEar(
      canvas,
      headRadius: headRadius,
      side: -1,
      tiltOffset: -earBounce,
    );
    _drawBunnyEar(
      canvas,
      headRadius: headRadius,
      side: 1,
      tiltOffset: earBounce,
    );

    // 4. 頭部の輪郭（やわらかいロップイヤー子犬・うさぎ風クリームベース）
    final headShadowPaint = Paint()
      ..color = const Color(0xFFF3B7D3).withValues(alpha: 0.32)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(0, headRadius * 0.10),
        width: headRadius * 2.18,
        height: headRadius * 1.88,
      ),
      headShadowPaint,
    );

    final headRect = Rect.fromCenter(
      center: Offset.zero,
      width: headRadius * 2.12,
      height: headRadius * 1.80,
    );
    final headPaint = Paint()
      ..shader = const RadialGradient(
        center: Alignment(0, -0.25),
        radius: 0.95,
        colors: [
          Color(0xFFFFFFFF),
          Color(0xFFFFF5FA),
          Color(0xFFFFE5F0),
        ],
      ).createShader(headRect);
    canvas.drawOval(headRect, headPaint);

    // 頭頂のパステルリボン（ラベンダー＋ピンク）
    _drawCrownRibbon(canvas, headRadius, phase, isHappy);

    // 5. まばたき計算（約3.6秒周期）
    final blinkOpen = _computeBlinkOpenness(t, isSleepy);

    // 視線オフセット
    final gx = (gazeX.clamp(0.0, 1.0) - 0.5) * 2.0;
    final gy = (gazeY.clamp(0.0, 1.0) - 0.5) * 2.0;
    final eyeOffsetX = headRadius * 0.42;
    final eyeCenterY = -headRadius * 0.02;
    final eyeBaseR = headRadius * 0.21;

    // 6. ほっぺ（ピンクのぷっくりチーク）
    final blushAlpha = isBeingPetted
        ? 0.78
        : (isHappy || isSpeaking ? 0.65 : 0.45);
    final blushPaint = Paint()
      ..color = const Color(0xFFFF88B5).withValues(alpha: blushAlpha)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6);
    for (final sx in const [-1.0, 1.0]) {
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(sx * headRadius * 0.60, headRadius * 0.24),
          width: headRadius * 0.34,
          height: headRadius * 0.20,
        ),
        blushPaint,
      );
    }

    // 7. 目（両目）
    for (final sx in const [-1.0, 1.0]) {
      final ex = sx * eyeOffsetX;
      _drawStarryEye(
        canvas,
        center: Offset(ex, eyeCenterY),
        r: eyeBaseR,
        blinkOpen: blinkOpen,
        gx: gx,
        gy: gy,
        isHappy: isHappy,
        isSleepy: isSleepy,
        phase: phase,
      );
    }

    // 8. 鼻・口（かわいいパステルピンクのお鼻＋ωくち）
    _drawNoseAndMouth(
      canvas,
      headRadius: headRadius,
      isHappy: isHappy,
      isSpeaking: isSpeaking,
      isSleepy: isSleepy,
      phase: phase,
    );

    canvas.restore();

    // 9. 状態別の浮遊エフェクト（なでなでハート、おしゃべり音符、ねむねむ Zzz）
    if (isBeingPetted) {
      _drawPettingHearts(
        canvas,
        size: size,
        headCenter: headCenter,
        headRadius: headRadius,
        phase: phase,
        focalPoint: petFocalPoint,
      );
    } else if (isSpeaking) {
      _drawMusicNotes(canvas, headCenter, headRadius, phase);
    } else if (isSleepy) {
      _drawSleepyZzz(canvas, headCenter, headRadius, phase);
    }
  }

  double _computeBlinkOpenness(double t, bool isSleepy) {
    if (isSleepy) {
      return 0.12;
    }
    if (t < 0.92) {
      return 1;
    }
    final local = (t - 0.92) / 0.08;
    return 1.0 - math.sin(local * math.pi);
  }

  void _drawBackgroundSparkles(
    Canvas canvas,
    Size size,
    double minDim,
    double phase,
  ) {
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
      _drawFourPointStar(
        canvas,
        center: p,
        radius: r,
        color: colors[i].withValues(alpha: 0.65),
      );
    }
  }

  void _drawBunnyEar(
    Canvas canvas, {
    required double headRadius,
    required double side,
    required double tiltOffset,
  }) {
    canvas
      ..save()
      ..translate(side * headRadius * 0.56, -headRadius * 0.72)
      ..rotate(side * 0.24 + tiltOffset);

    final outerRect = Rect.fromCenter(
      center: Offset(0, -headRadius * 0.44),
      width: headRadius * 0.48,
      height: headRadius * 1.08,
    );
    final outerPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color(0xFFFFB3D4),
          Color(0xFFFFD8EA),
        ],
      ).createShader(outerRect);
    final innerRect = Rect.fromCenter(
      center: Offset(0, -headRadius * 0.40),
      width: headRadius * 0.26,
      height: headRadius * 0.74,
    );
    final innerPaint = Paint()..color = const Color(0xFFFFF4D8);
    canvas
      ..drawRRect(
        RRect.fromRectAndRadius(outerRect, Radius.circular(headRadius * 0.24)),
        outerPaint,
      )
      ..drawRRect(
        RRect.fromRectAndRadius(innerRect, Radius.circular(headRadius * 0.13)),
        innerPaint,
      )
      ..restore();
  }

  void _drawCrownRibbon(
    Canvas canvas,
    double headRadius,
    double phase,
    bool isHappy,
  ) {
    final tilt = isHappy ? math.sin(phase * 3.0) * 0.06 : 0.0;
    canvas
      ..save()
      ..translate(headRadius * 0.28, -headRadius * 0.84)
      ..rotate(0.18 + tilt);

    final wingW = headRadius * 0.26;
    final wingH = headRadius * 0.20;
    final wingPaint = Paint()..color = const Color(0xFFFF6CA8);
    final borderPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.5, headRadius * 0.018);

    final leftWing = Path()
      ..moveTo(0, 0)
      ..quadraticBezierTo(-wingW * 0.9, -wingH * 0.8, -wingW, 0)
      ..quadraticBezierTo(-wingW * 0.9, wingH * 0.8, 0, 0)
      ..close();
    final rightWing = Path()
      ..moveTo(0, 0)
      ..quadraticBezierTo(wingW * 0.9, -wingH * 0.8, wingW, 0)
      ..quadraticBezierTo(wingW * 0.9, wingH * 0.8, 0, 0)
      ..close();
    final knotPaint = Paint()..color = const Color(0xFFFFE066);

    canvas
      ..drawPath(leftWing, wingPaint)
      ..drawPath(rightWing, wingPaint)
      ..drawPath(leftWing, borderPaint)
      ..drawPath(rightWing, borderPaint)
      ..drawCircle(Offset.zero, headRadius * 0.075, knotPaint)
      ..drawCircle(Offset.zero, headRadius * 0.075, borderPaint)
      ..restore();
  }

  void _drawStarryEye(
    Canvas canvas, {
    required Offset center,
    required double r,
    required double blinkOpen,
    required double gx,
    required double gy,
    required bool isHappy,
    required bool isSleepy,
    required double phase,
  }) {
    if (isHappy && blinkOpen > 0.4) {
      final archPaint = Paint()
        ..color = const Color(0xFF543348)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(4, r * 0.24)
        ..strokeCap = StrokeCap.round;
      final archPath = Path()
        ..moveTo(center.dx - r * 0.78, center.dy + r * 0.16)
        ..quadraticBezierTo(
          center.dx,
          center.dy - r * 0.72,
          center.dx + r * 0.78,
          center.dy + r * 0.16,
        );
      canvas
        ..drawPath(archPath, archPaint)
        ..drawLine(
          Offset(center.dx + r * 0.74, center.dy + r * 0.04),
          Offset(center.dx + r * 0.98, center.dy - r * 0.18),
          archPaint..strokeWidth = math.max(2.5, r * 0.14),
        );
      return;
    }

    if (blinkOpen < 0.25) {
      final sleepPaint = Paint()
        ..color = const Color(0xFF5D3A50)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(3.5, r * 0.20)
        ..strokeCap = StrokeCap.round;
      final sweep = isSleepy ? r * 0.28 : r * 0.12;
      final path = Path()
        ..moveTo(center.dx - r * 0.74, center.dy)
        ..quadraticBezierTo(
          center.dx,
          center.dy + sweep,
          center.dx + r * 0.74,
          center.dy,
        );
      canvas.drawPath(path, sleepPaint);
      return;
    }

    final pupilShift = Offset(gx * r * 0.22, gy * r * 0.16);
    final irisCenter = center + pupilShift;
    final irisRect = Rect.fromCircle(center: irisCenter, radius: r);
    final irisPaint = Paint()
      ..shader = const RadialGradient(
        center: Alignment(0, -0.35),
        radius: 0.9,
        colors: [
          Color(0xFF47253B),
          Color(0xFF703B5E),
          Color(0xFF9F5B88),
        ],
      ).createShader(irisRect);
    final whitePaint = Paint()..color = Colors.white;
    canvas
      ..drawCircle(irisCenter, r, irisPaint)
      ..drawCircle(
        irisCenter + Offset(-r * 0.30, -r * 0.32),
        r * 0.34,
        whitePaint,
      )
      ..drawCircle(
        irisCenter + Offset(r * 0.28, r * 0.28),
        r * 0.15,
        whitePaint,
      );

    final twinkle = 0.8 + 0.2 * math.sin(phase * 2.5);
    _drawFourPointStar(
      canvas,
      center: irisCenter + Offset(r * 0.34, -r * 0.20),
      radius: r * 0.20 * twinkle,
      color: const Color(0xFFFFF3B0),
    );

    final lashPaint = Paint()
      ..color = const Color(0xFF47253B)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(2.5, r * 0.14)
      ..strokeCap = StrokeCap.round;
    final sign = center.dx < 0 ? -1.0 : 1.0;
    canvas.drawLine(
      irisCenter + Offset(sign * r * 0.72, -r * 0.56),
      irisCenter + Offset(sign * r * 1.04, -r * 0.78),
      lashPaint,
    );
  }

  void _drawNoseAndMouth(
    Canvas canvas, {
    required double headRadius,
    required bool isHappy,
    required bool isSpeaking,
    required bool isSleepy,
    required double phase,
  }) {
    final nosePaint = Paint()..color = const Color(0xFFFF7BA9);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(0, headRadius * 0.18),
        width: headRadius * 0.16,
        height: headRadius * 0.11,
      ),
      nosePaint,
    );

    final stroke = Paint()
      ..color = const Color(0xFF5D3A50)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(3, headRadius * 0.032)
      ..strokeCap = StrokeCap.round;

    final mouthTopY = headRadius * 0.23;
    if (isSpeaking) {
      final openH =
          headRadius * (0.14 + 0.08 * (0.5 + 0.5 * math.sin(phase * 6.0)));
      final mouthRect = Rect.fromCenter(
        center: Offset(0, mouthTopY + headRadius * 0.12),
        width: headRadius * 0.24,
        height: openH,
      );
      canvas
        ..drawOval(mouthRect, Paint()..color = const Color(0xFFFF6D9D))
        ..drawOval(mouthRect, stroke);
      return;
    }

    if (isSleepy) {
      canvas.drawCircle(
        Offset(0, mouthTopY + headRadius * 0.12),
        headRadius * 0.055,
        stroke,
      );
      return;
    }

    final w = headRadius * (isHappy ? 0.16 : 0.13);
    final drop = headRadius * (isHappy ? 0.15 : 0.11);
    final mouthPath = Path()
      ..moveTo(-w * 1.15, mouthTopY + drop * 0.35)
      ..quadraticBezierTo(
        -w * 0.55,
        mouthTopY + drop * 1.25,
        0,
        mouthTopY + drop * 0.15,
      )
      ..quadraticBezierTo(
        w * 0.55,
        mouthTopY + drop * 1.25,
        w * 1.15,
        mouthTopY + drop * 0.35,
      );
    canvas.drawPath(mouthPath, stroke);

    if (isHappy) {
      final tongueRect = Rect.fromCenter(
        center: Offset(0, mouthTopY + drop * 1.25),
        width: headRadius * 0.15,
        height: headRadius * 0.16,
      );
      canvas.drawOval(tongueRect, Paint()..color = const Color(0xFFFF7AA8));
    }
  }

  void _drawFourPointStar(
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

  void _drawHeart(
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

  void _drawPettingHearts(
    Canvas canvas, {
    required Size size,
    required Offset headCenter,
    required double headRadius,
    required double phase,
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
      _drawHeart(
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
    Offset headCenter,
    double headRadius,
    double phase,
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
    Offset headCenter,
    double headRadius,
    double phase,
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

  @override
  bool shouldRepaint(_KawaiiFacePainter oldDelegate) {
    return t != oldDelegate.t ||
        mood != oldDelegate.mood ||
        gazeX != oldDelegate.gazeX ||
        gazeY != oldDelegate.gazeY ||
        isBeingPetted != oldDelegate.isBeingPetted ||
        petFocalPoint != oldDelegate.petFocalPoint;
  }
}
