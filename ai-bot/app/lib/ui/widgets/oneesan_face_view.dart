import 'dart:math' as math;

import 'package:ai_bot_app/domain/robot_state.dart';
import 'package:ai_bot_app/ui/widgets/kawaii_face_common.dart';
import 'package:material_ui/material_ui.dart';

/// お姉さんキャラクターの Rive 未初期化時フォールバック用アニメフェイス。
class const OneesanFaceView({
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
      painterBuilder: (t) => _OneesanFacePainter(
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

class _OneesanFacePainter({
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
      gradientColors: const [
        Color(0xFFFFEFE6),
        Color(0xFFFFF7F2),
        Color(0xFFEBE8FF),
      ],
    );

    final isHappy = mood == RobotMood.happy || isBeingPetted;
    final isSleepy = mood == RobotMood.sleepy;
    final gx = (gazeX.clamp(0.0, 1.0) - 0.5) * 2.0;
    final gy = (gazeY.clamp(0.0, 1.0) - 0.5) * 2.0;

    final bob = math.sin(phase * (isHappy ? 2.5 : 1.0)) * minDim * 0.012;
    final tilt = switch (mood) {
      RobotMood.curious => 0.08 + math.sin(phase * 1.5) * 0.02,
      RobotMood.sleepy => -0.04 + math.sin(phase) * 0.015,
      _ => isBeingPetted ? math.sin(phase * 4.5) * 0.04 : gx * 0.035,
    };

    final headRadius = minDim * 0.34;
    final headCenter = Offset(
      cx + gx * headRadius * 0.06,
      cy + minDim * 0.03 + bob + gy * headRadius * 0.04,
    );

    canvas
      ..save()
      ..translate(headCenter.dx, headCenter.dy)
      ..rotate(tilt);

    // 1. 逆視差ウェーブ後ろ髪
    _drawBackHair(canvas, headRadius, gx, gy, phase);

    // 2. 首・丸襟ブラウス・ピンク肩紐
    _drawCollarBody(canvas, headRadius, gx, gy);

    // 3. 頭部輪郭
    final faceOffset = Offset(gx * headRadius * 0.03, gy * headRadius * 0.02);
    final faceRect = Rect.fromCenter(
      center: faceOffset,
      width: headRadius * 1.98,
      height: headRadius * 1.82,
    );
    canvas
      ..drawOval(
        faceRect.shift(Offset(0, headRadius * 0.06)),
        Paint()
          ..color = const Color(0x44D898A8)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14),
      )
      ..drawOval(
        faceRect,
        Paint()
          ..shader = const RadialGradient(
            center: Alignment(0, -0.2),
            radius: 0.9,
            colors: [
              Color(0xFFFFFAF4),
              Color(0xFFFFF0E4),
              Color(0xFFFFDEC8),
            ],
          ).createShader(faceRect),
      )
      ..drawOval(
        faceRect,
        Paint()
          ..color = const Color(0xFF7B432C)
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(2.5, headRadius * 0.03),
      );

    // 4. ほっぺチーク＆斜線
    _drawBlush(canvas, headRadius, faceOffset, isHappy);

    // 5. お姉さんの目（ローズアンバー宝石瞳）
    final blinkOpen = kawaiiBlinkOpenness(t, isSleepy: isSleepy);
    for (final sx in const [-1.0, 1.0]) {
      _drawOneesanEye(
        canvas,
        center: faceOffset + Offset(sx * headRadius * 0.41, -headRadius * 0.04),
        r: headRadius * 0.21,
        blinkOpen: blinkOpen,
        gx: gx,
        gy: gy,
        isHappy: isHappy,
        isSleepy: isSleepy,
        phase: phase,
      );
    }

    // 6. お口（音声連動・笑顔・発話）
    _drawMouth(
      canvas,
      headRadius: headRadius,
      faceOffset: faceOffset,
      isHappy: isHappy,
      isSleepy: isSleepy,
      phase: phase,
    );

    // 7. 横髪カール＆分け目前髪＆リボン
    _drawFrontHairAndRibbon(canvas, headRadius, faceOffset, gx, phase);

    canvas.restore();

    drawKawaiiForegroundBokeh(
      canvas,
      size,
      phase: phase,
      gazeX: gx,
      gazeY: gy,
      tint: const Color(0xFFFFD8C2),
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

  void _drawBackHair(
    Canvas canvas,
    double headRadius,
    double gx,
    double gy,
    double phase,
  ) {
    final shift = Offset(
      -gx * headRadius * 0.06 + math.sin(phase) * headRadius * 0.02,
      -gy * headRadius * 0.03,
    );
    final rect = Rect.fromCenter(
      center: shift + Offset(0, headRadius * 0.22),
      width: headRadius * 2.52,
      height: headRadius * 2.55,
    );
    final rrect = RRect.fromRectAndCorners(
      rect,
      topLeft: Radius.circular(headRadius * 1.25),
      topRight: Radius.circular(headRadius * 1.25),
      bottomLeft: Radius.circular(headRadius * 0.65),
      bottomRight: Radius.circular(headRadius * 0.65),
    );
    canvas
      ..drawRRect(
        rrect,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFCC8652), Color(0xFFA8643A), Color(0xFF7D4524)],
          ).createShader(rect),
      )
      ..drawRRect(
        rrect,
        Paint()
          ..color = const Color(0xFF66371D)
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(2.5, headRadius * 0.03),
      );
  }

  void _drawCollarBody(
    Canvas canvas,
    double headRadius,
    double gx,
    double gy,
  ) {
    final offset = Offset(-gx * headRadius * 0.02, -gy * headRadius * 0.02);
    final outline = Paint()
      ..color = const Color(0xFFA86E66)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(2, headRadius * 0.024);

    final torsoRect = Rect.fromCenter(
      center: offset + Offset(0, headRadius * 1.32),
      width: headRadius * 1.65,
      height: headRadius * 0.72,
    );
    canvas
      ..drawOval(torsoRect, Paint()..color = const Color(0xFFFFF8FA))
      ..drawOval(torsoRect, outline);

    for (final sx in const [-1.0, 1.0]) {
      final strap = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: offset + Offset(sx * headRadius * 0.46, headRadius * 1.26),
          width: headRadius * 0.16,
          height: headRadius * 0.42,
        ),
        Radius.circular(headRadius * 0.05),
      );
      canvas.drawRRect(strap, Paint()..color = const Color(0xFFFFB2CC));
    }

    final neckRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: offset + Offset(0, headRadius * 0.94),
        width: headRadius * 0.30,
        height: headRadius * 0.34,
      ),
      Radius.circular(headRadius * 0.10),
    );
    canvas
      ..drawRRect(neckRect, Paint()..color = const Color(0xFFFFE5D2))
      ..drawRRect(neckRect, outline);
  }

  void _drawBlush(
    Canvas canvas,
    double headRadius,
    Offset faceOffset,
    bool isHappy,
  ) {
    final blushPaint = Paint()
      ..color = const Color(
        0xFFFF8E9B,
      ).withValues(alpha: isHappy ? 0.65 : 0.45)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7);
    final hashPaint = Paint()
      ..color = const Color(0xCCFF6D8E)
      ..strokeWidth = math.max(1.8, headRadius * 0.018)
      ..strokeCap = StrokeCap.round;

    for (final sx in const [-1.0, 1.0]) {
      final c = faceOffset + Offset(sx * headRadius * 0.60, headRadius * 0.24);
      canvas.drawOval(
        Rect.fromCenter(
          center: c,
          width: headRadius * 0.36,
          height: headRadius * 0.20,
        ),
        blushPaint,
      );
      for (var i = -1; i <= 1; i++) {
        final dx = i * headRadius * 0.06;
        canvas.drawLine(
          c + Offset(dx - headRadius * 0.02, headRadius * 0.025),
          c + Offset(dx + headRadius * 0.02, -headRadius * 0.025),
          hashPaint,
        );
      }
    }
  }

  void _drawOneesanEye(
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
    final browY = center.dy - r * 1.48;
    final sign = center.dx < 0 ? -1.0 : 1.0;
    canvas.drawLine(
      Offset(center.dx - r * 0.55, browY),
      Offset(center.dx + r * 0.55, browY - sign * r * 0.08),
      Paint()
        ..color = const Color(0xFF6B3A20)
        ..strokeWidth = math.max(2.2, r * 0.13)
        ..strokeCap = StrokeCap.round,
    );

    if (isHappy && blinkOpen > 0.4) {
      final arch = Path()
        ..moveTo(center.dx - r * 0.78, center.dy + r * 0.18)
        ..quadraticBezierTo(
          center.dx,
          center.dy - r * 0.70,
          center.dx + r * 0.78,
          center.dy + r * 0.18,
        );
      canvas.drawPath(
        arch,
        Paint()
          ..color = const Color(0xFF4D2418)
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(3.5, r * 0.22)
          ..strokeCap = StrokeCap.round,
      );
      return;
    }

    if (blinkOpen < 0.25) {
      final sleep = Path()
        ..moveTo(center.dx - r * 0.74, center.dy)
        ..quadraticBezierTo(
          center.dx,
          center.dy + (isSleepy ? r * 0.28 : r * 0.12),
          center.dx + r * 0.74,
          center.dy,
        );
      canvas.drawPath(
        sleep,
        Paint()
          ..color = const Color(0xFF5C2F20)
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(3, r * 0.19)
          ..strokeCap = StrokeCap.round,
      );
      return;
    }

    final irisCenter = center + Offset(gx * r * 0.22, gy * r * 0.15);
    final irisRect = Rect.fromCircle(center: irisCenter, radius: r);
    canvas
      ..drawCircle(
        irisCenter,
        r,
        Paint()
          ..shader = const RadialGradient(
            center: Alignment(0, -0.35),
            radius: 0.92,
            colors: [Color(0xFF3E180F), Color(0xFF8C4826), Color(0xFFE69D58)],
          ).createShader(irisRect),
      )
      ..drawCircle(
        irisCenter + Offset(-r * 0.30, -r * 0.32),
        r * 0.33,
        Paint()..color = Colors.white,
      )
      ..drawCircle(
        irisCenter + Offset(r * 0.28, r * 0.28),
        r * 0.14,
        Paint()..color = Colors.white,
      );

    drawKawaiiStar(
      canvas,
      center: irisCenter + Offset(r * 0.32, -r * 0.20),
      radius: r * (0.18 + 0.03 * math.sin(phase * 2.5)),
      color: const Color(0xFFFFF2B0),
    );
  }

  void _drawMouth(
    Canvas canvas, {
    required double headRadius,
    required Offset faceOffset,
    required bool isHappy,
    required bool isSleepy,
    required double phase,
  }) {
    final mouthCenter = faceOffset + Offset(0, headRadius * 0.42);
    final stroke = Paint()
      ..color = const Color(0xFF8C413C)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(2.5, headRadius * 0.028)
      ..strokeCap = StrokeCap.round;

    final effectiveSpeak = speechLevel > 0.01
        ? speechLevel.clamp(0.0, 1.0)
        : (mood == RobotMood.speaking
              ? 0.35 + 0.65 * (0.5 + 0.5 * math.sin(phase * 7.0))
              : 0.0);

    if (effectiveSpeak > 0.08 || mood == RobotMood.surprised) {
      final factor = mood == RobotMood.surprised ? 0.85 : effectiveSpeak;
      final mouthRect = Rect.fromCenter(
        center: mouthCenter,
        width: headRadius * (0.18 + 0.06 * factor),
        height: headRadius * (0.10 + 0.14 * factor),
      );
      canvas
        ..drawOval(mouthRect, Paint()..color = const Color(0xFFCC4B5C))
        ..drawOval(mouthRect, stroke);
      return;
    }

    if (isSleepy) {
      canvas.drawLine(
        mouthCenter + Offset(-headRadius * 0.08, 0),
        mouthCenter + Offset(headRadius * 0.08, 0),
        stroke,
      );
      return;
    }

    final smile = Path()
      ..moveTo(mouthCenter.dx - headRadius * 0.12, mouthCenter.dy - 2)
      ..quadraticBezierTo(
        mouthCenter.dx,
        mouthCenter.dy + headRadius * (isHappy ? 0.14 : 0.10),
        mouthCenter.dx + headRadius * 0.12,
        mouthCenter.dy - 2,
      );
    canvas.drawPath(smile, stroke);
  }

  void _drawFrontHairAndRibbon(
    Canvas canvas,
    double headRadius,
    Offset faceOffset,
    double gx,
    double phase,
  ) {
    final sway = math.sin(phase) * 0.03;
    final hairFill = Paint()
      ..shader =
          const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFDF9E6A), Color(0xFFC47B49), Color(0xFFA15B32)],
          ).createShader(
            Rect.fromCircle(
              center: faceOffset - Offset(0, headRadius * 0.55),
              radius: headRadius,
            ),
          );
    final hairStroke = Paint()
      ..color = const Color(0xFF66371D)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(2.5, headRadius * 0.028)
      ..strokeJoin = StrokeJoin.round;

    for (final sx in const [-1.0, 1.0]) {
      canvas
        ..save()
        ..translate(
          faceOffset.dx + sx * headRadius * 0.92,
          faceOffset.dy - headRadius * 0.45,
        )
        ..rotate(sx * sway);
      final lockRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(
          -headRadius * 0.11,
          0,
          headRadius * 0.22,
          headRadius * 1.42,
        ),
        Radius.circular(headRadius * 0.11),
      );
      canvas
        ..drawRRect(lockRect, hairFill)
        ..drawRRect(lockRect, hairStroke)
        ..restore();
    }

    final bangsPath = Path()
      ..moveTo(
        faceOffset.dx - headRadius * 1.02,
        faceOffset.dy - headRadius * 0.35,
      )
      ..quadraticBezierTo(
        faceOffset.dx,
        faceOffset.dy - headRadius * 1.45,
        faceOffset.dx + headRadius * 1.02,
        faceOffset.dy - headRadius * 0.35,
      )
      ..lineTo(
        faceOffset.dx + headRadius * 0.62,
        faceOffset.dy - headRadius * 0.28,
      )
      ..lineTo(
        faceOffset.dx + headRadius * 0.34,
        faceOffset.dy - headRadius * 0.52,
      )
      ..lineTo(
        faceOffset.dx + gx * headRadius * 0.04,
        faceOffset.dy - headRadius * 0.26,
      )
      ..lineTo(
        faceOffset.dx - headRadius * 0.34,
        faceOffset.dy - headRadius * 0.52,
      )
      ..lineTo(
        faceOffset.dx - headRadius * 0.62,
        faceOffset.dy - headRadius * 0.28,
      )
      ..close();
    canvas
      ..drawPath(bangsPath, hairFill)
      ..drawPath(bangsPath, hairStroke)
      // 右前髪ピンクおリボン
      ..save()
      ..translate(
        faceOffset.dx + headRadius * 0.62,
        faceOffset.dy - headRadius * 0.66,
      )
      ..rotate(0.24 + math.sin(phase * 2.0) * 0.04);
    final w = headRadius * 0.22;
    final h = headRadius * 0.15;
    final ribbonPaint = Paint()..color = const Color(0xFFFF78AC);
    final ribbonBorder = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    for (final sx in const [-1.0, 1.0]) {
      final wing = Path()
        ..moveTo(0, 0)
        ..quadraticBezierTo(sx * w, -h, sx * w, 0)
        ..quadraticBezierTo(sx * w, h, 0, 0)
        ..close();
      canvas
        ..drawPath(wing, ribbonPaint)
        ..drawPath(wing, ribbonBorder);
    }
    canvas
      ..drawCircle(
        Offset.zero,
        headRadius * 0.055,
        Paint()..color = const Color(0xFFFFB4D2),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_OneesanFacePainter oldDelegate) =>
      t != oldDelegate.t ||
      mood != oldDelegate.mood ||
      gazeX != oldDelegate.gazeX ||
      gazeY != oldDelegate.gazeY ||
      speechLevel != oldDelegate.speechLevel ||
      isBeingPetted != oldDelegate.isBeingPetted ||
      petFocalPoint != oldDelegate.petFocalPoint;
}
