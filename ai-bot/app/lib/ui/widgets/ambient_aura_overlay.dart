import 'dart:math' as math;

import 'package:ai_bot_app/domain/companion_life.dart';
import 'package:ai_bot_app/domain/robot_state.dart';
import 'package:ai_bot_app/domain/thermal_policy.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

/// タッチ座標パーティクルの発火通知ペイロード。
class const TouchPulseEvent({
  required final Offset position,
  required final int sequence,
  final bool isHeart = true,
});

class _TouchParticle({
  required var double x,
  required var double y,
  required var double vx,
  required var double vy,
  required final double maxLife,
  required final double size,
  required final bool isHeart,
  required final Color color,
}) {
  double life = 0;
}

/// 感情・夜モード・充電状態に応じたオーラカラーを算出する共通ヘルパー。
Color computeAmbientAuraColor({
  required RobotMood mood,
  required bool isBeingPetted,
  required bool isPickedUp,
  bool isNightMode = false,
  bool isCharging = false,
}) {
  Color base;
  if (isPickedUp) {
    base = const Color(0xFFFFB703);
  } else if (isBeingPetted || mood == RobotMood.happy) {
    base = const Color(0xFFFF6BA8);
  } else {
    base = switch (mood) {
      RobotMood.speaking => const Color(0xFF4CC9F0),
      RobotMood.listening => const Color(0xFF2EC4B6),
      RobotMood.curious => const Color(0xFFA78BFA),
      RobotMood.surprised => const Color(0xFFFF9F1C),
      RobotMood.sleepy => const Color(0xFF64748B),
      RobotMood.neutral => const Color(0xFF93C5FD),
      RobotMood.happy => const Color(0xFFFF6BA8),
    };
  }
  if (isNightMode) {
    base = Color.lerp(base, const Color(0xFFF59E0B), 0.62) ?? base;
  }
  if (isCharging) {
    base = Color.lerp(base, const Color(0xFFA3E635), 0.38) ?? base;
  }
  return base;
}

/// 画面上部に表示する思考ふきだしオーバーレイ。
class const CompanionThoughtBubble({
  required final CompanionThought? activeThought,
  required final Color accentColor,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final thought = activeThought;
    return Positioned(
      top: 48,
      left: 0,
      right: 0,
      child: IgnorePointer(
        child: SafeArea(
          bottom: false,
          child: Align(
            alignment: Alignment.topCenter,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 240),
              child: thought == null
                  ? const SizedBox.shrink()
                  : Container(
                      key: const Key('companion_thought_bubble'),
                      constraints: const BoxConstraints(maxWidth: 270),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.68),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: accentColor.withValues(alpha: 0.72),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            thought.emoji,
                            style: const TextStyle(fontSize: 14),
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              thought.text,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 画面全体の感情オーラ・タッチ追従パーティクル・思考ふきだしを重ねる演出レイヤー。
class const AmbientAuraOverlay({
  required final RobotMood mood,
  required final double speechLevel,
  required final bool isBeingPetted,
  required final bool isPickedUp,
  required final CompanionThought? activeThought,
  required final ValueListenable<TouchPulseEvent?> touchPulse,
  final bool isNightMode = false,
  final bool isCharging = false,
  final bool showThoughtBubble = true,
  final DeviceThermalLevel thermalLevel = DeviceThermalLevel.nominal,
  super.key,
}) extends StatefulWidget {
  @override
  State<AmbientAuraOverlay> createState() => _AmbientAuraOverlayState();
}

class _AmbientAuraOverlayState()
    extends State<AmbientAuraOverlay>
    with SingleTickerProviderStateMixin {
  final math.Random _rng = math.Random(17);
  final List<_TouchParticle> _particles = [];
  final ValueNotifier<double> _phaseNotifier = ValueNotifier<double>(0);
  late final Ticker _ticker;
  Duration _lastElapsed = Duration.zero;
  Duration _lastNotifyElapsed = Duration.zero;
  double _phaseSec = 0;
  int _lastPulseSeq = -1;
  bool _tickerModeEnabled = true;

  bool get _hasActiveSoundPulse => widget.speechLevel > 0.01;

  bool get _isHot =>
      widget.thermalLevel == DeviceThermalLevel.serious ||
      widget.thermalLevel == DeviceThermalLevel.critical;

  bool get _shouldAnimate {
    if (!_tickerModeEnabled) {
      return false;
    }
    if (_isHot && _particles.isEmpty) {
      return false;
    }
    if (_particles.isNotEmpty ||
        _hasActiveSoundPulse ||
        widget.isBeingPetted ||
        widget.isPickedUp) {
      return true;
    }
    return widget.mood != RobotMood.sleepy && !widget.isNightMode;
  }

  void _syncTicker() {
    if (_shouldAnimate) {
      if (!_ticker.isActive) {
        _lastElapsed = Duration.zero;
        _lastNotifyElapsed = Duration.zero;
        _ticker.start();
      }
    } else if (_ticker.isActive) {
      _ticker.stop();
      _lastElapsed = Duration.zero;
      _lastNotifyElapsed = Duration.zero;
    }
  }

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    widget.touchPulse.addListener(_onTouchPulse);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tickerModeEnabled = TickerMode.valuesOf(context).enabled;
    _syncTicker();
  }

  @override
  void didUpdateWidget(AmbientAuraOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.touchPulse != widget.touchPulse) {
      oldWidget.touchPulse.removeListener(_onTouchPulse);
      widget.touchPulse.addListener(_onTouchPulse);
    }
    _syncTicker();
  }

  @override
  void dispose() {
    widget.touchPulse.removeListener(_onTouchPulse);
    _ticker.dispose();
    _phaseNotifier.dispose();
    super.dispose();
  }

  void _onTouchPulse() {
    final ev = widget.touchPulse.value;
    if (ev == null || ev.sequence == _lastPulseSeq) {
      return;
    }
    _lastPulseSeq = ev.sequence;
    final palette = ev.isHeart
        ? const [
            Color(0xFFFF6BA8),
            Color(0xFFFF9EC7),
            Color(0xFFFFD166),
          ]
        : const [
            Color(0xFF6EC6FF),
            Color(0xFFFFD166),
            Color(0xFFA78BFA),
          ];
    for (var i = 0; i < 4; i++) {
      if (_particles.length >= 28) {
        _particles.removeAt(0);
      }
      _particles.add(
        _TouchParticle(
          x: ev.position.dx + (_rng.nextDouble() - 0.5) * 26,
          y: ev.position.dy + (_rng.nextDouble() - 0.5) * 18,
          vx: (_rng.nextDouble() - 0.5) * 44,
          vy: -42 - _rng.nextDouble() * 48,
          maxLife: 0.75 + _rng.nextDouble() * 0.4,
          size: 7 + _rng.nextDouble() * 5,
          isHeart: ev.isHeart || i.isEven,
          color: palette[i % palette.length],
        ),
      );
    }
    _syncTicker();
  }

  void _onTick(Duration elapsed) {
    final rawDt = _lastElapsed == Duration.zero
        ? 1 / 60
        : (elapsed - _lastElapsed).inMicroseconds / 1000000.0;
    _lastElapsed = elapsed;
    final dt = rawDt.clamp(0.0, 0.05);
    _phaseSec += dt;

    final hadParticles = _particles.isNotEmpty;
    if (hadParticles) {
      for (var i = _particles.length - 1; i >= 0; i--) {
        final p = _particles[i];
        if (p.life + dt >= p.maxLife) {
          _particles.removeAt(i);
          continue;
        }
        p
          ..life += dt
          ..x += p.vx * dt
          ..y += p.vy * dt
          ..vy *= 0.985;
      }
    }
    final isQuiet =
        !hadParticles &&
        !_hasActiveSoundPulse &&
        !widget.isBeingPetted &&
        !widget.isPickedUp;
    if (!isQuiet ||
        _lastNotifyElapsed == Duration.zero ||
        elapsed - _lastNotifyElapsed >= const Duration(milliseconds: 66)) {
      _lastNotifyElapsed = elapsed;
      _phaseNotifier.value = _phaseSec;
    }
    if (!_shouldAnimate) {
      _ticker.stop();
      _lastElapsed = Duration.zero;
      _lastNotifyElapsed = Duration.zero;
    }
  }

  Color _auraColor() => computeAmbientAuraColor(
    mood: widget.mood,
    isBeingPetted: widget.isBeingPetted,
    isPickedUp: widget.isPickedUp,
    isNightMode: widget.isNightMode,
    isCharging: widget.isCharging,
  );

  @override
  Widget build(BuildContext context) {
    final energy = math.max(
      widget.isBeingPetted ? 0.85 : 0.20,
      widget.speechLevel.clamp(0.0, 1.0),
    );
    final nightBonus = widget.isNightMode ? 0.05 : 0.0;
    final chargeBonus = widget.isCharging ? 0.04 : 0.0;
    final auraColor = _auraColor();

    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (widget.isNightMode)
            ColoredBox(
              key: const Key('ambient_night_scrim'),
              color: const Color(0xFF0E0A1C).withValues(alpha: 0.32),
            ),
          RepaintBoundary(
            child: CustomPaint(
              painter: _AmbientAuraPainter(
                phaseNotifier: _phaseNotifier,
                auraColor: auraColor,
                energy: energy,
                nightBonus: nightBonus,
                chargeBonus: chargeBonus,
                strokeWidth: 4.0 + energy * 6.0,
                particles: _particles,
              ),
            ),
          ),
          if (widget.showThoughtBubble)
            CompanionThoughtBubble(
              activeThought: widget.activeThought,
              accentColor: auraColor,
            ),
        ],
      ),
    );
  }
}

class _AmbientAuraPainter({
  required final ValueListenable<double> phaseNotifier,
  required final Color auraColor,
  required final double energy,
  required final double nightBonus,
  required final double chargeBonus,
  required final double strokeWidth,
  required final List<_TouchParticle> particles,
}) extends CustomPainter {
  this : super(repaint: phaseNotifier);

  @override
  void paint(Canvas canvas, Size size) {
    final breath = 0.5 + 0.5 * math.sin(phaseNotifier.value * 2.1);
    final ringAlpha = (0.08 +
            breath * 0.08 +
            energy * 0.22 +
            nightBonus +
            chargeBonus)
        .clamp(0.0, 0.44);
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(
      rect.deflate(2),
      const Radius.circular(24),
    );

    // MaskFilter.blur の全画面フィルレート負荷を避け、同心の低アルファ描線でグローを表現
    final outerPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth + 14
      ..color = auraColor.withValues(alpha: ringAlpha * 0.16);
    final midPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth + 6
      ..color = auraColor.withValues(alpha: ringAlpha * 0.30);
    final corePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..color = auraColor.withValues(alpha: ringAlpha * 0.85);
    canvas
      ..drawRRect(rrect, outerPaint)
      ..drawRRect(rrect, midPaint)
      ..drawRRect(rrect, corePaint);

    for (final p in particles) {
      final t = (p.life / p.maxLife).clamp(0.0, 1.0);
      final alpha = (1.0 - t) * 0.92;
      final paint = Paint()
        ..color = p.color.withValues(alpha: alpha)
        ..style = PaintingStyle.fill;
      if (p.isHeart) {
        _drawHeart(canvas, Offset(p.x, p.y), p.size * (1.0 - t * 0.25), paint);
      } else {
        canvas.drawCircle(
          Offset(p.x, p.y),
          p.size * 0.45 * (1.0 - t * 0.3),
          paint,
        );
      }
    }
  }

  void _drawHeart(Canvas canvas, Offset c, double r, Paint paint) {
    final path = Path()
      ..moveTo(c.dx, c.dy + r * 0.72)
      ..cubicTo(
        c.dx - r * 1.15,
        c.dy - r * 0.1,
        c.dx - r * 0.55,
        c.dy - r * 0.95,
        c.dx,
        c.dy - r * 0.25,
      )
      ..cubicTo(
        c.dx + r * 0.55,
        c.dy - r * 0.95,
        c.dx + r * 1.15,
        c.dy - r * 0.1,
        c.dx,
        c.dy + r * 0.72,
      );
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _AmbientAuraPainter oldDelegate) =>
      oldDelegate.phaseNotifier != phaseNotifier ||
      oldDelegate.auraColor != auraColor ||
      oldDelegate.energy != energy ||
      oldDelegate.nightBonus != nightBonus ||
      oldDelegate.chargeBonus != chargeBonus ||
      oldDelegate.strokeWidth != strokeWidth ||
      particles.isNotEmpty;
}
