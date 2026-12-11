import 'dart:math' as math;

import 'package:ai_bot_app/domain/spatial_map.dart';
import 'package:material_ui/material_ui.dart';

/// 探索モード時のみ右上に表示する RoBart 流 2D 占有格子マップ＋タップ移動ウィジェット。
class const SpatialMapOverlay({
  required final SpatialNavigationState spatial,
  required final void Function(double xM, double zM) onNavigateToPoint,
  required final VoidCallback onReturnHome,
  required final VoidCallback onClose,
  super.key,
}) extends StatelessWidget {
  static const double _mapSize = 152;

  @override
  Widget build(BuildContext context) {
    final trackColor = switch (spatial.pose.trackingState) {
      SpatialTrackingState.normal => Colors.greenAccent,
      SpatialTrackingState.limited => Colors.amberAccent,
      SpatialTrackingState.notAvailable => Colors.redAccent,
    };

    return Container(
      width: _mapSize + 16,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white24),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: trackColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  spatial.isDemoSimulated
                      ? 'デモ SLAM'
                      : (spatial.lidarMeshActive ? 'LiDAR SLAM' : 'ARKit SLAM'),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              GestureDetector(
                key: const Key('spatial_return_home_btn'),
                onTap: onReturnHome,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.teal.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Text(
                    '帰還',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              GestureDetector(
                key: const Key('spatial_close_btn'),
                onTap: onClose,
                child: const Padding(
                  padding: EdgeInsets.all(2),
                  child: Icon(Icons.close, size: 15, color: Colors.white70),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SpatialMapCanvas(
              canvasKey: const Key('spatial_minimap_canvas'),
              spatial: spatial,
              size: _mapSize,
              onNavigateToPoint: onNavigateToPoint,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            spatial.isNavigating
                ? 'A* 自律移動中 (${spatial.plannedPath.length}点)'
                : 'マップタップ / 音声で移動先を指定',
            style: const TextStyle(color: Colors.white70, fontSize: 10),
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

/// 再利用可能なインタラクティブ 2D 占有格子マップ描画・タップ移動キャンバス。
class const SpatialMapCanvas({
  required final SpatialNavigationState spatial,
  required final double size,
  required final void Function(double xM, double zM) onNavigateToPoint,
  final Key? canvasKey,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final grid = spatial.grid ?? OccupancyGrid.empty();
    return GestureDetector(
      key: canvasKey,
      onTapDown: (details) {
        final gx = (details.localPosition.dx / size) * grid.width;
        final gz = (details.localPosition.dy / size) * grid.height;
        final world = grid.gridToWorld(
          gx.floor().clamp(0, grid.width - 1),
          gz.floor().clamp(0, grid.height - 1),
        );
        onNavigateToPoint(world.x, world.z);
      },
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _SpatialGridPainter(
            grid: grid,
            spatial: spatial,
          ),
        ),
      ),
    );
  }
}

class const _SpatialGridPainter({
  required final OccupancyGrid grid,
  required final SpatialNavigationState spatial,
}) extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final bgPaint = Paint()..color = const Color(0xFF121722);
    canvas.drawRect(Offset.zero & size, bgPaint);

    final cellW = size.width / grid.width;
    final cellH = size.height / grid.height;
    final freePaint = Paint()..color = const Color(0xFF214A56);
    final occPaint = Paint()..color = const Color(0xFFE05247);

    for (var gz = 0; gz < grid.height; gz++) {
      for (var gx = 0; gx < grid.width; gx++) {
        final v = grid.cellAt(gx, gz);
        if (v == OccupancyGrid.cellUnknown) {
          continue;
        }
        final rect = Rect.fromLTWH(
          gx * cellW,
          gz * cellH,
          cellW + 0.3,
          cellH + 0.3,
        );
        canvas.drawRect(
          rect,
          v == OccupancyGrid.cellOccupied ? occPaint : freePaint,
        );
      }
    }

    Offset worldToPx(double x, double z) {
      final gx = (x - grid.originX) / grid.cellSizeM;
      final gz = (z - grid.originZ) / grid.cellSizeM;
      return Offset(gx * cellW, gz * cellH);
    }

    // ホーム原点 (0, 0)
    final homePt = worldToPx(0, 0);
    canvas.drawCircle(
      homePt,
      4.5,
      Paint()..color = Colors.amber.withValues(alpha: 0.9),
    );

    // 候補ウェイポイント [1], [2]...
    for (final wp in spatial.candidateWaypoints) {
      final pt = worldToPx(wp.x, wp.z);
      canvas.drawCircle(
        pt,
        6.5,
        Paint()..color = Colors.teal.withValues(alpha: 0.92),
      );
      final tp = TextPainter(
        text: TextSpan(
          text: '${wp.id}',
          style: const TextStyle(
            color: Colors.white,
            fontSize: 8,
            fontWeight: FontWeight.bold,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, pt - Offset(tp.width / 2, tp.height / 2));
    }

    // A* 計画経路
    if (spatial.plannedPath.isNotEmpty) {
      final pathPaint = Paint()
        ..color = Colors.cyanAccent
        ..strokeWidth = 2.0
        ..style = PaintingStyle.stroke;
      final p = Path()
        ..moveTo(
          worldToPx(spatial.pose.x, spatial.pose.z).dx,
          worldToPx(spatial.pose.x, spatial.pose.z).dy,
        );
      for (final node in spatial.plannedPath) {
        final pt = worldToPx(node.x, node.z);
        p.lineTo(pt.dx, pt.dy);
      }
      canvas.drawPath(p, pathPaint);
    }

    // アクティブゴール
    final goal = spatial.activeGoal;
    if (goal != null) {
      final gPt = worldToPx(goal.x, goal.z);
      canvas.drawCircle(
        gPt,
        4.5,
        Paint()
          ..color = Colors.cyanAccent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }

    // ロボット現在位置 & 背面 LiDAR 進行方向矢印
    final botPt = worldToPx(spatial.pose.x, spatial.pose.z);
    final rearDir = Offset(
      math.sin(spatial.pose.rearYawRad),
      -math.cos(spatial.pose.rearYawRad),
    );
    canvas
      ..drawLine(
        botPt,
        botPt + rearDir * 10,
        Paint()
          ..color = Colors.white
          ..strokeWidth = 2.2,
      )
      ..drawCircle(botPt, 4, Paint()..color = Colors.lightBlueAccent);
  }

  @override
  bool shouldRepaint(_SpatialGridPainter oldDelegate) =>
      oldDelegate.grid != grid || oldDelegate.spatial != spatial;
}
