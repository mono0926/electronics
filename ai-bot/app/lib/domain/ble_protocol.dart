import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// ESP32 (`ai_bot.ino`) と完全一致する BLE GATT 定数およびバイナリプロトコル。
class BleProtocol._() {
  static const String deviceName = 'AI-Bot-ESP32';
  static const String serviceUuid = 'a1b07001-5e4d-4c3b-9a2f-10a1b0700001';
  static const String commandCharUuid = 'a1b07002-5e4d-4c3b-9a2f-10a1b0700001';
  static const String telemetryCharUuid =
      'a1b07003-5e4d-4c3b-9a2f-10a1b0700001';
  static const String authCharUuid = 'a1b07004-5e4d-4c3b-9a2f-10a1b0700001';
  static const String calibrationCharUuid =
      'a1b07005-5e4d-4c3b-9a2f-10a1b0700001';

  static const String defaultBlePin = '202612';
  static const int authNonceLength = 8;
  static const int authResponseLength = 8;
  static const int authResultOk = 0x01;

  static const int calibrationMagic = 0xC1;
  static const int calibrationPayloadLength = 10;
  static const int calibFlagSave = 1 << 0;
  static const int calibFlagReset = 1 << 1;
  static const int defaultCliffStopMm = 90;
  static const int minCliffStopMm = 45;
  static const int maxCliffStopMm = 220;
  static const int minTofOffsetMm = -100;
  static const int maxTofOffsetMm = 100;

  static const int commandHeader = 0xA5;
  static const int cmdFlagEstop = 1 << 0;
  static const int cmdFlagBypassTof = 1 << 1;

  static const int flagFrontBlocked = 1 << 0;
  static const int flagRearBlocked = 1 << 1;
  static const int flagWatchdogStop = 1 << 2;
  static const int flagEstopActive = 1 << 3;
  static const int flagFrontTofOk = 1 << 4;
  static const int flagRearTofOk = 1 << 5;
  static const int flagCliffFront = 1 << 6;
  static const int flagCliffRear = 1 << 7;

  static const int flag2CliffFrontOk = 1 << 0;
  static const int flag2CliffRearOk = 1 << 1;
  static const int flag2DegradedSpeed = 1 << 2;
  static const int flag2TofStaleErr = 1 << 3;
  static const int flag2AuthRequired = 1 << 4;

  static const int invalidDistanceMm = 0xFFFF;

  /// 8 Byte ランダム nonce と共有 PIN から SHA-256 チャレンジ応答 (先頭 8 Bytes) を生成する。
  static Uint8List computeAuthResponse({
    required List<int> nonce,
    required String pin,
  }) {
    final pinBytes = utf8.encode(pin);
    final cappedPin = pinBytes.length > 32 ? pinBytes.sublist(0, 32) : pinBytes;
    final digest = sha256.convert([...nonce, ...cappedPin]);
    return Uint8List.fromList(digest.bytes.sublist(0, authResponseLength));
  }

  /// iPhone -> ESP32 制御コマンド (4 Bytes) を生成する。
  static Uint8List encodeCommand({
    required int leftPct,
    required int rightPct,
    bool emergencyStop = false,
    bool bypassTofGuard = false,
  }) {
    final clampedLeft = leftPct.clamp(-100, 100);
    final clampedRight = rightPct.clamp(-100, 100);
    var flags = 0;
    if (emergencyStop) {
      flags |= cmdFlagEstop;
    }
    if (bypassTofGuard) {
      flags |= cmdFlagBypassTof;
    }
    return Uint8List.fromList([
      commandHeader,
      clampedLeft & 0xFF,
      clampedRight & 0xFF,
      flags & 0xFF,
    ]);
  }

  /// ESP32 -> iPhone テレメトリ (12 Bytes, Little Endian; 8 Bytes 旧形式とも互換) をパースする。
  static BotTelemetry? decodeTelemetry(
    List<int> bytes, {
    DateTime? receivedAt,
  }) {
    if (bytes.length < 8) {
      return null;
    }
    final data = ByteData.sublistView(Uint8List.fromList(bytes));
    final frontMm = data.getUint16(0, Endian.little);
    final rearMm = data.getUint16(2, Endian.little);
    final safetyFlags = data.getUint8(4);
    final safetyFlags2 = data.getUint8(5);
    final uptime100ms = data.getUint16(6, Endian.little);
    final cliffFrontMm = bytes.length >= 12
        ? data.getUint16(8, Endian.little)
        : invalidDistanceMm;
    final cliffRearMm = bytes.length >= 12
        ? data.getUint16(10, Endian.little)
        : invalidDistanceMm;
    return BotTelemetry(
      frontMm: frontMm,
      rearMm: rearMm,
      cliffFrontMm: cliffFrontMm,
      cliffRearMm: cliffRearMm,
      safetyFlags: safetyFlags,
      safetyFlags2: safetyFlags2,
      uptime100ms: uptime100ms,
      receivedAt: receivedAt ?? DateTime.now(),
    );
  }

  /// ESP32 キャリブレーション設定コマンド (10 Bytes, Little Endian) を生成する。
  static Uint8List encodeCalibration(
    BotCalibration calib, {
    bool saveToNvs = true,
    bool resetToDefaults = false,
  }) {
    var flags = 0;
    if (saveToNvs) {
      flags |= calibFlagSave;
    }
    if (resetToDefaults) {
      flags |= calibFlagReset;
    }
    final clamped = resetToDefaults ? BotCalibration.defaults : calib.clamped();
    final data = ByteData(calibrationPayloadLength)
      ..setUint8(0, calibrationMagic)
      ..setUint8(1, flags)
      ..setUint16(2, clamped.cliffFrontStopMm, Endian.little)
      ..setUint16(4, clamped.cliffRearStopMm, Endian.little)
      ..setInt16(6, clamped.frontOffsetMm, Endian.little)
      ..setInt16(8, clamped.rearOffsetMm, Endian.little);
    return data.buffer.asUint8List();
  }

  /// ESP32 から読み取ったキャリブレーション値 (10 Bytes, Little Endian) をパースする。
  static BotCalibration? decodeCalibration(List<int> bytes) {
    if (bytes.length < calibrationPayloadLength) {
      return null;
    }
    final data = ByteData.sublistView(Uint8List.fromList(bytes));
    if (data.getUint8(0) != calibrationMagic) {
      return null;
    }
    final rawCf = data.getUint16(2, Endian.little);
    final rawCr = data.getUint16(4, Endian.little);
    final rawFo = data.getInt16(6, Endian.little);
    final rawRo = data.getInt16(8, Endian.little);
    return BotCalibration(
      cliffFrontStopMm: rawCf == 0
          ? defaultCliffStopMm
          : rawCf.clamp(minCliffStopMm, maxCliffStopMm),
      cliffRearStopMm: rawCr == 0
          ? defaultCliffStopMm
          : rawCr.clamp(minCliffStopMm, maxCliffStopMm),
      frontOffsetMm: rawFo.clamp(minTofOffsetMm, maxTofOffsetMm),
      rearOffsetMm: rawRo.clamp(minTofOffsetMm, maxTofOffsetMm),
    );
  }
}

/// ESP32 の NVS に保存されるセンサーキャリブレーション値。
class const BotCalibration({
  final int cliffFrontStopMm = BleProtocol.defaultCliffStopMm,
  final int cliffRearStopMm = BleProtocol.defaultCliffStopMm,
  final int frontOffsetMm = 0,
  final int rearOffsetMm = 0,
}) {
  static const defaults = BotCalibration();

  BotCalibration clamped() => BotCalibration(
    cliffFrontStopMm: cliffFrontStopMm.clamp(
      BleProtocol.minCliffStopMm,
      BleProtocol.maxCliffStopMm,
    ),
    cliffRearStopMm: cliffRearStopMm.clamp(
      BleProtocol.minCliffStopMm,
      BleProtocol.maxCliffStopMm,
    ),
    frontOffsetMm: frontOffsetMm.clamp(
      BleProtocol.minTofOffsetMm,
      BleProtocol.maxTofOffsetMm,
    ),
    rearOffsetMm: rearOffsetMm.clamp(
      BleProtocol.minTofOffsetMm,
      BleProtocol.maxTofOffsetMm,
    ),
  );

  BotCalibration copyWith({
    int? cliffFrontStopMm,
    int? cliffRearStopMm,
    int? frontOffsetMm,
    int? rearOffsetMm,
  }) => BotCalibration(
    cliffFrontStopMm: cliffFrontStopMm ?? this.cliffFrontStopMm,
    cliffRearStopMm: cliffRearStopMm ?? this.cliffRearStopMm,
    frontOffsetMm: frontOffsetMm ?? this.frontOffsetMm,
    rearOffsetMm: rearOffsetMm ?? this.rearOffsetMm,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BotCalibration &&
          cliffFrontStopMm == other.cliffFrontStopMm &&
          cliffRearStopMm == other.cliffRearStopMm &&
          frontOffsetMm == other.frontOffsetMm &&
          rearOffsetMm == other.rearOffsetMm;

  @override
  int get hashCode => Object.hash(
    cliffFrontStopMm,
    cliffRearStopMm,
    frontOffsetMm,
    rearOffsetMm,
  );

  @override
  String toString() =>
      'BotCalibration(CF=$cliffFrontStopMm, CR=$cliffRearStopMm, '
      'offF=$frontOffsetMm, offR=$rearOffsetMm)';
}

/// ESP32 から通知されるテレメトリデータ。
class const BotTelemetry({
  required final int frontMm,
  required final int rearMm,
  final int cliffFrontMm = BleProtocol.invalidDistanceMm,
  final int cliffRearMm = BleProtocol.invalidDistanceMm,
  required final int safetyFlags,
  final int safetyFlags2 = 0,
  required final int uptime100ms,
  final DateTime? receivedAt,
}) {
  static const empty = BotTelemetry(
    frontMm: BleProtocol.invalidDistanceMm,
    rearMm: BleProtocol.invalidDistanceMm,
    safetyFlags: 0,
    uptime100ms: 0,
  );

  bool get isFrontBlocked => (safetyFlags & BleProtocol.flagFrontBlocked) != 0;
  bool get isRearBlocked => (safetyFlags & BleProtocol.flagRearBlocked) != 0;
  bool get isCliffFrontBlocked =>
      (safetyFlags & BleProtocol.flagCliffFront) != 0;
  bool get isCliffRearBlocked => (safetyFlags & BleProtocol.flagCliffRear) != 0;
  bool get isCliffBlocked => isCliffFrontBlocked || isCliffRearBlocked;
  bool get isWatchdogStopped =>
      (safetyFlags & BleProtocol.flagWatchdogStop) != 0;
  bool get isEstopActive => (safetyFlags & BleProtocol.flagEstopActive) != 0;
  bool get isFrontTofAvailable =>
      (safetyFlags & BleProtocol.flagFrontTofOk) != 0;
  bool get isRearTofAvailable => (safetyFlags & BleProtocol.flagRearTofOk) != 0;
  bool get isCliffFrontTofAvailable =>
      (safetyFlags2 & BleProtocol.flag2CliffFrontOk) != 0;
  bool get isCliffRearTofAvailable =>
      (safetyFlags2 & BleProtocol.flag2CliffRearOk) != 0;
  bool get isDegradedSpeed =>
      (safetyFlags2 & BleProtocol.flag2DegradedSpeed) != 0;
  bool get hasTofStaleError =>
      (safetyFlags2 & BleProtocol.flag2TofStaleErr) != 0;
  bool get isAuthRequired =>
      (safetyFlags2 & BleProtocol.flag2AuthRequired) != 0;

  /// テレメトリが直近 [maxAge] 以内に受信された新鮮なデータかどうかを返す。
  bool isFresh({
    DateTime? now,
    Duration maxAge = const Duration(milliseconds: 800),
  }) {
    final ts = receivedAt;
    if (ts == null) {
      return false;
    }
    final diff = (now ?? DateTime.now()).difference(ts);
    return !diff.isNegative && diff <= maxAge;
  }

  String get frontDisplay =>
      frontMm == BleProtocol.invalidDistanceMm ? '---' : '${frontMm}mm';
  String get rearDisplay =>
      rearMm == BleProtocol.invalidDistanceMm ? '---' : '${rearMm}mm';
  String get cliffFrontDisplay => cliffFrontMm == BleProtocol.invalidDistanceMm
      ? '---'
      : '${cliffFrontMm}mm';
  String get cliffRearDisplay =>
      cliffRearMm == BleProtocol.invalidDistanceMm ? '---' : '${cliffRearMm}mm';
}
