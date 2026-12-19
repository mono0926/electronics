import 'dart:async';

import 'package:ai_bot_app/domain/ambient_senses.dart';
import 'package:ai_bot_app/domain/body_sense.dart';
import 'package:ai_bot_app/domain/robot_state.dart';
import 'package:flutter/services.dart';

/// iOS ネイティブ (`DualCameraVisionPlugin.swift`) と連携し、
/// 前面カメラ + 背面超広角カメラの同時利用 (AVCaptureMultiCamSession) と
/// Apple Vision 顔検出ストリームを扱うサービス。
class DualCameraService() {
  static const _methodChannel = MethodChannel('ai_bot/camera');
  static const _visionChannel = EventChannel('ai_bot/vision_events');

  Stream<FaceDetectionResult>? _visionStream;

  Stream<FaceDetectionResult> get visionStream {
    _visionStream ??= _visionChannel
        .receiveBroadcastStream()
        .map((event) {
          if (event is Map) {
            return _parseFace(event);
          }
          return FaceDetectionResult.none;
        })
        .handleError((Object _) {
          // 非対応プラットフォーム / 権限未許可時は無視
        });
    return _visionStream!;
  }

  static FaceDetectionResult _parseFace(Map<Object?, Object?> event) {
    final rawRecognizedName =
        (event['recognizedPersonName'] as String? ?? '').trim();
    return FaceDetectionResult(
      detected: event['detected'] == true,
      centerX: (event['cx'] as num?)?.toDouble() ?? 0.5,
      centerY: (event['cy'] as num?)?.toDouble() ?? 0.5,
      width: (event['width'] as num?)?.toDouble() ?? 0.0,
      height: (event['height'] as num?)?.toDouble() ?? 0.0,
      dualCameraActive: event['dualActive'] == true,
      activeCamera: event['activeCamera'] as String? ?? 'front',
      personDetected: event['personDetected'] == true,
      personCenterX: (event['personCx'] as num?)?.toDouble() ?? 0.5,
      personCenterY: (event['personCy'] as num?)?.toDouble() ?? 0.5,
      personWidth: (event['personWidth'] as num?)?.toDouble() ?? 0.0,
      personHeight: (event['personHeight'] as num?)?.toDouble() ?? 0.0,
      sourceIsFront: event['sourceIsFront'] as bool? ?? true,
      sessionInterrupted: event['interrupted'] == true,
      lidarActive: event['lidarActive'] == true,
      rearDepthMinMm: (event['rearDepthMinMm'] as num?)?.toInt() ?? 0xFFFF,
      rearDepthLeftMm: (event['rearDepthLeftMm'] as num?)?.toInt() ?? 0xFFFF,
      rearDepthCenterMm:
          (event['rearDepthCenterMm'] as num?)?.toInt() ?? 0xFFFF,
      rearDepthRightMm: (event['rearDepthRightMm'] as num?)?.toInt() ?? 0xFFFF,
      frontTrueDepthActive: event['frontTrueDepthActive'] == true,
      frontDepthMm: (event['frontDepthMm'] as num?)?.toInt() ?? 0xFFFF,
      smileScore: (event['smileScore'] as num?)?.toDouble() ?? 0.0,
      isLookingAtRobot: event['isLookingAtRobot'] == true,
      handGesture: HandGesture.parse(event['handGesture'] as String?),
      handCenterX: (event['handCx'] as num?)?.toDouble() ?? 0.5,
      handCenterY: (event['handCy'] as num?)?.toDouble() ?? 0.5,
      handConfidence: (event['handConfidence'] as num?)?.toDouble() ?? 0.0,
      bodyPose: BodyPoseAction.parse(event['bodyPose'] as String?),
      ambientBrightness:
          (event['ambientBrightness'] as num?)?.toDouble() ?? 0.5,
      recognizedPersonName: rawRecognizedName.isEmpty
          ? null
          : rawRecognizedName,
      recognizedPersonConfidence:
          (event['recognizedPersonConfidence'] as num?)?.toDouble() ?? 0.0,
    );
  }

  static List<String> _extractNames(dynamic raw) {
    final list = raw is Map ? raw['names'] : raw;
    if (list is! List) {
      return const [];
    }
    return [
      for (final item in list)
        if (item is String && item.trim().isNotEmpty) item.trim(),
    ];
  }

  Future<bool> isMultiCamSupported() async {
    try {
      final supported = await _methodChannel.invokeMethod<bool>(
        'isMultiCamSupported',
      );
      return supported ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> isLiDARSupported() async {
    try {
      final supported = await _methodChannel.invokeMethod<bool>(
        'isLiDARSupported',
      );
      return supported ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<({bool dualActive, String activeCamera, bool lidarActive})> start({
    required bool dualCamera,
    String preferredCamera = 'front',
  }) async {
    try {
      final result = await _methodChannel.invokeMapMethod<String, dynamic>(
        'start',
        {
          'dualCamera': dualCamera,
          'preferredCamera': preferredCamera,
        },
      );
      return (
        dualActive: result?['dualActive'] == true,
        activeCamera: result?['activeCamera'] as String? ?? preferredCamera,
        lidarActive: result?['lidarActive'] == true,
      );
    } on MissingPluginException {
      return (
        dualActive: false,
        activeCamera: preferredCamera,
        lidarActive: false,
      );
    } on PlatformException {
      return (
        dualActive: false,
        activeCamera: preferredCamera,
        lidarActive: false,
      );
    }
  }

  Future<void> switchCamera(String camera) async {
    try {
      await _methodChannel.invokeMethod<void>(
        'switchCamera',
        {'camera': camera},
      );
    } on MissingPluginException {
      // デスクトップ/テスト環境
    } on PlatformException {
      // 失敗時は現状維持
    }
  }

  Future<Uint8List?> captureJpeg({
    required CameraCaptureMode mode,
    int maxWidth = 768,
    double quality = 0.70,
  }) async {
    final modeArg = switch (mode) {
      CameraCaptureMode.dualComposite => 'composite',
      CameraCaptureMode.frontOnly => 'front',
      CameraCaptureMode.rearUltraWide => 'rear',
    };
    try {
      return await _methodChannel.invokeMethod<Uint8List>('captureJpeg', {
        'mode': modeArg,
        'maxWidth': maxWidth,
        'quality': quality,
      });
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  Future<void> setVisionThrottle({required double minIntervalSec}) async {
    try {
      await _methodChannel.invokeMethod<void>('setVisionThrottle', {
        'minIntervalSec': minIntervalSec,
      });
    } on MissingPluginException {
      // noop
    } on PlatformException {
      // noop
    }
  }

  Future<bool> isTelephotoSupported() async {
    try {
      final supported = await _methodChannel.invokeMethod<bool>(
        'isTelephotoSupported',
      );
      return supported ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<({Uint8List jpeg, bool opticalTelephoto})?> captureTelephotoJpeg({
    int maxWidth = 1024,
    double quality = 0.80,
  }) async {
    try {
      final res = await _methodChannel.invokeMapMethod<String, dynamic>(
        'captureTelephotoJpeg',
        {'maxWidth': maxWidth, 'quality': quality},
      );
      final bytes = res?['jpeg'];
      if (bytes is! Uint8List) {
        return null;
      }
      return (
        jpeg: bytes,
        opticalTelephoto: res?['opticalTelephoto'] == true,
      );
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  Future<void> setDepthHeatmapEnabled({required bool enabled}) async {
    try {
      await _methodChannel.invokeMethod<void>('setDepthHeatmapEnabled', {
        'enabled': enabled,
      });
    } on MissingPluginException {
      // noop
    } on PlatformException {
      // noop
    }
  }

  Future<Uint8List?> captureDepthHeatmapJpeg() async {
    try {
      return await _methodChannel.invokeMethod<Uint8List>(
        'captureDepthHeatmapJpeg',
      );
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// 最新カメラフレームからオンデバイス OCR（日本語・英語）で文字を読み取る。
  Future<Map<String, dynamic>> recognizeText({String source = 'rear'}) async {
    try {
      final res = await _methodChannel.invokeMapMethod<String, dynamic>(
        'recognizeText',
        {'source': source},
      );
      return res ??
          {'ok': false, 'text': '', 'lines': const <String>[], 'error': 'none'};
    } on MissingPluginException {
      return {
        'ok': false,
        'text': '',
        'lines': const <String>[],
        'error': 'unavailable',
      };
    } on PlatformException {
      return {
        'ok': false,
        'text': '',
        'lines': const <String>[],
        'error': 'ocr_failed',
      };
    }
  }

  Future<({bool enrolled, int sampleCount, List<String> names, String? error})>
  enrollFace(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      return (
        enrolled: false,
        sampleCount: 0,
        names: const <String>[],
        error: '名前を入力してください',
      );
    }
    try {
      final res = await _methodChannel.invokeMapMethod<String, dynamic>(
        'enrollFace',
        {'name': trimmed},
      );
      return (
        enrolled: res?['enrolled'] == true,
        sampleCount: (res?['sampleCount'] as num?)?.toInt() ?? 0,
        names: _extractNames(res?['names']),
        error: res?['error'] as String?,
      );
    } on MissingPluginException {
      return (
        enrolled: false,
        sampleCount: 0,
        names: const <String>[],
        error: 'この端末では顔登録に対応していません',
      );
    } on PlatformException catch (e) {
      return (
        enrolled: false,
        sampleCount: 0,
        names: const <String>[],
        error: e.message ?? '顔登録に失敗しました',
      );
    }
  }

  Future<List<String>> listEnrolledFaces() async {
    try {
      final res = await _methodChannel.invokeMethod<dynamic>(
        'listEnrolledFaces',
      );
      return _extractNames(res);
    } on MissingPluginException {
      return const [];
    } on PlatformException {
      return const [];
    }
  }

  Future<List<String>> deleteEnrolledFace(String name) async {
    try {
      final res = await _methodChannel.invokeMethod<dynamic>(
        'deleteEnrolledFace',
        {'name': name.trim()},
      );
      return _extractNames(res);
    } on MissingPluginException {
      return const [];
    } on PlatformException {
      return const [];
    }
  }

  Future<void> clearEnrolledFaces() async {
    try {
      await _methodChannel.invokeMethod<void>('clearEnrolledFaces');
    } on MissingPluginException {
      // noop
    } on PlatformException {
      // noop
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
}
