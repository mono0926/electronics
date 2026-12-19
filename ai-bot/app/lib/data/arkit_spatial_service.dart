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
});

/// iOS ネイティブ (`ArkitSpatialPlugin.swift`) と連携し、
/// ARKit + LiDAR による 6-DoF 自己位置推定、2D 占有格子マップ生成、
/// および RoBart 流 AnnotatingCamera 映像生成を担うサービス。
class ArkitSpatialService() {
  static const _methodChannel = MethodChannel('ai_bot/spatial');
  static const _eventChannel = EventChannel('ai_bot/spatial_events');

  Stream<ArkitSpatialUpdate>? _spatialStream;
  OccupancyGrid? _cachedGrid;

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
    final gridWidth = (event['gridWidth'] as num?)?.toInt();
    final gridHeight = (event['gridHeight'] as num?)?.toInt();
    final cellSizeM = (event['cellSizeM'] as num?)?.toDouble();
    final originX = (event['originX'] as num?)?.toDouble();
    final originZ = (event['originZ'] as num?)?.toDouble();

    if (rawBytes is Uint8List &&
        gridWidth != null &&
        gridHeight != null &&
        gridWidth > 0 &&
        gridHeight > 0 &&
        rawBytes.length == gridWidth * gridHeight) {
      _cachedGrid = OccupancyGrid(
        width: gridWidth,
        height: gridHeight,
        cellSizeM: cellSizeM ?? 0.10,
        originX: originX ?? -(gridWidth * (cellSizeM ?? 0.10)) / 2.0,
        originZ: originZ ?? -(gridHeight * (cellSizeM ?? 0.10)) / 2.0,
        cells: Uint8List.fromList(rawBytes),
      );
    }

    return ArkitSpatialUpdate(
      pose: pose,
      grid: _cachedGrid,
      meshAnchorCount: (event['meshAnchorCount'] as num?)?.toInt() ?? 0,
      personDetected: event['personDetected'] == true,
      faceDetected: event['faceDetected'] == true,
      targetCenterX: (event['targetCx'] as num?)?.toDouble() ?? 0.5,
      targetCenterY: (event['targetCy'] as num?)?.toDouble() ?? 0.5,
      targetWidth: (event['targetWidth'] as num?)?.toDouble() ?? 0.0,
      targetHeight: (event['targetHeight'] as num?)?.toDouble() ?? 0.0,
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

  Future<({bool started, bool lidarMeshActive})> start() async {
    try {
      final res = await _methodChannel.invokeMapMethod<String, dynamic>(
        'start',
      );
      return (
        started: res?['started'] == true,
        lidarMeshActive: res?['lidarMeshActive'] == true,
      );
    } on MissingPluginException {
      return (started: false, lidarMeshActive: false);
    } on PlatformException {
      return (started: false, lidarMeshActive: false);
    }
  }

  Future<void> stop() async {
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
