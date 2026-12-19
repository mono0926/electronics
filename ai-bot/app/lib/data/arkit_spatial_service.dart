import 'dart:async';

import 'package:ai_bot_app/data/pigeon_stream_helper.dart';
import 'package:ai_bot_app/domain/spatial_map.dart';
import 'package:ai_bot_app/src/generated/ai_bot_api.g.dart';
import 'package:flutter/services.dart';

/// ARKit 空間認識ストリームから届く 6-DoF 姿勢と（更新時のみの）占有格子マップ・人検出結果。
class const ArkitSpatialUpdate({
  required final SpatialPose pose,
  final OccupancyGrid? grid,
  final int meshAnchorCount = 0,
  final bool personDetected = false,
  final bool faceDetected = false,
  final double targetCenterX = 0.5,
  final double targetCenterY = 0.5,
  final double targetWidth = 0.0,
  final double targetHeight = 0.0,
  final double faceWidth = 0.0,
  final double faceHeight = 0.0,
  final double personWidth = 0.0,
  final double personHeight = 0.0,
  final bool meshClassificationActive = false,
  final WorldMappingStatus worldMappingStatus = WorldMappingStatus.notAvailable,
  final bool relocalizedFromSavedMap = false,
  final bool hasSavedWorldMap = false,
  final bool gridUpdated = false,
  final String? recognizedPersonName,
});

/// iOS ネイティブ (`ArkitSpatialPlugin.swift` / Pigeon `ArkitSpatialHostApi`) と連携し、
/// ARKit + LiDAR による 6-DoF 自己位置推定、2D 占有格子マップ生成、
/// および RoBart 流 AnnotatingCamera 映像生成を担うサービス。
class ArkitSpatialService({ArkitSpatialHostApi? api}) {
  final ArkitSpatialHostApi _api = api ?? ArkitSpatialHostApi();

  Stream<ArkitSpatialUpdate>? _spatialStream;
  OccupancyGrid? _cachedGrid;
  Uint8List? _cachedSemanticCells;

  Stream<ArkitSpatialUpdate> get spatialStream {
    _spatialStream ??= createReusablePigeonBroadcastStream(
      () => _api.spatialEvents().map(_fromDto),
      onSourceError: (_, _) {
        // 非対応プラットフォームでは無音フォールバック
      },
    );
    return _spatialStream!;
  }

  ArkitSpatialUpdate _fromDto(SpatialEventDto dto) {
    final trackingState = switch (dto.trackingState) {
      'normal' => SpatialTrackingState.normal,
      'limited' => SpatialTrackingState.limited,
      _ => SpatialTrackingState.notAvailable,
    };
    final pose = SpatialPose(
      x: dto.x,
      y: dto.y,
      z: dto.z,
      frontYawRad: dto.frontYawRad,
      rearYawRad: dto.rearYawRad,
      floorY: dto.floorY,
      trackingState: trackingState,
      lidarMeshActive: dto.lidarMeshActive,
    );

    final rawBytes = dto.gridBytes;
    final rawSemanticBytes = dto.semanticGridBytes;
    final gridWidth = dto.gridWidth;
    final gridHeight = dto.gridHeight;
    final cellSizeM = dto.cellSizeM;
    final originX = dto.originX;
    final originZ = dto.originZ;

    final expectedLen =
        (gridWidth != null &&
            gridHeight != null &&
            gridWidth > 0 &&
            gridHeight > 0)
        ? gridWidth * gridHeight
        : null;

    if (rawSemanticBytes != null &&
        (expectedLen == null || rawSemanticBytes.length == expectedLen)) {
      _cachedSemanticCells = Uint8List.fromList(rawSemanticBytes);
    }

    var gridUpdated = false;
    if (rawBytes != null &&
        expectedLen != null &&
        rawBytes.length == expectedLen) {
      final semanticForGrid =
          _cachedSemanticCells != null &&
              _cachedSemanticCells!.length == expectedLen
          ? Uint8List.fromList(_cachedSemanticCells!)
          : null;
      _cachedGrid = OccupancyGrid(
        width: gridWidth!,
        height: gridHeight!,
        cellSizeM: cellSizeM ?? 0.10,
        originX: originX ?? -(gridWidth * (cellSizeM ?? 0.10)) / 2.0,
        originZ: originZ ?? -(gridHeight * (cellSizeM ?? 0.10)) / 2.0,
        cells: Uint8List.fromList(rawBytes),
        semanticCells: semanticForGrid,
      );
      gridUpdated = true;
    } else if (rawSemanticBytes != null && _cachedGrid != null) {
      final currentGrid = _cachedGrid!;
      if (rawSemanticBytes.length == currentGrid.width * currentGrid.height) {
        _cachedGrid = OccupancyGrid(
          width: currentGrid.width,
          height: currentGrid.height,
          cellSizeM: currentGrid.cellSizeM,
          originX: currentGrid.originX,
          originZ: currentGrid.originZ,
          cells: currentGrid.cells,
          semanticCells: Uint8List.fromList(rawSemanticBytes),
        );
        gridUpdated = true;
      }
    }

    final rawRecName = dto.recognizedPersonName.trim();
    final faceWidth = dto.faceWidth ?? (dto.faceDetected ? dto.targetWidth : 0);
    final faceHeight =
        dto.faceHeight ?? (dto.faceDetected ? dto.targetHeight : 0);
    final personWidth =
        dto.personWidth ?? (dto.personDetected ? dto.targetWidth : 0);
    final personHeight =
        dto.personHeight ?? (dto.personDetected ? dto.targetHeight : 0);

    return ArkitSpatialUpdate(
      pose: pose,
      grid: _cachedGrid,
      meshAnchorCount: dto.meshAnchorCount,
      personDetected: dto.personDetected,
      faceDetected: dto.faceDetected,
      targetCenterX: dto.targetCx,
      targetCenterY: dto.targetCy,
      targetWidth: dto.targetWidth,
      targetHeight: dto.targetHeight,
      faceWidth: faceWidth,
      faceHeight: faceHeight,
      personWidth: personWidth,
      personHeight: personHeight,
      meshClassificationActive: dto.meshClassificationActive,
      worldMappingStatus: WorldMappingStatus.parse(dto.worldMappingStatus),
      relocalizedFromSavedMap: dto.relocalizedFromSavedMap,
      hasSavedWorldMap: dto.hasSavedWorldMap,
      gridUpdated: gridUpdated,
      recognizedPersonName: rawRecName.isEmpty ? null : rawRecName,
    );
  }

  Future<bool> isSupported() async {
    try {
      return await _api.isSupported();
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> isLiDARMeshSupported() async {
    try {
      return await _api.isLiDARMeshSupported();
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<
    ({
      bool started,
      bool lidarMeshActive,
      bool meshClassificationActive,
      bool loadedSavedMap,
    })
  >
  start({bool loadSavedMap = true}) async {
    _cachedGrid = null;
    _cachedSemanticCells = null;
    try {
      final res = await _api.start(loadSavedMap);
      return (
        started: res.started,
        lidarMeshActive: res.lidarMeshActive,
        meshClassificationActive: res.meshClassificationActive,
        loadedSavedMap: res.loadedSavedMap,
      );
    } on MissingPluginException {
      return (
        started: false,
        lidarMeshActive: false,
        meshClassificationActive: false,
        loadedSavedMap: false,
      );
    } on PlatformException {
      return (
        started: false,
        lidarMeshActive: false,
        meshClassificationActive: false,
        loadedSavedMap: false,
      );
    }
  }

  Future<({bool saved, String? reason})> saveWorldMap() async {
    try {
      final res = await _api.saveWorldMap();
      return (saved: res.saved, reason: res.reason);
    } on MissingPluginException {
      return (saved: false, reason: '未対応プラットフォーム');
    } on PlatformException catch (e) {
      return (saved: false, reason: e.message ?? 'マップ保存に失敗しました');
    }
  }

  Future<bool> hasSavedWorldMap() async {
    try {
      return await _api.hasSavedWorldMap();
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<void> clearSavedWorldMap() async {
    try {
      await _api.clearSavedWorldMap();
    } on MissingPluginException {
      // noop
    } on PlatformException {
      // noop
    }
  }

  Future<void> stop() async {
    _cachedGrid = null;
    _cachedSemanticCells = null;
    try {
      await _api.stop();
    } on MissingPluginException {
      // noop
    } on PlatformException {
      // noop
    }
  }

  Future<void> resetMap() async {
    _cachedGrid = null;
    _cachedSemanticCells = null;
    try {
      await _api.resetMap();
    } on MissingPluginException {
      // noop
    } on PlatformException {
      // noop
    }
  }

  Future<void> setThrottle({
    required double eventIntervalSec,
    required double gridIntervalSec,
  }) async {
    try {
      await _api.setThrottle(eventIntervalSec, gridIntervalSec);
    } on MissingPluginException {
      // noop
    } on PlatformException {
      // noop
    }
  }

  Future<void> setPersonDetectionEnabled({required bool enabled}) async {
    try {
      await _api.setPersonDetectionEnabled(enabled);
    } on MissingPluginException {
      // noop
    } on PlatformException {
      // noop
    }
  }

  Future<Uint8List?> captureAnnotatedJpeg({
    List<SpatialWaypoint> waypoints = const [],
    double quality = 0.70,
  }) async {
    try {
      return await _api.captureAnnotatedJpeg([
        for (final w in waypoints) SpatialWaypointDto(id: w.id, x: w.x, z: w.z),
      ], quality);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}
