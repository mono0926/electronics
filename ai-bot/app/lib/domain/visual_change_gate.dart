import 'dart:math' as math;

import 'package:ai_bot_app/domain/body_sense.dart';
import 'package:ai_bot_app/domain/robot_state.dart';

/// Proactive Video ON 時に「変化がある時だけ高頻度・静止時は間引き」制御するゲート。
class VisualChangeGate() {
  DateTime? _lastSentAt;
  bool _lastFaceVisible = false;
  bool _lastSmiling = false;
  HandGesture _lastHandGesture = HandGesture.none;
  int _lastDistanceMm = 0xFFFF;

  void reset() {
    _lastSentAt = null;
    _lastFaceVisible = false;
    _lastSmiling = false;
    _lastHandGesture = HandGesture.none;
    _lastDistanceMm = 0xFFFF;
  }

  /// 今回映像フレームを送るべきか判定し、送る場合は比較基準スナップショットを更新する。
  bool shouldSendFrame({
    required DateTime now,
    required int baseIntervalSec,
    required FaceDetectionResult face,
    required bool spatialActive,
    required bool playActive,
    bool forceImmediate = false,
    bool bypassRateLimit = false,
    double minActiveIntervalSec = 1.0,
  }) {
    final faceVisible = face.detected || face.personDetected;
    final smiling = face.isSmiling;
    final gesture = face.handGesture;
    final distMm = face.sourceIsFront ? face.frontDepthMm : face.rearDepthMinMm;
    final distChanged =
        distMm != 0xFFFF &&
        _lastDistanceMm != 0xFFFF &&
        (distMm - _lastDistanceMm).abs() >= 180;

    final hasSceneChange =
        forceImmediate ||
        faceVisible != _lastFaceVisible ||
        (smiling && !_lastSmiling) ||
        (gesture != HandGesture.none && gesture != _lastHandGesture) ||
        distChanged;

    final lastSent = _lastSentAt;
    if (bypassRateLimit || lastSent == null) {
      _recordSent(now, faceVisible, smiling, gesture, distMm);
      return true;
    }

    final elapsedSec = now.difference(lastSent).inMilliseconds / 1000.0;
    final floorSec = math.max(1, minActiveIntervalSec).toDouble();
    final minAllowedSec = (spatialActive || playActive || hasSceneChange)
        ? floorSec
        : math.max(baseIntervalSec * 3, 6).toDouble();

    if (elapsedSec >= minAllowedSec) {
      _recordSent(now, faceVisible, smiling, gesture, distMm);
      return true;
    }
    return false;
  }

  void _recordSent(
    DateTime now,
    bool faceVisible,
    bool smiling,
    HandGesture gesture,
    int distMm,
  ) {
    _lastSentAt = now;
    _lastFaceVisible = faceVisible;
    _lastSmiling = smiling;
    _lastHandGesture = gesture;
    if (distMm != 0xFFFF) {
      _lastDistanceMm = distMm;
    }
  }
}
