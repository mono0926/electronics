import 'dart:async';
import 'dart:math' as math;

import 'package:ai_bot_app/domain/robot_state.dart';
import 'package:ai_bot_app/ui/widgets/kawaii_face_common.dart';
import 'package:material_ui/material_ui.dart';

/// 表情差分 PNG（neutral / blink / speaking / sleepy）を保持するキャラクター定義。
class const IllustratedCharacterAssets({
  required final String neutralPath,
  required final String blinkPath,
  required final String speakingPath,
  required final String sleepyPath,
  required final Color backdropColor,
}) {
  static const cat = IllustratedCharacterAssets(
    neutralPath: 'assets/characters/cat/neutral.png',
    blinkPath: 'assets/characters/cat/blink.png',
    speakingPath: 'assets/characters/cat/speaking.png',
    sleepyPath: 'assets/characters/cat/sleepy.png',
    backdropColor: Color(0xFFFFEFF7),
  );

  static const oneesan = IllustratedCharacterAssets(
    neutralPath: 'assets/characters/oneesan/neutral.png',
    blinkPath: 'assets/characters/oneesan/blink.png',
    speakingPath: 'assets/characters/oneesan/speaking.png',
    sleepyPath: 'assets/characters/oneesan/sleepy.png',
    backdropColor: Color(0xFFFFF4EA),
  );

  static const dog = IllustratedCharacterAssets(
    neutralPath: 'assets/characters/dog/neutral.png',
    blinkPath: 'assets/characters/dog/blink.png',
    speakingPath: 'assets/characters/dog/speaking.png',
    sleepyPath: 'assets/characters/dog/sleepy.png',
    backdropColor: Color(0xFFEAF7EF),
  );
}

/// 4枚の表情差分イラストを 60fps 呼吸・視線パララックス・音声連動リップシンクで動かすビュー。
class const IllustratedFaceView({
  super.key,
  required final IllustratedCharacterAssets assets,
  required final RobotMood mood,
  required final Offset gazeOffset,
  required final double speechLevel,
  required final bool isBeingPetted,
  final Offset? petFocalPoint,
}) extends StatefulWidget {
  @override
  State<IllustratedFaceView> createState() => _IllustratedFaceViewState();
}

class _IllustratedFaceViewState()
    extends State<IllustratedFaceView>
    with SingleTickerProviderStateMixin {
  final _rng = math.Random();
  late final AnimationController _animController;
  IllustratedCharacterAssets? _precachedAssets;
  double _lastAnimValue = 0;
  double _elapsedSec = 0;
  double _nextSaccadeSec = 2.2;
  double _saccadeX = 0;
  double _saccadeY = 0;
  double _smoothGazeX = 0;
  double _smoothGazeY = 0;

  @override
  void initState() {
    super.initState();
    _smoothGazeX = widget.gazeOffset.dx.clamp(-1.0, 1.0);
    _smoothGazeY = widget.gazeOffset.dy.clamp(-1.0, 1.0);
    _animController =
        AnimationController(
            vsync: this,
            duration: const Duration(milliseconds: 10800),
          )
          ..addListener(_onTick)
          ..repeat();
  }

  void _onTick() {
    final current = _animController.value;
    final deltaVal = current >= _lastAnimValue
        ? current - _lastAnimValue
        : (1 - _lastAnimValue) + current;
    _lastAnimValue = current;
    final dt = (deltaVal * 10.8).clamp(0, 0.05);
    _elapsedSec += dt;

    if (widget.gazeOffset.distance <= 0.01 &&
        widget.mood != RobotMood.sleepy &&
        _elapsedSec >= _nextSaccadeSec) {
      _nextSaccadeSec = _elapsedSec + 2 + _rng.nextDouble() * 1.8;
      _saccadeX = (_rng.nextDouble() * 2 - 1) * 0.14;
      _saccadeY = (_rng.nextDouble() * 2 - 1) * 0.08;
    }

    final (targetX, targetY) = switch (widget) {
      _ when widget.gazeOffset.distance > 0.01 => (
        widget.gazeOffset.dx.clamp(-1.0, 1.0),
        widget.gazeOffset.dy.clamp(-1.0, 1.0),
      ),
      _ when widget.mood == RobotMood.sleepy => (0.0, 0.18),
      _ => (_saccadeX, _saccadeY),
    };

    final alpha = 1 - math.exp(-dt * 10);
    _smoothGazeX += (targetX - _smoothGazeX) * alpha;
    _smoothGazeY += (targetY - _smoothGazeY) * alpha;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final tickerEnabled = TickerMode.valuesOf(context).enabled;
    if (!tickerEnabled && _animController.isAnimating) {
      _animController.stop();
    } else if (tickerEnabled && !_animController.isAnimating) {
      _animController.repeat();
    }
    _precacheCharacterAssetsIfNeeded();
  }

  @override
  void didUpdateWidget(IllustratedFaceView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.assets != oldWidget.assets) {
      _precacheCharacterAssetsIfNeeded();
    }
  }

  void _precacheCharacterAssetsIfNeeded() {
    if (_precachedAssets == widget.assets) {
      return;
    }
    _precachedAssets = widget.assets;
    final paths = [
      widget.assets.neutralPath,
      widget.assets.blinkPath,
      widget.assets.speakingPath,
      widget.assets.sleepyPath,
    ];
    for (final path in paths) {
      unawaited(
        precacheImage(AssetImage(path), context).catchError((Object _) {}),
      );
    }
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  double _computeBlinkOpacity(double elapsedSec) {
    if (widget.mood == RobotMood.sleepy) {
      return 0;
    }
    if (widget.isBeingPetted || widget.mood == RobotMood.happy) {
      return 1;
    }
    final blinkT = (elapsedSec % 3.6) / 3.6;
    final openness = kawaiiBlinkOpenness(blinkT, isSleepy: false);
    return (1.0 - openness).clamp(0.0, 1.0);
  }

  double _computeSpeakOpacity(double phase) {
    if (widget.mood == RobotMood.sleepy ||
        widget.isBeingPetted ||
        widget.mood == RobotMood.happy) {
      return 0;
    }
    if (widget.speechLevel > 0.01) {
      return widget.speechLevel.clamp(0.0, 1.0);
    }
    if (widget.mood == RobotMood.speaking) {
      return 0.3 + 0.7 * (0.5 + 0.5 * math.sin(phase * 10.0));
    }
    return 0;
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: widget.assets.backdropColor,
      child: ClipRect(
        child: AnimatedBuilder(
          animation: _animController,
          builder: (context, _) {
            final t = _animController.value;
            final phase = t * 2 * math.pi;
            final elapsedSec = t * 10.8;

            final breathWave = math.sin(phase * 2);
            final moodBounceY = switch (widget.mood) {
              RobotMood.happy => -math.sin(phase * 4).abs() * 4,
              RobotMood.listening => 2,
              _ => 0,
            };
            final breathY = breathWave * 4 + moodBounceY;
            final squashX = 1 + breathWave * 0.006;
            final squashY = 1 - breathWave * 0.008;
            final oledDriftX = math.sin(phase) * 3;
            final oledDriftY = math.cos(phase) * 2;
            final gazeDx = _smoothGazeX * 14;
            final gazeDy = _smoothGazeY * 9;

            final speakOpacity = _computeSpeakOpacity(phase);
            final blinkOpacity = _computeBlinkOpacity(elapsedSec);
            final sleepyOpacity = widget.mood == RobotMood.sleepy ? 1.0 : 0.0;

            final moodScale = switch (widget.mood) {
              RobotMood.surprised => 1.12,
              RobotMood.listening => 1.1,
              _ => 1.08 + speakOpacity * 0.012,
            };
            final petScale = widget.isBeingPetted
                ? 1.09 + 0.015 * math.sin(phase * 8)
                : moodScale;
            final tiltAngle = switch (widget.mood) {
              RobotMood.curious => 0.055 + math.sin(phase * 1.5) * 0.015,
              RobotMood.listening => -0.025 + math.sin(phase) * 0.01,
              RobotMood.sleepy => -0.04 + math.sin(phase) * 0.015,
              _ => widget.isBeingPetted ? math.sin(phase * 6) * 0.03 : 0.0,
            };
            final perspective = Matrix4.identity()
              ..setEntry(3, 2, 0.0011)
              ..rotateY(_smoothGazeX * 0.09)
              ..rotateX(-_smoothGazeY * 0.07)
              ..rotateZ(tiltAngle);

            return Stack(
              fit: StackFit.expand,
              children: [
                Transform(
                  alignment: Alignment.center,
                  transform: perspective,
                  child: Transform.translate(
                    offset: Offset(
                      gazeDx + oledDriftX,
                      gazeDy + breathY + oledDriftY,
                    ),
                    child: Transform.scale(
                      scaleX: petScale * squashX,
                      scaleY: petScale * squashY,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          _LayerImage(path: widget.assets.neutralPath),
                          _LayerImage(
                            path: widget.assets.speakingPath,
                            opacity: speakOpacity,
                          ),
                          _LayerImage(
                            path: widget.assets.blinkPath,
                            opacity: blinkOpacity,
                          ),
                          _LayerImage(
                            path: widget.assets.sleepyPath,
                            opacity: sleepyOpacity,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Positioned.fill(
                  child: IgnorePointer(
                    child: CustomPaint(
                      painter: _IllustratedEffectsPainter(
                        t: t,
                        phase: phase,
                        gazeX: _smoothGazeX,
                        gazeY: _smoothGazeY,
                        bokehTint: widget.assets.backdropColor,
                        mood: widget.mood,
                        isBeingPetted: widget.isBeingPetted,
                        petFocalPoint: widget.petFocalPoint,
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class const _LayerImage({
  required final String path,
  final double opacity = 1.0,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Image.asset(
      path,
      fit: BoxFit.cover,
      gaplessPlayback: true,
      opacity: opacity >= 0.999
          ? null
          : AlwaysStoppedAnimation<double>(opacity),
      errorBuilder: (context, _, _) => const SizedBox.shrink(),
    );
  }
}

class const _IllustratedEffectsPainter({
  required final double t,
  required final double phase,
  required final double gazeX,
  required final double gazeY,
  required final Color bokehTint,
  required final RobotMood mood,
  required final bool isBeingPetted,
  final Offset? petFocalPoint,
}) extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    drawKawaiiForegroundBokeh(
      canvas,
      size,
      phase: phase,
      gazeX: gazeX,
      gazeY: gazeY,
      tint: bokehTint,
    );
    final headCenter = Offset(size.width * 0.5, size.height * 0.5);
    final headRadius = size.shortestSide * 0.34;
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

  @override
  bool shouldRepaint(covariant _IllustratedEffectsPainter oldDelegate) =>
      oldDelegate.t != t ||
      oldDelegate.gazeX != gazeX ||
      oldDelegate.gazeY != gazeY ||
      oldDelegate.mood != mood ||
      oldDelegate.isBeingPetted != isBeingPetted ||
      oldDelegate.petFocalPoint != petFocalPoint;
}
