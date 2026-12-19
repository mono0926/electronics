import 'dart:async';
import 'dart:typed_data';

import 'package:ai_bot_app/application/robot_controller.dart';
import 'package:ai_bot_app/data/ble_robot_service.dart';
import 'package:ai_bot_app/data/dual_camera_service.dart';
import 'package:ai_bot_app/data/gemini_live_protocol.dart';
import 'package:ai_bot_app/data/gemini_live_service.dart';
import 'package:ai_bot_app/data/live_audio_service.dart';
import 'package:ai_bot_app/data/memory_repository.dart';
import 'package:ai_bot_app/data/settings_repository.dart';
import 'package:ai_bot_app/domain/ble_protocol.dart';
import 'package:ai_bot_app/domain/robot_state.dart';
import 'package:ai_bot_app/ui/screens/settings_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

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

    test('decodes 8-byte little-endian telemetry packet (legacy compat)', () {
      final bd = ByteData(8)
        ..setUint16(0, 320, Endian.little)
        ..setUint16(2, 0xFFFF, Endian.little)
        ..setUint8(
          4,
          BleProtocol.flagFrontTofOk |
              BleProtocol.flagFrontBlocked |
              BleProtocol.flagCliffFront,
        )
        ..setUint8(
          5,
          BleProtocol.flag2CliffFrontOk | BleProtocol.flag2CliffRearOk,
        )
        ..setUint16(6, 1234, Endian.little);

      final telem = BleProtocol.decodeTelemetry(bd.buffer.asUint8List());
      expect(telem, isNotNull);
      expect(telem!.frontMm, 320);
      expect(telem.rearMm, 0xFFFF);
      expect(telem.cliffFrontMm, BleProtocol.invalidDistanceMm);
      expect(telem.cliffRearMm, BleProtocol.invalidDistanceMm);
      expect(telem.frontDisplay, '320mm');
      expect(telem.rearDisplay, '---');
      expect(telem.cliffFrontDisplay, '---');
      expect(telem.cliffRearDisplay, '---');
      expect(telem.isFrontTofAvailable, isTrue);
      expect(telem.isFrontBlocked, isTrue);
      expect(telem.isRearBlocked, isFalse);
      expect(telem.isCliffFrontBlocked, isTrue);
      expect(telem.isCliffRearBlocked, isFalse);
      expect(telem.isCliffBlocked, isTrue);
      expect(telem.isCliffFrontTofAvailable, isTrue);
      expect(telem.isCliffRearTofAvailable, isTrue);
      expect(telem.uptime100ms, 1234);
    });

    test('decodes 12-byte little-endian telemetry packet with cliff mm', () {
      final bd = ByteData(12)
        ..setUint16(0, 410, Endian.little)
        ..setUint16(2, 580, Endian.little)
        ..setUint8(4, BleProtocol.flagFrontTofOk | BleProtocol.flagRearTofOk)
        ..setUint8(
          5,
          BleProtocol.flag2CliffFrontOk | BleProtocol.flag2CliffRearOk,
        )
        ..setUint16(6, 5678, Endian.little)
        ..setUint16(8, 44, Endian.little)
        ..setUint16(10, 0xFFFF, Endian.little);

      final telem = BleProtocol.decodeTelemetry(bd.buffer.asUint8List());
      expect(telem, isNotNull);
      expect(telem!.frontMm, 410);
      expect(telem.rearMm, 580);
      expect(telem.cliffFrontMm, 44);
      expect(telem.cliffRearMm, BleProtocol.invalidDistanceMm);
      expect(telem.cliffFrontDisplay, '44mm');
      expect(telem.cliffRearDisplay, '---');
      expect(telem.uptime100ms, 5678);
    });

    test('returns null when telemetry packet is shorter than 8 bytes', () {
      expect(BleProtocol.decodeTelemetry([1, 2, 3]), isNull);
    });
  });

  group('BleRobotService.startScan adapter readiness & lifecycle', () {
    test(
      'waits for adapter unknown -> on before scanning and waits scan end',
      () async {
        final adapterCtrl = StreamController<BluetoothAdapterState>.broadcast();
        final isScanningCtrl = StreamController<bool>.broadcast();
        final scanResultsCtrl = StreamController<List<ScanResult>>.broadcast();
        var scanCalls = 0;

        final svc = BleRobotService(
          isSupportedCheck: () async => true,
          adapterStateStream: () => adapterCtrl.stream,
          isScanningStream: () => isScanningCtrl.stream,
          scanResultsStream: () => scanResultsCtrl.stream,
          startScanFn: ({required withServices, required timeout}) async {
            scanCalls++;
          },
          stopScanFn: () async {},
          adapterReadyTimeout: const Duration(milliseconds: 500),
          scanTimeout: const Duration(milliseconds: 500),
        );
        final statuses = <BleConnectionStatus>[];
        final errors = <String>[];
        final sSub = svc.statusStream.listen(statuses.add);
        final eSub = svc.errorStream.listen(errors.add);
        addTearDown(() async {
          await sSub.cancel();
          await eSub.cancel();
          await svc.dispose();
          await adapterCtrl.close();
          await isScanningCtrl.close();
          await scanResultsCtrl.close();
        });

        svc.setDemoMode(false);
        statuses.clear();

        final scanFuture = svc.startScan();
        await Future<void>.delayed(Duration.zero);
        expect(svc.status, BleConnectionStatus.scanning);

        // CBManagerStateUnknown 相当ではまだ startScan を呼ばない
        adapterCtrl.add(BluetoothAdapterState.unknown);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(scanCalls, 0);

        // 許可完了などで on に遷移したらスキャン開始
        adapterCtrl.add(BluetoothAdapterState.on);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(scanCalls, 1);
        expect(svc.status, BleConnectionStatus.scanning);

        // isScanning=true の間はスキャン中を維持し、false で完了へ戻る
        isScanningCtrl.add(true);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(svc.status, BleConnectionStatus.scanning);

        isScanningCtrl.add(false);
        await scanFuture;
        await Future<void>.delayed(Duration.zero);
        expect(svc.status, BleConnectionStatus.disconnected);
        expect(errors.single, contains('見つかりませんでした'));
      },
    );

    test('fails cleanly when Bluetooth permission is unauthorized', () async {
      var scanCalls = 0;
      final svc = BleRobotService(
        isSupportedCheck: () async => true,
        adapterStateStream: () =>
            Stream.value(BluetoothAdapterState.unauthorized),
        startScanFn: ({required withServices, required timeout}) async {
          scanCalls++;
        },
        stopScanFn: () async {},
      );
      final errors = <String>[];
      final eSub = svc.errorStream.listen(errors.add);
      addTearDown(() async {
        await eSub.cancel();
        await svc.dispose();
      });

      svc.setDemoMode(false);
      await svc.startScan();
      await Future<void>.delayed(Duration.zero);

      expect(scanCalls, 0);
      expect(svc.status, BleConnectionStatus.disconnected);
      expect(errors.single, contains('権限が拒否'));
    });

    test('fails cleanly when Bluetooth adapter is off', () async {
      var scanCalls = 0;
      final svc = BleRobotService(
        isSupportedCheck: () async => true,
        adapterStateStream: () => Stream.value(BluetoothAdapterState.off),
        startScanFn: ({required withServices, required timeout}) async {
          scanCalls++;
        },
        stopScanFn: () async {},
      );
      final errors = <String>[];
      final eSub = svc.errorStream.listen(errors.add);
      addTearDown(() async {
        await eSub.cancel();
        await svc.dispose();
      });

      svc.setDemoMode(false);
      await svc.startScan();
      await Future<void>.delayed(Duration.zero);

      expect(scanCalls, 0);
      expect(svc.status, BleConnectionStatus.disconnected);
      expect(errors.single, contains('オンにしてください'));
    });

    test(
      'reports timeout guidance if adapter stays in unknown state',
      () async {
        final adapterCtrl = StreamController<BluetoothAdapterState>.broadcast();
        var scanCalls = 0;
        final svc = BleRobotService(
          isSupportedCheck: () async => true,
          adapterStateStream: () => adapterCtrl.stream,
          startScanFn: ({required withServices, required timeout}) async {
            scanCalls++;
          },
          stopScanFn: () async {},
          adapterReadyTimeout: const Duration(milliseconds: 60),
        );
        final errors = <String>[];
        final eSub = svc.errorStream.listen(errors.add);
        addTearDown(() async {
          await eSub.cancel();
          await svc.dispose();
          await adapterCtrl.close();
        });

        svc.setDemoMode(false);
        await svc.startScan();
        await Future<void>.delayed(Duration.zero);

        expect(scanCalls, 0);
        expect(svc.status, BleConnectionStatus.disconnected);
        expect(errors.single, contains('初期化が完了しませんでした'));
      },
    );

    test(
      'disposing while waiting for adapter unknown completes cleanly',
      () async {
        final adapterCtrl = StreamController<BluetoothAdapterState>.broadcast();
        var scanCalls = 0;
        final svc = BleRobotService(
          isSupportedCheck: () async => true,
          adapterStateStream: () => adapterCtrl.stream,
          startScanFn: ({required withServices, required timeout}) async {
            scanCalls++;
          },
          stopScanFn: () async {},
          adapterReadyTimeout: const Duration(seconds: 10),
        );
        addTearDown(adapterCtrl.close);

        svc.setDemoMode(false);
        final scanFuture = svc.startScan();
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await svc.dispose();
        await scanFuture;

        expect(scanCalls, 0);
      },
    );

    test(
      'ignores duplicate startScan calls while scanning is active',
      () async {
        final isScanningCtrl = StreamController<bool>.broadcast();
        final scanResultsCtrl = StreamController<List<ScanResult>>.broadcast();
        var scanCalls = 0;

        final svc = BleRobotService(
          isSupportedCheck: () async => true,
          adapterStateStream: () => Stream.value(BluetoothAdapterState.on),
          isScanningStream: () => isScanningCtrl.stream,
          scanResultsStream: () => scanResultsCtrl.stream,
          startScanFn: ({required withServices, required timeout}) async {
            scanCalls++;
          },
          stopScanFn: () async {},
        );
        addTearDown(() async {
          await svc.dispose();
          await isScanningCtrl.close();
          await scanResultsCtrl.close();
        });

        svc.setDemoMode(false);
        final first = svc.startScan();
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await svc.startScan();

        expect(scanCalls, 1);
        expect(svc.status, BleConnectionStatus.scanning);

        isScanningCtrl.add(false);
        await first;
      },
    );

    test(
      'setDemoMode(true) mid-scan calls stopScanFn and cancels scan sub',
      () async {
        var scanSubCanceled = false;
        var stopCalls = 0;
        final isScanningCtrl = StreamController<bool>.broadcast();
        final scanResultsCtrl = StreamController<List<ScanResult>>.broadcast(
          onCancel: () => scanSubCanceled = true,
        );

        final svc = BleRobotService(
          isSupportedCheck: () async => true,
          adapterStateStream: () => Stream.value(BluetoothAdapterState.on),
          isScanningStream: () => isScanningCtrl.stream,
          scanResultsStream: () => scanResultsCtrl.stream,
          startScanFn: ({required withServices, required timeout}) async {},
          stopScanFn: () async => stopCalls++,
        );
        addTearDown(() async {
          await svc.dispose();
          await isScanningCtrl.close();
          await scanResultsCtrl.close();
        });

        svc.setDemoMode(false);
        final scanFuture = svc.startScan();
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(svc.status, BleConnectionStatus.scanning);

        svc.setDemoMode(true);
        await scanFuture;
        await Future<void>.delayed(Duration.zero);

        expect(stopCalls, 1);
        expect(scanSubCanceled, isTrue);
        expect(svc.status, BleConnectionStatus.demo);
      },
    );

    test(
      'surfaces scanResultsStream error and avoids not-found banner',
      () async {
        final isScanningCtrl = StreamController<bool>.broadcast();
        final scanResultsCtrl = StreamController<List<ScanResult>>.broadcast();
        final svc = BleRobotService(
          isSupportedCheck: () async => true,
          adapterStateStream: () => Stream.value(BluetoothAdapterState.on),
          isScanningStream: () => isScanningCtrl.stream,
          scanResultsStream: () => scanResultsCtrl.stream,
          startScanFn: ({required withServices, required timeout}) async {},
          stopScanFn: () async {},
        );
        final errors = <String>[];
        final eSub = svc.errorStream.listen(errors.add);
        addTearDown(() async {
          await eSub.cancel();
          await svc.dispose();
          await isScanningCtrl.close();
          await scanResultsCtrl.close();
        });

        svc.setDemoMode(false);
        final scanFuture = svc.startScan();
        await Future<void>.delayed(const Duration(milliseconds: 20));

        scanResultsCtrl.addError(Exception('corebluetooth error'));
        await scanFuture;
        await Future<void>.delayed(Duration.zero);

        expect(svc.status, BleConnectionStatus.disconnected);
        expect(errors.single, contains('BLE スキャン失敗'));
        expect(errors.single, isNot(contains('見つかりませんでした')));
      },
    );

    test(
      'RobotController clears stale BLE banners while preserving scan errors',
      () async {
        FlutterSecureStorage.setMockInitialValues({});
        final binding = TestWidgetsFlutterBinding.ensureInitialized();
        const permCh = MethodChannel(
          'flutter.baseflow.com/permissions/methods',
        );
        const sensorsCh = MethodChannel(
          'dev.fluttercommunity.plus/sensors/method',
        );
        binding.defaultBinaryMessenger.setMockMethodCallHandler(
          permCh,
          (_) async => 1,
        );
        binding.defaultBinaryMessenger.setMockMethodCallHandler(
          sensorsCh,
          (_) async => null,
        );
        addTearDown(() {
          binding.defaultBinaryMessenger.setMockMethodCallHandler(permCh, null);
          binding.defaultBinaryMessenger.setMockMethodCallHandler(
            sensorsCh,
            null,
          );
        });

        final fakeBle = _FakeControllerBleService();
        final fakeCam = _StubDualCameraService();
        final fakeAudio = _StubLiveAudioService();
        final fakeLive = _StubGeminiLiveService();
        final memRepo = MemoryRepository(InMemoryKeyValueStore());

        final container = ProviderContainer(
          overrides: [
            bleServiceProvider.overrideWithValue(fakeBle),
            dualCameraServiceProvider.overrideWithValue(fakeCam),
            liveAudioServiceProvider.overrideWithValue(fakeAudio),
            geminiLiveServiceProvider.overrideWithValue(fakeLive),
            memoryRepositoryProvider.overrideWithValue(memRepo),
          ],
        );
        addTearDown(() async {
          await fakeBle.dispose();
          await fakeCam.dispose();
          await fakeAudio.dispose();
          await fakeLive.dispose();
          container.dispose();
        });

        container.read(robotControllerProvider);
        await Future<void>.delayed(const Duration(milliseconds: 40));
        final ctrl = container.read(robotControllerProvider.notifier);
        await ctrl.updateSettings(
          container
              .read(robotControllerProvider)
              .settings
              .copyWith(
                demoMode: false,
              ),
        );

        // 1) スキャン完了（デバイス発見等でエラーなし）で「スキャン中...」が消える
        fakeBle.emitStatus(BleConnectionStatus.scanning);
        await Future<void>.delayed(Duration.zero);
        expect(
          container.read(robotControllerProvider).statusBanner,
          contains('スキャン中'),
        );
        fakeBle.emitStatus(BleConnectionStatus.disconnected);
        await Future<void>.delayed(Duration.zero);
        expect(
          container.read(robotControllerProvider).statusBanner,
          contains('BLE 実機モード'),
        );

        // 2) エラー後に disconnected に遷移してもエラー文言は保持される
        fakeBle
          ..emitStatus(BleConnectionStatus.scanning)
          ..emitError('BLE スキャン失敗: テストエラー')
          ..emitStatus(BleConnectionStatus.disconnected);
        await Future<void>.delayed(Duration.zero);
        expect(
          container.read(robotControllerProvider).statusBanner,
          'BLE スキャン失敗: テストエラー',
        );

        // 3) 接続完了後に切断された場合も「接続完了」が残留しない
        fakeBle.emitStatus(BleConnectionStatus.connected);
        await Future<void>.delayed(Duration.zero);
        expect(
          container.read(robotControllerProvider).statusBanner,
          contains('接続完了'),
        );
        fakeBle.emitStatus(BleConnectionStatus.disconnected);
        await Future<void>.delayed(Duration.zero);
        expect(
          container.read(robotControllerProvider).statusBanner,
          contains('BLE 実機モード'),
        );
      },
    );

    testWidgets(
      'SettingsScreen uses SafeArea and updates BLE button by connection state',
      (tester) async {
        FlutterSecureStorage.setMockInitialValues({});
        final fakeBle = _FakeControllerBleService();
        final fakeCam = _StubDualCameraService();
        final fakeAudio = _StubLiveAudioService();
        final fakeLive = _StubGeminiLiveService();
        final memRepo = MemoryRepository(InMemoryKeyValueStore());

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              bleServiceProvider.overrideWithValue(fakeBle),
              dualCameraServiceProvider.overrideWithValue(fakeCam),
              liveAudioServiceProvider.overrideWithValue(fakeAudio),
              geminiLiveServiceProvider.overrideWithValue(fakeLive),
              memoryRepositoryProvider.overrideWithValue(memRepo),
            ],
            child: const MaterialApp(home: SettingsScreen()),
          ),
        );
        await tester.pump(const Duration(milliseconds: 60));

        expect(find.byType(SafeArea), findsAtLeastNWidgets(1));

        final ctx = tester.element(find.byType(SettingsScreen));
        final container = ProviderScope.containerOf(ctx);
        await container
            .read(robotControllerProvider.notifier)
            .updateSettings(
              container
                  .read(robotControllerProvider)
                  .settings
                  .copyWith(
                    demoMode: false,
                  ),
            );
        await tester.pump();
        await tester.scrollUntilVisible(
          find.text('スキャン'),
          300,
          scrollable: find
              .descendant(
                of: find.byType(ListView),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.pump();

        expect(find.text('スキャン'), findsOneWidget);

        fakeBle.emitStatus(BleConnectionStatus.scanning);
        await tester.pump();
        expect(find.text('スキャン中...'), findsOneWidget);

        fakeBle.emitStatus(BleConnectionStatus.connecting);
        await tester.pump();
        expect(find.text('接続中...'), findsOneWidget);

        fakeBle.emitStatus(BleConnectionStatus.connected);
        await tester.pump();
        expect(find.text('切断'), findsOneWidget);
        await tester.ensureVisible(find.text('切断'));
        await tester.tap(find.text('切断'));
        await tester.pump();
        expect(fakeBle.disconnectCount, 1);

        await fakeBle.dispose();
        await fakeCam.dispose();
        await fakeAudio.dispose();
        await fakeLive.dispose();
      },
    );

    test(
      'BleRobotService keep-alive expires stale motor command to (0,0) and resets across disconnect/reconnect',
      () async {
        var fakeNow = DateTime(2026, 12, 13, 8);
        final written = <Uint8List>[];
        final svc = BleRobotService(
          clock: () => fakeNow,
          commandLeaseDuration: const Duration(milliseconds: 200),
          keepAliveInterval: const Duration(milliseconds: 25),
        );
        addTearDown(svc.dispose);

        svc.connectForTest(
          onWrite: (payload) async {
            written.add(Uint8List.fromList(payload));
          },
        );

        await svc.sendMotor(leftPct: 60, rightPct: 60);
        expect(written.last[1], 60);
        expect(written.last[2], 60);

        // リース期限内 (100ms): keep-alive は最新指令を維持
        fakeNow = fakeNow.add(const Duration(milliseconds: 100));
        await Future<void>.delayed(const Duration(milliseconds: 40));
        expect(written.last[1], 60);
        expect(written.last[2], 60);

        // リース期限超過 (250ms > 200ms): 自動で (0, 0) へ安全減衰
        fakeNow = fakeNow.add(const Duration(milliseconds: 150));
        await Future<void>.delayed(const Duration(milliseconds: 45));
        expect(written.last[1], 0);
        expect(written.last[2], 0);

        // 走行中に切断 -> 再接続しても旧指令は絶対に蘇生しない
        await svc.sendMotor(leftPct: 75, rightPct: 75);
        expect(written.last[1], 75);
        svc.simulateLinkDisconnectForTest();
        written.clear();

        svc.connectForTest(
          onWrite: (payload) async {
            written.add(Uint8List.fromList(payload));
          },
        );
        await Future<void>.delayed(const Duration(milliseconds: 60));
        expect(written, isNotEmpty);
        for (final pkt in written) {
          expect(pkt[1], 0);
          expect(pkt[2], 0);
        }
      },
    );

    test(
      'BleRobotService clears ESTOP flag latch after command lease expires',
      () async {
        var fakeNow = DateTime(2026, 12, 20, 8);
        final written = <Uint8List>[];
        final svc = BleRobotService(
          clock: () => fakeNow,
          commandLeaseDuration: const Duration(milliseconds: 200),
          keepAliveInterval: const Duration(milliseconds: 25),
        );
        addTearDown(svc.dispose);

        svc.connectForTest(
          onWrite: (payload) async {
            written.add(Uint8List.fromList(payload));
          },
        );

        await svc.sendMotor(leftPct: 0, rightPct: 0, emergencyStop: true);
        expect(written.last[3] & BleProtocol.cmdFlagEstop, isNonZero);

        // リース期限内 (100ms): 短絡ブレーキ保持のため ESTOP ビットを維持
        fakeNow = fakeNow.add(const Duration(milliseconds: 100));
        await Future<void>.delayed(const Duration(milliseconds: 45));
        expect(written.last[1], 0);
        expect(written.last[2], 0);
        expect(written.last[3] & BleProtocol.cmdFlagEstop, isNonZero);

        // リース期限超過 (250ms > 200ms): 停止 (0, 0) 維持のまま ESTOP ラッチ解除
        fakeNow = fakeNow.add(const Duration(milliseconds: 150));
        await Future<void>.delayed(const Duration(milliseconds: 45));
        expect(written.last[1], 0);
        expect(written.last[2], 0);
        expect(written.last[3] & BleProtocol.cmdFlagEstop, 0);
      },
    );

    test(
      'BotTelemetry decodes degraded/stale flags2 and tracks freshness',
      () {
        final t0 = DateTime(2026, 12, 13, 8);
        final raw = Uint8List.fromList([
          0xFF, 0xFF, // front=0xFFFF
          0x2C, 0x01, // rear=300mm
          BleProtocol.flagRearTofOk,
          BleProtocol.flag2CliffFrontOk |
              BleProtocol.flag2DegradedSpeed |
              BleProtocol.flag2TofStaleErr,
          0x0A, 0x00,
        ]);
        final telem = BleProtocol.decodeTelemetry(raw, receivedAt: t0);
        expect(telem, isNotNull);
        expect(telem!.isDegradedSpeed, isTrue);
        expect(telem.hasTofStaleError, isTrue);
        expect(
          telem.isFresh(now: t0.add(const Duration(milliseconds: 500))),
          isTrue,
        );
        expect(
          telem.isFresh(now: t0.add(const Duration(milliseconds: 1000))),
          isFalse,
        );
      },
    );

    test(
      'BLE SHA-256 auth accepts matching PIN and rejects wrong PIN',
      () async {
        final nonce = <int>[1, 2, 3, 4, 5, 6, 7, 8];
        final expected = BleProtocol.computeAuthResponse(
          nonce: nonce,
          pin: '202612',
        );
        expect(expected.length, BleProtocol.authResponseLength);

        // 同一入力なら決定論的に一致、異なるPINなら不一致
        expect(
          BleProtocol.computeAuthResponse(nonce: nonce, pin: '202612'),
          expected,
        );
        expect(
          BleProtocol.computeAuthResponse(nonce: nonce, pin: '999999'),
          isNot(expected),
        );

        // 正常PINハンドシェイク
        final okSvc = BleRobotService()..setAuthPin('202612');
        addTearDown(okSvc.dispose);
        var stateBytes = nonce;
        final authed = await okSvc.performAuthHandshakeForTest(
          readAuth: () async => stateBytes,
          writeAuth: (written) async {
            final match =
                written.length == expected.length &&
                List.generate(
                  expected.length,
                  (i) => written[i] == expected[i],
                ).every((v) => v);
            stateBytes = [match ? BleProtocol.authResultOk : 0x00];
          },
        );
        expect(authed, isTrue);

        // 不正PINハンドシェイクは拒否
        final badSvc = BleRobotService()..setAuthPin('000000');
        addTearDown(badSvc.dispose);
        stateBytes = nonce;
        final badAuthed = await badSvc.performAuthHandshakeForTest(
          readAuth: () async => stateBytes,
          writeAuth: (written) async {
            final match =
                written.length == expected.length &&
                List.generate(
                  expected.length,
                  (i) => written[i] == expected[i],
                ).every((v) => v);
            stateBytes = [match ? BleProtocol.authResultOk : 0x00];
          },
        );
        expect(badAuthed, isFalse);
      },
    );

    test(
      'sendMotor while disconnected never latches commands across reconnect',
      () async {
        final written = <Uint8List>[];
        final svc = BleRobotService(
          keepAliveInterval: const Duration(milliseconds: 25),
        );
        addTearDown(svc.dispose);

        svc.setDemoMode(false);
        // 切断中に前進指令を送ってもラッチされない
        await svc.sendMotor(leftPct: 75, rightPct: 75);

        svc.connectForTest(
          onWrite: (p) async {
            written.add(p);
          },
        );
        await Future<void>.delayed(const Duration(milliseconds: 70));

        expect(written, isNotEmpty);
        for (final p in written) {
          expect(p[1].toSigned(8), 0);
          expect(p[2].toSigned(8), 0);
        }
      },
    );

    test(
      'BLE disconnect and demoMode toggle halt active follow mode cleanly',
      () async {
        final binding = TestWidgetsFlutterBinding.ensureInitialized();
        const sensorsChannel = MethodChannel(
          'dev.fluttercommunity.plus/sensors/method',
        );
        binding.defaultBinaryMessenger.setMockMethodCallHandler(
          sensorsChannel,
          (call) async => null,
        );
        addTearDown(
          () => binding.defaultBinaryMessenger.setMockMethodCallHandler(
            sensorsChannel,
            null,
          ),
        );
        FlutterSecureStorage.setMockInitialValues({});
        final fakeBle = _FakeControllerBleService();
        final container = ProviderContainer(
          overrides: [bleServiceProvider.overrideWithValue(fakeBle)],
        );
        addTearDown(container.dispose);

        container.read(robotControllerProvider);
        await Future<void>.delayed(const Duration(milliseconds: 30));
        final ctrl = container.read(robotControllerProvider.notifier);

        await ctrl.setFollowMode(FollowMode.person);
        expect(
          container.read(robotControllerProvider).followMode,
          FollowMode.person,
        );

        // BLE 切断イベントで追従が自動 OFF になる
        fakeBle.emitStatus(BleConnectionStatus.disconnected);
        await Future<void>.delayed(Duration.zero);
        expect(
          container.read(robotControllerProvider).followMode,
          FollowMode.off,
        );

        // デモ切替でも追従が自動 OFF になる
        await ctrl.setFollowMode(FollowMode.face);
        expect(
          container.read(robotControllerProvider).followMode,
          FollowMode.face,
        );
        final curSettings = container.read(robotControllerProvider).settings;
        await ctrl.updateSettings(
          curSettings.copyWith(demoMode: !curSettings.demoMode),
        );
        expect(
          container.read(robotControllerProvider).followMode,
          FollowMode.off,
        );
      },
    );

    test('SettingsRepository persists and clears lastBleDeviceId', () async {
      final repo = SettingsRepository();
      expect(await repo.loadLastBleDeviceId(), isNull);

      await repo.saveLastBleDeviceId('  AA:BB:CC:DD:EE:FF  ');
      expect(await repo.loadLastBleDeviceId(), 'AA:BB:CC:DD:EE:FF');

      await repo.saveLastBleDeviceId('   ');
      expect(await repo.loadLastBleDeviceId(), isNull);
    });

    test(
      'BleRobotService enables OS autoConnect for preferred ID and cancels '
      'on explicit disconnect or demo mode',
      () async {
        final fakeDevice = _FakeAutoConnectDevice('AA:BB:CC:DD:EE:FF');
        final svc = BleRobotService(
          deviceFromIdFn: (_) => fakeDevice,
        );
        addTearDown(() async {
          await fakeDevice.dispose();
          await svc.dispose();
        });

        svc.setPreferredDeviceId('AA:BB:CC:DD:EE:FF');
        // demoMode 中は自動接続を開始しない
        expect(svc.isAutoConnecting, isFalse);
        expect(fakeDevice.connectCalls, isEmpty);

        // 実機モード切替で OS 待ち受け（mtu: null, autoConnect: true）を開始
        svc.setDemoMode(false);
        await Future<void>.delayed(Duration.zero);
        expect(svc.isAutoConnecting, isTrue);
        expect(fakeDevice.connectCalls, hasLength(1));
        expect(fakeDevice.connectCalls.first.autoConnect, isTrue);
        expect(fakeDevice.connectCalls.first.mtu, isNull);
        expect(svc.status, BleConnectionStatus.disconnected);

        // 明示 disconnect で OS 待ち受けを解除
        await svc.disconnect();
        expect(svc.isAutoConnecting, isFalse);
        expect(fakeDevice.disconnectCount, 1);

        // 再度実機モードへ戻すと再び待ち受け開始
        svc.setDemoMode(false);
        await Future<void>.delayed(Duration.zero);
        expect(svc.isAutoConnecting, isTrue);
        expect(fakeDevice.connectCalls, hasLength(2));

        // demoMode に戻すと待ち受け解除
        svc.setDemoMode(true);
        await Future<void>.delayed(Duration.zero);
        expect(svc.isAutoConnecting, isFalse);
        expect(fakeDevice.disconnectCount, greaterThanOrEqualTo(2));
      },
    );

    test(
      'BleRobotService retries autoConnect when adapter transitions unknown '
      'to on after initial failure',
      () async {
        final adapterCtrl = StreamController<BluetoothAdapterState>.broadcast();
        final fakeDevice = _FakeAutoConnectDevice('AA:BB:CC:DD:EE:02')
          ..failNextConnect = true;
        final svc = BleRobotService(
          adapterStateStream: () => adapterCtrl.stream,
          deviceFromIdFn: (_) => fakeDevice,
        );
        addTearDown(() async {
          await svc.dispose();
          await fakeDevice.dispose();
          await adapterCtrl.close();
        });

        svc
          ..setPreferredDeviceId('AA:BB:CC:DD:EE:02')
          ..setDemoMode(false);
        await Future<void>.delayed(Duration.zero);

        // 1 回目は unknown 状態のため connect() が例外で失敗し待ち受け中断
        expect(fakeDevice.connectCalls, hasLength(1));
        expect(svc.isAutoConnecting, isFalse);

        // Bluetooth が on に遷移すると自動で再試行される
        adapterCtrl.add(BluetoothAdapterState.on);
        await Future<void>.delayed(Duration.zero);

        expect(fakeDevice.connectCalls, hasLength(2));
        expect(fakeDevice.connectCalls.last.autoConnect, isTrue);
        expect(fakeDevice.connectCalls.last.mtu, isNull);
        expect(svc.isAutoConnecting, isTrue);
      },
    );
  });
}

class _FakeAutoConnectDevice(final String rawId) extends Fake
    // ignore: avoid_implementing_value_types
    implements BluetoothDevice {
  final _stateCtrl = StreamController<BluetoothConnectionState>.broadcast();
  final List<({bool autoConnect, int? mtu})> connectCalls = [];
  int disconnectCount = 0;
  bool failNextConnect = false;

  @override
  DeviceIdentifier get remoteId => DeviceIdentifier(rawId);

  @override
  Stream<BluetoothConnectionState> get connectionState => _stateCtrl.stream;

  @override
  Future<void> connect({
    Duration timeout = const Duration(seconds: 35),
    int? mtu = 512,
    bool autoConnect = false,
  }) async {
    connectCalls.add((autoConnect: autoConnect, mtu: mtu));
    if (failNextConnect) {
      failNextConnect = false;
      throw StateError('Bluetooth adapter not ready');
    }
  }

  @override
  Future<void> disconnect({
    int timeout = 35,
    bool queue = true,
    int androidDelay = 2000,
  }) async {
    disconnectCount++;
  }

  Future<void> dispose() => _stateCtrl.close();
}

class _FakeControllerBleService() extends BleRobotService {
  final _statusCtrl = StreamController<BleConnectionStatus>.broadcast();
  final _errCtrl = StreamController<String>.broadcast();
  final _telemCtrl = StreamController<BotTelemetry>.broadcast();
  final _devCtrl = StreamController<List<DiscoveredBotDevice>>.broadcast();
  int disconnectCount = 0;

  void emitStatus(BleConnectionStatus s) => _statusCtrl.add(s);
  void emitError(String e) => _errCtrl.add(e);

  @override
  Stream<BleConnectionStatus> get statusStream => _statusCtrl.stream;

  @override
  Stream<String> get errorStream => _errCtrl.stream;

  @override
  Stream<BotTelemetry> get telemetryStream => _telemCtrl.stream;

  @override
  Stream<List<DiscoveredBotDevice>> get devicesStream => _devCtrl.stream;

  @override
  void setDemoMode(bool enabled) {}

  @override
  Future<void> disconnect() async {
    disconnectCount++;
  }

  @override
  Future<void> dispose() async {
    await _statusCtrl.close();
    await _errCtrl.close();
    await _telemCtrl.close();
    await _devCtrl.close();
  }
}

class _StubDualCameraService() extends DualCameraService {
  final _ctrl = StreamController<FaceDetectionResult>.broadcast();

  @override
  Stream<FaceDetectionResult> get visionStream => _ctrl.stream;

  @override
  Future<void> stop() async {}

  Future<void> dispose() => _ctrl.close();
}

class _StubLiveAudioService() extends LiveAudioService {
  final _ctrl = StreamController<double>.broadcast();

  @override
  Stream<double> get outputLevelStream => _ctrl.stream;

  @override
  Stream<Uint8List> get micStream => const Stream.empty();

  @override
  Future<void> stopCapture() async {}

  Future<void> dispose() => _ctrl.close();
}

class _StubGeminiLiveService() extends GeminiLiveService {
  final _connCtrl = StreamController<bool>.broadcast();
  final _evCtrl = StreamController<GeminiLiveServerEvent>.broadcast();
  final _errCtrl = StreamController<String>.broadcast();

  @override
  Stream<bool> get connectionStream => _connCtrl.stream;

  @override
  Stream<GeminiLiveServerEvent> get events => _evCtrl.stream;

  @override
  Stream<String> get errorStream => _errCtrl.stream;

  @override
  Future<void> dispose() async {
    await _connCtrl.close();
    await _evCtrl.close();
    await _errCtrl.close();
  }
}
