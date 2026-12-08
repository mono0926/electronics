import 'dart:typed_data';

import 'package:ai_bot_app/domain/ble_protocol.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('BleProtocol', () {
    test(
      'encodes 4-byte command packet with signed motor values and flags',
      () {
        final bytes = BleProtocol.encodeCommand(
          leftPct: 60,
          rightPct: -45,
          emergencyStop: true,
          bypassTofGuard: true,
        );

        expect(bytes.length, 4);
        expect(bytes[0], 0xA5);
        expect(bytes[1].toSigned(8), 60);
        expect(bytes[2].toSigned(8), -45);
        expect(
          bytes[3],
          BleProtocol.cmdFlagEstop | BleProtocol.cmdFlagBypassTof,
        );
      },
    );

    test('clamps motor speeds outside -100..100', () {
      final bytes = BleProtocol.encodeCommand(
        leftPct: 180,
        rightPct: -200,
      );

      expect(bytes[1].toSigned(8), 100);
      expect(bytes[2].toSigned(8), -100);
      expect(bytes[3], 0);
    });

    test('decodes 8-byte little-endian telemetry packet', () {
      final bd = ByteData(8)
        ..setUint16(0, 320, Endian.little)
        ..setUint16(2, 0xFFFF, Endian.little)
        ..setUint8(4, BleProtocol.flagFrontTofOk | BleProtocol.flagFrontBlocked)
        ..setUint8(5, 0)
        ..setUint16(6, 1234, Endian.little);

      final telem = BleProtocol.decodeTelemetry(bd.buffer.asUint8List());
      expect(telem, isNotNull);
      expect(telem!.frontMm, 320);
      expect(telem.rearMm, 0xFFFF);
      expect(telem.frontDisplay, '320mm');
      expect(telem.rearDisplay, '---');
      expect(telem.isFrontTofAvailable, isTrue);
      expect(telem.isFrontBlocked, isTrue);
      expect(telem.isRearBlocked, isFalse);
      expect(telem.uptime100ms, 1234);
    });

    test('returns null when telemetry packet is shorter than 8 bytes', () {
      expect(BleProtocol.decodeTelemetry([1, 2, 3]), isNull);
    });
  });
}
