import 'dart:async';
import 'dart:math' as math;

import 'package:ai_bot_app/domain/robot_state.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rive/rive.dart' as rive;

/// 会話・リアクション状態に応じた Rive 更新の目標フレーム間隔（秒）を返す。
///
/// - `0`: フルレート（60Hz+ / ネイティブ vsync）
/// - `1 / 24`: 待機・通常時（24fps）
/// - `1 / 12`: 眠い・おやすみ時（12fps）
double targetRiveFrameIntervalSec({
  required RobotMood mood,
  required double speechLevel,
  required bool isBeingPetted,
}) {
  final isActiveReaction =
      isBeingPetted ||
      speechLevel > 0.01 ||
      mood == RobotMood.speaking ||
      mood == RobotMood.listening ||
      mood == RobotMood.surprised ||
      mood == RobotMood.happy;
  if (isActiveReaction) {
    return 0;
  }
  if (mood == RobotMood.sleepy) {
    return 1 / 12;
  }
  return 1 / 24;
}

/// Rive `.riv` アセットと統一 `BotFace` ViewModel を使って表情を描画するビュー。
///
/// 待機・通常時は 24fps（眠いときは 12fps）にフレームレートを抑え、会話やリアクション時は
/// 60/120Hz のフルレートへ自動昇格して GPU 負荷・発熱を抑える。テスト環境等では
/// [fallbackBuilder] へ切り替える。
class const RiveFaceView({
  super.key,
  required final String assetPath,
  required final RobotMood mood,
  required final Offset gazeOffset,
  required final double speechLevel,
  required final bool isBeingPetted,
  required final WidgetBuilder fallbackBuilder,
}) extends StatefulWidget {
  @override
  State<RiveFaceView> createState() => _RiveFaceViewState();
}

class _RiveFaceViewState()
    extends State<RiveFaceView>
    with SingleTickerProviderStateMixin {
  final math.Random _rng = math.Random(42);
  late final Ticker _ticker;
  rive.File? _file;
  rive.RiveWidgetController? _controller;
  rive.ViewModelInstance? _vmi;
  rive.ViewModelInstanceNumber? _gazeXProp;
  rive.ViewModelInstanceNumber? _gazeYProp;
  rive.ViewModelInstanceNumber? _mouthOpenProp;
  rive.ViewModelInstanceNumber? _moodProp;
  rive.ViewModelInstanceBoolean? _isPettedProp;

  int _loadGeneration = 0;
  bool _loadFailed = false;
  Duration _lastElapsed = Duration.zero;
  double _frameAccumulatorSec = 0;
  double _elapsedSec = 0;
  double _nextSaccadeSec = 2.4;
  double _saccadeX = 0;
  double _saccadeY = 0;
  double _smoothGazeX = 0;
  double _smoothGazeY = 0;
  double _smoothMouthOpen = 0;
  final ValueNotifier<Offset> _oledShift = ValueNotifier(Offset.zero);

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    if (rive.RiveNative.isInitialized) {
      unawaited(_loadRiveFile(widget.assetPath));
    } else {
      _loadFailed = true;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final tickerEnabled = TickerMode.valuesOf(context).enabled;
    if (tickerEnabled && !_ticker.isActive) {
      _lastElapsed = Duration.zero;
      _ticker.start();
    } else if (!tickerEnabled && _ticker.isActive) {
      _ticker.stop();
    }
  }

  @override
  void didUpdateWidget(RiveFaceView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.assetPath != oldWidget.assetPath) {
      if (rive.RiveNative.isInitialized) {
        unawaited(_loadRiveFile(widget.assetPath));
      } else {
        setState(() => _loadFailed = true);
      }
    } else {
      _syncDiscreteProperties();
    }
  }

  Future<void> _loadRiveFile(String assetPath) async {
    if (!rive.RiveNative.isInitialized) {
      if (mounted && !_loadFailed) {
        setState(() => _loadFailed = true);
      }
      return;
    }
    final generation = ++_loadGeneration;
    _disposeRiveResources();

    rive.File? loadedFile;
    rive.RiveWidgetController? controller;
    rive.ViewModelInstance? vmi;
    try {
      loadedFile = await rive.File.asset(
        assetPath,
        riveFactory: rive.Factory.rive,
      );
      if (!mounted || generation != _loadGeneration) {
        loadedFile?.dispose();
        return;
      }
      if (loadedFile == null) {
        setState(() => _loadFailed = true);
        return;
      }

      controller = rive.RiveWidgetController(loadedFile);
      vmi = controller.dataBind(rive.DataBind.auto());
      if (!mounted || generation != _loadGeneration) {
        vmi.dispose();
        controller.dispose();
        loadedFile.dispose();
        return;
      }

      _file = loadedFile;
      _controller = controller;
      _vmi = vmi;
      _gazeXProp = vmi.number('gazeX');
      _gazeYProp = vmi.number('gazeY');
      _mouthOpenProp = vmi.number('mouthOpen');
      _moodProp = vmi.number('mood');
      _isPettedProp = vmi.boolean('isPetted');

      _seedInitialContinuousState();
      _syncDiscreteProperties();
      _pushContinuousProperties();
      _syncControllerActive();
      setState(() => _loadFailed = false);
    } on Object catch (_) {
      vmi?.dispose();
      controller?.dispose();
      loadedFile?.dispose();
      if (!mounted || generation != _loadGeneration) {
        return;
      }
      setState(() => _loadFailed = true);
    }
  }

  void _seedInitialContinuousState() {
    final targetGaze = _computeTargetGaze();
    _smoothGazeX = targetGaze.dx;
    _smoothGazeY = targetGaze.dy;
    _smoothMouthOpen = _computeTargetMouthOpen();
  }

  void _onTick(Duration elapsed) {
    final rawDt = _lastElapsed == Duration.zero
        ? 1 / 60
        : (elapsed - _lastElapsed).inMicroseconds / 1000000.0;
    _lastElapsed = elapsed;
    final clampedRawDt = rawDt.clamp(0.0, 0.1);

    final interval = targetRiveFrameIntervalSec(
      mood: widget.mood,
      speechLevel: widget.speechLevel,
      isBeingPetted: widget.isBeingPetted,
    );
    _syncControllerActive(interval);

    double dt;
    if (interval > 0) {
      _frameAccumulatorSec += clampedRawDt;
      if (_frameAccumulatorSec < interval) {
        return;
      }
      dt = _frameAccumulatorSec.clamp(0.0, 0.15);
      _frameAccumulatorSec = 0;
    } else {
      _frameAccumulatorSec = 0;
      dt = clampedRawDt.clamp(0.0, 0.05);
    }

    _elapsedSec += dt;

    if (widget.gazeOffset.distance <= 0.01 &&
        widget.mood != RobotMood.sleepy &&
        _elapsedSec >= _nextSaccadeSec) {
      final (minInterval, maxJitter, ampX, ampY) = switch (widget.mood) {
        RobotMood.curious || RobotMood.happy => (1.5, 1.4, 0.18, 0.10),
        RobotMood.listening => (2.8, 1.8, 0.09, 0.05),
        RobotMood.surprised => (1.2, 1, 0.07, 0.04),
        _ => (2.2, 1.8, 0.14, 0.08),
      };
      _nextSaccadeSec =
          _elapsedSec + minInterval + _rng.nextDouble() * maxJitter;
      _saccadeX = (_rng.nextDouble() * 2 - 1) * ampX;
      _saccadeY = (_rng.nextDouble() * 2 - 1) * ampY;
    }

    final nextShift = Offset(
      math.sin(_elapsedSec * 0.25) * 2,
      math.cos(_elapsedSec * 0.19) * 2,
    );
    if ((nextShift - _oledShift.value).distanceSquared > 0.04) {
      _oledShift.value = nextShift;
    }

    final targetGaze = _computeTargetGaze();
    final gazeAlpha = 1.0 - math.exp(-dt * 14.0);
    _smoothGazeX += (targetGaze.dx - _smoothGazeX) * gazeAlpha;
    _smoothGazeY += (targetGaze.dy - _smoothGazeY) * gazeAlpha;

    final targetMouth = _computeTargetMouthOpen();
    final mouthRate = targetMouth > _smoothMouthOpen ? 32.0 : 11.0;
    final mouthAlpha = 1.0 - math.exp(-dt * mouthRate);
    _smoothMouthOpen += (targetMouth - _smoothMouthOpen) * mouthAlpha;

    _pushContinuousProperties();

    final controller = _controller;
    if (interval > 0 && controller != null) {
      controller.stateMachine.advanceAndApply(dt);
      controller.scheduleRepaint();
    }
  }

  Offset _computeTargetGaze() {
    if (widget.gazeOffset.distance > 0.01) {
      return Offset(
        widget.gazeOffset.dx.clamp(-1.0, 1.0),
        widget.gazeOffset.dy.clamp(-1.0, 1.0),
      );
    }
    if (widget.mood == RobotMood.sleepy) {
      return const Offset(0, 0.18);
    }
    return Offset(_saccadeX, _saccadeY);
  }

  double _computeTargetMouthOpen() {
    if (widget.mood == RobotMood.sleepy) {
      return 0;
    }
    if (widget.speechLevel > 0.01) {
      return widget.speechLevel.clamp(0, 1) * 100;
    }
    if (widget.mood == RobotMood.speaking) {
      final syllable =
          0.5 +
          0.35 * math.sin(_elapsedSec * 12.6) +
          0.15 * math.sin(_elapsedSec * 23.1);
      return 22.0 + 58.0 * syllable.clamp(0.0, 1.0);
    }
    return 0;
  }

  void _syncDiscreteProperties() {
    _moodProp?.value = _moodCode(widget.mood);
    _isPettedProp?.value = widget.isBeingPetted;
    _syncControllerActive();
  }

  void _syncControllerActive([double? intervalSec]) {
    final controller = _controller;
    if (controller == null) {
      return;
    }
    final interval =
        intervalSec ??
        targetRiveFrameIntervalSec(
          mood: widget.mood,
          speechLevel: widget.speechLevel,
          isBeingPetted: widget.isBeingPetted,
        );
    final shouldBeActive = interval <= 0;
    if (controller.active != shouldBeActive) {
      controller.active = shouldBeActive;
    }
  }

  void _pushContinuousProperties() {
    _gazeXProp?.value = _smoothGazeX.clamp(-1.0, 1.0);
    _gazeYProp?.value = _smoothGazeY.clamp(-1.0, 1.0);
    _mouthOpenProp?.value = _smoothMouthOpen.clamp(0.0, 100.0);
  }

  double _moodCode(RobotMood mood) => switch (mood) {
    RobotMood.neutral => 0,
    RobotMood.happy => 1,
    RobotMood.curious => 2,
    RobotMood.listening => 3,
    RobotMood.speaking => 4,
    RobotMood.surprised => 5,
    RobotMood.sleepy => 6,
  };

  void _disposeRiveResources() {
    _gazeXProp?.dispose();
    _gazeXProp = null;
    _gazeYProp?.dispose();
    _gazeYProp = null;
    _mouthOpenProp?.dispose();
    _mouthOpenProp = null;
    _moodProp?.dispose();
    _moodProp = null;
    _isPettedProp?.dispose();
    _isPettedProp = null;
    _controller?.dispose();
    _controller = null;
    _vmi?.dispose();
    _vmi = null;
    _file?.dispose();
    _file = null;
  }

  @override
  void dispose() {
    _loadGeneration++;
    _ticker.dispose();
    _oledShift.dispose();
    _disposeRiveResources();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (_loadFailed || controller == null) {
      return widget.fallbackBuilder(context);
    }
    return ClipRect(
      child: Transform.scale(
        scale: 1.015,
        child: ValueListenableBuilder<Offset>(
          valueListenable: _oledShift,
          builder: (context, shift, child) =>
              Transform.translate(offset: shift, child: child),
          child: RepaintBoundary(
            child: rive.RiveWidget(controller: controller, fit: rive.Fit.cover),
          ),
        ),
      ),
    );
  }
}
