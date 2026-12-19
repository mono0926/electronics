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

/// 持ち上げ（基準重力ベクトルからの符号付き傾き角 0..180°）と揺らし（加速度ピーク）をデバウンス判定する。
class BodySenseDetector({
  final double pickupTiltDeg = 32.0,
  final double settleTiltDeg = 20.0,
  final int requiredConfirmSamples = 3,
  final Duration minConfirmDuration = Duration.zero,
  final Duration stationaryRecalibrateDuration = const Duration(
    milliseconds: 3500,
  ),
  final double stationaryMaxDriftDeg = 4.0,
  final double shakeDeltaThresholdMs2 = 6.5,
  final Duration shakeWindow = const Duration(milliseconds: 900),
  final Duration shakeCooldown = const Duration(seconds: 4),
}) {
  bool _isPickedUp = false;
  int _tiltUpStreak = 0;
  int _tiltDownStreak = 0;
  DateTime? _tiltUpSince;
  DateTime? _tiltDownSince;
  DateTime? _stationarySince;
  double _stationaryRefX = 0;
  double _stationaryRefY = 1;
  double _stationaryRefZ = 0;
  int _stationarySamples = 0;
  bool _baseCalibrated = false;
  double _baseX = 0;
  double _baseY = 1;
  double _baseZ = 0;
  final ListQueue<DateTime> _shakePeaks = ListQueue<DateTime>();
  DateTime? _lastShakeEventAt;

  bool get isPickedUp => _isPickedUp;

  void reset() {
    _isPickedUp = false;
    _tiltUpStreak = 0;
    _tiltDownStreak = 0;
    _tiltUpSince = null;
    _tiltDownSince = null;
    _stationarySince = null;
    _stationaryRefX = 0;
    _stationaryRefY = 1;
    _stationaryRefZ = 0;
    _stationarySamples = 0;
    _baseCalibrated = false;
    _baseX = 0;
    _baseY = 1;
    _baseZ = 0;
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

    final gx = x / mag;
    final gy = y / mag;
    final gz = z / mag;

    // 起動直後の静止状態（≈1g）から設置基準の単位重力ベクトルを自動キャリブレーション
    // 横向き・30〜45°傾斜クレードルでの起動でも 0° 基準となり誤って「抱っこ中」に張り付かない。
    // 基準未確定の間は持ち上げ判定を行わず、最初の静止姿勢を待つ。
    if (!_baseCalibrated) {
      if ((mag - 9.80665).abs() <= 1.8) {
        _baseX = gx;
        _baseY = gy;
        _baseZ = gz;
        _baseCalibrated = true;
      }
      return BodyPostureEvent.none;
    }

    // 符号付き内積で真の傾き角 [0°..180°] を算出（逆さま 180°・横持ち 90° で 0° 誤復帰しない）
    final dot = (gx * _baseX + gy * _baseY + gz * _baseZ).clamp(-1.0, 1.0);
    final tiltDeg = math.acos(dot) * 180.0 / math.pi;

    if (!_isPickedUp) {
      if (tiltDeg >= pickupTiltDeg) {
        _tiltUpStreak++;
        _tiltUpSince ??= ts;
        final durOk = ts.difference(_tiltUpSince!) >= minConfirmDuration;
        if (_tiltUpStreak >= requiredConfirmSamples && durOk) {
          _isPickedUp = true;
          _tiltUpStreak = 0;
          _tiltDownStreak = 0;
          _tiltUpSince = null;
          _tiltDownSince = null;
          return BodyPostureEvent.pickedUp;
        }
      } else {
        _tiltUpStreak = 0;
        _tiltUpSince = null;
      }
      return BodyPostureEvent.none;
    }

    if (tiltDeg <= settleTiltDeg) {
      _stationarySince = null;
      _stationarySamples = 0;
      _tiltDownStreak++;
      _tiltDownSince ??= ts;
      final durOk = ts.difference(_tiltDownSince!) >= minConfirmDuration;
      if (_tiltDownStreak >= requiredConfirmSamples && durOk) {
        _isPickedUp = false;
        _tiltDownStreak = 0;
        _tiltUpStreak = 0;
        _tiltDownSince = null;
        _tiltUpSince = null;
        return BodyPostureEvent.putDown;
      }
    } else {
      _tiltDownStreak = 0;
      _tiltDownSince = null;
      // 机平置き起動→クレードル装着など、新姿勢で振動なく一定時間静置された場合は
      // 基準重力ベクトルを自動再キャリブレーションして「抱っこ中」張り付きを解消する
      if ((mag - 9.80665).abs() <= 0.6) {
        if (_stationarySince == null) {
          _stationaryRefX = gx;
          _stationaryRefY = gy;
          _stationaryRefZ = gz;
          _stationarySince = ts;
          _stationarySamples = 1;
        } else {
          final driftDot =
              (gx * _stationaryRefX +
                      gy * _stationaryRefY +
                      gz * _stationaryRefZ)
                  .clamp(-1.0, 1.0);
          final driftDeg = math.acos(driftDot) * 180.0 / math.pi;
          if (driftDeg <= stationaryMaxDriftDeg) {
            _stationarySamples++;
            if (_stationarySamples >= 6 &&
                ts.difference(_stationarySince!) >=
                    stationaryRecalibrateDuration) {
              _baseX = gx;
              _baseY = gy;
              _baseZ = gz;
              _isPickedUp = false;
              _tiltDownStreak = 0;
              _tiltUpStreak = 0;
              _tiltDownSince = null;
              _tiltUpSince = null;
              _stationarySince = null;
              _stationarySamples = 0;
              return BodyPostureEvent.putDown;
            }
          } else {
            _stationaryRefX = gx;
            _stationaryRefY = gy;
            _stationaryRefZ = gz;
            _stationarySince = ts;
            _stationarySamples = 1;
          }
        }
      } else {
        _stationarySince = null;
        _stationarySamples = 0;
      }
    }
    return BodyPostureEvent.none;
  }
}
