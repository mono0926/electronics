import 'dart:async';
import 'dart:math' as math;

import 'package:ai_bot_app/domain/robot_state.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rive/rive.dart' as rive;

/// Rive `.riv` アセットと統一 `BotFace` ViewModel を使って表情を描画するビュー。
///
/// テスト環境やネイティブ未初期化時など読み込み不能時は [fallbackBuilder] へ切り替える。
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
  late final AnimationController _demoSpeakController;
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

  @override
  void initState() {
    super.initState();
    _demoSpeakController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    )..addListener(_syncMouthOpen);
    _syncDemoSpeakAnimation();
    if (rive.RiveNative.isInitialized) {
      unawaited(_loadRiveFile(widget.assetPath));
    } else {
      _loadFailed = true;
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
      _syncAllProperties();
    }
    _syncDemoSpeakAnimation();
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

      _syncAllProperties();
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

  void _syncDemoSpeakAnimation() {
    final needsDemoWave =
        widget.mood == RobotMood.speaking && widget.speechLevel <= 0.01;
    if (needsDemoWave) {
      if (!_demoSpeakController.isAnimating) {
        _demoSpeakController.repeat();
      }
    } else if (_demoSpeakController.isAnimating) {
      _demoSpeakController.stop();
    }
  }

  void _syncAllProperties() {
    _gazeXProp?.value = widget.gazeOffset.dx.clamp(-1.0, 1.0);
    _gazeYProp?.value = widget.gazeOffset.dy.clamp(-1.0, 1.0);
    _moodProp?.value = _moodCode(widget.mood);
    _isPettedProp?.value = widget.isBeingPetted;
    _syncMouthOpen();
  }

  void _syncMouthOpen() {
    final prop = _mouthOpenProp;
    if (prop == null) {
      return;
    }
    if (widget.speechLevel > 0.01) {
      prop.value = widget.speechLevel.clamp(0.0, 1.0) * 100.0;
    } else if (widget.mood == RobotMood.speaking) {
      final angle = _demoSpeakController.value * 2 * math.pi;
      final wave = 0.5 + 0.5 * math.sin(angle);
      prop.value = 25.0 + 53.0 * wave;
    } else {
      prop.value = 0.0;
    }
  }

  double _moodCode(RobotMood mood) => switch (mood) {
    RobotMood.neutral => 0.0,
    RobotMood.happy => 1.0,
    RobotMood.curious => 2.0,
    RobotMood.listening => 3.0,
    RobotMood.speaking => 4.0,
    RobotMood.surprised => 5.0,
    RobotMood.sleepy => 6.0,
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
    _demoSpeakController.dispose();
    _disposeRiveResources();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (_loadFailed || controller == null) {
      return widget.fallbackBuilder(context);
    }
    return rive.RiveWidget(
      controller: controller,
      fit: rive.Fit.cover,
    );
  }
}
