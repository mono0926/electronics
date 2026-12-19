import 'dart:math' as math;
import 'dart:typed_data';

/// ARKit 空間トラッキングの精度状態。
enum SpatialTrackingState() {
  notAvailable,
  limited,
  normal,
}

/// ARKit ARWorldMap のマッピング進捗状態。
enum WorldMappingStatus() {
  notAvailable,
  limited,
  extending,
  mapped;

  static WorldMappingStatus parse(String? raw) {
    return switch ((raw ?? '').trim().toLowerCase()) {
      'limited' => WorldMappingStatus.limited,
      'extending' => WorldMappingStatus.extending,
      'mapped' => WorldMappingStatus.mapped,
      _ => WorldMappingStatus.notAvailable,
    };
  }
}

/// LiDAR ARMeshClassification に基づくセマンティック家具・空間分類コード。
enum SemanticCellType(final int code, final String labelJa) {
  none(0, '不明'),
  floor(1, '床'),
  wall(2, '壁'),
  table(3, 'テーブル'),
  seat(4, '椅子・ソファ'),
  door(5, 'ドア'),
  other(6, '家具・障害物');

  static SemanticCellType fromCode(int code) {
    for (final v in values) {
      if (v.code == code) {
        return v;
      }
    }
    return SemanticCellType.none;
  }

  static SemanticCellType parse(String? raw) {
    return switch ((raw ?? '').trim().toLowerCase()) {
      'floor' => SemanticCellType.floor,
      'wall' => SemanticCellType.wall,
      'table' => SemanticCellType.table,
      'seat' || 'chair' || 'sofa' => SemanticCellType.seat,
      'door' => SemanticCellType.door,
      'other' => SemanticCellType.other,
      _ => SemanticCellType.none,
    };
  }
}

/// LiDAR 意味分類で検出された家具ランドマーク（重心座標と占有セル数）。
class const SemanticLandmark({
  required final SemanticCellType type,
  required final double x,
  required final double z,
  required final int cellCount,
}) {
  String get summary =>
      '${type.labelJa} (${x.toStringAsFixed(1)}m, ${z.toStringAsFixed(1)}m)';
}

/// ARKit ワールド座標系 (m, XZ平面) におけるロボットの自己位置・姿勢。
class const SpatialPose({
  final double x = 0.0,
  final double y = 0.0,
  final double z = 0.0,
  final double frontYawRad = 0.0,
  final double rearYawRad = 0.0,
  final double floorY = -0.11,
  final SpatialTrackingState trackingState = SpatialTrackingState.notAvailable,
  final bool lidarMeshActive = false,
}) {
  static const origin = SpatialPose();

  double distanceTo(double tx, double tz) {
    final dx = tx - x;
    final dz = tz - z;
    return math.sqrt(dx * dx + dz * dz);
  }
}

/// XZ 平面上の 2D ワールド座標点 (単位: m)。
class const SpatialPoint(final double x, final double z) {
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SpatialPoint && x == other.x && z == other.z;

  @override
  int get hashCode => Object.hash(x, z);

  @override
  String toString() =>
      'SpatialPoint(${x.toStringAsFixed(2)}, ${z.toStringAsFixed(2)})';
}

/// RoBart 流 AnnotatingCamera 用・映像重畳向け番号付き経由点候補。
class const SpatialWaypoint({
  required final int id,
  required final double x,
  required final double z,
  required final double distanceM,
  required final double bearingDeg,
}) {
  SpatialPoint get point => SpatialPoint(x, z);
}

/// 2D 占有格子マップ（0: 未知, 1: 通行可能, 2: 障害物）＋任意の LiDAR 意味分類レイヤ。
class OccupancyGrid({
  required final int width,
  required final int height,
  required final double cellSizeM,
  required final double originX,
  required final double originZ,
  required final Uint8List cells,
  final Uint8List? semanticCells,
}) {
  factory empty({
    int width = 80,
    int height = 80,
    double cellSizeM = 0.10,
  }) {
    return OccupancyGrid(
      width: width,
      height: height,
      cellSizeM: cellSizeM,
      originX: -(width * cellSizeM) / 2.0,
      originZ: -(height * cellSizeM) / 2.0,
      cells: Uint8List(width * height),
      semanticCells: Uint8List(width * height),
    );
  }

  /// デモモード用の仮想リビング（家具障害物 2 個・外周壁付き 3.6m 四方）を生成する。
  factory demoLivingRoom() {
    final grid = OccupancyGrid.empty();
    final sem = grid.semanticCells!;
    for (var gz = 0; gz < grid.height; gz++) {
      for (var gx = 0; gx < grid.width; gx++) {
        final p = grid.gridToWorld(gx, gz);
        final inRoom =
            p.x >= -1.75 && p.x <= 1.75 && p.z >= -2.15 && p.z <= 1.35;
        final isWall =
            (p.x >= -1.85 && p.x <= 1.85 && p.z >= -2.25 && p.z <= 1.45) &&
            !inRoom;
        final inTable =
            p.x >= -0.35 && p.x <= 0.35 && p.z >= 0.45 && p.z <= 0.95;
        final inToyBox =
            p.x >= -1.25 && p.x <= -0.65 && p.z >= -0.75 && p.z <= -0.15;
        final idx = gz * grid.width + gx;
        if (isWall) {
          grid.cells[idx] = cellOccupied;
          sem[idx] = SemanticCellType.wall.code;
        } else if (inTable) {
          grid.cells[idx] = cellOccupied;
          sem[idx] = SemanticCellType.table.code;
        } else if (inToyBox) {
          grid.cells[idx] = cellOccupied;
          sem[idx] = SemanticCellType.seat.code;
        } else if (inRoom) {
          grid.cells[idx] = cellFree;
          sem[idx] = SemanticCellType.floor.code;
        }
      }
    }
    return grid;
  }

  static const int cellUnknown = 0;
  static const int cellFree = 1;
  static const int cellOccupied = 2;

  ({int gx, int gz}) worldToGrid(double x, double z) {
    final gx = ((x - originX) / cellSizeM).floor();
    final gz = ((z - originZ) / cellSizeM).floor();
    return (gx: gx, gz: gz);
  }

  SpatialPoint gridToWorld(int gx, int gz) {
    return SpatialPoint(
      originX + (gx + 0.5) * cellSizeM,
      originZ + (gz + 0.5) * cellSizeM,
    );
  }

  bool inBounds(int gx, int gz) =>
      gx >= 0 && gx < width && gz >= 0 && gz < height;

  int cellAt(int gx, int gz) {
    if (!inBounds(gx, gz)) {
      return cellUnknown;
    }
    return cells[gz * width + gx];
  }

  SemanticCellType semanticAt(int gx, int gz) {
    final sem = semanticCells;
    if (sem == null || !inBounds(gx, gz)) {
      return SemanticCellType.none;
    }
    final idx = gz * width + gx;
    if (idx < 0 || idx >= sem.length) {
      return SemanticCellType.none;
    }
    return SemanticCellType.fromCode(sem[idx]);
  }

  /// セマンティック分類セルから家具（テーブル・椅子/ソファ・ドア）の代表重心一覧を抽出する。
  List<SemanticLandmark> extractLandmarks() {
    final sem = semanticCells;
    if (sem == null || sem.length != width * height) {
      return const [];
    }
    const targets = [
      SemanticCellType.table,
      SemanticCellType.seat,
      SemanticCellType.door,
    ];
    final results = <SemanticLandmark>[];
    for (final target in targets) {
      var sumX = 0.0;
      var sumZ = 0.0;
      var count = 0;
      for (var gz = 0; gz < height; gz++) {
        for (var gx = 0; gx < width; gx++) {
          if (sem[gz * width + gx] == target.code) {
            final pt = gridToWorld(gx, gz);
            sumX += pt.x;
            sumZ += pt.z;
            count++;
          }
        }
      }
      if (count >= 2) {
        results.add(
          SemanticLandmark(
            type: target,
            x: sumX / count,
            z: sumZ / count,
            cellCount: count,
          ),
        );
      }
    }
    return results;
  }

  int get freeCellCount {
    var count = 0;
    for (final v in cells) {
      if (v == cellFree) {
        count++;
      }
    }
    return count;
  }

  int get occupiedCellCount {
    var count = 0;
    for (final v in cells) {
      if (v == cellOccupied) {
        count++;
      }
    }
    return count;
  }

  double get exploredAreaM2 =>
      (freeCellCount + occupiedCellCount) * cellSizeM * cellSizeM;

  /// 車体半径（φ190mm 前後＋安全マージン）分で障害物を膨張させた安全グリッドを返す。
  OccupancyGrid inflateObstacles({double robotRadiusM = 0.14}) {
    final radiusCells = math.max(0, (robotRadiusM / cellSizeM).ceil());
    final out = Uint8List.fromList(cells);
    if (radiusCells == 0) {
      return OccupancyGrid(
        width: width,
        height: height,
        cellSizeM: cellSizeM,
        originX: originX,
        originZ: originZ,
        cells: out,
      );
    }
    final rSq = robotRadiusM * robotRadiusM;
    for (var gz = 0; gz < height; gz++) {
      for (var gx = 0; gx < width; gx++) {
        if (cells[gz * width + gx] != cellOccupied) {
          continue;
        }
        for (var dz = -radiusCells; dz <= radiusCells; dz++) {
          final nz = gz + dz;
          if (nz < 0 || nz >= height) {
            continue;
          }
          for (var dx = -radiusCells; dx <= radiusCells; dx++) {
            final nx = gx + dx;
            if (nx < 0 || nx >= width) {
              continue;
            }
            final distSq =
                (dx * cellSizeM) * (dx * cellSizeM) +
                (dz * cellSizeM) * (dz * cellSizeM);
            if (distSq <= rSq) {
              out[nz * width + nx] = cellOccupied;
            }
          }
        }
      }
    }
    return OccupancyGrid(
      width: width,
      height: height,
      cellSizeM: cellSizeM,
      originX: originX,
      originZ: originZ,
      cells: out,
    );
  }

  /// 背面 LiDAR/カメラ視野（`rearYawRad` 前方 ±35°・見通しクリア）内の通行候補点を最大 [maxCount] 個抽出する。
  List<SpatialWaypoint> generateCandidateWaypoints(
    SpatialPose pose, {
    double robotRadiusM = 0.14,
    int maxCount = 6,
  }) {
    final safe = inflateObstacles(robotRadiusM: robotRadiusM);
    final raw = <({double x, double z, double dist, double bearingDeg})>[];
    for (var gz = 0; gz < height; gz++) {
      for (var gx = 0; gx < width; gx++) {
        if (safe.cellAt(gx, gz) != cellFree) {
          continue;
        }
        final pt = gridToWorld(gx, gz);
        final dx = pt.x - pose.x;
        final dz = pt.z - pose.z;
        final dist = math.sqrt(dx * dx + dz * dz);
        if (dist < 0.55 || dist > 2.8) {
          continue;
        }
        final targetYaw = math.atan2(dx, -dz);
        final diff = normalizeAngleRad(targetYaw - pose.rearYawRad);
        final bearingDeg = diff * 180.0 / math.pi;
        if (bearingDeg.abs() > 35.0) {
          continue;
        }
        if (!_hasClearFreeRay(safe, pose.x, pose.z, pt.x, pt.z)) {
          continue;
        }
        raw.add((x: pt.x, z: pt.z, dist: dist, bearingDeg: bearingDeg));
      }
    }

    raw.sort((a, b) {
      final byDist = (a.dist - 1.4).abs().compareTo((b.dist - 1.4).abs());
      if (byDist != 0) {
        return byDist;
      }
      return a.bearingDeg.abs().compareTo(b.bearingDeg.abs());
    });

    final selected = <SpatialWaypoint>[];
    for (final c in raw) {
      if (selected.length >= maxCount) {
        break;
      }
      var tooClose = false;
      for (final s in selected) {
        final ddx = c.x - s.x;
        final ddz = c.z - s.z;
        if (ddx * ddx + ddz * ddz < 0.45 * 0.45) {
          tooClose = true;
          break;
        }
      }
      if (!tooClose) {
        selected.add(
          SpatialWaypoint(
            id: selected.length + 1,
            x: c.x,
            z: c.z,
            distanceM: c.dist,
            bearingDeg: c.bearingDeg,
          ),
        );
      }
    }
    return selected;
  }

  static bool _hasClearFreeRay(
    OccupancyGrid safeGrid,
    double x0,
    double z0,
    double x1,
    double z1,
  ) {
    final dx = x1 - x0;
    final dz = z1 - z0;
    final dist = math.sqrt(dx * dx + dz * dz);
    final steps = math.max(1, (dist / (safeGrid.cellSizeM * 0.5)).ceil());
    for (var i = 1; i <= steps; i++) {
      final t = i / steps;
      final g = safeGrid.worldToGrid(x0 + dx * t, z0 + dz * t);
      if (safeGrid.cellAt(g.gx, g.gz) == cellOccupied) {
        return false;
      }
    }
    return true;
  }

  static double normalizeAngleRad(double rad) {
    var a = rad % (2 * math.pi);
    if (a > math.pi) {
      a -= 2 * math.pi;
    } else if (a <= -math.pi) {
      a += 2 * math.pi;
    }
    return a;
  }
}

/// ARKit + LiDAR 空間認識＆自律ナビゲーションの統合状態。
class const SpatialNavigationState({
  final bool isActive = false,
  final bool isSupported = false,
  final bool isDemoSimulated = false,
  final bool lidarMeshActive = false,
  final bool meshClassificationActive = false,
  final bool hasSavedWorldMap = false,
  final bool relocalizedFromSavedMap = false,
  final WorldMappingStatus worldMappingStatus = WorldMappingStatus.notAvailable,
  final List<SemanticLandmark> semanticLandmarks = const [],
  final SpatialPose pose = SpatialPose.origin,
  final OccupancyGrid? grid,
  final List<SpatialPoint> plannedPath = const [],
  final List<SpatialWaypoint> candidateWaypoints = const [],
  final SpatialPoint? activeGoal,
  final bool isNavigating = false,
  final int meshAnchorCount = 0,
}) {
  SpatialNavigationState copyWith({
    bool? isActive,
    bool? isSupported,
    bool? isDemoSimulated,
    bool? lidarMeshActive,
    bool? meshClassificationActive,
    bool? hasSavedWorldMap,
    bool? relocalizedFromSavedMap,
    WorldMappingStatus? worldMappingStatus,
    List<SemanticLandmark>? semanticLandmarks,
    SpatialPose? pose,
    OccupancyGrid? grid,
    List<SpatialPoint>? plannedPath,
    List<SpatialWaypoint>? candidateWaypoints,
    SpatialPoint? activeGoal,
    bool clearGoal = false,
    bool? isNavigating,
    int? meshAnchorCount,
  }) {
    return SpatialNavigationState(
      isActive: isActive ?? this.isActive,
      isSupported: isSupported ?? this.isSupported,
      isDemoSimulated: isDemoSimulated ?? this.isDemoSimulated,
      lidarMeshActive: lidarMeshActive ?? this.lidarMeshActive,
      meshClassificationActive:
          meshClassificationActive ?? this.meshClassificationActive,
      hasSavedWorldMap: hasSavedWorldMap ?? this.hasSavedWorldMap,
      relocalizedFromSavedMap:
          relocalizedFromSavedMap ?? this.relocalizedFromSavedMap,
      worldMappingStatus: worldMappingStatus ?? this.worldMappingStatus,
      semanticLandmarks: semanticLandmarks ?? this.semanticLandmarks,
      pose: pose ?? this.pose,
      grid: grid ?? this.grid,
      plannedPath: plannedPath ?? this.plannedPath,
      candidateWaypoints: candidateWaypoints ?? this.candidateWaypoints,
      activeGoal: clearGoal ? null : (activeGoal ?? this.activeGoal),
      isNavigating: isNavigating ?? this.isNavigating,
      meshAnchorCount: meshAnchorCount ?? this.meshAnchorCount,
    );
  }
}
