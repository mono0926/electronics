import 'dart:math' as math;

import 'package:ai_bot_app/domain/motion_controller.dart';
import 'package:ai_bot_app/domain/spatial_map.dart';

/// 1 経由点への P 制御追従出力結果。
class const WaypointDriveResult({
  required final MotorCommand command,
  required final bool arrived,
  required final double distanceM,
  required final double headingErrorDeg,
}) {
  const new idle({
    double distanceM = 0,
    double headingErrorDeg = 0,
  }) : this(
         command: MotorCommand.stop,
         arrived: true,
         distanceM: distanceM,
         headingErrorDeg: headingErrorDeg,
       );
}

/// A* 経路計画と 6-DoF 姿勢ベースの P 制御経由点追従ロジック。
class const PathPlanner._() {
  static double normalizeAngleRad(double rad) =>
      OccupancyGrid.normalizeAngleRad(rad);

  /// ARKit XZ 平面上のベクトル `(dx, dz)` に対応する方位角 rad (-Z=0, +X=+pi/2) を返す。
  static double headingRadForDelta(double dx, double dz) => math.atan2(dx, -dz);

  /// 占有格子マップ上で障害物を膨張考慮した 8 近傍 A* 経路を探索し、見通し平滑化して返す。
  static List<SpatialPoint> findPath(
    OccupancyGrid grid, {
    required SpatialPoint start,
    required SpatialPoint goal,
    double robotRadiusM = 0.14,
  }) {
    final safe = grid.inflateObstacles(robotRadiusM: robotRadiusM);
    final rawStartCell = safe.worldToGrid(start.x, start.z);
    if (!safe.inBounds(rawStartCell.gx, rawStartCell.gz)) {
      return const [];
    }
    final startCell = _nearestWalkableCell(safe, rawStartCell, maxRadius: 3);
    if (startCell == null) {
      return const [];
    }
    final rawGoalCell = safe.worldToGrid(goal.x, goal.z);
    final goalCell = _nearestWalkableCell(safe, rawGoalCell, maxRadius: 3);
    if (goalCell == null) {
      return const [];
    }

    if (startCell.gx == goalCell.gx && startCell.gz == goalCell.gz) {
      return [
        goalCell.gx == rawGoalCell.gx && goalCell.gz == rawGoalCell.gz
            ? goal
            : safe.gridToWorld(goalCell.gx, goalCell.gz),
      ];
    }

    final total = safe.width * safe.height;
    final gScore = List<double>.filled(total, double.infinity);
    final cameFrom = List<int>.filled(total, -1);
    final closed = List<bool>.filled(total, false);

    final startIdx = startCell.gz * safe.width + startCell.gx;
    final goalIdx = goalCell.gz * safe.width + goalCell.gx;
    gScore[startIdx] = 0.0;

    final open = _MinHeap()
      ..push(
        _HeapNode(startIdx, _octile(startCell.gx, startCell.gz, goalCell)),
      );

    const dirs = <(int dx, int dz, double stepCost)>[
      (1, 0, 1.0),
      (-1, 0, 1.0),
      (0, 1, 1.0),
      (0, -1, 1.0),
      (1, 1, 1.41421356),
      (1, -1, 1.41421356),
      (-1, 1, 1.41421356),
      (-1, -1, 1.41421356),
    ];

    var expanded = 0;
    var found = false;
    while (open.isNotEmpty && expanded < 6400) {
      final current = open.pop();
      final currIdx = current.index;
      if (closed[currIdx]) {
        continue;
      }
      if (currIdx == goalIdx) {
        found = true;
        break;
      }
      closed[currIdx] = true;
      expanded++;

      final cx = currIdx % safe.width;
      final cz = currIdx ~/ safe.width;

      for (final (dx, dz, stepCost) in dirs) {
        final nx = cx + dx;
        final nz = cz + dz;
        if (!safe.inBounds(nx, nz)) {
          continue;
        }
        final nIdx = nz * safe.width + nx;
        if (closed[nIdx]) {
          continue;
        }
        final cellVal = safe.cellAt(nx, nz);
        if (cellVal == OccupancyGrid.cellOccupied) {
          continue;
        }
        // 斜め移動時の障害物コーナーすり抜けを禁止
        if (dx != 0 && dz != 0) {
          if (safe.cellAt(cx + dx, cz) == OccupancyGrid.cellOccupied ||
              safe.cellAt(cx, cz + dz) == OccupancyGrid.cellOccupied) {
            continue;
          }
        }
        // 未知領域は通行可能扱いより高コストにして既知フリー空間を優先
        final terrainMult = cellVal == OccupancyGrid.cellUnknown ? 2.4 : 1.0;
        final proximityCost = _obstacleProximityPenalty(safe, nx, nz);
        final tentative =
            gScore[currIdx] + stepCost * terrainMult + proximityCost;
        if (tentative < gScore[nIdx]) {
          cameFrom[nIdx] = currIdx;
          gScore[nIdx] = tentative;
          final f = tentative + _octile(nx, nz, goalCell);
          open.push(_HeapNode(nIdx, f));
        }
      }
    }

    if (!found) {
      return const [];
    }

    final rawPts = <SpatialPoint>[];
    var trace = goalIdx;
    while (trace != -1 && trace != startIdx) {
      final gx = trace % safe.width;
      final gz = trace ~/ safe.width;
      rawPts.add(safe.gridToWorld(gx, gz));
      trace = cameFrom[trace];
    }
    if (rawPts.isEmpty) {
      return const [];
    }
    final forwardPts = rawPts.reversed.toList();
    // 元のゴール座標が安全セル内なら最終点として採用
    if (goalCell.gx == rawGoalCell.gx && goalCell.gz == rawGoalCell.gz) {
      forwardPts[forwardPts.length - 1] = goal;
    }
    return _smoothPath(safe, start, forwardPts);
  }

  /// 現在の 6-DoF 姿勢と目標経由点から左右モーター指令（後ろ向き LiDAR 主体対応）を算出する。
  static WaypointDriveResult computeWaypointDriveCommand({
    required SpatialPose pose,
    required SpatialPoint target,
    required int maxSpeedPct,
    bool driveRearFirst = true,
    int frontDistanceMm = 0xFFFF,
    int rearDistanceMm = 0xFFFF,
    int rearLeftMm = 0xFFFF,
    int rearCenterMm = 0xFFFF,
    int rearRightMm = 0xFFFF,
    bool? leadingSensorHealthy,
    double arrivalToleranceM = 0.12,
  }) {
    final dx = target.x - pose.x;
    final dz = target.z - pose.z;
    final distM = math.sqrt(dx * dx + dz * dz);
    if (distM <= arrivalToleranceM) {
      return WaypointDriveResult(
        command: MotorCommand.stop,
        arrived: true,
        distanceM: distM,
        headingErrorDeg: 0,
      );
    }

    final activeYaw = driveRearFirst ? pose.rearYawRad : pose.frontYawRad;
    final desiredYaw = headingRadForDelta(dx, dz);
    final headingErrRad = normalizeAngleRad(desiredYaw - activeYaw);
    final headingErrDeg = headingErrRad * 180.0 / math.pi;

    // 方位誤差 35° 超はその場旋回（並進しないため障害物前からの離脱転回を許可）
    if (headingErrRad.abs() > 35.0 * math.pi / 180.0) {
      final spin = MotionController.computeTurnVelocity(
        headingErrDeg,
        maxSpeedPct: maxSpeedPct,
      );
      return WaypointDriveResult(
        command: spin,
        arrived: false,
        distanceM: distM,
        headingErrorDeg: headingErrDeg,
      );
    }

    // 進行方向側の近接障害物停止ガード（並進開始前 200mm 以下・またはセンサー異常時は fail-closed 停止）
    final leadingDistMm = driveRearFirst ? rearDistanceMm : frontDistanceMm;
    if (leadingSensorHealthy == false ||
        (leadingDistMm > 0 && leadingDistMm < 200)) {
      return WaypointDriveResult(
        command: MotorCommand.stop,
        arrived: false,
        distanceM: distM,
        headingErrorDeg: headingErrDeg,
      );
    }

    final linearNorm = (distM / 0.45).clamp(0.32, 0.78);
    final alignment = math.max(0.25, math.cos(headingErrRad));
    final v = linearNorm * alignment * maxSpeedPct;
    final forwardSign = driveRearFirst ? -1.0 : 1.0;

    final reactiveBias = driveRearFirst
        ? MotionController.computeReactiveRearAvoidanceBias(
            leftMm: rearLeftMm,
            centerMm: rearCenterMm,
            rightMm: rearRightMm,
          )
        : 0;
    final turnP =
        (headingErrRad * 0.95 * maxSpeedPct * 0.55) + reactiveBias * 0.5;
    final cappedTurn = turnP.clamp(
      -maxSpeedPct * 0.45,
      maxSpeedPct * 0.45,
    );

    // 剛体 2WD: ω_cw = (v_L - v_R)/B のため前進・後退どちらでも +cappedTurn で右(時計回り)旋回
    final left = (forwardSign * v + cappedTurn).round().clamp(
      -maxSpeedPct,
      maxSpeedPct,
    );
    final right = (forwardSign * v - cappedTurn).round().clamp(
      -maxSpeedPct,
      maxSpeedPct,
    );
    return WaypointDriveResult(
      command: MotorCommand(left, right),
      arrived: false,
      distanceM: distM,
      headingErrorDeg: headingErrDeg,
    );
  }

  /// Pure Pursuit 曲線追従コントローラ：
  /// 経路ポリライン上の前方注視点（lookahead）への曲率 $\kappa = 2 \sin(\alpha) / L_d$ から
  /// 経由点ごとの一時停止を排した滑らかなカーブ走行指令を算出する。
  static WaypointDriveResult computePurePursuitCommand({
    required SpatialPose pose,
    required List<SpatialPoint> path,
    required int maxSpeedPct,
    double lookaheadM = 0.38,
    double wheelbaseM = 0.16,
    bool driveRearFirst = true,
    int frontDistanceMm = 0xFFFF,
    int rearDistanceMm = 0xFFFF,
    int rearLeftMm = 0xFFFF,
    int rearCenterMm = 0xFFFF,
    int rearRightMm = 0xFFFF,
    bool? leadingSensorHealthy,
    double arrivalToleranceM = 0.14,
  }) {
    if (path.isEmpty) {
      return const WaypointDriveResult.idle();
    }
    final finalGoal = path.last;
    final distToGoal = pose.distanceTo(finalGoal.x, finalGoal.z);
    if (distToGoal <= arrivalToleranceM) {
      return WaypointDriveResult(
        command: MotorCommand.stop,
        arrived: true,
        distanceM: distToGoal,
        headingErrorDeg: 0,
      );
    }

    // 経路ポリライン各線分と半径 lookaheadM の円の進行方向側交点を算出（頂点スキップによる角ショートカット・往復を防止）
    final lookaheadPt = _findPurePursuitLookahead(
      pose: pose,
      path: path,
      lookaheadM: lookaheadM,
    );

    final dx = lookaheadPt.x - pose.x;
    final dz = lookaheadPt.z - pose.z;
    final ld = math.max(0.12, math.sqrt(dx * dx + dz * dz));
    final activeYaw = driveRearFirst ? pose.rearYawRad : pose.frontYawRad;
    final desiredYaw = headingRadForDelta(dx, dz);
    final alpha = normalizeAngleRad(desiredYaw - activeYaw);
    final headingErrDeg = alpha * 180.0 / math.pi;

    // 大きく後ろ向き（55°超）の場合はその場旋回で向きを揃える
    if (alpha.abs() > 55.0 * math.pi / 180.0) {
      final spin = MotionController.computeTurnVelocity(
        headingErrDeg,
        maxSpeedPct: maxSpeedPct,
      );
      return WaypointDriveResult(
        command: spin,
        arrived: false,
        distanceM: distToGoal,
        headingErrorDeg: headingErrDeg,
      );
    }

    // 進行方向側の近接障害物停止ガード（fail-closed）
    final leadingDistMm = driveRearFirst ? rearDistanceMm : frontDistanceMm;
    if (leadingSensorHealthy == false ||
        (leadingDistMm > 0 && leadingDistMm < 200)) {
      return WaypointDriveResult(
        command: MotorCommand.stop,
        arrived: false,
        distanceM: distToGoal,
        headingErrorDeg: headingErrDeg,
      );
    }

    // ゴール近傍での穏やかな減速＋曲率に応じた自動コーナリング減速
    final curvature = (2.0 * math.sin(alpha)) / ld;
    final curveSlowdown = (1.0 / (1.0 + curvature.abs() * 0.25)).clamp(
      0.42,
      1.0,
    );
    final goalSlowdown = (distToGoal / 0.50).clamp(0.30, 0.82);
    final v = goalSlowdown * curveSlowdown * maxSpeedPct;
    final forwardSign = driveRearFirst ? -1.0 : 1.0;

    final reactiveBias = driveRearFirst
        ? MotionController.computeReactiveRearAvoidanceBias(
            leftMm: rearLeftMm,
            centerMm: rearCenterMm,
            rightMm: rearRightMm,
          )
        : 0;
    // 差動2輪: ω = v * curvature -> Δv = (wheelbase/2) * ω にゲイン調整＋障害物回避バイアス
    final deltaTurn =
        (v * curvature * wheelbaseM * 1.8) + reactiveBias * 0.45;
    final cappedTurn = deltaTurn.clamp(
      -maxSpeedPct * 0.52,
      maxSpeedPct * 0.52,
    );

    final left = (forwardSign * v + cappedTurn).round().clamp(
      -maxSpeedPct,
      maxSpeedPct,
    );
    final right = (forwardSign * v - cappedTurn).round().clamp(
      -maxSpeedPct,
      maxSpeedPct,
    );
    return WaypointDriveResult(
      command: MotorCommand(left, right),
      arrived: false,
      distanceM: distToGoal,
      headingErrorDeg: headingErrDeg,
    );
  }

  /// 現在位置の単調非減少な進行インデックスを算出する。
  /// 頂点への直接到達（reachRadiusM 以内）に加え、線分 [cur, next] からの
  /// 直交（クロストラック）距離が reachRadiusM 以内かつ十分進行（proj >= 0.5）した
  /// 場合のみ 1 頂点だけ前進させることで、U 字・障害物迂回経路の壁越しショートカットを防ぐ。
  static int advancePathIndex({
    required SpatialPose pose,
    required List<SpatialPoint> path,
    required int currentIdx,
    double reachRadiusM = 0.24,
  }) {
    if (path.isEmpty) {
      return 0;
    }
    var idx = currentIdx.clamp(0, path.length - 1);
    while (idx < path.length - 1) {
      final cur = path[idx];
      if (pose.distanceTo(cur.x, cur.z) <= reachRadiusM) {
        idx++;
        continue;
      }
      final next = path[idx + 1];
      final segDx = next.x - cur.x;
      final segDz = next.z - cur.z;
      final segLenSq = segDx * segDx + segDz * segDz;
      if (segLenSq < 1e-6) {
        idx++;
        continue;
      }
      final proj =
          ((pose.x - cur.x) * segDx + (pose.z - cur.z) * segDz) / segLenSq;
      final clampedProj = proj.clamp(0.0, 1.0);
      final closestX = cur.x + segDx * clampedProj;
      final closestZ = cur.z + segDz * clampedProj;
      final crossTrackDist = pose.distanceTo(closestX, closestZ);
      // 線分コリドー内（crossTrackDist <= reachRadiusM）かつ後半（proj >= 0.5）に
      // 十分進入している場合のみ 1 頂点前進し、1 ティックでの連鎖コーナー飛ばしを防ぐ
      if (crossTrackDist <= reachRadiusM &&
          proj >= 0.5 &&
          pose.distanceTo(next.x, next.z) <= pose.distanceTo(cur.x, cur.z)) {
        idx++;
      }
      break;
    }
    return idx;
  }

  static SpatialPoint _findPurePursuitLookahead({
    required SpatialPose pose,
    required List<SpatialPoint> path,
    required double lookaheadM,
  }) {
    final finalGoal = path.last;
    if (path.length == 1) {
      return finalGoal;
    }
    // 全中間頂点が lookaheadM 以内に収まる単純直近経路のみ finalGoal を直接返す
    // （U 字・仕切り迂回経路で障害物越しに finalGoal へショートカットするのを防ぐ）
    var allWithinLookahead = true;
    for (final pt in path) {
      if (pose.distanceTo(pt.x, pt.z) > lookaheadM) {
        allWithinLookahead = false;
        break;
      }
    }
    if (allWithinLookahead) {
      return finalGoal;
    }

    // ポリラインを先頭から順に辿り、現在位置を中心とする半径 lookaheadM の円から
    // 初めて外へ出る線分の交点を採用した時点で打ち切る（非隣接の後続区間へ飛び越えない）
    for (var i = 0; i < path.length; i++) {
      final a = i == 0 ? SpatialPoint(pose.x, pose.z) : path[i - 1];
      final b = path[i];
      if (pose.distanceTo(b.x, b.z) < lookaheadM) {
        continue;
      }
      final dx = b.x - a.x;
      final dz = b.z - a.z;
      final fx = a.x - pose.x;
      final fz = a.z - pose.z;
      final qa = dx * dx + dz * dz;
      if (qa < 1e-6) {
        continue;
      }
      final qb = 2.0 * (fx * dx + fz * dz);
      final qc = fx * fx + fz * fz - lookaheadM * lookaheadM;
      final disc = qb * qb - 4.0 * qa * qc;
      if (disc < 0) {
        // この線分自体が円の完全に外側にあるため、手前の未到達頂点へ復帰する
        return i == 0 ? b : a;
      }
      final sqrtDisc = math.sqrt(disc);
      final t1 = (-qb - sqrtDisc) / (2.0 * qa);
      final t2 = (-qb + sqrtDisc) / (2.0 * qa);
      // 円から外へ抜ける交点（大きい方の t ∈ [0, 1]）を優先して即座に返す
      if (t2 >= 0.0 && t2 <= 1.0) {
        return SpatialPoint(a.x + dx * t2, a.z + dz * t2);
      }
      if (t1 >= 0.0 && t1 <= 1.0) {
        return SpatialPoint(a.x + dx * t1, a.z + dz * t1);
      }
      return i == 0 ? b : a;
    }
    // 経路から lookaheadM 以上外れている場合は先頭の未到達頂点へ安全復帰
    return path.first;
  }

  static ({int gx, int gz})? _nearestWalkableCell(
    OccupancyGrid safe,
    ({int gx, int gz}) center, {
    required int maxRadius,
  }) {
    if (safe.inBounds(center.gx, center.gz) &&
        safe.cellAt(center.gx, center.gz) != OccupancyGrid.cellOccupied) {
      return center;
    }
    ({int gx, int gz})? best;
    var bestDist = double.infinity;
    for (var dz = -maxRadius; dz <= maxRadius; dz++) {
      for (var dx = -maxRadius; dx <= maxRadius; dx++) {
        final gx = center.gx + dx;
        final gz = center.gz + dz;
        if (!safe.inBounds(gx, gz)) {
          continue;
        }
        if (safe.cellAt(gx, gz) == OccupancyGrid.cellOccupied) {
          continue;
        }
        final d = (dx * dx + dz * dz).toDouble();
        if (d < bestDist) {
          bestDist = d;
          best = (gx: gx, gz: gz);
        }
      }
    }
    return best;
  }

  static double _octile(int x0, int z0, ({int gx, int gz}) goal) {
    final dx = (goal.gx - x0).abs();
    final dz = (goal.gz - z0).abs();
    final hi = math.max(dx, dz);
    final lo = math.min(dx, dz);
    return (hi - lo) + 1.41421356 * lo;
  }

  static double _obstacleProximityPenalty(OccupancyGrid safe, int gx, int gz) {
    const n4 = <(int, int)>[(1, 0), (-1, 0), (0, 1), (0, -1)];
    for (final (dx, dz) in n4) {
      if (safe.cellAt(gx + dx, gz + dz) == OccupancyGrid.cellOccupied) {
        return 0.45;
      }
    }
    return 0;
  }

  static List<SpatialPoint> _smoothPath(
    OccupancyGrid safe,
    SpatialPoint start,
    List<SpatialPoint> pts,
  ) {
    if (pts.length <= 1) {
      return pts;
    }
    final result = <SpatialPoint>[];
    var anchor = start;
    var i = 0;
    while (i < pts.length) {
      var furthest = i;
      for (var j = pts.length - 1; j > i; j--) {
        if (_hasClearLineOfSight(safe, anchor, pts[j])) {
          furthest = j;
          break;
        }
      }
      result.add(pts[furthest]);
      anchor = pts[furthest];
      i = furthest + 1;
    }
    return result;
  }

  static bool _hasClearLineOfSight(
    OccupancyGrid safe,
    SpatialPoint a,
    SpatialPoint b,
  ) {
    final dx = b.x - a.x;
    final dz = b.z - a.z;
    final dist = math.sqrt(dx * dx + dz * dz);
    final steps = math.max(1, (dist / (safe.cellSizeM * 0.25)).ceil());
    for (var i = 1; i <= steps; i++) {
      final t = i / steps;
      final g = safe.worldToGrid(a.x + dx * t, a.z + dz * t);
      if (!safe.inBounds(g.gx, g.gz) ||
          safe.cellAt(g.gx, g.gz) == OccupancyGrid.cellOccupied) {
        return false;
      }
    }
    return true;
  }
}

final class const _HeapNode(final int index, final double fScore);

final class _MinHeap() {
  final List<_HeapNode> _items = <_HeapNode>[];

  bool get isNotEmpty => _items.isNotEmpty;

  void push(_HeapNode node) {
    _items.add(node);
    var idx = _items.length - 1;
    while (idx > 0) {
      final parent = (idx - 1) >> 1;
      if (_items[idx].fScore >= _items[parent].fScore) {
        break;
      }
      final tmp = _items[parent];
      _items[parent] = _items[idx];
      _items[idx] = tmp;
      idx = parent;
    }
  }

  _HeapNode pop() {
    final top = _items.first;
    final last = _items.removeLast();
    if (_items.isNotEmpty) {
      _items[0] = last;
      var idx = 0;
      final n = _items.length;
      while (true) {
        final left = idx * 2 + 1;
        final right = left + 1;
        var smallest = idx;
        if (left < n && _items[left].fScore < _items[smallest].fScore) {
          smallest = left;
        }
        if (right < n && _items[right].fScore < _items[smallest].fScore) {
          smallest = right;
        }
        if (smallest == idx) {
          break;
        }
        final tmp = _items[idx];
        _items[idx] = _items[smallest];
        _items[smallest] = tmp;
        idx = smallest;
      }
    }
    return top;
  }
}
