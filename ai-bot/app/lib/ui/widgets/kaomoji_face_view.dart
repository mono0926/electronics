import 'dart:math' as math;

import 'package:ai_bot_app/domain/robot_state.dart';
import 'package:material_ui/material_ui.dart';

/// ダークネイビー OLED にホログラフィックオーラと音声反応 EQ で発光する
/// `(　´･‿･｀)` フェイスアニメーション。
class const KaomojiFaceView({
  required final RobotMood mood,
  required final double gazeX,
  required final double gazeY,
  final double speechLevel = 0,
  final bool isBeingPetted = false,
  super.key,
}) extends StatefulWidget {
  @override
  State<KaomojiFaceView> createState() => _KaomojiFaceViewState();
}

class _KaomojiFaceViewState()
    extends State<KaomojiFaceView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3400),
    )..repeat();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final tickerEnabled = TickerMode.valuesOf(context).enabled;
    if (!tickerEnabled && _controller.isAnimating) {
      _controller.stop();
    } else if (tickerEnabled && !_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Color _accentColor() {
    if (widget.isBeingPetted || widget.mood == RobotMood.happy) {
      return const Color(0xFFFF88B8);
    }
    return switch (widget.mood) {
      RobotMood.listening => const Color(0xFF56E6E0),
      RobotMood.speaking => const Color(0xFFFFCF7A),
      RobotMood.curious => const Color(0xFF8CD6FF),
      RobotMood.surprised => const Color(0xFFFF7A85),
      RobotMood.sleepy => const Color(0xFF9EA8E8),
      RobotMood.neutral || RobotMood.happy => const Color(0xFFFFE5B4),
    };
  }

  @override
  Widget build(BuildContext context) {
    final accent = _accentColor();
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = _controller.value;
        final isBlinking = t > 0.90 && t < 0.96;
        final talkToggle =
            widget.mood == RobotMood.speaking && ((t * 14).floor().isEven);
        final floatY = math.sin(t * math.pi * 2) * 5.0;
        final offsetX = (widget.gazeX - 0.5).clamp(-0.5, 0.5) * 32.0;
        final offsetY = (widget.gazeY - 0.5).clamp(-0.5, 0.5) * 20.0;
        final voiceEnergy = widget.speechLevel > 0.01
            ? widget.speechLevel.clamp(0.0, 1.0)
            : (widget.mood == RobotMood.speaking
                  ? 0.35 + 0.65 * (0.5 + 0.5 * math.sin(t * math.pi * 12))
                  : 0.0);

        final kaomoji = _resolveKaomoji(
          isBlinking: isBlinking,
          talkToggle: talkToggle,
        );

        return DecoratedBox(
          decoration: const BoxDecoration(
            gradient: RadialGradient(
              colors: [Color(0xFF162030), Color(0xFF000000)],
              radius: 1,
            ),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              CustomPaint(
                painter: _HolographicKaomojiPainter(
                  t: t,
                  accent: accent,
                  offset: Offset(offsetX * 0.45, offsetY * 0.45 + floatY * 0.5),
                  voiceEnergy: voiceEnergy,
                  isSleepy: widget.mood == RobotMood.sleepy,
                ),
              ),
              Center(
                child: Transform.translate(
                  offset: Offset(offsetX, offsetY + floatY),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Text(
                        kaomoji,
                        style: TextStyle(
                          fontSize: 92,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFFFFF8E8),
                          letterSpacing: 2,
                          shadows: [
                            Shadow(
                              color: accent.withValues(alpha: 0.65),
                              blurRadius: 24,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  String _resolveKaomoji({
    required bool isBlinking,
    required bool talkToggle,
  }) {
    if (isBlinking || widget.mood == RobotMood.sleepy) {
      return '(　´-‿-｀)';
    }
    return switch (widget.mood) {
      RobotMood.happy => '(　´＾‿＾｀)',
      RobotMood.curious => '(　´･ω･｀)',
      RobotMood.listening => '(　´･‿･｀)?',
      RobotMood.speaking => talkToggle ? '(　´･〇･｀)' : '(　´･‿･｀)',
      RobotMood.surprised => '(　´ﾟдﾟ｀)',
      RobotMood.neutral => '(　´･‿･｀)',
      RobotMood.sleepy => '(　´-‿-｀)',
    };
  }
}

class _HolographicKaomojiPainter({
  required final double t,
  required final Color accent,
  required final Offset offset,
  required final double voiceEnergy,
  required final bool isSleepy,
}) extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width * 0.5, size.height * 0.5) + offset;
    final rx = math.min(size.width * 0.36, size.height * 0.66);
    final ry = size.height * 0.36;
    final pulse = 0.85 + 0.15 * math.sin(t * 2 * math.pi);

    // ホログラフィックオーラリング
    final ringPaint = Paint()
      ..color = accent.withValues(alpha: (isSleepy ? 0.18 : 0.32) * pulse)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2;
    canvas.drawOval(
      Rect.fromCenter(center: center, width: rx * 2, height: ry * 2),
      ringPaint,
    );

    // 音声反応左右 EQ バー
    final eqAlpha = (0.18 + voiceEnergy * 0.72).clamp(0.0, 0.9);
    final eqPaint = Paint()
      ..color = accent.withValues(alpha: eqAlpha)
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 4;
    for (final sx in const [-1.0, 1.0]) {
      for (var i = 0; i < 2; i++) {
        final barX = center.dx + sx * (rx * 0.90 + i * 11);
        final amp = ry * (0.12 + voiceEnergy * (i == 0 ? 0.30 : 0.18)) * pulse;
        canvas.drawLine(
          Offset(barX, center.dy - amp),
          Offset(barX, center.dy + amp),
          eqPaint,
        );
      }
    }

    // HUD コーナーリチクル
    const margin = 20.0;
    const arm = 18.0;
    final hudPaint = Paint()
      ..color = accent.withValues(alpha: 0.38)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    for (final sx in const [-1.0, 1.0]) {
      for (final sy in const [-1.0, 1.0]) {
        final corner = Offset(
          sx < 0 ? margin : size.width - margin,
          sy < 0 ? margin : size.height - margin,
        );
        canvas
          ..drawLine(corner, corner + Offset(-sx * arm, 0), hudPaint)
          ..drawLine(corner, corner + Offset(0, -sy * arm), hudPaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _HolographicKaomojiPainter oldDelegate) =>
      oldDelegate.t != t ||
      oldDelegate.accent != accent ||
      oldDelegate.offset != offset ||
      oldDelegate.voiceEnergy != voiceEnergy ||
      oldDelegate.isSleepy != isSleepy;
}
