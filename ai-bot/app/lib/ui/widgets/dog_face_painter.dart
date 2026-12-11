import 'dart:math' as math;

import 'package:ai_bot_app/domain/robot_state.dart';
import 'package:ai_bot_app/ui/widgets/kawaii_face_common.dart';
import 'package:material_ui/material_ui.dart';

/// 添付犬イラストの世界観を 60fps アニメーションで描画する犬フェイスウィジェット。
class const DogFaceView({
  required final RobotMood mood,
  required final double gazeX,
  required final double gazeY,
  final double speechLevel = 0,
  final bool isBeingPetted = false,
  final Offset? petFocalPoint,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return KawaiiAnimatedFaceCanvas(
      painterBuilder: (t) => _DogFacePainter(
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

class _DogFacePainter({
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
    final minDim = math.min(size.width, size.height);
    final phase = t * 2 * math.pi;

    drawKawaiiSparkleBackground(
      canvas,
      size,
      minDim,
      phase,
      gradientColors: const [
        Color(0xFFE7F8EF),
        Color(0xFFFFFAED),
        Color(0xFFEBF4FF),
      ],
    );

    final isHappy = mood == RobotMood.happy || isBeingPetted;
    final isSleepy = mood == RobotMood.sleepy;
    final isSpeaking = mood == RobotMood.speaking || speechLevel > 0.01;
    final gx = (gazeX.clamp(0.0, 1.0) - 0.5) * 2.0;
    final gy = (gazeY.clamp(0.0, 1.0) - 0.5) * 2.0;
    final headBob =
        math.sin(phase) * (isHappy ? minDim * 0.022 : minDim * 0.010);
    final headTilt = switch (mood) {
      RobotMood.curious => 0.09 + math.sin(phase * 1.4) * 0.02,
      RobotMood.sleepy => -0.04 + math.sin(phase) * 0.015,
      _ => isBeingPetted ? math.sin(phase * 5.0) * 0.04 : gx * 0.035,
    };

    final unit = math.min(size.width * 0.56, size.height * 0.88);
    final headCenter = Offset(
      size.width * 0.5 + gx * unit * 0.045,
      size.height * 0.50 + headBob + gy * unit * 0.03,
    );

    canvas
      ..save()
      ..translate(headCenter.dx, headCenter.dy)
      ..rotate(headTilt);

    // しっぽ・首輪・鈴（逆視差）
    _drawTailAndCollar(canvas, unit, gx, gy, phase, isHappy);

    // 垂れ耳 (左右)
    final earPaint = Paint()..color = const Color(0xFFCE894B);
    final earStroke = Paint()
      ..color = const Color(0xFF6E3D1C)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5;
    final earTilt = mood == RobotMood.curious || mood == RobotMood.listening
        ? 0.09
        : (isHappy ? math.sin(phase * 4.0) * 0.06 : 0.0);
    for (final sx in const [-1.0, 1.0]) {
      _drawEar(
        canvas,
        sx * unit * 0.36 - gx * unit * 0.02,
        -unit * 0.08 - gy * unit * 0.01,
        unit,
        sx.toInt(),
        -sx * earTilt,
        earPaint,
        earStroke,
      );
    }

    // 顔ベース
    final faceRect = Rect.fromCenter(
      center: Offset(0, -unit * 0.04),
      width: unit * 0.74,
      height: unit * 0.72,
    );
    canvas
      ..drawOval(
        faceRect.shift(Offset(0, unit * 0.04)),
        Paint()
          ..color = const Color(0x44C8A070)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14),
      )
      ..drawOval(
        faceRect,
        Paint()
          ..shader = const RadialGradient(
            center: Alignment(0, -0.25),
            radius: 0.9,
            colors: [
              Color(0xFFFFFAED),
              Color(0xFFFFE7C3),
              Color(0xFFF3C48A),
            ],
          ).createShader(faceRect),
      )
      ..drawOval(
        faceRect,
        Paint()
          ..color = const Color(0xFF6E3D1C)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5,
      );

    // ほっぺ＆キャラメルまろ眉
    final featureShift = Offset(gx * unit * 0.022, gy * unit * 0.015);
    _drawBrowsAndBlush(canvas, unit, featureShift, isHappy, isSpeaking);

    // 瞳
    final blinkOpen = kawaiiBlinkOpenness(t, isSleepy: isSleepy);
    for (final sx in const [-1.0, 1.0]) {
      _drawEye(
        canvas,
        featureShift.dx + sx * unit * 0.16,
        featureShift.dy - unit * 0.08,
        unit,
        gx * unit * 0.03,
        gy * unit * 0.02,
        blinkOpen,
        isHappy,
        isSleepy,
        phase,
      );
    }

    // マズル・鼻・口（最前景パララックス）
    final muzzleShift = Offset(gx * unit * 0.036, gy * unit * 0.022);
    canvas
      ..save()
      ..translate(muzzleShift.dx, muzzleShift.dy)
      ..drawOval(
        Rect.fromCenter(
          center: Offset(0, unit * 0.12),
          width: unit * 0.30,
          height: unit * 0.22,
        ),
        Paint()..color = const Color(0xEEFFFDF7),
      );
    final noseCenter = Offset(0, unit * 0.07);
    canvas
      ..drawOval(
        Rect.fromCenter(
          center: noseCenter,
          width: unit * 0.13,
          height: unit * 0.09,
        ),
        Paint()..color = const Color(0xFF2B140A),
      )
      ..drawOval(
        Rect.fromCenter(
          center: noseCenter + Offset(-unit * 0.024, -unit * 0.018),
          width: unit * 0.034,
          height: unit * 0.020,
        ),
        Paint()..color = Colors.white,
      );
    _drawMouth(canvas, 0, unit * 0.115, unit, isHappy, isSpeaking, phase);
    canvas
      ..restore()
      ..restore();

    drawKawaiiForegroundBokeh(
      canvas,
      size,
      phase: phase,
      gazeX: gx,
      gazeY: gy,
      tint: const Color(0xFFBDE8D8),
    );
    drawKawaiiMoodEffects(
      canvas,
      size: size,
      t: t,
      phase: phase,
      headCenter: headCenter,
      headRadius: unit * 0.36,
      mood: mood,
      isBeingPetted: isBeingPetted,
      petFocalPoint: petFocalPoint,
    );
  }

  void _drawTailAndCollar(
    Canvas canvas,
    double unit,
    double gx,
    double gy,
    double phase,
    bool isHappy,
  ) {
    final wag = math.sin(phase * (isHappy ? 5.0 : 1.5)) * 0.22;
    canvas
      ..save()
      ..translate(
        unit * 0.24 - gx * unit * 0.03,
        unit * 0.42 - gy * unit * 0.02,
      )
      ..rotate(0.45 + wag);
    final tailRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, -unit * 0.14, unit * 0.09, unit * 0.22),
      Radius.circular(unit * 0.045),
    );
    canvas
      ..drawRRect(tailRect, Paint()..color = const Color(0xFFF3C48A))
      ..restore();

    final collarRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(-gx * unit * 0.015, unit * 0.34 - gy * unit * 0.01),
        width: unit * 0.44,
        height: unit * 0.11,
      ),
      Radius.circular(unit * 0.055),
    );
    final bellCenter = Offset(
      -gx * unit * 0.015,
      unit * 0.39 - gy * unit * 0.01,
    );
    canvas
      ..drawRRect(collarRect, Paint()..color = const Color(0xFFE63956))
      ..drawCircle(
        bellCenter,
        unit * 0.05,
        Paint()..color = const Color(0xFFFFD54A),
      )
      ..drawCircle(
        bellCenter,
        unit * 0.05,
        Paint()
          ..color = const Color(0xFF9C6914)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
  }

  void _drawBrowsAndBlush(
    Canvas canvas,
    double unit,
    Offset shift,
    bool isHappy,
    bool isSpeaking,
  ) {
    for (final sx in const [-1.0, 1.0]) {
      canvas
        ..save()
        ..translate(shift.dx + sx * unit * 0.16, shift.dy - unit * 0.19)
        ..rotate(-sx * 0.16)
        ..drawOval(
          Rect.fromCenter(
            center: Offset.zero,
            width: unit * 0.09,
            height: unit * 0.048,
          ),
          Paint()..color = const Color(0xFFC98A4B),
        )
        ..restore();
    }

    final blushAlpha = isHappy ? 0.65 : (isSpeaking ? 0.55 : 0.38);
    final blush = Paint()
      ..color = const Color(0xFFFF7A8A).withValues(alpha: blushAlpha)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7);
    for (final sx in const [-1.0, 1.0]) {
      canvas.drawOval(
        Rect.fromCenter(
          center: shift + Offset(sx * unit * 0.23, unit * 0.07),
          width: unit * 0.14,
          height: unit * 0.08,
        ),
        blush,
      );
    }
  }

  void _drawEar(
    Canvas canvas,
    double x,
    double y,
    double unit,
    int side,
    double extraRot,
    Paint paint,
    Paint stroke,
  ) {
    canvas
      ..save()
      ..translate(x, y)
      ..rotate(side * -0.22 + extraRot);
    final rrect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(side * unit * 0.04, unit * 0.14),
        width: unit * 0.22,
        height: unit * 0.44,
      ),
      Radius.circular(unit * 0.11),
    );
    canvas
      ..drawRRect(rrect, paint)
      ..drawRRect(rrect, stroke)
      ..restore();
  }

  void _drawEye(
    Canvas canvas,
    double x,
    double y,
    double unit,
    double lookDx,
    double lookDy,
    double blinkOpen,
    bool isHappy,
    bool isSleepy,
    double phase,
  ) {
    final eyeR = unit * 0.078;
    if (isHappy && blinkOpen > 0.4) {
      final path = Path()
        ..moveTo(x - eyeR, y + eyeR * 0.16)
        ..quadraticBezierTo(x, y - eyeR * 0.85, x + eyeR, y + eyeR * 0.16);
      canvas.drawPath(
        path,
        Paint()
          ..color = const Color(0xFF4E2A0E)
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = unit * 0.022,
      );
      return;
    }

    if (blinkOpen < 0.25) {
      final path = Path()
        ..moveTo(x - eyeR, y)
        ..quadraticBezierTo(
          x,
          y + (isSleepy ? eyeR * 0.35 : eyeR * 0.12),
          x + eyeR,
          y,
        );
      canvas.drawPath(
        path,
        Paint()
          ..color = const Color(0xFF4E2A0E)
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = unit * 0.020,
      );
      return;
    }

    final irisCenter = Offset(x + lookDx, y + lookDy);
    canvas
      ..drawCircle(
        irisCenter,
        eyeR,
        Paint()
          ..shader = const RadialGradient(
            center: Alignment(0, -0.3),
            radius: 0.9,
            colors: [Color(0xFF30180D), Color(0xFF7A431D), Color(0xFFE09F56)],
          ).createShader(Rect.fromCircle(center: irisCenter, radius: eyeR)),
      )
      ..drawCircle(
        irisCenter + Offset(-eyeR * 0.28, -eyeR * 0.30),
        eyeR * 0.28,
        Paint()..color = Colors.white,
      );
    drawKawaiiStar(
      canvas,
      center: irisCenter + Offset(eyeR * 0.28, -eyeR * 0.18),
      radius: eyeR * (0.18 + 0.03 * math.sin(phase * 2.5)),
      color: const Color(0xFFFFF2A6),
    );
  }

  void _drawMouth(
    Canvas canvas,
    double cx,
    double mouthTopY,
    double unit,
    bool isHappy,
    bool isSpeaking,
    double phase,
  ) {
    final linePaint = Paint()
      ..color = const Color(0xFF6E3C20)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = unit * 0.015;

    final openRatio = switch (mood) {
      RobotMood.speaking =>
        speechLevel > 0.01
            ? speechLevel.clamp(0.0, 1.0)
            : 0.35 + ((math.sin(phase * 7.0) + 1.0) * 0.5) * 0.65,
      RobotMood.happy => 0.72,
      RobotMood.surprised => 0.9,
      _ => isSpeaking ? speechLevel.clamp(0.0, 1.0) : 0.0,
    };

    if (openRatio > 0.08) {
      final mouthRect = Rect.fromCenter(
        center: Offset(cx, mouthTopY + unit * 0.085),
        width: unit * 0.13,
        height: unit * 0.105 * openRatio,
      );
      canvas
        ..drawOval(mouthRect, Paint()..color = const Color(0xFFB84056))
        ..drawOval(
          Rect.fromCenter(
            center: Offset(cx, mouthTopY + unit * 0.105),
            width: unit * 0.085,
            height: unit * 0.06 * openRatio,
          ),
          Paint()..color = const Color(0xFFFF8DA3),
        )
        ..drawOval(mouthRect, linePaint);
      return;
    }

    canvas.drawLine(
      Offset(cx, mouthTopY),
      Offset(cx, mouthTopY + unit * 0.045),
      linePaint,
    );
    final mouthPath = Path()
      ..moveTo(cx - unit * 0.12, mouthTopY + unit * 0.045)
      ..quadraticBezierTo(
        cx - unit * 0.06,
        mouthTopY + unit * 0.10,
        cx,
        mouthTopY + unit * 0.048,
      )
      ..quadraticBezierTo(
        cx + unit * 0.06,
        mouthTopY + unit * 0.10,
        cx + unit * 0.12,
        mouthTopY + unit * 0.045,
      );
    canvas.drawPath(mouthPath, linePaint);
  }

  @override
  bool shouldRepaint(covariant _DogFacePainter oldDelegate) =>
      oldDelegate.t != t ||
      oldDelegate.mood != mood ||
      oldDelegate.gazeX != gazeX ||
      oldDelegate.gazeY != gazeY ||
      oldDelegate.speechLevel != speechLevel ||
      oldDelegate.isBeingPetted != isBeingPetted ||
      oldDelegate.petFocalPoint != petFocalPoint;
}
