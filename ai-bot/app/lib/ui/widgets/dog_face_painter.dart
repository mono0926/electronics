import 'dart:math' as math;

import 'package:ai_bot_app/domain/robot_state.dart';
import 'package:material_ui/material_ui.dart';

/// 添付犬イラストの世界観を 60fps アニメーションで描画する犬フェイスウィジェット。
class const DogFaceView({
  required final RobotMood mood,
  required final double gazeX,
  required final double gazeY,
  super.key,
}) extends StatefulWidget {
  @override
  State<DogFaceView> createState() => _DogFaceViewState();
}

class _DogFaceViewState()
    extends State<DogFaceView>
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
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = _controller.value;
        // 3.6秒周期の自然な瞬き (0.88..0.95 で閉じる)
        var blink = 0.0;
        if (widget.mood == RobotMood.sleepy) {
          blink = 0.85;
        } else if (t > 0.88 && t < 0.96) {
          final p = (t - 0.88) / 0.08;
          blink = math.sin(p * math.pi);
        }

        final talkWave = widget.mood == RobotMood.speaking
            ? (math.sin(t * math.pi * 16) + 1) * 0.5
            : 0.0;

        final headBob =
            math.sin(t * math.pi * 2) *
            (widget.mood == RobotMood.happy ? 8.0 : 3.0);

        return CustomPaint(
          painter: _DogFacePainter(
            mood: widget.mood,
            gazeX: widget.gazeX,
            gazeY: widget.gazeY,
            blink: blink,
            talkWave: talkWave,
            headBob: headBob,
          ),
          child: const SizedBox.expand(),
        );
      },
    );
  }
}

class _DogFacePainter({
  required final RobotMood mood,
  required final double gazeX,
  required final double gazeY,
  required final double blink,
  required final double talkWave,
  required final double headBob,
}) extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    // 水彩風の柔らかなターコイズ〜ミント背景
    final bgPaint = Paint()
      ..shader = const RadialGradient(
        center: Alignment(0.1, -0.15),
        radius: 1.1,
        colors: [
          Color(0xFFC5EFE6),
          Color(0xFF7FD5CC),
          Color(0xFF4BB6AE),
        ],
      ).createShader(rect);
    canvas
      ..drawRect(rect, bgPaint)
      // やわらかい水彩にじみ円
      ..drawCircle(
        Offset(size.width * 0.18, size.height * 0.25),
        size.height * 0.35,
        Paint()..color = const Color(0x28FFFDF0),
      )
      ..drawCircle(
        Offset(size.width * 0.84, size.height * 0.72),
        size.height * 0.38,
        Paint()..color = const Color(0x222A8E89),
      );

    final cx = size.width * 0.5;
    final cy = size.height * 0.52 + headBob;
    final unit = math.min(size.width * 0.56, size.height * 0.88);

    // 赤い首輪チラ見せ (LOVE 風アクセント)
    final collarRect = Rect.fromCenter(
      center: Offset(cx, cy + unit * 0.44),
      width: unit * 0.52,
      height: unit * 0.14,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(collarRect, Radius.circular(unit * 0.07)),
      Paint()..color = const Color(0xFFC62828),
    );

    // 垂れ耳 (左右)
    final earPaint = Paint()..color = const Color(0xFFEDD5AA);
    final earTilt = mood == RobotMood.curious || mood == RobotMood.listening
        ? 0.08
        : 0.0;
    _drawEar(
      canvas,
      cx - unit * 0.36,
      cy - unit * 0.08,
      unit,
      -1,
      earTilt,
      earPaint,
    );
    _drawEar(
      canvas,
      cx + unit * 0.36,
      cy - unit * 0.08,
      unit,
      1,
      -earTilt,
      earPaint,
    );

    // 顔ベース (優しいクリーム色)
    final facePath = Path()
      ..addOval(
        Rect.fromCenter(
          center: Offset(cx, cy - unit * 0.04),
          width: unit * 0.74,
          height: unit * 0.78,
        ),
      );
    canvas
      ..drawPath(facePath, Paint()..color = const Color(0xFFFFFCEB))
      ..drawPath(
        facePath,
        Paint()
          ..color = const Color(0x33BFA882)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0,
      )
      // マズル (丸みのある鼻周り)
      ..drawOval(
        Rect.fromCenter(
          center: Offset(cx, cy + unit * 0.16),
          width: unit * 0.44,
          height: unit * 0.36,
        ),
        Paint()..color = const Color(0xFFFFFCEB),
      );

    // ほっぺ
    if (mood == RobotMood.happy || mood == RobotMood.speaking) {
      final blush = Paint()..color = const Color(0x45FF8A80);
      canvas
        ..drawOval(
          Rect.fromCenter(
            center: Offset(cx - unit * 0.22, cy + unit * 0.08),
            width: unit * 0.11,
            height: unit * 0.06,
          ),
          blush,
        )
        ..drawOval(
          Rect.fromCenter(
            center: Offset(cx + unit * 0.22, cy + unit * 0.08),
            width: unit * 0.11,
            height: unit * 0.06,
          ),
          blush,
        );
    }

    // 瞳 (顔位置追従)
    final lookDx = (gazeX - 0.5).clamp(-0.5, 0.5) * unit * 0.06;
    final lookDy = (gazeY - 0.5).clamp(-0.5, 0.5) * unit * 0.04;
    _drawEye(canvas, cx - unit * 0.16, cy - unit * 0.08, unit, lookDx, lookDy);
    _drawEye(canvas, cx + unit * 0.16, cy - unit * 0.08, unit, lookDx, lookDy);

    // 鼻 (つやつや黒丸＋ハイライト)
    final noseCenter = Offset(cx, cy + unit * 0.11);
    canvas
      ..drawOval(
        Rect.fromCenter(
          center: noseCenter,
          width: unit * 0.15,
          height: unit * 0.105,
        ),
        Paint()..color = const Color(0xFF1D1A16),
      )
      ..drawOval(
        Rect.fromCenter(
          center: noseCenter + Offset(-unit * 0.03, -unit * 0.022),
          width: unit * 0.036,
          height: unit * 0.022,
        ),
        Paint()..color = Colors.white,
      );

    // 口 (ω ＋ 笑顔 / 発話アニメーション)
    _drawMouth(canvas, cx, cy + unit * 0.165, unit);
  }

  void _drawEar(
    Canvas canvas,
    double x,
    double y,
    double unit,
    int side,
    double extraRot,
    Paint paint,
  ) {
    canvas
      ..save()
      ..translate(x, y)
      ..rotate(side * -0.18 + extraRot);
    final rect = Rect.fromCenter(
      center: Offset(side * unit * 0.04, unit * 0.14),
      width: unit * 0.24,
      height: unit * 0.52,
    );
    canvas
      ..drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(unit * 0.12)),
        paint,
      )
      ..restore();
  }

  void _drawEye(
    Canvas canvas,
    double x,
    double y,
    double unit,
    double lookDx,
    double lookDy,
  ) {
    final eyeR = unit * 0.072;
    if (mood == RobotMood.happy && blink < 0.2) {
      // にっこりアーチ目
      final arcPaint = Paint()
        ..color = const Color(0xFF4E2A0E)
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = unit * 0.024;
      final path = Path()
        ..moveTo(x - eyeR, y + eyeR * 0.15)
        ..quadraticBezierTo(x, y - eyeR * 0.9, x + eyeR, y + eyeR * 0.15);
      canvas.drawPath(path, arcPaint);
      return;
    }

    if (blink > 0.65) {
      final linePaint = Paint()
        ..color = const Color(0xFF4E2A0E)
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = unit * 0.022;
      canvas.drawLine(
        Offset(x - eyeR, y),
        Offset(x + eyeR, y),
        linePaint,
      );
      return;
    }

    final scaleY = (1.0 - blink * 0.85).clamp(0.15, 1.0);
    canvas
      ..save()
      ..translate(x, y)
      ..scale(1, scaleY)
      // 細い上まぶた線
      ..drawArc(
        Rect.fromCenter(
          center: const Offset(0, -2),
          width: eyeR * 2.3,
          height: eyeR * 2.1,
        ),
        math.pi * 1.15,
        math.pi * 0.7,
        false,
        Paint()
          ..color = const Color(0xFF6B4C32)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0,
      )
      // 茶色い虹彩
      ..drawCircle(
        Offset(lookDx, lookDy),
        eyeR,
        Paint()..color = const Color(0xFF6A380E),
      )
      // 黒目
      ..drawCircle(
        Offset(lookDx, lookDy),
        eyeR * 0.56,
        Paint()..color = const Color(0xFF14110E),
      )
      // きらきらハイライト
      ..drawCircle(
        Offset(lookDx - eyeR * 0.24, lookDy - eyeR * 0.26),
        eyeR * 0.22,
        Paint()..color = Colors.white,
      )
      ..restore();
  }

  void _drawMouth(Canvas canvas, double cx, double mouthTopY, double unit) {
    final linePaint = Paint()
      ..color = const Color(0xFF4A3B2C)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = unit * 0.014;

    canvas.drawLine(
      Offset(cx, mouthTopY),
      Offset(cx, mouthTopY + unit * 0.055),
      linePaint,
    );

    final mouthPath = Path()
      ..moveTo(cx - unit * 0.13, mouthTopY + unit * 0.05)
      ..quadraticBezierTo(
        cx - unit * 0.06,
        mouthTopY + unit * 0.11,
        cx,
        mouthTopY + unit * 0.055,
      )
      ..quadraticBezierTo(
        cx + unit * 0.06,
        mouthTopY + unit * 0.11,
        cx + unit * 0.13,
        mouthTopY + unit * 0.05,
      );
    canvas.drawPath(mouthPath, linePaint);

    final openRatio = switch (mood) {
      RobotMood.speaking => 0.35 + talkWave * 0.65,
      RobotMood.happy => 0.75,
      RobotMood.surprised => 0.9,
      _ => 0.0,
    };

    if (openRatio > 0.05) {
      final mouthRect = Rect.fromCenter(
        center: Offset(cx, mouthTopY + unit * 0.115),
        width: unit * 0.14,
        height: unit * 0.10 * openRatio,
      );
      canvas.drawOval(mouthRect, Paint()..color = const Color(0xFFD85C6A));
    }
  }

  @override
  bool shouldRepaint(covariant _DogFacePainter oldDelegate) =>
      oldDelegate.mood != mood ||
      oldDelegate.gazeX != gazeX ||
      oldDelegate.gazeY != gazeY ||
      oldDelegate.blink != blink ||
      oldDelegate.talkWave != talkWave ||
      oldDelegate.headBob != headBob;
}
