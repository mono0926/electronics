import 'package:ai_bot_app/domain/ble_protocol.dart';

/// 崖センサー校正の結果。
class const CliffCalibrationOutcome({
  required final BotCalibration nextCalibration,
  required final int? frontMedianMm,
  required final int? rearMedianMm,
  required final bool frontCalibrated,
  required final bool rearCalibrated,
  required final String message,
}) {
  bool get ok => frontCalibrated || rearCalibrated;
}

/// 前後水平 ToF 壁距離オフセット校正の結果。
class const WallOffsetCalibrationOutcome({
  required final BotCalibration nextCalibration,
  required final int? medianMeasuredMm,
  required final int? newOffsetMm,
  required final bool ok,
  required final String message,
});

/// ジャイロ直進トリム自動校正の 1 ステップ更新結果。
class const TrimStepResult({
  required final double leftTrim,
  required final double rightTrim,
  required final double bias,
  required final double nextGain,
  required final bool converged,
});

/// センサー校正（崖閾値・壁距離オフセット）と直進トリム収束の純粋計算ヘルパー。
class const CalibrationMath._() {
  static const int minSamples = 3;
  static const double minTrim = 0.70;
  static const double maxTrim = 1;
  static const double maxBias = 0.30;

  /// 有効サンプルから中央値を求める。空なら null を返す。
  static double? median(List<int> samples) {
    if (samples.isEmpty) {
      return null;
    }
    final sorted = List<int>.from(samples)..sort();
    final mid = sorted.length ~/ 2;
    if (sorted.length.isOdd) {
      return sorted[mid].toDouble();
    }
    return (sorted[mid - 1] + sorted[mid]) / 2.0;
  }

  static List<int> _filterValid(List<int> samples) => [
    for (final s in samples)
      if (s > 0 && s < BleProtocol.invalidDistanceMm) s,
  ];

  static ({int? medianMm, int? stopMm, String? error}) _evaluateCliffSensor({
    required String label,
    required List<int> samples,
    required int marginMm,
  }) {
    final valid = _filterValid(samples);
    if (valid.length < minSamples) {
      return (medianMm: null, stopMm: null, error: '$label: 有効データ不足');
    }
    final sorted = List<int>.from(valid)..sort();
    final spread = sorted.last - sorted.first;
    final med = median(sorted)!;
    if (med < 12 || med > 140) {
      return (
        medianMm: med.round(),
        stopMm: null,
        error: '$label: 床距離が範囲外 (${med.round()}mm)',
      );
    }
    if (spread > 40) {
      return (
        medianMm: med.round(),
        stopMm: null,
        error: '$label: 揺らぎ大 (幅${spread}mm)',
      );
    }
    final stopMm = (med.round() + marginMm).clamp(
      BleProtocol.minCliffStopMm,
      BleProtocol.maxCliffStopMm,
    );
    return (medianMm: med.round(), stopMm: stopMm, error: null);
  }

  /// 平坦床の距離サンプルから前後崖センサー閾値を個別に算出する。
  static CliffCalibrationOutcome computeCliffCalibration({
    required List<int> frontSamples,
    required List<int> rearSamples,
    required BotCalibration current,
    int marginMm = 45,
  }) {
    final fRes = _evaluateCliffSensor(
      label: '前CF',
      samples: frontSamples,
      marginMm: marginMm,
    );
    final rRes = _evaluateCliffSensor(
      label: '後CR',
      samples: rearSamples,
      marginMm: marginMm,
    );
    final frontOk = fRes.stopMm != null;
    final rearOk = rRes.stopMm != null;
    final next = current.copyWith(
      cliffFrontStopMm: fRes.stopMm,
      cliffRearStopMm: rRes.stopMm,
    );

    if (!frontOk && !rearOk) {
      return CliffCalibrationOutcome(
        nextCalibration: current,
        frontMedianMm: fRes.medianMm,
        rearMedianMm: rRes.medianMm,
        frontCalibrated: false,
        rearCalibrated: false,
        message: '平らな床で校正できませんでした（${fRes.error} / ${rRes.error}）',
      );
    }

    final parts = <String>[
      if (frontOk)
        '前CF: 床${fRes.medianMm}mm→閾値${fRes.stopMm}mm'
      else
        '${fRes.error}(既存${current.cliffFrontStopMm}mm維持)',
      if (rearOk)
        '後CR: 床${rRes.medianMm}mm→閾値${rRes.stopMm}mm'
      else
        '${rRes.error}(既存${current.cliffRearStopMm}mm維持)',
    ];
    return CliffCalibrationOutcome(
      nextCalibration: next,
      frontMedianMm: fRes.medianMm,
      rearMedianMm: rRes.medianMm,
      frontCalibrated: frontOk,
      rearCalibrated: rearOk,
      message: '崖センサー校正完了: ${parts.join(' / ')}',
    );
  }

  /// 壁から [targetMm] 離した状態の実測値から、冪等な絶対オフセットを算出する。
  static WallOffsetCalibrationOutcome computeWallOffsetCalibration({
    required bool isFront,
    required int targetMm,
    required List<int> samples,
    required BotCalibration current,
  }) {
    final label = isFront ? '前面ToF' : '後面ToF';
    final valid = _filterValid(samples);
    if (valid.length < minSamples) {
      return WallOffsetCalibrationOutcome(
        nextCalibration: current,
        medianMeasuredMm: null,
        newOffsetMm: null,
        ok: false,
        message: '$label: 有効データ不足（壁に向けて静止させてください）',
      );
    }
    final sorted = List<int>.from(valid)..sort();
    final spread = sorted.last - sorted.first;
    final med = median(sorted)!;
    if (med < 30 || med > 500) {
      return WallOffsetCalibrationOutcome(
        nextCalibration: current,
        medianMeasuredMm: med.round(),
        newOffsetMm: null,
        ok: false,
        message: '$label: 距離が範囲外です (${med.round()}mm / 目安 ${targetMm}mm)',
      );
    }
    if (spread > 35) {
      return WallOffsetCalibrationOutcome(
        nextCalibration: current,
        medianMeasuredMm: med.round(),
        newOffsetMm: null,
        ok: false,
        message: '$label: 値が安定しません（揺らぎ幅 ${spread}mm）',
      );
    }
    final baseOffset = isFront ? current.frontOffsetMm : current.rearOffsetMm;
    final rawOffset = baseOffset + (targetMm - med.round());
    final newOffset = rawOffset.clamp(
      BleProtocol.minTofOffsetMm,
      BleProtocol.maxTofOffsetMm,
    );
    final next = isFront
        ? current.copyWith(frontOffsetMm: newOffset)
        : current.copyWith(rearOffsetMm: newOffset);
    final signed = newOffset >= 0 ? '+$newOffset' : '$newOffset';
    return WallOffsetCalibrationOutcome(
      nextCalibration: next,
      medianMeasuredMm: med.round(),
      newOffsetMm: newOffset,
      ok: true,
      message:
          '$label 校正完了: 実測${med.round()}mm → 基準${targetMm}mm (補正 ${signed}mm)',
    );
  }

  /// 左右トリムから符号付きバイアス（`>0` で左を減速、`[-0.30, +0.30]`）を求める。
  static double biasFromTrims(double leftTrim, double rightTrim) {
    final raw = (1.0 - leftTrim) - (1.0 - rightTrim);
    return raw.clamp(-maxBias, maxBias);
  }

  /// 符号付きバイアスから左右トリム（`0.01` 刻み、`[0.70, 1.00]`）を算出する。
  static ({double leftTrim, double rightTrim}) trimsFromBias(double bias) {
    final clamped = bias.clamp(-maxBias, maxBias);
    final roundedMag = ((clamped.abs() * 100.0).round() / 100.0).clamp(
      0.0,
      maxBias,
    );
    if (roundedMag == 0.0) {
      return (leftTrim: maxTrim, rightTrim: maxTrim);
    }
    if (clamped > 0) {
      return (
        leftTrim: ((maxTrim - roundedMag) * 100.0).round() / 100.0,
        rightTrim: maxTrim,
      );
    }
    return (
      leftTrim: maxTrim,
      rightTrim: ((maxTrim - roundedMag) * 100.0).round() / 100.0,
    );
  }

  /// ジャイロのヨー角ドリフト `deltaYawDeg`（`+`＝右旋回＝左が強い）から
  /// 次回の左右トリムを算出する。符号反転時はゲインを半減して発振を防ぐ。
  static TrimStepResult computeNextTrimStep({
    required double currentBias,
    required double deltaYawDeg,
    double? previousDeltaYawDeg,
    double currentGain = 0.012,
    double toleranceDeg = 2.0,
    double maxStep = 0.08,
  }) {
    final currentTrims = trimsFromBias(currentBias);
    if (deltaYawDeg.abs() <= toleranceDeg) {
      return TrimStepResult(
        leftTrim: currentTrims.leftTrim,
        rightTrim: currentTrims.rightTrim,
        bias: currentBias,
        nextGain: currentGain,
        converged: true,
      );
    }
    var effectiveGain = currentGain;
    if (previousDeltaYawDeg != null && previousDeltaYawDeg * deltaYawDeg < 0) {
      effectiveGain = (currentGain * 0.5).clamp(0.003, 0.02);
    }
    final step = (deltaYawDeg * effectiveGain).clamp(-maxStep, maxStep);
    final nextBias = (currentBias + step).clamp(-maxBias, maxBias);
    final nextTrims = trimsFromBias(nextBias);
    return TrimStepResult(
      leftTrim: nextTrims.leftTrim,
      rightTrim: nextTrims.rightTrim,
      bias: nextBias,
      nextGain: effectiveGain,
      converged: false,
    );
  }
}
