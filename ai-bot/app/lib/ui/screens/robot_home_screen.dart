import 'dart:async';

import 'package:ai_bot_app/application/robot_controller.dart';
import 'package:ai_bot_app/domain/hide_and_seek.dart';
import 'package:ai_bot_app/domain/motion_controller.dart';
import 'package:ai_bot_app/domain/robot_state.dart';
import 'package:ai_bot_app/domain/thermal_policy.dart';
import 'package:ai_bot_app/ui/screens/settings_screen.dart';
import 'package:ai_bot_app/ui/screens/vision_monitor_screen.dart';
import 'package:ai_bot_app/ui/widgets/dog_face_painter.dart';
import 'package:ai_bot_app/ui/widgets/hide_and_seek_overlay.dart';
import 'package:ai_bot_app/ui/widgets/illustrated_face_view.dart';
import 'package:ai_bot_app/ui/widgets/kaomoji_face_view.dart';
import 'package:ai_bot_app/ui/widgets/kawaii_cat_face_view.dart';
import 'package:ai_bot_app/ui/widgets/oneesan_face_view.dart';
import 'package:ai_bot_app/ui/widgets/rive_face_view.dart';
import 'package:ai_bot_app/ui/widgets/spatial_map_overlay.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class const RobotHomeScreen({super.key}) extends StatefulWidget {
  @override
  State<RobotHomeScreen> createState() => _RobotHomeScreenState();
}

class _RobotHomeScreenState() extends State<RobotHomeScreen> {
  bool _showOverlay = false;

  void _toggleOverlay() => setState(() => _showOverlay = !_showOverlay);

  @override
  Widget build(BuildContext context) {
    // 各レイヤーを独立した Consumer + .select() に分離し、
    // 10Hz BLE テレメトリ更新で顔アニメーション全体が再描画されないようにする
    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          _RobotFaceLayer(onLongPress: _toggleOverlay),
          const _OledSleepDimmer(),
          const _TopStatusBar(),
          _BottomTranscriptLayer(showOverlay: _showOverlay),
          _BottomActionButtons(
            showOverlay: _showOverlay,
            onToggleOverlay: _toggleOverlay,
          ),
          const _HideAndSeekOverlayLayer(),
          const _SpatialOverlayLayer(),
          if (_showOverlay)
            const Positioned(
              left: 16,
              right: 16,
              bottom: 66,
              child: Align(
                alignment: Alignment.bottomLeft,
                child: _ControlDrawer(),
              ),
            ),
        ],
      ),
    );
  }
}

class const _RobotFaceLayer({required final VoidCallback onLongPress})
    extends ConsumerStatefulWidget {
  @override
  ConsumerState<_RobotFaceLayer> createState() => _RobotFaceLayerState();
}

class _RobotFaceLayerState() extends ConsumerState<_RobotFaceLayer> {
  Offset? _petFocalPoint;

  @override
  Widget build(BuildContext context) {
    final props = ref.watch(
      robotControllerProvider.select(
        (ui) => (
          faceStyle: ui.settings.faceStyle,
          mood: ui.mood,
          speechLevel: ui.speechLevel,
          isBeingPetted: ui.isBeingPetted,
          hasFace: ui.face.sourceIsFront && ui.face.detected,
          hasPerson: ui.face.sourceIsFront && ui.face.personDetected,
          faceCx: ui.face.centerX,
          faceCy: ui.face.centerY,
          personCx: ui.face.personCenterX,
          personCy: ui.face.personCenterY,
        ),
      ),
    );
    final ctrl = ref.read(robotControllerProvider.notifier);

    final gazeX = props.hasFace
        ? MotionController.computeScreenGazeX(props.faceCx)
        : (props.hasPerson
              ? MotionController.computeScreenGazeX(props.personCx)
              : 0.5);
    final gazeY = props.hasFace
        ? props.faceCy
        : (props.hasPerson ? props.personCy : 0.5);
    final gazeOffset = Offset(
      ((gazeX - 0.5) * 2.0).clamp(-1.0, 1.0),
      ((gazeY - 0.5) * 2.0).clamp(-1.0, 1.0),
    );

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        final uiState = ref.read(robotControllerProvider);
        if (uiState.settings.hasGeminiCredentials) {
          unawaited(ctrl.toggleLiveSession());
        } else if (!uiState.hideAndSeek.isActive) {
          unawaited(ctrl.doHappyDance());
        }
      },
      onPanStart: (details) {
        setState(() => _petFocalPoint = details.localPosition);
        ctrl.onPetted();
      },
      onPanUpdate: (details) {
        setState(() => _petFocalPoint = details.localPosition);
        ctrl.onPetted();
      },
      onPanEnd: (_) => setState(() => _petFocalPoint = null),
      onPanCancel: () => setState(() => _petFocalPoint = null),
      onLongPress: widget.onLongPress,
      child: switch (props.faceStyle) {
        FaceStyle.catRive => RiveFaceView(
          key: const ValueKey(FaceStyle.catRive),
          assetPath: 'assets/rive/cat_face.riv',
          mood: props.mood,
          gazeOffset: gazeOffset,
          speechLevel: props.speechLevel,
          isBeingPetted: props.isBeingPetted,
          fallbackBuilder: (_) => KawaiiCatFaceView(
            mood: props.mood,
            gazeX: gazeX,
            gazeY: gazeY,
            speechLevel: props.speechLevel,
            isBeingPetted: props.isBeingPetted,
            petFocalPoint: _petFocalPoint,
          ),
        ),
        FaceStyle.catIllust => IllustratedFaceView(
          key: const ValueKey(FaceStyle.catIllust),
          assets: IllustratedCharacterAssets.cat,
          mood: props.mood,
          gazeOffset: gazeOffset,
          speechLevel: props.speechLevel,
          isBeingPetted: props.isBeingPetted,
          petFocalPoint: _petFocalPoint,
        ),
        FaceStyle.oneesanRive => RiveFaceView(
          key: const ValueKey(FaceStyle.oneesanRive),
          assetPath: 'assets/rive/oneesan_face.riv',
          mood: props.mood,
          gazeOffset: gazeOffset,
          speechLevel: props.speechLevel,
          isBeingPetted: props.isBeingPetted,
          fallbackBuilder: (_) => OneesanFaceView(
            mood: props.mood,
            gazeX: gazeX,
            gazeY: gazeY,
            speechLevel: props.speechLevel,
            isBeingPetted: props.isBeingPetted,
            petFocalPoint: _petFocalPoint,
          ),
        ),
        FaceStyle.oneesanIllust => IllustratedFaceView(
          key: const ValueKey(FaceStyle.oneesanIllust),
          assets: IllustratedCharacterAssets.oneesan,
          mood: props.mood,
          gazeOffset: gazeOffset,
          speechLevel: props.speechLevel,
          isBeingPetted: props.isBeingPetted,
          petFocalPoint: _petFocalPoint,
        ),
        FaceStyle.dogRive => RiveFaceView(
          key: const ValueKey(FaceStyle.dogRive),
          assetPath: 'assets/rive/dog_face.riv',
          mood: props.mood,
          gazeOffset: gazeOffset,
          speechLevel: props.speechLevel,
          isBeingPetted: props.isBeingPetted,
          fallbackBuilder: (_) => DogFaceView(
            mood: props.mood,
            gazeX: gazeX,
            gazeY: gazeY,
            speechLevel: props.speechLevel,
            isBeingPetted: props.isBeingPetted,
            petFocalPoint: _petFocalPoint,
          ),
        ),
        FaceStyle.dogIllust => IllustratedFaceView(
          key: const ValueKey(FaceStyle.dogIllust),
          assets: IllustratedCharacterAssets.dog,
          mood: props.mood,
          gazeOffset: gazeOffset,
          speechLevel: props.speechLevel,
          isBeingPetted: props.isBeingPetted,
          petFocalPoint: _petFocalPoint,
        ),
        FaceStyle.kaomojiRive => RiveFaceView(
          key: const ValueKey(FaceStyle.kaomojiRive),
          assetPath: 'assets/rive/kaomoji_face.riv',
          mood: props.mood,
          gazeOffset: gazeOffset,
          speechLevel: props.speechLevel,
          isBeingPetted: props.isBeingPetted,
          fallbackBuilder: (_) => KaomojiFaceView(
            mood: props.mood,
            gazeX: gazeX,
            gazeY: gazeY,
            speechLevel: props.speechLevel,
            isBeingPetted: props.isBeingPetted,
          ),
        ),
      },
    );
  }
}

class const _OledSleepDimmer() extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isSleepy = ref.watch(
      robotControllerProvider.select((ui) => ui.mood == RobotMood.sleepy),
    );
    return Positioned.fill(
      child: IgnorePointer(
        child: AnimatedOpacity(
          key: const Key('oled_sleep_dimmer'),
          opacity: isSleepy ? 0.56 : 0.0,
          duration: const Duration(milliseconds: 600),
          child: const ColoredBox(color: Colors.black),
        ),
      ),
    );
  }
}

class const _TelemetryStatusPill() extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final telem = ref.watch(
      robotControllerProvider.select(
        (ui) => (
          frontDisplay: ui.telemetry.frontDisplay,
          rearDisplay: ui.telemetry.rearDisplay,
          cliffFrontDisplay: ui.telemetry.cliffFrontDisplay,
          cliffRearDisplay: ui.telemetry.cliffRearDisplay,
          isFrontBlocked: ui.telemetry.isFrontBlocked,
          isRearBlocked: ui.telemetry.isRearBlocked,
          isCliffBlocked: ui.telemetry.isCliffBlocked,
        ),
      ),
    );
    return _StatusPill(
      icon: Icons.sensors,
      label: telem.isCliffBlocked
          ? '段差! F:${telem.frontDisplay} R:${telem.rearDisplay} '
                'CF:${telem.cliffFrontDisplay} CR:${telem.cliffRearDisplay}'
          : 'F:${telem.frontDisplay}  R:${telem.rearDisplay}  '
                'CF:${telem.cliffFrontDisplay}  CR:${telem.cliffRearDisplay}',
      color:
          (telem.isFrontBlocked || telem.isRearBlocked || telem.isCliffBlocked)
          ? Colors.red
          : Colors.black54,
    );
  }
}

class const _TopStatusBar() extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bar = ref.watch(
      robotControllerProvider.select(
        (ui) => (
          bleStatus: ui.bleStatus,
          hasRearLidarDepth: ui.face.hasRearLidarDepth,
          rearLidarDisplay: ui.face.rearLidarDisplay,
          dualCameraActive: ui.face.dualCameraActive,
          spatialActive: ui.spatial.isActive,
          hidePhase: ui.hideAndSeek.phase,
          lidarMeshActive: ui.spatial.lidarMeshActive,
          isNavigating: ui.spatial.isNavigating,
          followMode: ui.followMode,
          isSearchingTarget: ui.isSearchingTarget,
          thermalLevel: ui.thermalLevel,
          liveConnected: ui.liveConnected,
          wakeWordListening: ui.wakeWordListening,
          wakeWord: ui.settings.faceStyle.profile.wakePrimaryWord,
        ),
      ),
    );

    return Positioned(
      top: 10,
      left: 14,
      right: 14,
      child: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: constraints.maxWidth),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _StatusPill(
                        icon: bar.bleStatus == BleConnectionStatus.connected
                            ? Icons.bluetooth_connected
                            : (bar.bleStatus == BleConnectionStatus.demo
                                  ? Icons.science_outlined
                                  : Icons.bluetooth_disabled),
                        label: switch (bar.bleStatus) {
                          BleConnectionStatus.connected => 'BLE接続中',
                          BleConnectionStatus.demo => 'DEMO',
                          BleConnectionStatus.scanning => 'スキャン中',
                          BleConnectionStatus.connecting => '接続中',
                          BleConnectionStatus.disconnected => '未接続',
                        },
                        color: bar.bleStatus == BleConnectionStatus.connected
                            ? Colors.green
                            : (bar.bleStatus == BleConnectionStatus.demo
                                  ? Colors.teal
                                  : Colors.orange),
                      ),
                      const SizedBox(width: 8),
                      const _TelemetryStatusPill(),
                      const SizedBox(width: 8),
                      _StatusPill(
                        icon: bar.hasRearLidarDepth
                            ? Icons.view_in_ar
                            : (bar.dualCameraActive
                                  ? Icons.cameraswitch
                                  : Icons.camera_alt_outlined),
                        label: bar.hasRearLidarDepth
                            ? (bar.dualCameraActive
                                  ? '2眼・LiDAR ${bar.rearLidarDisplay}'
                                  : 'LiDAR ${bar.rearLidarDisplay}')
                            : (bar.dualCameraActive ? '前後2眼' : '単眼'),
                        color: bar.hasRearLidarDepth
                            ? Colors.deepPurple
                            : (bar.dualCameraActive
                                  ? Colors.indigo
                                  : Colors.black54),
                      ),
                    ],
                  ),
                  const SizedBox(width: 8),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (bar.hidePhase != HideAndSeekPhase.inactive) ...[
                        _StatusPill(
                          icon: Icons.visibility_off,
                          label: switch (bar.hidePhase) {
                            HideAndSeekPhase.counting => 'かくれんぼ待機',
                            HideAndSeekPhase.searching => 'かくれんぼ探索',
                            HideAndSeekPhase.found => 'みーつけた！',
                            HideAndSeekPhase.returningHome => '帰還中',
                            HideAndSeekPhase.inactive => '',
                          },
                          color: Colors.pink,
                        ),
                        const SizedBox(width: 6),
                      ],
                      if (bar.spatialActive) ...[
                        _StatusPill(
                          icon: Icons.explore,
                          label: bar.lidarMeshActive ? 'SLAM・LiDAR' : 'SLAM',
                          color: bar.isNavigating
                              ? Colors.teal
                              : Colors.deepPurple,
                        ),
                        const SizedBox(width: 6),
                      ],
                      if (bar.followMode != FollowMode.off) ...[
                        _StatusPill(
                          icon: bar.isSearchingTarget
                              ? Icons.radar
                              : Icons.directions_walk,
                          label: bar.isSearchingTarget
                              ? '探索中'
                              : (bar.followMode == FollowMode.person
                                    ? '後ろ追従'
                                    : '顔追従'),
                          color: bar.isSearchingTarget
                              ? Colors.amber
                              : Colors.blue,
                        ),
                        const SizedBox(width: 6),
                      ],
                      if (ThermalPolicy.forLevel(
                        bar.thermalLevel,
                      ).showThermalPill) ...[
                        _StatusPill(
                          icon: Icons.thermostat,
                          label: bar.thermalLevel == DeviceThermalLevel.critical
                              ? '冷却中'
                              : '高温制限',
                          color: bar.thermalLevel == DeviceThermalLevel.critical
                              ? Colors.red.shade700
                              : Colors.deepOrange,
                        ),
                        const SizedBox(width: 6),
                      ],
                      if (bar.liveConnected)
                        const _StatusPill(
                          icon: Icons.graphic_eq,
                          label: 'LIVE',
                          color: Colors.deepOrange,
                        )
                      else if (bar.wakeWordListening)
                        _StatusPill(
                          icon: Icons.hearing,
                          label: '待機「${bar.wakeWord}」',
                          color: Colors.teal.shade700,
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class const _BottomTranscriptLayer({required final bool showOverlay})
    extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(
      robotControllerProvider.select(
        (ui) => (
          userTranscript: ui.userTranscript,
          aiTranscript: ui.aiTranscript,
          statusBanner: ui.statusBanner,
          avatarEmoji: ui.settings.faceStyle.profile.avatarEmoji,
        ),
      ),
    );
    final showBanner =
        showOverlay ||
        (!data.statusBanner.startsWith('デモモード待機中') &&
            !data.statusBanner.startsWith('BLE 実機モード'));

    return Positioned(
      left: 16,
      right: 224,
      bottom: 14,
      child: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (data.userTranscript.isNotEmpty)
              _TranscriptBubble(text: '👤 ${data.userTranscript}'),
            if (data.aiTranscript.isNotEmpty)
              _TranscriptBubble(
                text: '${data.avatarEmoji} ${data.aiTranscript}',
              ),
            if (showBanner) _TranscriptBubble(text: data.statusBanner),
          ],
        ),
      ),
    );
  }
}

class const _BottomActionButtons({
  required final bool showOverlay,
  required final VoidCallback onToggleOverlay,
}) extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final faceStyle = ref.watch(
      robotControllerProvider.select((ui) => ui.settings.faceStyle),
    );
    final ctrl = ref.read(robotControllerProvider.notifier);

    return Positioned(
      right: 14,
      bottom: 14,
      child: SafeArea(
        top: false,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            FloatingActionButton.small(
              heroTag: 'face_toggle',
              tooltip: '顔デザイン切替',
              onPressed: () => unawaited(ctrl.toggleFaceStyle()),
              child: Icon(switch (faceStyle) {
                FaceStyle.catRive => Icons.auto_awesome,
                FaceStyle.catIllust => Icons.image,
                FaceStyle.oneesanRive => Icons.face_retouching_natural,
                FaceStyle.oneesanIllust => Icons.face_3,
                FaceStyle.dogRive => Icons.pets,
                FaceStyle.dogIllust => Icons.photo_camera_front,
                FaceStyle.kaomojiRive => Icons.sentiment_satisfied_alt,
              }),
            ),
            const SizedBox(width: 8),
            FloatingActionButton.small(
              heroTag: 'controls_toggle',
              tooltip: '操作パネル表示',
              onPressed: onToggleOverlay,
              child: Icon(showOverlay ? Icons.close : Icons.tune),
            ),
            const SizedBox(width: 8),
            FloatingActionButton.small(
              heroTag: 'settings_btn',
              tooltip: '設定',
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const SettingsScreen(),
                ),
              ),
              child: const Icon(Icons.settings),
            ),
            const SizedBox(width: 8),
            FloatingActionButton.small(
              heroTag: 'estop_btn',
              backgroundColor: Colors.red.shade700,
              foregroundColor: Colors.white,
              tooltip: '緊急停止',
              onPressed: () => unawaited(ctrl.emergencyStop()),
              child: const Icon(Icons.stop),
            ),
          ],
        ),
      ),
    );
  }
}

class const _HideAndSeekOverlayLayer() extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(
      robotControllerProvider.select(
        (ui) => (
          hideAndSeek: ui.hideAndSeek,
          isDemoMode: ui.settings.demoMode,
          isSpatialActive: ui.spatial.isActive,
        ),
      ),
    );
    if (!data.hideAndSeek.isActive) {
      return const SizedBox.shrink();
    }
    final ctrl = ref.read(robotControllerProvider.notifier);
    return Positioned(
      left: 14,
      top: 48,
      child: SafeArea(
        child: HideAndSeekOverlay(
          hideAndSeek: data.hideAndSeek,
          isDemoMode: data.isDemoMode,
          isSpatialActive: data.isSpatialActive,
          onReadyNow: () => unawaited(ctrl.startHideAndSeekSearchNow()),
          onExtendCountdown: ctrl.extendHideAndSeekCountdown,
          onSimulateFound: () => unawaited(ctrl.simulateHideAndSeekFound()),
          onReturnHome: () => unawaited(ctrl.returnHomeFromHideAndSeek()),
          onPlayAgain: () => unawaited(ctrl.startHideAndSeek()),
          onStop: () => unawaited(ctrl.stopHideAndSeek()),
        ),
      ),
    );
  }
}

class const _SpatialOverlayLayer() extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final spatial = ref.watch(
      robotControllerProvider.select((ui) => ui.spatial),
    );
    if (!spatial.isActive) {
      return const SizedBox.shrink();
    }
    final ctrl = ref.read(robotControllerProvider.notifier);
    return Positioned(
      right: 16,
      top: 48,
      child: SafeArea(
        child: SpatialMapOverlay(
          spatial: spatial,
          onNavigateToPoint: (x, z) =>
              unawaited(ctrl.navigateToWorldPoint(x, z)),
          onReturnHome: () => unawaited(ctrl.returnHome()),
          onClose: () => unawaited(ctrl.stopSpatialExploration()),
        ),
      ),
    );
  }
}

class const _StatusPill({
  required final IconData icon,
  required final String label,
  required final Color color,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: Colors.white),
          const SizedBox(width: 4),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class const _TranscriptBubble({required final String text})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.58),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        text,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(color: Colors.white, fontSize: 13),
      ),
    );
  }
}

class const _ControlDrawer() extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final drawer = ref.watch(
      robotControllerProvider.select(
        (ui) => (
          followMode: ui.followMode,
          spatialActive: ui.spatial.isActive,
          hideAndSeekActive: ui.hideAndSeek.isActive,
          cameraMode: ui.cameraMode,
          leftMotorPct: ui.leftMotorPct,
          rightMotorPct: ui.rightMotorPct,
        ),
      ),
    );
    final ctrl = ref.read(robotControllerProvider.notifier);

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(16),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
          // 手動十字キー
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _HoldDriveButton(
                icon: Icons.arrow_upward,
                onPress: () => unawaited(ctrl.manualDrive(60, 60)),
                onRelease: () => unawaited(ctrl.manualDrive(0, 0)),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _HoldDriveButton(
                    icon: Icons.rotate_left,
                    onPress: () => unawaited(ctrl.manualDrive(-55, 55)),
                    onRelease: () => unawaited(ctrl.manualDrive(0, 0)),
                  ),
                  const SizedBox(width: 8),
                  _HoldDriveButton(
                    icon: Icons.rotate_right,
                    onPress: () => unawaited(ctrl.manualDrive(55, -55)),
                    onRelease: () => unawaited(ctrl.manualDrive(0, 0)),
                  ),
                ],
              ),
              _HoldDriveButton(
                icon: Icons.arrow_downward,
                onPress: () => unawaited(ctrl.manualDrive(-55, -55)),
                onRelease: () => unawaited(ctrl.manualDrive(0, 0)),
              ),
            ],
          ),
          const SizedBox(width: 12),
          // モード・アクションボタン
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Wrap(
                spacing: 6,
                children: [
                  ChoiceChip(
                    label: const Text('後ろ追従'),
                    selected: drawer.followMode == FollowMode.person,
                    onSelected: (v) => unawaited(
                      ctrl.setFollowMode(
                        v ? FollowMode.person : FollowMode.off,
                      ),
                    ),
                  ),
                  ChoiceChip(
                    label: const Text('顔追従'),
                    selected: drawer.followMode == FollowMode.face,
                    onSelected: (v) => unawaited(
                      ctrl.setFollowMode(v ? FollowMode.face : FollowMode.off),
                    ),
                  ),
                  ChoiceChip(
                    label: const Text('空間探索 (SLAM)'),
                    selected: drawer.spatialActive,
                    onSelected: (v) => unawaited(
                      v
                          ? ctrl.startSpatialExploration()
                          : ctrl.stopSpatialExploration(),
                    ),
                  ),
                  ChoiceChip(
                    key: const Key('hide_and_seek_chip'),
                    label: const Text('かくれんぼ'),
                    selected: drawer.hideAndSeekActive,
                    onSelected: (v) => unawaited(
                      v ? ctrl.startHideAndSeek() : ctrl.stopHideAndSeek(),
                    ),
                  ),
                  if (drawer.spatialActive) ...[
                    ActionChip(
                      label: const Text('ホーム帰還'),
                      onPressed: () => unawaited(ctrl.returnHome()),
                    ),
                    ActionChip(
                      label: const Text('マップリセット'),
                      onPressed: () => unawaited(ctrl.resetSpatialMap()),
                    ),
                  ],
                  ActionChip(
                    label: const Text('180°ターン'),
                    onPressed: () => unawaited(ctrl.turnByDegrees(180)),
                  ),
                  ActionChip(
                    label: const Text('ダンス'),
                    onPressed: () => unawaited(ctrl.doHappyDance()),
                  ),
                  Builder(
                    builder: (drawerCtx) => ActionChip(
                      label: const Text('ビジョンモニター'),
                      onPressed: () => Navigator.of(drawerCtx).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const VisionMonitorScreen(),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                children: [
                  ChoiceChip(
                    label: const Text('前後合成'),
                    selected:
                        drawer.cameraMode == CameraCaptureMode.dualComposite,
                    onSelected: (_) => unawaited(
                      ctrl.setCameraMode(CameraCaptureMode.dualComposite),
                    ),
                  ),
                  ChoiceChip(
                    label: const Text('前面'),
                    selected: drawer.cameraMode == CameraCaptureMode.frontOnly,
                    onSelected: (_) => unawaited(
                      ctrl.setCameraMode(CameraCaptureMode.frontOnly),
                    ),
                  ),
                  ChoiceChip(
                    label: const Text('背面0.5x'),
                    selected:
                        drawer.cameraMode == CameraCaptureMode.rearUltraWide,
                    onSelected: (_) => unawaited(
                      ctrl.setCameraMode(CameraCaptureMode.rearUltraWide),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Motor L:${drawer.leftMotorPct}%  R:${drawer.rightMotorPct}%',
                style: const TextStyle(color: Colors.white70, fontSize: 12),
              ),
            ],
          ),
        ],
        ),
      ),
    );
  }
}

class const _HoldDriveButton({
  required final IconData icon,
  required final VoidCallback onPress,
  required final VoidCallback onRelease,
}) extends StatefulWidget {
  @override
  State<_HoldDriveButton> createState() => _HoldDriveButtonState();
}

class _HoldDriveButtonState() extends State<_HoldDriveButton> {
  Timer? _repeatTimer;

  void _startHold() {
    _repeatTimer?.cancel();
    widget.onPress();
    // BLE 350ms コマンドリースを押下中のみ定期更新する（UI フリーズ時は自動停止）
    _repeatTimer = Timer.periodic(
      const Duration(milliseconds: 120),
      (_) => widget.onPress(),
    );
  }

  void _endHold() {
    if (_repeatTimer != null) {
      _repeatTimer?.cancel();
      _repeatTimer = null;
      widget.onRelease();
    }
  }

  @override
  void dispose() {
    _endHold();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => _startHold(),
      onTapUp: (_) => _endHold(),
      onTapCancel: _endHold,
      child: Container(
        margin: const EdgeInsets.all(2),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: Colors.white24,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(widget.icon, color: Colors.white, size: 22),
      ),
    );
  }
}
