import 'dart:async';

import 'package:ai_bot_app/domain/spatial_map.dart';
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

/// iOS ネイティブ (`ArkitSpatialPlugin.swift`) と連携し、
/// ARKit + LiDAR による 6-DoF 自己位置推定、2D 占有格子マップ生成、
/// および RoBart 流 AnnotatingCamera 映像生成を担うサービス。
class ArkitSpatialService() {
  static const _methodChannel = MethodChannel('ai_bot/spatial');
  static const _eventChannel = EventChannel('ai_bot/spatial_events');

  Stream<ArkitSpatialUpdate>? _spatialStream;
  OccupancyGrid? _cachedGrid;
  Uint8List? _cachedSemanticCells;

  Stream<ArkitSpatialUpdate> get spatialStream {
    _spatialStream ??= _eventChannel
        .receiveBroadcastStream()
        .map(_parseEvent)
        .handleError((Object _) {
          // 非対応プラットフォームでは無音フォールバック
        });
    return _spatialStream!;
  }

  ArkitSpatialUpdate _parseEvent(dynamic event) {
    if (event is! Map) {
      return ArkitSpatialUpdate(pose: SpatialPose.origin, grid: _cachedGrid);
    }
    final stateStr = event['trackingState'] as String? ?? 'notAvailable';
    final trackingState = switch (stateStr) {
      'normal' => SpatialTrackingState.normal,
      'limited' => SpatialTrackingState.limited,
      _ => SpatialTrackingState.notAvailable,
    };
    final lidarActive = event['lidarMeshActive'] == true;
    final pose = SpatialPose(
      x: (event['x'] as num?)?.toDouble() ?? 0.0,
      y: (event['y'] as num?)?.toDouble() ?? 0.0,
      z: (event['z'] as num?)?.toDouble() ?? 0.0,
      frontYawRad: (event['frontYawRad'] as num?)?.toDouble() ?? 0.0,
      rearYawRad: (event['rearYawRad'] as num?)?.toDouble() ?? 0.0,
      floorY: (event['floorY'] as num?)?.toDouble() ?? -0.11,
      trackingState: trackingState,
      lidarMeshActive: lidarActive,
    );

    final rawBytes = event['gridBytes'];
    final rawSemanticBytes = event['semanticGridBytes'];
    final gridWidth = (event['gridWidth'] as num?)?.toInt();
    final gridHeight = (event['gridHeight'] as num?)?.toInt();
    final cellSizeM = (event['cellSizeM'] as num?)?.toDouble();
    final originX = (event['originX'] as num?)?.toDouble();
    final originZ = (event['originZ'] as num?)?.toDouble();

    final expectedLen =
        (gridWidth != null &&
            gridHeight != null &&
            gridWidth > 0 &&
            gridHeight > 0)
        ? gridWidth * gridHeight
        : null;

    if (rawSemanticBytes is Uint8List &&
        (expectedLen == null || rawSemanticBytes.length == expectedLen)) {
      _cachedSemanticCells = Uint8List.fromList(rawSemanticBytes);
    }

    var gridUpdated = false;
    if (rawBytes is Uint8List &&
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
    } else if (rawSemanticBytes is Uint8List && _cachedGrid != null) {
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

    final rawRecName = (event['recognizedPersonName'] as String? ?? '').trim();

    final targetWidth = (event['targetWidth'] as num?)?.toDouble() ?? 0.0;
    final targetHeight = (event['targetHeight'] as num?)?.toDouble() ?? 0.0;
    final faceWidth =
        (event['faceWidth'] as num?)?.toDouble() ??
        (event['faceDetected'] == true ? targetWidth : 0.0);
    final faceHeight =
        (event['faceHeight'] as num?)?.toDouble() ??
        (event['faceDetected'] == true ? targetHeight : 0.0);
    final personWidth =
        (event['personWidth'] as num?)?.toDouble() ??
        (event['personDetected'] == true ? targetWidth : 0.0);
    final personHeight =
        (event['personHeight'] as num?)?.toDouble() ??
        (event['personDetected'] == true ? targetHeight : 0.0);

    return ArkitSpatialUpdate(
      pose: pose,
      grid: _cachedGrid,
      meshAnchorCount: (event['meshAnchorCount'] as num?)?.toInt() ?? 0,
      personDetected: event['personDetected'] == true,
      faceDetected: event['faceDetected'] == true,
      targetCenterX: (event['targetCx'] as num?)?.toDouble() ?? 0.5,
      targetCenterY: (event['targetCy'] as num?)?.toDouble() ?? 0.5,
      targetWidth: targetWidth,
      targetHeight: targetHeight,
      faceWidth: faceWidth,
      faceHeight: faceHeight,
      personWidth: personWidth,
      personHeight: personHeight,
      meshClassificationActive: event['meshClassificationActive'] == true,
      worldMappingStatus: WorldMappingStatus.parse(
        event['worldMappingStatus'] as String?,
      ),
      relocalizedFromSavedMap: event['relocalizedFromSavedMap'] == true,
      hasSavedWorldMap: event['hasSavedWorldMap'] == true,
      gridUpdated: gridUpdated,
      recognizedPersonName: rawRecName.isEmpty ? null : rawRecName,
    );
  }

  Future<bool> isSupported() async {
    try {
      return (await _methodChannel.invokeMethod<bool>('isSupported')) ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> isLiDARMeshSupported() async {
    try {
      return (await _methodChannel.invokeMethod<bool>(
            'isLiDARMeshSupported',
          )) ??
          false;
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
      final res = await _methodChannel.invokeMapMethod<String, dynamic>(
        'start',
        {'loadSavedMap': loadSavedMap},
      );
      return (
        started: res?['started'] == true,
        lidarMeshActive: res?['lidarMeshActive'] == true,
        meshClassificationActive: res?['meshClassificationActive'] == true,
        loadedSavedMap: res?['loadedSavedMap'] == true,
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
      final res = await _methodChannel.invokeMapMethod<String, dynamic>(
        'saveWorldMap',
      );
      return (
        saved: res?['saved'] == true,
        reason: res?['reason'] as String?,
      );
    } on MissingPluginException {
      return (saved: false, reason: '未対応プラットフォーム');
    } on PlatformException catch (e) {
      return (saved: false, reason: e.message ?? 'マップ保存に失敗しました');
    }
  }

  Future<bool> hasSavedWorldMap() async {
    try {
      return (await _methodChannel.invokeMethod<bool>('hasSavedWorldMap')) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<void> clearSavedWorldMap() async {
    try {
      await _methodChannel.invokeMethod<void>('clearSavedWorldMap');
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
      await _methodChannel.invokeMethod<void>('stop');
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
      await _methodChannel.invokeMethod<void>('resetMap');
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
      await _methodChannel.invokeMethod<void>('setThrottle', {
        'eventIntervalSec': eventIntervalSec,
        'gridIntervalSec': gridIntervalSec,
      });
    } on MissingPluginException {
      // noop
    } on PlatformException {
      // noop
    }
  }

  Future<void> setPersonDetectionEnabled({required bool enabled}) async {
    try {
      await _methodChannel.invokeMethod<void>('setPersonDetectionEnabled', {
        'enabled': enabled,
      });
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
      final wpList = [
        for (final w in waypoints) {'id': w.id, 'x': w.x, 'z': w.z},
      ];
      return await _methodChannel.invokeMethod<Uint8List>(
        'captureAnnotatedJpeg',
        {'waypoints': wpList, 'quality': quality},
      );
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}
