import 'dart:async';

import 'package:ai_bot_app/application/robot_controller.dart';
import 'package:ai_bot_app/domain/motion_controller.dart';
import 'package:ai_bot_app/domain/robot_state.dart';
import 'package:ai_bot_app/domain/thermal_policy.dart';
import 'package:ai_bot_app/ui/screens/settings_screen.dart';
import 'package:ai_bot_app/ui/screens/vision_monitor_screen.dart';
import 'package:ai_bot_app/ui/widgets/dog_face_painter.dart';
import 'package:ai_bot_app/ui/widgets/illustrated_face_view.dart';
import 'package:ai_bot_app/ui/widgets/kaomoji_face_view.dart';
import 'package:ai_bot_app/ui/widgets/kawaii_cat_face_view.dart';
import 'package:ai_bot_app/ui/widgets/oneesan_face_view.dart';
import 'package:ai_bot_app/ui/widgets/rive_face_view.dart';
import 'package:ai_bot_app/ui/widgets/spatial_map_overlay.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class const RobotHomeScreen({super.key}) extends ConsumerStatefulWidget {
  @override
  ConsumerState<RobotHomeScreen> createState() => _RobotHomeScreenState();
}

class _RobotHomeScreenState() extends ConsumerState<RobotHomeScreen> {
  bool _showOverlay = false;
  Offset? _petFocalPoint;

  @override
  Widget build(BuildContext context) {
    final ui = ref.watch(robotControllerProvider);
    final ctrl = ref.read(robotControllerProvider.notifier);

    final hasFace = ui.face.sourceIsFront && ui.face.detected;
    final hasPerson = ui.face.sourceIsFront && ui.face.personDetected;
    final gazeX = hasFace
        ? MotionController.computeScreenGazeX(ui.face.centerX)
        : (hasPerson
              ? MotionController.computeScreenGazeX(ui.face.personCenterX)
              : 0.5);
    final gazeY = hasFace
        ? ui.face.centerY
        : (hasPerson ? ui.face.personCenterY : 0.5);
    final gazeOffset = Offset(
      ((gazeX - 0.5) * 2.0).clamp(-1.0, 1.0),
      ((gazeY - 0.5) * 2.0).clamp(-1.0, 1.0),
    );
    final wakeWord = ui.settings.faceStyle.profile.wakePrimaryWord;
    final showBanner =
        _showOverlay ||
        (!ui.statusBanner.startsWith('デモモード待機中') &&
            !ui.statusBanner.startsWith('BLE 実機モード'));

    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          // フルスクリーン顔 UI（タップで会話開始/ダンス、なでなでで喜び演出、長押しでパネル表示）
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              if (ui.settings.hasGeminiCredentials) {
                unawaited(ctrl.toggleLiveSession());
              } else {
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
            onLongPress: () => setState(() => _showOverlay = !_showOverlay),
            child: switch (ui.settings.faceStyle) {
              FaceStyle.catRive => RiveFaceView(
                key: const ValueKey(FaceStyle.catRive),
                assetPath: 'assets/rive/cat_face.riv',
                mood: ui.mood,
                gazeOffset: gazeOffset,
                speechLevel: ui.speechLevel,
                isBeingPetted: ui.isBeingPetted,
                fallbackBuilder: (_) => KawaiiCatFaceView(
                  mood: ui.mood,
                  gazeX: gazeX,
                  gazeY: gazeY,
                  speechLevel: ui.speechLevel,
                  isBeingPetted: ui.isBeingPetted,
                  petFocalPoint: _petFocalPoint,
                ),
              ),
              FaceStyle.catIllust => IllustratedFaceView(
                key: const ValueKey(FaceStyle.catIllust),
                assets: IllustratedCharacterAssets.cat,
                mood: ui.mood,
                gazeOffset: gazeOffset,
                speechLevel: ui.speechLevel,
                isBeingPetted: ui.isBeingPetted,
                petFocalPoint: _petFocalPoint,
              ),
              FaceStyle.oneesanRive => RiveFaceView(
                key: const ValueKey(FaceStyle.oneesanRive),
                assetPath: 'assets/rive/oneesan_face.riv',
                mood: ui.mood,
                gazeOffset: gazeOffset,
                speechLevel: ui.speechLevel,
                isBeingPetted: ui.isBeingPetted,
                fallbackBuilder: (_) => OneesanFaceView(
                  mood: ui.mood,
                  gazeX: gazeX,
                  gazeY: gazeY,
                  speechLevel: ui.speechLevel,
                  isBeingPetted: ui.isBeingPetted,
                  petFocalPoint: _petFocalPoint,
                ),
              ),
              FaceStyle.oneesanIllust => IllustratedFaceView(
                key: const ValueKey(FaceStyle.oneesanIllust),
                assets: IllustratedCharacterAssets.oneesan,
                mood: ui.mood,
                gazeOffset: gazeOffset,
                speechLevel: ui.speechLevel,
                isBeingPetted: ui.isBeingPetted,
                petFocalPoint: _petFocalPoint,
              ),
              FaceStyle.dogRive => RiveFaceView(
                key: const ValueKey(FaceStyle.dogRive),
                assetPath: 'assets/rive/dog_face.riv',
                mood: ui.mood,
                gazeOffset: gazeOffset,
                speechLevel: ui.speechLevel,
                isBeingPetted: ui.isBeingPetted,
                fallbackBuilder: (_) => DogFaceView(
                  mood: ui.mood,
                  gazeX: gazeX,
                  gazeY: gazeY,
                  speechLevel: ui.speechLevel,
                  isBeingPetted: ui.isBeingPetted,
                  petFocalPoint: _petFocalPoint,
                ),
              ),
              FaceStyle.dogIllust => IllustratedFaceView(
                key: const ValueKey(FaceStyle.dogIllust),
                assets: IllustratedCharacterAssets.dog,
                mood: ui.mood,
                gazeOffset: gazeOffset,
                speechLevel: ui.speechLevel,
                isBeingPetted: ui.isBeingPetted,
                petFocalPoint: _petFocalPoint,
              ),
              FaceStyle.kaomojiRive => RiveFaceView(
                key: const ValueKey(FaceStyle.kaomojiRive),
                assetPath: 'assets/rive/kaomoji_face.riv',
                mood: ui.mood,
                gazeOffset: gazeOffset,
                speechLevel: ui.speechLevel,
                isBeingPetted: ui.isBeingPetted,
                fallbackBuilder: (_) => KaomojiFaceView(
                  mood: ui.mood,
                  gazeX: gazeX,
                  gazeY: gazeY,
                  speechLevel: ui.speechLevel,
                  isBeingPetted: ui.isBeingPetted,
                ),
              ),
            },
          ),

          // おひるねモード時の OLED 保護自動減光ベール
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedOpacity(
                key: const Key('oled_sleep_dimmer'),
                opacity: ui.mood == RobotMood.sleepy ? 0.56 : 0.0,
                duration: const Duration(milliseconds: 600),
                child: const ColoredBox(color: Colors.black),
              ),
            ),
          ),

          // 上部ステータスバー（控えめ表示）
          Positioned(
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
                              icon:
                                  ui.bleStatus == BleConnectionStatus.connected
                                  ? Icons.bluetooth_connected
                                  : (ui.bleStatus == BleConnectionStatus.demo
                                        ? Icons.science_outlined
                                        : Icons.bluetooth_disabled),
                              label: switch (ui.bleStatus) {
                                BleConnectionStatus.connected => 'BLE接続中',
                                BleConnectionStatus.demo => 'DEMO',
                                BleConnectionStatus.scanning => 'スキャン中',
                                BleConnectionStatus.connecting => '接続中',
                                BleConnectionStatus.disconnected => '未接続',
                              },
                              color:
                                  ui.bleStatus == BleConnectionStatus.connected
                                  ? Colors.green
                                  : (ui.bleStatus == BleConnectionStatus.demo
                                        ? Colors.teal
                                        : Colors.orange),
                            ),
                            const SizedBox(width: 8),
                            _StatusPill(
                              icon: Icons.sensors,
                              label: ui.telemetry.isCliffBlocked
                                  ? '段差! F:${ui.telemetry.frontDisplay} '
                                        'R:${ui.telemetry.rearDisplay}'
                                  : 'F:${ui.telemetry.frontDisplay}  '
                                        'R:${ui.telemetry.rearDisplay}',
                              color:
                                  (ui.telemetry.isFrontBlocked ||
                                      ui.telemetry.isRearBlocked ||
                                      ui.telemetry.isCliffBlocked)
                                  ? Colors.red
                                  : Colors.black54,
                            ),
                            const SizedBox(width: 8),
                            _StatusPill(
                              icon: ui.face.hasRearLidarDepth
                                  ? Icons.view_in_ar
                                  : (ui.face.dualCameraActive
                                        ? Icons.cameraswitch
                                        : Icons.camera_alt_outlined),
                              label: ui.face.hasRearLidarDepth
                                  ? (ui.face.dualCameraActive
                                        ? '2眼・LiDAR ${ui.face.rearLidarDisplay}'
                                        : 'LiDAR ${ui.face.rearLidarDisplay}')
                                  : (ui.face.dualCameraActive ? '前後2眼' : '単眼'),
                              color: ui.face.hasRearLidarDepth
                                  ? Colors.deepPurple
                                  : (ui.face.dualCameraActive
                                        ? Colors.indigo
                                        : Colors.black54),
                            ),
                          ],
                        ),
                        const SizedBox(width: 8),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (ui.spatial.isActive) ...[
                              _StatusPill(
                                icon: Icons.explore,
                                label: ui.spatial.lidarMeshActive
                                    ? 'SLAM・LiDAR'
                                    : 'SLAM',
                                color: ui.spatial.isNavigating
                                    ? Colors.teal
                                    : Colors.deepPurple,
                              ),
                              const SizedBox(width: 6),
                            ],
                            if (ui.followMode != FollowMode.off) ...[
                              _StatusPill(
                                icon: ui.isSearchingTarget
                                    ? Icons.radar
                                    : Icons.directions_walk,
                                label: ui.isSearchingTarget
                                    ? '探索中'
                                    : (ui.followMode == FollowMode.person
                                          ? '後ろ追従'
                                          : '顔追従'),
                                color: ui.isSearchingTarget
                                    ? Colors.amber
                                    : Colors.blue,
                              ),
                              const SizedBox(width: 6),
                            ],
                            if (ThermalPolicy.forLevel(
                              ui.thermalLevel,
                            ).showThermalPill) ...[
                              _StatusPill(
                                icon: Icons.thermostat,
                                label:
                                    ui.thermalLevel ==
                                        DeviceThermalLevel.critical
                                    ? '冷却中'
                                    : '高温制限',
                                color:
                                    ui.thermalLevel ==
                                        DeviceThermalLevel.critical
                                    ? Colors.red.shade700
                                    : Colors.deepOrange,
                              ),
                              const SizedBox(width: 6),
                            ],
                            if (ui.liveConnected)
                              const _StatusPill(
                                icon: Icons.graphic_eq,
                                label: 'LIVE',
                                color: Colors.deepOrange,
                              )
                            else if (ui.wakeWordListening)
                              _StatusPill(
                                icon: Icons.hearing,
                                label: '待機「$wakeWord」',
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
          ),

          // 会話字幕・ステータスバナー（下部）
          Positioned(
            left: 16,
            right: 140,
            bottom: 14,
            child: SafeArea(
              top: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (ui.userTranscript.isNotEmpty)
                    _TranscriptBubble(text: '👤 ${ui.userTranscript}'),
                  if (ui.aiTranscript.isNotEmpty)
                    _TranscriptBubble(
                      text:
                          '${ui.settings.faceStyle.profile.avatarEmoji} '
                          '${ui.aiTranscript}',
                    ),
                  if (showBanner) _TranscriptBubble(text: ui.statusBanner),
                ],
              ),
            ),
          ),

          // 右下コントロール群（顔切替 / パネル表示 / 設定 / 緊急停止）
          Positioned(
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
                    child: Icon(switch (ui.settings.faceStyle) {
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
                    onPressed: () =>
                        setState(() => _showOverlay = !_showOverlay),
                    child: Icon(_showOverlay ? Icons.close : Icons.tune),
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
          ),

          // 空間探索モード時のみ表示する 2D 占有マップオーバーレイ
          if (ui.spatial.isActive)
            Positioned(
              right: 16,
              top: 48,
              child: SafeArea(
                child: SpatialMapOverlay(
                  spatial: ui.spatial,
                  onNavigateToPoint: (x, z) =>
                      unawaited(ctrl.navigateToWorldPoint(x, z)),
                  onReturnHome: () => unawaited(ctrl.returnHome()),
                  onClose: () => unawaited(ctrl.stopSpatialExploration()),
                ),
              ),
            ),

          // 操作・テストオーバーレイパネル
          if (_showOverlay)
            Positioned(
              left: 16,
              bottom: 66,
              child: _ControlDrawer(ui: ui, ctrl: ctrl),
            ),
        ],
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

class const _ControlDrawer({
  required final RobotUiState ui,
  required final RobotController ctrl,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(16),
      ),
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
                    selected: ui.followMode == FollowMode.person,
                    onSelected: (v) => unawaited(
                      ctrl.setFollowMode(
                        v ? FollowMode.person : FollowMode.off,
                      ),
                    ),
                  ),
                  ChoiceChip(
                    label: const Text('顔追従'),
                    selected: ui.followMode == FollowMode.face,
                    onSelected: (v) => unawaited(
                      ctrl.setFollowMode(v ? FollowMode.face : FollowMode.off),
                    ),
                  ),
                  ChoiceChip(
                    label: const Text('空間探索 (SLAM)'),
                    selected: ui.spatial.isActive,
                    onSelected: (v) => unawaited(
                      v
                          ? ctrl.startSpatialExploration()
                          : ctrl.stopSpatialExploration(),
                    ),
                  ),
                  if (ui.spatial.isActive) ...[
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
                    selected: ui.cameraMode == CameraCaptureMode.dualComposite,
                    onSelected: (_) => unawaited(
                      ctrl.setCameraMode(CameraCaptureMode.dualComposite),
                    ),
                  ),
                  ChoiceChip(
                    label: const Text('前面'),
                    selected: ui.cameraMode == CameraCaptureMode.frontOnly,
                    onSelected: (_) => unawaited(
                      ctrl.setCameraMode(CameraCaptureMode.frontOnly),
                    ),
                  ),
                  ChoiceChip(
                    label: const Text('背面0.5x'),
                    selected: ui.cameraMode == CameraCaptureMode.rearUltraWide,
                    onSelected: (_) => unawaited(
                      ctrl.setCameraMode(CameraCaptureMode.rearUltraWide),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Motor L:${ui.leftMotorPct}%  R:${ui.rightMotorPct}%',
                style: const TextStyle(color: Colors.white70, fontSize: 12),
              ),
            ],
          ),
        ],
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
