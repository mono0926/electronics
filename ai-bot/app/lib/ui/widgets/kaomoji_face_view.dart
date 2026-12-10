import 'dart:math' as math;

import 'package:ai_bot_app/domain/robot_state.dart';
import 'package:material_ui/material_ui.dart';

/// ダークネイビー背景にやわらかく発光する `(　´･‿･｀)` フェイスアニメーション。
class const KaomojiFaceView({
  required final RobotMood mood,
  required final double gazeX,
  required final double gazeY,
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
        final isBlinking = t > 0.90 && t < 0.96;
        final talkToggle =
            widget.mood == RobotMood.speaking && ((t * 14).floor().isEven);
        final floatY = math.sin(t * math.pi * 2) * 5.0;
        final offsetX = (widget.gazeX - 0.5).clamp(-0.5, 0.5) * 32.0;
        final offsetY = (widget.gazeY - 0.5).clamp(-0.5, 0.5) * 20.0;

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
          child: Center(
            child: Transform.translate(
              offset: Offset(offsetX, offsetY + floatY),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Text(
                    kaomoji,
                    style: const TextStyle(
                      fontSize: 92,
                      fontWeight: FontWeight.w500,
                      color: Color(0xFFFFF8E8),
                      letterSpacing: 2,
                      shadows: [
                        Shadow(
                          color: Color(0x99FFE0B2),
                          blurRadius: 22,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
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
