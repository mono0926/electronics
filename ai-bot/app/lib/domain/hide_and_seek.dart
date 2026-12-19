import 'dart:collection';
import 'dart:math' as math;

import 'package:ai_bot_app/domain/ja_text_normalizer.dart';
import 'package:ai_bot_app/domain/path_planner.dart';
import 'package:ai_bot_app/domain/spatial_map.dart';

/// かくれんぼモードの進行フェーズ。
enum HideAndSeekPhase() {
  inactive,
  counting,
  searching,
  verifyingTarget,
  celebratingNext,
  found,
  returningHome,
}

/// 隠れている人を見つけた検知ソース。
enum HideAndSeekFoundSource() {
  none,
  visionFace,
  visionPerson,
  geminiVision,
  demoSimulated,
}

/// かくれんぼモード全体の不変状態スナップショット。
class const HideAndSeekState({
  final HideAndSeekPhase phase = HideAndSeekPhase.inactive,
  final int countdownRemainingSec = 0,
  final int countdownTotalSec = 10,
  final int extensionCount = 0,
  final bool waitingForReadyReply = false,
  final DateTime? searchStartedAt,
  final Duration elapsedSearchDuration = Duration.zero,
  final int visitedFrontierCount = 0,
  final int hintPromptCount = 0,
  final HideAndSeekFoundSource foundSource = HideAndSeekFoundSource.none,
  final SpatialPoint? activeFrontierTarget,
  final String? foundLocationNote,
  final String? targetDescription,
  final int targetCount = 1,
  final int foundCount = 0,
}) {
  static const int maxExtensions = 3;

  bool get isActive => phase != HideAndSeekPhase.inactive;

  bool get requiresTargetVerification =>
      targetDescription?.trim().isNotEmpty ?? false;

  /// カウントダウン中はカメラ・Vision 認識を完全停止してズルを防ぐ。
  bool get isAntiCheatBlind => phase == HideAndSeekPhase.counting;

  String get formattedElapsedTime {
    final totalSecs = math.max(0, elapsedSearchDuration.inSeconds);
    final mins = totalSecs ~/ 60;
    final secs = totalSecs % 60;
    if (mins == 0) {
      return '$secs秒';
    }
    return '$mins分${secs.toString().padLeft(2, '0')}秒';
  }

  String get formattedClock {
    final totalSecs = math.max(0, elapsedSearchDuration.inSeconds);
    final mins = totalSecs ~/ 60;
    final secs = totalSecs % 60;
    return '${mins.toString().padLeft(2, '0')}:'
        '${secs.toString().padLeft(2, '0')}';
  }

  HideAndSeekState copyWith({
    HideAndSeekPhase? phase,
    int? countdownRemainingSec,
    int? countdownTotalSec,
    int? extensionCount,
    bool? waitingForReadyReply,
    DateTime? searchStartedAt,
    bool clearSearchStartedAt = false,
    Duration? elapsedSearchDuration,
    int? visitedFrontierCount,
    int? hintPromptCount,
    HideAndSeekFoundSource? foundSource,
    SpatialPoint? activeFrontierTarget,
    bool clearActiveFrontier = false,
    String? foundLocationNote,
    bool clearFoundLocationNote = false,
    String? targetDescription,
    bool clearTargetDescription = false,
    int? targetCount,
    int? foundCount,
  }) {
    return HideAndSeekState(
      phase: phase ?? this.phase,
      countdownRemainingSec:
          countdownRemainingSec ?? this.countdownRemainingSec,
      countdownTotalSec: countdownTotalSec ?? this.countdownTotalSec,
      extensionCount: extensionCount ?? this.extensionCount,
      waitingForReadyReply: waitingForReadyReply ?? this.waitingForReadyReply,
      searchStartedAt: clearSearchStartedAt
          ? null
          : (searchStartedAt ?? this.searchStartedAt),
      elapsedSearchDuration:
          elapsedSearchDuration ?? this.elapsedSearchDuration,
      visitedFrontierCount: visitedFrontierCount ?? this.visitedFrontierCount,
      hintPromptCount: hintPromptCount ?? this.hintPromptCount,
      foundSource: foundSource ?? this.foundSource,
      activeFrontierTarget: clearActiveFrontier
          ? null
          : (activeFrontierTarget ?? this.activeFrontierTarget),
      foundLocationNote: clearFoundLocationNote
          ? null
          : (foundLocationNote ?? this.foundLocationNote),
      targetDescription: clearTargetDescription
          ? null
          : (targetDescription ?? this.targetDescription),
      targetCount: targetCount ?? this.targetCount,
      foundCount: foundCount ?? this.foundCount,
    );
  }
}

/// かくれんぼ中の子どもの音声返答から抽出した意図。
enum HideAndSeekVoiceIntent() {
  ready,
  notReady,
  stop,
}

/// 日本語の「もういいよ」「まあだだよ」「おしまい」等の揺らぎを吸収して意図判定する純粋ロジック。
class const HideAndSeekVoiceMatcher._() {
  static const List<String> _stopKeywords = [
    'かくれんぼおわり',
    'かくれんぼ終わり',
    'かくれんぼおしまい',
    'かくれんぼやめる',
    'かくれんぼやめよう',
    'かくれんぼ止める',
    'おしまい',
    'もうやめる',
    'もう止める',
    'やめる',
    '終わり',
  ];

  static const List<String> _notReadyKeywords = [
    'まあだだよ',
    'まだだよ',
    'まだまって',
    'まだ待って',
    'ちょっとまって',
    'ちょっと待って',
    'まって',
    '待って',
    'もうちょっと',
    'まだ',
  ];

  static const List<String> _readyKeywords = [
    'もういいよ',
    'いいよ',
    'さがして',
    '探して',
    'スタート',
  ];

  static HideAndSeekVoiceIntent? match(String transcript) {
    final normalized = JaTextNormalizer.normalize(transcript);
    if (normalized.isEmpty) {
      return null;
    }
    if (_containsAny(normalized, _stopKeywords)) {
      return HideAndSeekVoiceIntent.stop;
    }
    // 「まだいいよ」等の誤認識を避けるため notReady を ready より先に評価
    if (_containsAny(normalized, _notReadyKeywords)) {
      return HideAndSeekVoiceIntent.notReady;
    }
    if (_containsAny(normalized, _readyKeywords)) {
      return HideAndSeekVoiceIntent.ready;
    }
    return null;
  }

  static bool _containsAny(String normalized, List<String> keywords) {
    for (final kw in keywords) {
      final normKw = JaTextNormalizer.normalize(kw);
      if (normKw.isNotEmpty && normalized.contains(normKw)) {
        return true;
      }
    }
    return false;
  }
}

/// 単発ノイズや極小誤検出を除外し、連続 2 フレーム以上で発見を確定するフィルタ。
class HideAndSeekDetectionFilter({
  final int requiredConsecutiveFrames = 2,
  final Duration maxFrameGap = const Duration(milliseconds: 1500),
  final double minFaceWidth = 0.06,
  final double minPersonHeight = 0.16,
}) {
  int _streak = 0;
  DateTime? _lastDetectedAt;

  int get currentStreak => _streak;

  void reset() {
    _streak = 0;
    _lastDetectedAt = null;
  }

  HideAndSeekFoundSource evaluate({
    required bool isAntiCheatBlind,
    required bool faceDetected,
    required bool personDetected,
    required double faceWidth,
    required double personHeight,
    DateTime? now,
  }) {
    if (isAntiCheatBlind) {
      reset();
      return HideAndSeekFoundSource.none;
    }

    final validFace = faceDetected && faceWidth >= minFaceWidth;
    final validPerson = personDetected && personHeight >= minPersonHeight;
    if (!validFace && !validPerson) {
      reset();
      return HideAndSeekFoundSource.none;
    }

    final ts = now ?? DateTime.now();
    if (_lastDetectedAt != null &&
        ts.difference(_lastDetectedAt!) > maxFrameGap) {
      _streak = 0;
    }
    _lastDetectedAt = ts;
    _streak++;

    if (_streak < requiredConsecutiveFrames) {
      return HideAndSeekFoundSource.none;
    }
    return validFace
        ? HideAndSeekFoundSource.visionFace
        : HideAndSeekFoundSource.visionPerson;
  }
}

/// 2D 占有格子マップから次の探索目標地点（未踏フロンティア優先・家具裏巡回補完）を選ぶ。
class const FrontierExplorer._() {
  static SpatialPoint? selectNextTarget({
    required OccupancyGrid grid,
    required SpatialPose pose,
    List<SpatialPoint> visitedTargets = const [],
    List<SpatialPoint> failedTargets = const [],
    double robotRadiusM = 0.14,
    double visitedRadiusM = 0.45,
  }) {
    final safe = grid.inflateObstacles(robotRadiusM: robotRadiusM);
    final start = SpatialPoint(pose.x, pose.z);

    // Tier 1: 未踏領域 (cellUnknown) に隣接する安全通行セルのクラスタを探索
    final frontierTarget = _selectFrontierClusterTarget(
      rawGrid: grid,
      safeGrid: safe,
      start: start,
      visitedTargets: visitedTargets,
      failedTargets: failedTargets,
      robotRadiusM: robotRadiusM,
      visitedRadiusM: visitedRadiusM,
    );
    if (frontierTarget != null) {
      return frontierTarget;
    }

    // Tier 2: マップが既知領域で埋まっている環境向けに家具・障害物近傍の巡回点を選定
    return _selectKnownSpacePatrolTarget(
      rawGrid: grid,
      safeGrid: safe,
      start: start,
      visitedTargets: visitedTargets,
      failedTargets: failedTargets,
      robotRadiusM: robotRadiusM,
      visitedRadiusM: math.max(visitedRadiusM, 0.55),
    );
  }

  static SpatialPoint? _selectFrontierClusterTarget({
    required OccupancyGrid rawGrid,
    required OccupancyGrid safeGrid,
    required SpatialPoint start,
    required List<SpatialPoint> visitedTargets,
    required List<SpatialPoint> failedTargets,
    required double robotRadiusM,
    required double visitedRadiusM,
  }) {
    final isFrontier = List<bool>.filled(rawGrid.width * rawGrid.height, false);
    const n4 = <(int, int)>[(1, 0), (-1, 0), (0, 1), (0, -1)];

    for (var gz = 0; gz < rawGrid.height; gz++) {
      for (var gx = 0; gx < rawGrid.width; gx++) {
        if (safeGrid.cellAt(gx, gz) != OccupancyGrid.cellFree) {
          continue;
        }
        var touchesUnknown = false;
        for (final (dx, dz) in n4) {
          final nx = gx + dx;
          final nz = gz + dz;
          if (rawGrid.inBounds(nx, nz) &&
              rawGrid.cellAt(nx, nz) == OccupancyGrid.cellUnknown) {
            touchesUnknown = true;
            break;
          }
        }
        if (touchesUnknown) {
          isFrontier[gz * rawGrid.width + gx] = true;
        }
      }
    }

    final visited = List<bool>.filled(rawGrid.width * rawGrid.height, false);
    const n8 = <(int, int)>[
      (1, 0),
      (-1, 0),
      (0, 1),
      (0, -1),
      (1, 1),
      (1, -1),
      (-1, 1),
      (-1, -1),
    ];

    final candidates = <({SpatialPoint pt, double score})>[];
    for (var gz = 0; gz < rawGrid.height; gz++) {
      for (var gx = 0; gx < rawGrid.width; gx++) {
        final rootIdx = gz * rawGrid.width + gx;
        if (!isFrontier[rootIdx] || visited[rootIdx]) {
          continue;
        }
        final cluster = <({int gx, int gz})>[];
        final queue = Queue<({int gx, int gz})>()..add((gx: gx, gz: gz));
        visited[rootIdx] = true;
        while (queue.isNotEmpty) {
          final cur = queue.removeFirst();
          cluster.add(cur);
          for (final (dx, dz) in n8) {
            final nx = cur.gx + dx;
            final nz = cur.gz + dz;
            if (!rawGrid.inBounds(nx, nz)) {
              continue;
            }
            final nIdx = nz * rawGrid.width + nx;
            if (isFrontier[nIdx] && !visited[nIdx]) {
              visited[nIdx] = true;
              queue.add((gx: nx, gz: nz));
            }
          }
        }

        if (cluster.length < 2) {
          continue;
        }

        var sumX = 0.0;
        var sumZ = 0.0;
        for (final cell in cluster) {
          final w = safeGrid.gridToWorld(cell.gx, cell.gz);
          sumX += w.x;
          sumZ += w.z;
        }
        final meanX = sumX / cluster.length;
        final meanZ = sumZ / cluster.length;

        var bestCell = cluster.first;
        var bestCellDist = double.infinity;
        for (final cell in cluster) {
          final w = safeGrid.gridToWorld(cell.gx, cell.gz);
          final d = math.pow(w.x - meanX, 2) + math.pow(w.z - meanZ, 2);
          if (d < bestCellDist) {
            bestCellDist = d.toDouble();
            bestCell = cell;
          }
        }

        final target = safeGrid.gridToWorld(bestCell.gx, bestCell.gz);
        if (_isNearAny(target, visitedTargets, visitedRadiusM) ||
            _isNearAny(target, failedTargets, visitedRadiusM)) {
          continue;
        }
        final distFromBot = _distM(target.x - start.x, target.z - start.z);
        if (distFromBot < 0.25) {
          continue;
        }
        final clusterBonus = math.min(cluster.length, 20) * 0.08;
        final score = clusterBonus - distFromBot;
        candidates.add((pt: target, score: score));
      }
    }

    candidates.sort((a, b) => b.score.compareTo(a.score));
    for (final c in candidates) {
      final path = PathPlanner.findPath(
        rawGrid,
        start: start,
        goal: c.pt,
        robotRadiusM: robotRadiusM,
      );
      if (path.isNotEmpty) {
        return c.pt;
      }
    }
    return null;
  }

  static SpatialPoint? _selectKnownSpacePatrolTarget({
    required OccupancyGrid rawGrid,
    required OccupancyGrid safeGrid,
    required SpatialPoint start,
    required List<SpatialPoint> visitedTargets,
    required List<SpatialPoint> failedTargets,
    required double robotRadiusM,
    required double visitedRadiusM,
  }) {
    final candidates = <({SpatialPoint pt, double score})>[];
    for (var gz = 0; gz < safeGrid.height; gz += 2) {
      for (var gx = 0; gx < safeGrid.width; gx += 2) {
        if (safeGrid.cellAt(gx, gz) != OccupancyGrid.cellFree) {
          continue;
        }
        final pt = safeGrid.gridToWorld(gx, gz);
        final distFromBot = _distM(pt.x - start.x, pt.z - start.z);
        if (distFromBot < 0.45) {
          continue;
        }
        if (_isNearAny(pt, visitedTargets, visitedRadiusM) ||
            _isNearAny(pt, failedTargets, visitedRadiusM)) {
          continue;
        }

        // 障害物（家具や壁裏など隠れ場所になりやすい周辺）へ適度なボーナスを与える
        var nearObstacleBonus = 0.0;
        for (var dz = -3; dz <= 3; dz++) {
          for (var dx = -3; dx <= 3; dx++) {
            final nx = gx + dx;
            final nz = gz + dz;
            if (rawGrid.inBounds(nx, nz) &&
                rawGrid.cellAt(nx, nz) == OccupancyGrid.cellOccupied) {
              nearObstacleBonus = 0.65;
              break;
            }
          }
          if (nearObstacleBonus > 0) {
            break;
          }
        }
        final idealDistPenalty = (distFromBot - 1.35).abs() * 0.45;
        final score = nearObstacleBonus - idealDistPenalty;
        candidates.add((pt: pt, score: score));
      }
    }

    candidates.sort((a, b) => b.score.compareTo(a.score));
    for (final c in candidates) {
      final path = PathPlanner.findPath(
        rawGrid,
        start: start,
        goal: c.pt,
        robotRadiusM: robotRadiusM,
      );
      if (path.isNotEmpty) {
        return c.pt;
      }
    }
    return null;
  }

  static bool _isNearAny(
    SpatialPoint pt,
    List<SpatialPoint> points,
    double radiusM,
  ) {
    final rSq = radiusM * radiusM;
    for (final other in points) {
      final dx = pt.x - other.x;
      final dz = pt.z - other.z;
      if (dx * dx + dz * dz <= rSq) {
        return true;
      }
    }
    return false;
  }

  static double _distM(double dx, double dz) => math.sqrt(dx * dx + dz * dz);
}
