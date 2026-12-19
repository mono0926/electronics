import 'dart:collection';
import 'dart:math' as math;

/// Apple Vision で検出するハンドジェスチャー種別。
enum HandGesture() {
  none,
  openPalm,
  wave,
  peace,
  fist;

  String get displayLabel => switch (this) {
    HandGesture.none => '',
    HandGesture.openPalm => '✋ ストップ/パー',
    HandGesture.wave => '👋 てふり',
    HandGesture.peace => '✌️ ピース/チョキ',
    HandGesture.fist => '✊ グー',
  };

  static HandGesture parse(String? raw) => switch ((raw ?? '').trim()) {
    'open_palm' || 'openPalm' => HandGesture.openPalm,
    'wave' => HandGesture.wave,
    'peace' => HandGesture.peace,
    'fist' => HandGesture.fist,
    _ => HandGesture.none,
  };
}

/// 顔画面上の部位別タッチ領域。
enum TouchZone() {
  forehead,
  leftCheek,
  rightCheek,
  chin;

  String get displayLabel => switch (this) {
    TouchZone.forehead => 'おでこ',
    TouchZone.leftCheek => '左ほっぺ',
    TouchZone.rightCheek => '右ほっぺ',
    TouchZone.chin => 'あごの下',
  };
}

/// 正規化タッチ座標 (0..1) から顔上の触覚ゾーンを分類する。
class const TouchZoneClassifier._() {
  static TouchZone classify({
    required double normalizedX,
    required double normalizedY,
  }) {
    final x = normalizedX.clamp(0.0, 1.0);
    final y = normalizedY.clamp(0.0, 1.0);
    if (y < 0.36) {
      return TouchZone.forehead;
    }
    if (y > 0.72) {
      return TouchZone.chin;
    }
    return x < 0.5 ? TouchZone.leftCheek : TouchZone.rightCheek;
  }
}

/// 加速度センサー (IMU) から検出する身体姿勢イベント。
enum BodyPostureEvent() {
  none,
  pickedUp,
  putDown,
  shaken,
}

/// 持ち上げ（ロール/ピッチ角）と揺らし（加速度ピーク）をデバウンス判定する。
class BodySenseDetector({
  final double pickupTiltDeg = 32.0,
  final double settleTiltDeg = 20.0,
  final int requiredConfirmSamples = 3,
  final double shakeDeltaThresholdMs2 = 6.5,
  final Duration shakeWindow = const Duration(milliseconds: 900),
  final Duration shakeCooldown = const Duration(seconds: 4),
}) {
  bool _isPickedUp = false;
  int _tiltUpStreak = 0;
  int _tiltDownStreak = 0;
  final ListQueue<DateTime> _shakePeaks = ListQueue<DateTime>();
  DateTime? _lastShakeEventAt;

  bool get isPickedUp => _isPickedUp;

  void reset() {
    _isPickedUp = false;
    _tiltUpStreak = 0;
    _tiltDownStreak = 0;
    _shakePeaks.clear();
    _lastShakeEventAt = null;
  }

  /// 3軸加速度 [m/s^2] を入力し、姿勢変化や揺らしイベントを返す。
  BodyPostureEvent updateAccelerometer({
    required double x,
    required double y,
    required double z,
    DateTime? now,
  }) {
    final mag = math.sqrt(x * x + y * y + z * z);
    if (!mag.isFinite || mag < 1.0) {
      return BodyPostureEvent.none;
    }
    final ts = now ?? DateTime.now();

    // 強い振動（揺らし）の検出
    if ((mag - 9.80665).abs() >= shakeDeltaThresholdMs2) {
      _shakePeaks.addLast(ts);
      while (_shakePeaks.isNotEmpty &&
          ts.difference(_shakePeaks.first) > shakeWindow) {
        _shakePeaks.removeFirst();
      }
      final cooldownPassed =
          _lastShakeEventAt == null ||
          ts.difference(_lastShakeEventAt!) >= shakeCooldown;
      if (_shakePeaks.length >= 3 && cooldownPassed) {
        _shakePeaks.clear();
        _lastShakeEventAt = ts;
        return BodyPostureEvent.shaken;
      }
    }

    // 重力方向からの傾き角推定（直立接地からのロール/ピッチ傾斜）
    // 縦横の設置姿勢に依存しないよう最大軸成分の余弦で角度を求める
    final maxAxis = math.max(x.abs(), math.max(y.abs(), z.abs()));
    final cosTilt = (maxAxis / mag).clamp(0.0, 1.0);
    final tiltDeg = math.acos(cosTilt) * 180.0 / math.pi;

    if (!_isPickedUp) {
      if (tiltDeg >= pickupTiltDeg) {
        _tiltUpStreak++;
        if (_tiltUpStreak >= requiredConfirmSamples) {
          _isPickedUp = true;
          _tiltUpStreak = 0;
          _tiltDownStreak = 0;
          return BodyPostureEvent.pickedUp;
        }
      } else {
        _tiltUpStreak = 0;
      }
      return BodyPostureEvent.none;
    }

    if (tiltDeg <= settleTiltDeg) {
      _tiltDownStreak++;
      if (_tiltDownStreak >= requiredConfirmSamples) {
        _isPickedUp = false;
        _tiltDownStreak = 0;
        _tiltUpStreak = 0;
        return BodyPostureEvent.putDown;
      }
    } else {
      _tiltDownStreak = 0;
    }
    return BodyPostureEvent.none;
  }
}
