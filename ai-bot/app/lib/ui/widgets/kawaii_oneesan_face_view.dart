import 'dart:math' as math;

import 'package:ai_bot_app/domain/robot_state.dart';
import 'package:ai_bot_app/ui/widgets/kawaii_face_common.dart';
import 'package:material_ui/material_ui.dart';

/// 4歳の女の子にとって優しくて親しみやすい「可愛いお姉さん」全画面フェイス。
class const KawaiiOneesanFaceView({
  required final RobotMood mood,
  final double gazeX = 0.5,
  final double gazeY = 0.5,
  final bool isBeingPetted = false,
  final Offset? petFocalPoint,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return KawaiiAnimatedFaceCanvas(
      painterBuilder: (t) => _KawaiiOneesanFacePainter(
        t: t,
        mood: mood,
        gazeX: gazeX,
        gazeY: gazeY,
        isBeingPetted: isBeingPetted,
        petFocalPoint: petFocalPoint,
      ),
    );
  }
}

class _KawaiiOneesanFacePainter({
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

    // 1. やわらかいピーチ・ラベンダー背景
    drawKawaiiSparkleBackground(
      canvas,
      size,
      minDim,
      phase,
      gradientColors: const [
        Color(0xFFFFE6EE),
        Color(0xFFFFF5E8),
        Color(0xFFF0E8FF),
      ],
    );

    final isHappy = mood == RobotMood.happy || isBeingPetted;
    final isSpeaking = mood == RobotMood.speaking;
    final isSleepy = mood == RobotMood.sleepy;
    final bobSpeed = isHappy ? 2.5 : (isSleepy ? 0.6 : 1.0);
    final bobAmp = isHappy ? minDim * 0.018 : minDim * 0.009;
    final headBob = math.sin(phase * bobSpeed) * bobAmp;
    final swayRad = isBeingPetted
        ? math.sin(phase * 4.5) * 0.036
        : (isHappy ? math.sin(phase * 2.5) * 0.018 : 0.0);

    final headRadius = minDim * 0.32;
    final headCenter = Offset(cx, cy + minDim * 0.03 + headBob);

    canvas
      ..save()
      ..translate(headCenter.dx, headCenter.dy)
      ..rotate(swayRad);

    // 2. ふんわり揺れるハニーブラウンの後ろ髪＆おようふく襟
    final hairSway = math.sin(phase * 1.2) * headRadius * 0.05;
    _drawBackHairAndCollar(canvas, headRadius, hairSway);

    // 3. お顔（なめらかなアニメ調輪郭）
    _drawFaceBase(canvas, headRadius);

    // 4. やさしい眉
    _drawEyebrows(canvas, headRadius, isHappy: isHappy, isSleepy: isSleepy);

    // 5. ほっぺ（ふんわりチーク＋斜線ハイライト）
    _drawBlush(
      canvas,
      headRadius: headRadius,
      isBeingPetted: isBeingPetted,
      isHappy: isHappy,
      isSpeaking: isSpeaking,
    );

    // 6. きらきら優しいお姉さんの瞳
    final blinkOpen = kawaiiBlinkOpenness(
      t,
      isSleepy: isSleepy,
    );
    final gx = (gazeX.clamp(0.0, 1.0) - 0.5) * 2.0;
    final gy = (gazeY.clamp(0.0, 1.0) - 0.5) * 2.0;
    for (final sx in const [-1.0, 1.0]) {
      _drawAnimeEye(
        canvas,
        center: Offset(sx * headRadius * 0.39, -headRadius * 0.02),
        r: headRadius * 0.21,
        side: sx,
        blinkOpen: blinkOpen,
        gx: gx,
        gy: gy,
        isHappy: isHappy,
        isSleepy: isSleepy,
        phase: phase,
      );
    }

    // 7. 小さな鼻＆ほほえみ口
    _drawNoseAndSmile(
      canvas,
      headRadius: headRadius,
      isHappy: isHappy,
      isSpeaking: isSpeaking,
      isSleepy: isSleepy,
      phase: phase,
    );

    // 8. 前髪・サイドヘア＆お星さまピンクヘアピン
    _drawFrontHairAndRibbon(canvas, headRadius, phase, isHappy);

    canvas.restore();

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

  void _drawBackHairAndCollar(
    Canvas canvas,
    double headRadius,
    double hairSway,
  ) {
    final backHairPath = Path()
      ..moveTo(-headRadius * 1.18, -headRadius * 0.15)
      ..quadraticBezierTo(
        -headRadius * 1.38 + hairSway,
        headRadius * 0.65,
        -headRadius * 1.10 + hairSway,
        headRadius * 1.32,
      )
      ..lineTo(headRadius * 1.10 + hairSway, headRadius * 1.32)
      ..quadraticBezierTo(
        headRadius * 1.38 + hairSway,
        headRadius * 0.65,
        headRadius * 1.18,
        -headRadius * 0.15,
      )
      ..quadraticBezierTo(
        0,
        -headRadius * 1.48,
        -headRadius * 1.18,
        -headRadius * 0.15,
      )
      ..close();

    final hairPaint = Paint()
      ..shader =
          const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color(0xFF936455),
              Color(0xFFB5806E),
              Color(0xFF815346),
            ],
          ).createShader(
            Rect.fromCenter(
              center: Offset(0, headRadius * 0.15),
              width: headRadius * 2.6,
              height: headRadius * 2.6,
            ),
          );
    canvas.drawPath(backHairPath, hairPaint);

    // パステルピンクの襟元＆首
    final neckRect = Rect.fromCenter(
      center: Offset(0, headRadius * 0.94),
      width: headRadius * 0.36,
      height: headRadius * 0.42,
    );
    canvas.drawRect(neckRect, Paint()..color = const Color(0xFFFFDFC8));

    final dressPath = Path()
      ..moveTo(-headRadius * 0.68, headRadius * 1.34)
      ..quadraticBezierTo(
        -headRadius * 0.40,
        headRadius * 0.96,
        0,
        headRadius * 1.02,
      )
      ..quadraticBezierTo(
        headRadius * 0.40,
        headRadius * 0.96,
        headRadius * 0.68,
        headRadius * 1.34,
      )
      ..close();
    canvas.drawPath(dressPath, Paint()..color = const Color(0xFFFFAED2));

    final collarPath = Path()
      ..moveTo(-headRadius * 0.34, headRadius * 1.02)
      ..quadraticBezierTo(
        -headRadius * 0.18,
        headRadius * 1.24,
        0,
        headRadius * 1.10,
      )
      ..quadraticBezierTo(
        headRadius * 0.18,
        headRadius * 1.24,
        headRadius * 0.34,
        headRadius * 1.02,
      )
      ..close();
    canvas.drawPath(collarPath, Paint()..color = Colors.white);
  }

  void _drawFaceBase(Canvas canvas, double headRadius) {
    final shadowPaint = Paint()
      ..color = const Color(0xFFE7B69B).withValues(alpha: 0.28)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12);

    final facePath = Path()
      ..moveTo(0, -headRadius * 0.88)
      ..cubicTo(
        headRadius * 0.92,
        -headRadius * 0.88,
        headRadius * 0.98,
        headRadius * 0.08,
        headRadius * 0.72,
        headRadius * 0.56,
      )
      ..quadraticBezierTo(
        0,
        headRadius * 1.04,
        -headRadius * 0.72,
        headRadius * 0.56,
      )
      ..cubicTo(
        -headRadius * 0.98,
        headRadius * 0.08,
        -headRadius * 0.92,
        -headRadius * 0.88,
        0,
        -headRadius * 0.88,
      )
      ..close();

    final facePaint = Paint()
      ..shader =
          const RadialGradient(
            center: Alignment(0, -0.15),
            radius: 0.95,
            colors: [
              Color(0xFFFFF3E8),
              Color(0xFFFFE5D4),
            ],
          ).createShader(
            Rect.fromCircle(center: Offset.zero, radius: headRadius),
          );

    canvas
      ..drawPath(facePath.shift(Offset(0, headRadius * 0.05)), shadowPaint)
      ..drawPath(facePath, facePaint);
  }

  void _drawEyebrows(
    Canvas canvas,
    double headRadius, {
    required bool isHappy,
    required bool isSleepy,
  }) {
    final browPaint = Paint()
      ..color = const Color(0xFF835547)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(2.5, headRadius * 0.025)
      ..strokeCap = StrokeCap.round;

    final lift = isHappy
        ? -headRadius * 0.05
        : (isSleepy ? headRadius * 0.03 : 0.0);
    for (final sx in const [-1.0, 1.0]) {
      final path = Path()
        ..moveTo(sx * headRadius * 0.22, -headRadius * 0.34 + lift)
        ..quadraticBezierTo(
          sx * headRadius * 0.40,
          -headRadius * 0.42 + lift,
          sx * headRadius * 0.56,
          -headRadius * 0.32 + lift,
        );
      canvas.drawPath(path, browPaint);
    }
  }

  void _drawBlush(
    Canvas canvas, {
    required double headRadius,
    required bool isBeingPetted,
    required bool isHappy,
    required bool isSpeaking,
  }) {
    final alpha = isBeingPetted ? 0.72 : (isHappy || isSpeaking ? 0.58 : 0.40);
    final blushPaint = Paint()
      ..color = const Color(0xFFFF88A8).withValues(alpha: alpha)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7);
    final linePaint = Paint()
      ..color = const Color(0xFFFF6D95).withValues(alpha: alpha * 0.75)
      ..strokeWidth = math.max(1.8, headRadius * 0.015)
      ..strokeCap = StrokeCap.round;

    for (final sx in const [-1.0, 1.0]) {
      final cx = sx * headRadius * 0.54;
      final cy = headRadius * 0.25;
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(cx, cy),
          width: headRadius * 0.32,
          height: headRadius * 0.17,
        ),
        blushPaint,
      );
      for (var k = -1; k <= 1; k++) {
        final x = cx + k * headRadius * 0.065;
        canvas.drawLine(
          Offset(x - headRadius * 0.02, cy + headRadius * 0.035),
          Offset(x + headRadius * 0.02, cy - headRadius * 0.035),
          linePaint,
        );
      }
    }
  }

  void _drawAnimeEye(
    Canvas canvas, {
    required Offset center,
    required double r,
    required double side,
    required double blinkOpen,
    required double gx,
    required double gy,
    required bool isHappy,
    required bool isSleepy,
    required double phase,
  }) {
    if (isHappy && blinkOpen > 0.4) {
      final archPaint = Paint()
        ..color = const Color(0xFF5D3530)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(4, r * 0.22)
        ..strokeCap = StrokeCap.round;
      final path = Path()
        ..moveTo(center.dx - r * 0.76, center.dy + r * 0.14)
        ..quadraticBezierTo(
          center.dx,
          center.dy - r * 0.68,
          center.dx + r * 0.76,
          center.dy + r * 0.14,
        );
      canvas
        ..drawPath(path, archPaint)
        ..drawLine(
          Offset(center.dx + side * r * 0.72, center.dy + r * 0.04),
          Offset(center.dx + side * r * 0.96, center.dy - r * 0.16),
          archPaint..strokeWidth = math.max(2.5, r * 0.13),
        );
      return;
    }

    if (blinkOpen < 0.25) {
      final sleepPaint = Paint()
        ..color = const Color(0xFF6B403A)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(3.5, r * 0.18)
        ..strokeCap = StrokeCap.round;
      final sweep = isSleepy ? r * 0.26 : r * 0.12;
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

    // 白目部分
    final scleraRect = Rect.fromCenter(
      center: center,
      width: r * 1.92,
      height: r * 2.05,
    );
    canvas.drawOval(scleraRect, Paint()..color = Colors.white);

    // 虹彩（ウォーム・ベリーアンバーグラデーション）
    final pupilShift = Offset(gx * r * 0.18, gy * r * 0.13);
    final irisCenter = center + pupilShift;
    final irisRect = Rect.fromCenter(
      center: irisCenter,
      width: r * 1.50,
      height: r * 1.72,
    );
    final irisPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color(0xFF53283C),
          Color(0xFF9C4E78),
          Color(0xFFF3A7C4),
        ],
      ).createShader(irisRect);
    final whitePaint = Paint()..color = Colors.white;
    canvas
      ..drawOval(irisRect, irisPaint)
      ..drawCircle(
        irisCenter,
        r * 0.34,
        Paint()..color = const Color(0xFF3E192B),
      )
      ..drawCircle(
        irisCenter + Offset(-r * 0.30, -r * 0.34),
        r * 0.29,
        whitePaint,
      )
      ..drawCircle(
        irisCenter + Offset(r * 0.26, r * 0.32),
        r * 0.13,
        whitePaint,
      );

    final twinkle = 0.8 + 0.2 * math.sin(phase * 2.5);
    drawKawaiiStar(
      canvas,
      center: irisCenter + Offset(r * 0.30, -r * 0.24),
      radius: r * 0.18 * twinkle,
      color: const Color(0xFFFFF5B8),
    );

    // 上まつげアーチ
    final lashPaint = Paint()
      ..color = const Color(0xFF4D2824)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(3.5, r * 0.22)
      ..strokeCap = StrokeCap.round;
    final topArc = Path()
      ..moveTo(center.dx - r * 0.94, center.dy - r * 0.22)
      ..quadraticBezierTo(
        center.dx,
        center.dy - r * 1.06,
        center.dx + r * 0.94,
        center.dy - r * 0.22,
      );
    canvas
      ..drawPath(topArc, lashPaint)
      ..drawLine(
        Offset(center.dx + side * r * 0.86, center.dy - r * 0.30),
        Offset(center.dx + side * r * 1.12, center.dy - r * 0.56),
        lashPaint..strokeWidth = math.max(2.5, r * 0.14),
      );
  }

  void _drawNoseAndSmile(
    Canvas canvas, {
    required double headRadius,
    required bool isHappy,
    required bool isSpeaking,
    required bool isSleepy,
    required double phase,
  }) {
    // ちょこんと可愛い小鼻ハイライト
    canvas.drawCircle(
      Offset(0, headRadius * 0.22),
      headRadius * 0.025,
      Paint()..color = const Color(0xFFD69A86),
    );

    final stroke = Paint()
      ..color = const Color(0xFF9C4D58)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(2.8, headRadius * 0.028)
      ..strokeCap = StrokeCap.round;

    final mouthY = headRadius * 0.42;
    if (isSpeaking) {
      final openH =
          headRadius * (0.12 + 0.07 * (0.5 + 0.5 * math.sin(phase * 6.0)));
      final mouthRect = Rect.fromCenter(
        center: Offset(0, mouthY),
        width: headRadius * 0.22,
        height: openH,
      );
      canvas
        ..drawOval(mouthRect, Paint()..color = const Color(0xFFFF7D9D))
        ..drawOval(mouthRect, stroke);
      return;
    }

    if (isSleepy) {
      canvas.drawCircle(Offset(0, mouthY), headRadius * 0.045, stroke);
      return;
    }

    if (isHappy) {
      final smilePath = Path()
        ..moveTo(-headRadius * 0.18, mouthY - headRadius * 0.02)
        ..quadraticBezierTo(
          0,
          mouthY + headRadius * 0.20,
          headRadius * 0.18,
          mouthY - headRadius * 0.02,
        )
        ..close();
      canvas
        ..drawPath(smilePath, Paint()..color = const Color(0xFFFF83A4))
        ..drawPath(smilePath, stroke);
      return;
    }

    final smile = Path()
      ..moveTo(-headRadius * 0.15, mouthY - headRadius * 0.02)
      ..quadraticBezierTo(
        0,
        mouthY + headRadius * 0.10,
        headRadius * 0.15,
        mouthY - headRadius * 0.02,
      );
    canvas.drawPath(smile, stroke);
  }

  void _drawFrontHairAndRibbon(
    Canvas canvas,
    double headRadius,
    double phase,
    bool isHappy,
  ) {
    final bangsPath = Path()
      ..moveTo(-headRadius * 1.05, -headRadius * 0.22)
      ..quadraticBezierTo(
        -headRadius * 0.92,
        -headRadius * 1.08,
        0,
        -headRadius * 1.08,
      )
      ..quadraticBezierTo(
        headRadius * 0.92,
        -headRadius * 1.08,
        headRadius * 1.05,
        -headRadius * 0.22,
      )
      // サイドおくれ毛（右）
      ..quadraticBezierTo(
        headRadius * 0.88,
        headRadius * 0.34,
        headRadius * 0.80,
        headRadius * 0.02,
      )
      ..quadraticBezierTo(
        headRadius * 0.62,
        -headRadius * 0.56,
        headRadius * 0.34,
        -headRadius * 0.30,
      )
      // 中央の透け前髪
      ..quadraticBezierTo(
        headRadius * 0.18,
        -headRadius * 0.62,
        0,
        -headRadius * 0.30,
      )
      ..quadraticBezierTo(
        -headRadius * 0.18,
        -headRadius * 0.62,
        -headRadius * 0.34,
        -headRadius * 0.30,
      )
      // サイドおくれ毛（左）
      ..quadraticBezierTo(
        -headRadius * 0.62,
        -headRadius * 0.56,
        -headRadius * 0.80,
        headRadius * 0.02,
      )
      ..quadraticBezierTo(
        -headRadius * 0.88,
        headRadius * 0.34,
        -headRadius * 1.05,
        -headRadius * 0.22,
      )
      ..close();

    final hairPaint = Paint()
      ..shader =
          const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color(0xFF9F6D5C),
              Color(0xFFC28E7B),
            ],
          ).createShader(
            Rect.fromCircle(
              center: Offset(0, -headRadius * 0.45),
              radius: headRadius * 1.1,
            ),
          );
    canvas.drawPath(bangsPath, hairPaint);

    // 右側のパステルピンクおリボンヘアピン＋お星さま
    final tilt = isHappy ? math.sin(phase * 3.0) * 0.06 : 0.0;
    canvas
      ..save()
      ..translate(headRadius * 0.62, -headRadius * 0.56)
      ..rotate(0.45 + tilt);

    final wingW = headRadius * 0.23;
    final wingH = headRadius * 0.17;
    final bowPaint = Paint()..color = const Color(0xFFFF74AD);
    final borderPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.5, headRadius * 0.016);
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

    canvas
      ..drawPath(leftWing, bowPaint)
      ..drawPath(rightWing, bowPaint)
      ..drawPath(leftWing, borderPaint)
      ..drawPath(rightWing, borderPaint)
      ..drawCircle(
        Offset.zero,
        headRadius * 0.06,
        Paint()..color = const Color(0xFFFFE57F),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_KawaiiOneesanFacePainter oldDelegate) {
    return t != oldDelegate.t ||
        mood != oldDelegate.mood ||
        gazeX != oldDelegate.gazeX ||
        gazeY != oldDelegate.gazeY ||
        isBeingPetted != oldDelegate.isBeingPetted ||
        petFocalPoint != oldDelegate.petFocalPoint;
  }
}
