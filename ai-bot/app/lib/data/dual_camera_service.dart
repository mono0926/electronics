import 'dart:async';

import 'package:ai_bot_app/data/pigeon_stream_helper.dart';
import 'package:ai_bot_app/domain/ambient_senses.dart';
import 'package:ai_bot_app/domain/body_sense.dart';
import 'package:ai_bot_app/domain/robot_state.dart';
import 'package:ai_bot_app/src/generated/ai_bot_api.g.dart';
import 'package:flutter/services.dart';

/// iOS ネイティブ (`DualCameraVisionPlugin.swift` / Pigeon `DualCameraHostApi`) と連携し、
/// 前面カメラ + 背面超広角カメラの同時利用と Apple Vision 顔検出ストリームを扱うサービス。
class DualCameraService({DualCameraHostApi? api}) {
  final DualCameraHostApi _api = api ?? DualCameraHostApi();
  Stream<FaceDetectionResult>? _visionStream;

  Stream<FaceDetectionResult> get visionStream {
    _visionStream ??= createReusablePigeonBroadcastStream(
      () => _api.visionEvents().map(_fromDto),
      onSourceError: (_, _) {
        // 非対応プラットフォーム / 権限未許可時は無視
      },
    );
    return _visionStream!;
  }

  static FaceDetectionResult _fromDto(VisionEventDto dto) {
    final rawRecognizedName = dto.recognizedPersonName.trim();
    return FaceDetectionResult(
      detected: dto.detected,
      centerX: dto.cx,
      centerY: dto.cy,
      width: dto.width,
      height: dto.height,
      dualCameraActive: dto.dualActive,
      activeCamera: dto.activeCamera,
      personDetected: dto.personDetected,
      personCenterX: dto.personCx,
      personCenterY: dto.personCy,
      personWidth: dto.personWidth,
      personHeight: dto.personHeight,
      sourceIsFront: dto.sourceIsFront,
      sessionInterrupted: dto.interrupted ?? false,
      lidarActive: dto.lidarActive,
      rearDepthMinMm: dto.rearDepthMinMm,
      rearDepthLeftMm: dto.rearDepthLeftMm,
      rearDepthCenterMm: dto.rearDepthCenterMm,
      rearDepthRightMm: dto.rearDepthRightMm,
      frontTrueDepthActive: dto.frontTrueDepthActive,
      frontDepthMm: dto.frontDepthMm,
      smileScore: dto.smileScore,
      isLookingAtRobot: dto.isLookingAtRobot,
      handGesture: HandGesture.parse(dto.handGesture),
      handCenterX: dto.handCx,
      handCenterY: dto.handCy,
      handConfidence: dto.handConfidence,
      bodyPose: BodyPoseAction.parse(dto.bodyPose),
      ambientBrightness: dto.ambientBrightness,
      recognizedPersonName: rawRecognizedName.isEmpty
          ? null
          : rawRecognizedName,
      recognizedPersonConfidence: dto.recognizedPersonConfidence,
    );
  }

  static List<String> _cleanNames(List<String> raw) => [
    for (final item in raw)
      if (item.trim().isNotEmpty) item.trim(),
  ];

  Future<bool> isMultiCamSupported() async {
    try {
      return await _api.isMultiCamSupported();
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> isLiDARSupported() async {
    try {
      return await _api.isLiDARSupported();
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
      final result = await _api.start(dualCamera, preferredCamera);
      return (
        dualActive: result.dualActive,
        activeCamera: result.activeCamera,
        lidarActive: result.lidarActive,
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
      await _api.switchCamera(camera);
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
      return await _api.captureJpeg(modeArg, maxWidth, quality);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  Future<void> setVisionThrottle({required double minIntervalSec}) async {
    try {
      await _api.setVisionThrottle(minIntervalSec);
    } on MissingPluginException {
      // noop
    } on PlatformException {
      // noop
    }
  }

  Future<bool> isTelephotoSupported() async {
    try {
      return await _api.isTelephotoSupported();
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
      final res = await _api.captureTelephotoJpeg(maxWidth, quality);
      if (res == null) {
        return null;
      }
      return (
        jpeg: res.jpeg,
        opticalTelephoto: res.opticalTelephoto,
      );
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  Future<void> setDepthHeatmapEnabled({required bool enabled}) async {
    try {
      await _api.setDepthHeatmapEnabled(enabled);
    } on MissingPluginException {
      // noop
    } on PlatformException {
      // noop
    }
  }

  Future<Uint8List?> captureDepthHeatmapJpeg() async {
    try {
      return await _api.captureDepthHeatmapJpeg();
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// 最新カメラフレームからオンデバイス OCR（日本語・英語）で文字を読み取る。
  Future<Map<String, dynamic>> recognizeText({String source = 'rear'}) async {
    try {
      final res = await _api.recognizeText(source);
      return {
        'ok': res.ok,
        if (res.source != null) 'source': res.source,
        'text': res.text,
        'lines': res.lines,
        if (res.error != null) 'error': res.error,
      };
    } on MissingPluginException {
      return {
        'ok': false,
        'text': '',
        'lines': const <String>[],
        'error': 'unavailable',
      };
    } on PlatformException catch (e) {
      return {
        'ok': false,
        'text': '',
        'lines': const <String>[],
        'error': e.code == 'channel-error' ? 'unavailable' : 'ocr_failed',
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
      final res = await _api.enrollFace(trimmed);
      return (
        enrolled: res.enrolled,
        sampleCount: res.sampleCount,
        names: _cleanNames(res.names),
        error: res.error,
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
      return _cleanNames(await _api.listEnrolledFaces());
    } on MissingPluginException {
      return const [];
    } on PlatformException {
      return const [];
    }
  }

  Future<List<String>> deleteEnrolledFace(String name) async {
    try {
      return _cleanNames(await _api.deleteEnrolledFace(name.trim()));
    } on MissingPluginException {
      return const [];
    } on PlatformException {
      return const [];
    }
  }

  Future<void> clearEnrolledFaces() async {
    try {
      await _api.clearEnrolledFaces();
    } on MissingPluginException {
      // noop
    } on PlatformException {
      // noop
    }
  }

  Future<void> stop() async {
    try {
      await _api.stop();
    } on MissingPluginException {
      // noop
    } on PlatformException {
      // noop
    }
  }
}
