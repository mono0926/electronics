import 'dart:math' as math;

import 'package:ai_bot_app/domain/robot_state.dart';
import 'package:ai_bot_app/ui/widgets/kawaii_face_common.dart';
import 'package:material_ui/material_ui.dart';

/// 4歳の女の子向けのゆめかわ子猫全画面フェイス（ねこ耳・ひげ・リボン・きらきら瞳・なでなで演出）。
class const KawaiiCatFaceView({
  required final RobotMood mood,
  final double gazeX = 0.5,
  final double gazeY = 0.5,
  final double speechLevel = 0,
  final bool isBeingPetted = false,
  final Offset? petFocalPoint,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return KawaiiAnimatedFaceCanvas(
      painterBuilder: (t) => _KawaiiCatFacePainter(
        t: t,
        mood: mood,
        gazeX: gazeX,
        gazeY: gazeY,
        speechLevel: speechLevel,
        isBeingPetted: isBeingPetted,
        petFocalPoint: petFocalPoint,
      ),
    );
  }
}

class _KawaiiCatFacePainter({
  required final double t,
  required final RobotMood mood,
  required final double gazeX,
  required final double gazeY,
  required final double speechLevel,
  required final bool isBeingPetted,
  required final Offset? petFocalPoint,
}) extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final minDim = math.min(size.width, size.height);
    final phase = t * 2 * math.pi;

    drawKawaiiSparkleBackground(
      canvas,
      size,
      minDim,
      phase,
    );

    final isHappy = mood == RobotMood.happy || isBeingPetted;
    final isSpeaking = mood == RobotMood.speaking || speechLevel > 0.01;
    final isSleepy = mood == RobotMood.sleepy;
    final gx = (gazeX.clamp(0.0, 1.0) - 0.5) * 2.0;
    final gy = (gazeY.clamp(0.0, 1.0) - 0.5) * 2.0;
    final bobSpeed = isHappy ? 3.0 : (isSleepy ? 0.6 : 1.0);
    final bobAmp = isHappy ? minDim * 0.022 : minDim * 0.011;
    final headBob = math.sin(phase * bobSpeed) * bobAmp;
    final wiggleRad = isBeingPetted
        ? math.sin(phase * 5.0) * 0.045
        : (mood == RobotMood.curious
              ? 0.09 + math.sin(phase * 1.4) * 0.02
              : (isHappy ? math.sin(phase * 3.0) * 0.022 : gx * 0.035));

    final headRadius = minDim * 0.36;
    final headCenter = Offset(
      cx + gx * headRadius * 0.06,
      cy + minDim * 0.055 + headBob + gy * headRadius * 0.04,
    );

    canvas
      ..save()
      ..translate(headCenter.dx, headCenter.dy)
      ..rotate(wiggleRad);

    // 1. 丸みのあるさんかく猫耳（なでなで・ご機嫌でぴょこぴょこ揺れる）
    final earTwitch = isBeingPetted || isHappy
        ? math.sin(phase * 4.5) * 0.09
        : math.sin(phase * 1.0) * 0.02;
    _drawCatEar(canvas, headRadius: headRadius, side: -1, tilt: -earTwitch);
    _drawCatEar(canvas, headRadius: headRadius, side: 1, tilt: earTwitch);

    // 2. 頭部のシルエット（もちもちクリーム色の子猫）
    final headShadowPaint = Paint()
      ..color = const Color(0xFFF3B7D3).withValues(alpha: 0.32)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(0, headRadius * 0.10),
        width: headRadius * 2.26,
        height: headRadius * 1.88,
      ),
      headShadowPaint,
    );

    final headRect = Rect.fromCenter(
      center: Offset.zero,
      width: headRadius * 2.20,
      height: headRadius * 1.80,
    );
    final headPaint = Paint()
      ..shader = const RadialGradient(
        center: Alignment(0, -0.25),
        radius: 0.95,
        colors: [
          Color(0xFFFFFFFF),
          Color(0xFFFFF6FA),
          Color(0xFFFFE6F2),
        ],
      ).createShader(headRect);
    canvas.drawOval(headRect, headPaint);

    // 右耳元の王冠ピンクおリボン
    _drawEarRibbon(canvas, headRadius, phase, isHappy);

    // 3. ほっぺ＆かわいい猫ひげ（左右2本ずつ）
    final blushAlpha = isBeingPetted
        ? 0.78
        : (isHappy || isSpeaking ? 0.65 : 0.45);
    final blushPaint = Paint()
      ..color = const Color(0xFFFF88B5).withValues(alpha: blushAlpha)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6);
    final whiskerPaint = Paint()
      ..color = const Color(0xFFBA8AA6)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(2.5, headRadius * 0.022)
      ..strokeCap = StrokeCap.round;

    for (final sx in const [-1.0, 1.0]) {
      canvas
        ..drawOval(
          Rect.fromCenter(
            center: Offset(sx * headRadius * 0.62, headRadius * 0.24),
            width: headRadius * 0.34,
            height: headRadius * 0.20,
          ),
          blushPaint,
        )
        ..drawLine(
          Offset(sx * headRadius * 0.78, headRadius * 0.12),
          Offset(sx * headRadius * 1.16, headRadius * 0.04),
          whiskerPaint,
        )
        ..drawLine(
          Offset(sx * headRadius * 0.80, headRadius * 0.24),
          Offset(sx * headRadius * 1.18, headRadius * 0.26),
          whiskerPaint,
        );
    }

    // 4. きらきら瞳
    final blinkOpen = kawaiiBlinkOpenness(
      t,
      isSleepy: isSleepy,
    );
    final faceShift = Offset(gx * headRadius * 0.03, gy * headRadius * 0.02);
    for (final sx in const [-1.0, 1.0]) {
      _drawStarryCatEye(
        canvas,
        center: faceShift + Offset(sx * headRadius * 0.42, -headRadius * 0.02),
        r: headRadius * 0.21,
        blinkOpen: blinkOpen,
        gx: gx,
        gy: gy,
        isHappy: isHappy,
        isSleepy: isSleepy,
        phase: phase,
      );
    }

    // 5. お鼻＆ωお口
    _drawCatNoseAndMouth(
      canvas,
      headRadius: headRadius,
      faceShift: faceShift,
      isHappy: isHappy,
      isSpeaking: isSpeaking,
      isSleepy: isSleepy,
      phase: phase,
    );

    canvas.restore();

    drawKawaiiForegroundBokeh(
      canvas,
      size,
      phase: phase,
      gazeX: gx,
      gazeY: gy,
      tint: const Color(0xFFFFD0E8),
    );
    drawKawaiiMoodEffects(
      canvas,
      size: size,
      t: t,
      phase: phase,
      headCenter: headCenter,
      headRadius: headRadius,
      mood: mood,
      isBeingPetted: isBeingPetted,
      petFocalPoint: petFocalPoint,
    );
  }

  void _drawCatEar(
    Canvas canvas, {
    required double headRadius,
    required double side,
    required double tilt,
  }) {
    canvas
      ..save()
      ..translate(side * headRadius * 0.62, -headRadius * 0.56)
      ..rotate(side * 0.28 + tilt);

    final w = headRadius * 0.58;
    final h = headRadius * 0.72;
    final outerPath = Path()
      ..moveTo(-w * 0.50, h * 0.15)
      ..quadraticBezierTo(-w * 0.12, -h * 0.96, 0, -h * 0.85)
      ..quadraticBezierTo(w * 0.12, -h * 0.96, w * 0.50, h * 0.15)
      ..close();

    final outerPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFFFFB2D4), Color(0xFFFFE2EF)],
      ).createShader(Rect.fromLTWH(-w * 0.5, -h, w, h * 1.15));

    final innerPath = Path()
      ..moveTo(-w * 0.28, h * 0.06)
      ..quadraticBezierTo(-w * 0.06, -h * 0.62, 0, -h * 0.56)
      ..quadraticBezierTo(w * 0.06, -h * 0.62, w * 0.28, h * 0.06)
      ..close();
    final innerPaint = Paint()..color = const Color(0xFFFFD1E6);

    canvas
      ..drawPath(outerPath, outerPaint)
      ..drawPath(innerPath, innerPaint)
      ..restore();
  }

  void _drawEarRibbon(
    Canvas canvas,
    double headRadius,
    double phase,
    bool isHappy,
  ) {
    final tilt = isHappy ? math.sin(phase * 3.0) * 0.06 : 0.0;
    canvas
      ..save()
      ..translate(headRadius * 0.42, -headRadius * 0.76)
      ..rotate(0.24 + tilt);

    final wingW = headRadius * 0.25;
    final wingH = headRadius * 0.19;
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
      ..drawCircle(Offset.zero, headRadius * 0.07, knotPaint)
      ..drawCircle(Offset.zero, headRadius * 0.07, borderPaint)
      ..restore();
  }

  void _drawStarryCatEye(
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
          Color(0xFFAA689A),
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
    drawKawaiiStar(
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

  void _drawCatNoseAndMouth(
    Canvas canvas, {
    required double headRadius,
    required Offset faceShift,
    required bool isHappy,
    required bool isSpeaking,
    required bool isSleepy,
    required double phase,
  }) {
    final nw = headRadius * 0.085;
    final ny = headRadius * 0.16;
    canvas
      ..save()
      ..translate(faceShift.dx * 1.25, faceShift.dy * 1.25);
    final nosePath = Path()
      ..moveTo(-nw, ny - nw * 0.4)
      ..lineTo(nw, ny - nw * 0.4)
      ..lineTo(0, ny + nw * 0.7)
      ..close();
    canvas.drawPath(nosePath, Paint()..color = const Color(0xFFFF7BA9));

    final stroke = Paint()
      ..color = const Color(0xFF5D3A50)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(3, headRadius * 0.032)
      ..strokeCap = StrokeCap.round;

    final mouthTopY = headRadius * 0.22;
    if (isSpeaking) {
      final level = speechLevel > 0.01
          ? speechLevel.clamp(0.0, 1.0)
          : 0.5 + 0.5 * math.sin(phase * 6.0);
      final openH = headRadius * (0.10 + 0.14 * level);
      final mouthRect = Rect.fromCenter(
        center: Offset(0, mouthTopY + headRadius * 0.12),
        width: headRadius * (0.20 + 0.06 * level),
        height: openH,
      );
      canvas
        ..drawOval(mouthRect, Paint()..color = const Color(0xFFFF6D9D))
        ..drawOval(mouthRect, stroke)
        ..restore();
      return;
    }

    if (isSleepy) {
      canvas
        ..drawCircle(
          Offset(0, mouthTopY + headRadius * 0.12),
          headRadius * 0.055,
          stroke,
        )
        ..restore();
      return;
    }

    final w = headRadius * (isHappy ? 0.17 : 0.14);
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
    canvas.restore();
  }

  @override
  bool shouldRepaint(_KawaiiCatFacePainter oldDelegate) {
    return t != oldDelegate.t ||
        mood != oldDelegate.mood ||
        gazeX != oldDelegate.gazeX ||
        gazeY != oldDelegate.gazeY ||
        speechLevel != oldDelegate.speechLevel ||
        isBeingPetted != oldDelegate.isBeingPetted ||
        petFocalPoint != oldDelegate.petFocalPoint;
  }
}
