import 'dart:async';
import 'dart:math' as math;

import 'package:ai_bot_app/application/robot_controller.dart';
import 'package:ai_bot_app/data/dual_camera_service.dart';
import 'package:ai_bot_app/domain/robot_state.dart';
import 'package:ai_bot_app/ui/widgets/spatial_map_overlay.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// JPEG/PNG バイト列のヘッダから実画像のアスペクト比（width / height）を取得する。
@visibleForTesting
double? extractImageAspectRatio(Uint8List bytes) {
  // PNG IHDR
  if (bytes.length >= 24 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47 &&
      bytes[4] == 0x0D &&
      bytes[5] == 0x0A &&
      bytes[6] == 0x1A &&
      bytes[7] == 0x0A) {
    final bd = ByteData.sublistView(bytes);
    final w = bd.getUint32(16);
    final h = bd.getUint32(20);
    if (w > 0 && h > 0) {
      return w / h;
    }
    return null;
  }

  // JPEG SOF0..SOF15
  if (bytes.length >= 4 && bytes[0] == 0xFF && bytes[1] == 0xD8) {
    var i = 2;
    while (i + 3 < bytes.length) {
      if (bytes[i] != 0xFF) {
        i++;
        continue;
      }
      while (i < bytes.length && bytes[i] == 0xFF) {
        i++;
      }
      if (i >= bytes.length) {
        break;
      }
      final marker = bytes[i];
      i++;
      if (marker == 0xD9 || marker == 0xDA) {
        break;
      }
      if (marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7)) {
        continue;
      }
      if (i + 1 >= bytes.length) {
        break;
      }
      final segLen = (bytes[i] << 8) | bytes[i + 1];
      if (segLen < 2 || i + segLen > bytes.length) {
        break;
      }
      final isSof =
          marker >= 0xC0 &&
          marker <= 0xCF &&
          marker != 0xC4 &&
          marker != 0xC8 &&
          marker != 0xCC;
      if (isSof && segLen >= 7) {
        final h = (bytes[i + 3] << 8) | bytes[i + 4];
        final w = (bytes[i + 5] << 8) | bytes[i + 6];
        if (w > 0 && h > 0) {
          return w / h;
        }
        return null;
      }
      i += segLen;
    }
  }
  return null;
}

/// 確認したい時だけ開く、カメラ・Vision 検出枠・LiDAR 深度ヒートマップ・空間マップの可視化モニター。
class const VisionMonitorScreen({super.key}) extends ConsumerStatefulWidget {
  @override
  ConsumerState<VisionMonitorScreen> createState() =>
      _VisionMonitorScreenState();
}

class _VisionMonitorScreenState() extends ConsumerState<VisionMonitorScreen> {
  static int _activeMonitorCount = 0;

  Timer? _pollTimer;
  late final DualCameraService _camera;
  bool _capturing = false;
  bool _showHeatmap = true;
  bool _telephotoLoading = false;

  Uint8List? _cameraBytes;
  double? _cameraAspectRatio;
  Uint8List? _heatmapBytes;
  Uint8List? _telephotoBytes;
  String? _telephotoLabel;

  @override
  void initState() {
    super.initState();
    _activeMonitorCount++;
    _camera = ref.read(dualCameraServiceProvider);
    unawaited(_camera.setDepthHeatmapEnabled(enabled: true));
    unawaited(_refreshFrames());
    _pollTimer = Timer.periodic(
      const Duration(milliseconds: 220),
      (_) => unawaited(_refreshFrames()),
    );
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _activeMonitorCount = math.max(0, _activeMonitorCount - 1);
    if (_activeMonitorCount == 0) {
      unawaited(_camera.setDepthHeatmapEnabled(enabled: false));
    }
    super.dispose();
  }

  Future<void> _refreshFrames() async {
    if (_capturing || !mounted) {
      return;
    }
    _capturing = true;
    try {
      final ui = ref.read(robotControllerProvider);
      final clearCameraForDemo =
          ui.spatial.isActive && ui.spatial.isDemoSimulated;
      Uint8List? camFrame;
      Uint8List? heatFrame;
      if (ui.spatial.isActive && !ui.spatial.isDemoSimulated) {
        final spatial = ref.read(arkitSpatialServiceProvider);
        camFrame = await spatial.captureAnnotatedJpeg(
          waypoints: ui.spatial.candidateWaypoints,
        );
      } else if (!clearCameraForDemo) {
        camFrame = await _camera.captureJpeg(
          mode: ui.cameraMode,
          maxWidth: 640,
          quality: 0.65,
        );
        if (_showHeatmap &&
            (ui.face.lidarActive || ui.face.frontTrueDepthActive)) {
          heatFrame = await _camera.captureDepthHeatmapJpeg();
        }
      }
      if (!mounted) {
        return;
      }
      setState(() {
        if (clearCameraForDemo) {
          _cameraBytes = null;
          _cameraAspectRatio = null;
        } else if (camFrame != null) {
          _cameraBytes = camFrame;
          _cameraAspectRatio =
              extractImageAspectRatio(camFrame) ?? _cameraAspectRatio;
        }
        if (heatFrame != null) {
          _heatmapBytes = heatFrame;
        }
      });
    } finally {
      _capturing = false;
    }
  }

  Future<void> _runTelephotoTest() async {
    if (_telephotoLoading || !mounted) {
      return;
    }
    setState(() => _telephotoLoading = true);
    try {
      final res = await ref
          .read(robotControllerProvider.notifier)
          .captureInspectDetailPreview();
      if (!mounted) {
        return;
      }
      setState(() {
        if (res != null) {
          _telephotoBytes = res.jpeg;
          _telephotoLabel = switch (res.source) {
            'telephoto_2x' => '2x 光学望遠',
            'arkit_spatial' => 'ARKit 空間高精細',
            _ => '2x デジタル拡大',
          };
        }
      });
    } finally {
      if (mounted) {
        setState(() => _telephotoLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final spatialActive = ref.watch(
      robotControllerProvider.select((u) => u.spatial.isActive),
    );
    final ctrl = ref.read(robotControllerProvider.notifier);

    return Scaffold(
      backgroundColor: const Color(0xFF0E121B),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            children: [
              _buildHeader(),
              const SizedBox(height: 8),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      flex: 3,
                      child: _buildCameraPane(),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: spatialActive
                          ? _buildSpatialPane(ctrl)
                          : _buildDepthTelemetryPane(ctrl),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Consumer(
      builder: (context, ref, _) {
        final hdr = ref.watch(
          robotControllerProvider.select(
            (ui) => (
              spatialActive: ui.spatial.isActive,
              lidarMeshActive: ui.spatial.lidarMeshActive,
              hasRearLidarDepth: ui.face.hasRearLidarDepth,
              rearLidarDisplay: ui.face.rearLidarDisplay,
              hasFrontTrueDepth: ui.face.hasFrontTrueDepth,
              frontDepthDisplay: ui.face.frontDepthDisplay,
              dualCameraActive: ui.face.dualCameraActive,
              thermalName: ui.thermalLevel.name,
            ),
          ),
        );
        final sensorLabel = hdr.spatialActive
            ? (hdr.lidarMeshActive ? 'ARKit LiDAR SLAM' : 'ARKit SLAM')
            : (hdr.hasRearLidarDepth
                  ? '2眼 + 背面LiDAR ${hdr.rearLidarDisplay}'
                  : (hdr.hasFrontTrueDepth
                        ? '前面 TrueDepth ${hdr.frontDepthDisplay}'
                        : (hdr.dualCameraActive ? '前後2眼' : '単眼')));

        return Row(
          children: [
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    const Icon(
                      Icons.visibility,
                      color: Colors.cyanAccent,
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    const Text(
                      'ビジョン ＆ LiDAR モニター',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(width: 10),
                    _MiniBadge(
                      label: sensorLabel,
                      color: Colors.indigo,
                    ),
                    const SizedBox(width: 6),
                    _MiniBadge(
                      label: 'Thermal: ${hdr.thermalName}',
                      color: switch (hdr.thermalName) {
                        'critical' => Colors.red.shade700,
                        'serious' => Colors.orange.shade800,
                        _ => Colors.white24,
                      },
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 4),
            IconButton(
              key: const Key('monitor_close_btn'),
              tooltip: '閉じる',
              color: Colors.white,
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.close),
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        );
      },
    );
  }

  Widget _buildCameraPane() {
    return Consumer(
      builder: (context, ref, _) {
        final cam = ref.watch(
          robotControllerProvider.select(
            (ui) => (
              spatialActive: ui.spatial.isActive,
              isDemoSimulated: ui.spatial.isDemoSimulated,
              face: ui.face,
              cameraMode: ui.cameraMode,
            ),
          ),
        );
        final fallbackAspect =
            (!cam.spatialActive &&
                cam.face.dualCameraActive &&
                cam.cameraMode == CameraCaptureMode.dualComposite)
            ? 8.0 / 3.0
            : 4.0 / 3.0;
        final effectiveAspect = _cameraAspectRatio ?? fallbackAspect;

        return Container(
          decoration: BoxDecoration(
            color: const Color(0xFF151B28),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.white24),
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Center(
                child: AspectRatio(
                  aspectRatio: effectiveAspect,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (_cameraBytes != null)
                        Image.memory(
                          _cameraBytes!,
                          gaplessPlayback: true,
                          fit: BoxFit.fill,
                        ),
                      if (!cam.spatialActive)
                        IgnorePointer(
                          child: CustomPaint(
                            key: const Key('vision_overlay_paint'),
                            painter: VisionOverlayPainter(
                              face: cam.face,
                              cameraMode: cam.cameraMode,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (_cameraBytes == null)
                Center(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      cam.isDemoSimulated
                          ? 'デモ空間探索中（右の占有マップをタップして走行テスト可）'
                          : 'カメラ映像を取得中...\n（実機またはデモでセンサーを確認できます）',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white60,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ),
              if (_telephotoBytes != null)
                Positioned(
                  right: 8,
                  top: 8,
                  child: Container(
                    width: 136,
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.84),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.cyanAccent),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                _telephotoLabel ?? '2x 望遠',
                                style: const TextStyle(
                                  color: Colors.cyanAccent,
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            GestureDetector(
                              onTap: () =>
                                  setState(() => _telephotoBytes = null),
                              child: const Icon(
                                Icons.close,
                                size: 13,
                                color: Colors.white70,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: Image.memory(
                            _telephotoBytes!,
                            height: 74,
                            fit: BoxFit.cover,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildSpatialPane(RobotController ctrl) {
    return Consumer(
      builder: (context, ref, _) {
        final spatial = ref.watch(
          robotControllerProvider.select((ui) => ui.spatial),
        );
        final pose = spatial.pose;
        final yawDeg = (pose.rearYawRad * 180.0 / math.pi).round();

        return Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: const Color(0xFF151B28),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.white24),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      '空間マップ (タップで A* 移動)',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  Text(
                    'Anchor:${spatial.meshAnchorCount}',
                    style: const TextStyle(color: Colors.white70, fontSize: 11),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Expanded(
                child: Center(
                  child: FittedBox(
                    child: SpatialMapCanvas(
                      canvasKey: const Key('monitor_spatial_canvas'),
                      spatial: spatial,
                      size: 184,
                      onNavigateToPoint: (x, z) =>
                          unawaited(ctrl.navigateToWorldPoint(x, z)),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'X:${pose.x.toStringAsFixed(2)}m  '
                'Z:${pose.z.toStringAsFixed(2)}m  '
                'Yaw:$yawDeg° (${pose.trackingState.name})',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white70, fontSize: 11),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.tonal(
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      onPressed: () => unawaited(ctrl.returnHome()),
                      child: const FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text('ホーム帰還'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      onPressed: () => unawaited(ctrl.stopSpatialExploration()),
                      child: const FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text('探索終了'),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildDepthTelemetryPane(RobotController ctrl) {
    String fmtMm(int mm) =>
        (mm > 0 && mm < 5000) ? '${(mm / 10).round()}cm' : '--';

    return Consumer(
      builder: (context, ref, _) {
        final face = ref.watch(robotControllerProvider.select((ui) => ui.face));
        return Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: const Color(0xFF151B28),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.white24),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      '深度＆センサー診断',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  FilterChip(
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    label: const Text(
                      'ヒートマップ',
                      style: TextStyle(fontSize: 11),
                    ),
                    selected: _showHeatmap,
                    onSelected: (v) {
                      setState(() => _showHeatmap = v);
                      unawaited(_camera.setDepthHeatmapEnabled(enabled: v));
                    },
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_showHeatmap)
                        SizedBox(
                          height: 96,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: ColoredBox(
                              color: const Color(0xFF0E121B),
                              child: _heatmapBytes != null
                                  ? Image.memory(
                                      _heatmapBytes!,
                                      gaplessPlayback: true,
                                      fit: BoxFit.contain,
                                    )
                                  : const Center(
                                      child: Text(
                                        'LiDAR / TrueDepth 深度待機中...',
                                        style: TextStyle(
                                          color: Colors.white60,
                                          fontSize: 11,
                                        ),
                                      ),
                                    ),
                            ),
                          ),
                        ),
                      const SizedBox(height: 6),
                      Consumer(
                        builder: (context, ref, _) {
                          final tof = ref.watch(
                            robotControllerProvider.select(
                              (ui) => (
                                front: ui.telemetry.frontDisplay,
                                rear: ui.telemetry.rearDisplay,
                                cliffFront: ui.telemetry.cliffFrontDisplay,
                                cliffRear: ui.telemetry.cliffRearDisplay,
                              ),
                            ),
                          );
                          return Text(
                            'ESP32 ToF  F:${tof.front}  R:${tof.rear}  '
                            'CF:${tof.cliffFront}  CR:${tof.cliffRear}',
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 11,
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '背面 LiDAR  L:${fmtMm(face.rearDepthLeftMm)}  '
                        'C:${fmtMm(face.rearDepthCenterMm)}  '
                        'R:${fmtMm(face.rearDepthRightMm)}',
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 11,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '前面 TrueDepth:${face.frontDepthDisplay}  '
                        '笑顔:${(face.smileScore * 100).round()}%  '
                        '目線:${face.isLookingAtRobot ? "◎" : "-"}',
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.tonal(
                      key: const Key('monitor_start_slam_btn'),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      onPressed: () =>
                          unawaited(ctrl.startSpatialExploration()),
                      child: const FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text('空間探索開始'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton(
                      key: const Key('monitor_telephoto_btn'),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      onPressed: _telephotoLoading ? null : _runTelephotoTest,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(_telephotoLoading ? '撮影中...' : '2x 望遠テスト'),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class const _MiniBadge({
  required final String label,
  required final Color color,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

@visibleForTesting
class const VisionOverlayPainter({
  required final FaceDetectionResult face,
  required final CameraCaptureMode cameraMode,
}) extends CustomPainter {
  bool get shouldDrawFrontOverlay =>
      face.sourceIsFront && cameraMode != CameraCaptureMode.rearUltraWide;

  @override
  void paint(Canvas canvas, Size size) {
    final hasLeftFront =
        face.dualCameraActive && cameraMode == CameraCaptureMode.dualComposite;
    final frontRegion = hasLeftFront
        ? Rect.fromLTWH(0, 0, size.width * 0.5, size.height)
        : Offset.zero & size;

    if (face.detected && shouldDrawFrontOverlay) {
      final w = face.width * frontRegion.width;
      final h = face.height * frontRegion.height;
      final cx = frontRegion.left + face.centerX * frontRegion.width;
      final cy = frontRegion.top + face.centerY * frontRegion.height;
      final rect = Rect.fromCenter(center: Offset(cx, cy), width: w, height: h);
      canvas.drawRect(
        rect,
        Paint()
          ..color = face.isSmiling ? Colors.amberAccent : Colors.greenAccent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }

    if (face.personDetected && shouldDrawFrontOverlay) {
      final w = face.personWidth * frontRegion.width;
      final h = face.personHeight * frontRegion.height;
      final cx = frontRegion.left + face.personCenterX * frontRegion.width;
      final cy = frontRegion.top + face.personCenterY * frontRegion.height;
      final rect = Rect.fromCenter(center: Offset(cx, cy), width: w, height: h);
      canvas.drawRect(
        rect,
        Paint()
          ..color = Colors.cyanAccent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6,
      );
    }

    if (face.hasRearLidarDepth && cameraMode != CameraCaptureMode.frontOnly) {
      final rearRegion = hasLeftFront
          ? Rect.fromLTWH(size.width * 0.5, 0, size.width * 0.5, size.height)
          : Offset.zero & size;
      final third = rearRegion.width / 3;
      final zones = [
        face.rearDepthLeftMm,
        face.rearDepthCenterMm,
        face.rearDepthRightMm,
      ];
      for (var i = 0; i < 3; i++) {
        final mm = zones[i];
        if (mm <= 0 || mm >= 5000) {
          continue;
        }
        final color = mm < 300
            ? Colors.red
            : (mm < 600 ? Colors.orange : Colors.tealAccent);
        canvas.drawRect(
          Rect.fromLTWH(
            rearRegion.left + i * third + 2,
            rearRegion.bottom - 8,
            third - 4,
            5,
          ),
          Paint()..color = color.withValues(alpha: 0.85),
        );
      }
    }
  }

  @override
  bool shouldRepaint(VisionOverlayPainter oldDelegate) =>
      oldDelegate.face != face || oldDelegate.cameraMode != cameraMode;
}
