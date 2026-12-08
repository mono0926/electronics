import 'dart:async';
import 'dart:math' as math;

import 'package:ai_bot_app/domain/ble_protocol.dart';
import 'package:ai_bot_app/domain/robot_state.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

class const DiscoveredBotDevice({
  required final String id,
  required final String name,
  required final int rssi,
  required final BluetoothDevice device,
});

/// ESP32 との BLE 通信、およびパーツ未接続時用のデモシミュレーターを提供する。
class BleRobotService() {
  final _statusController = StreamController<BleConnectionStatus>.broadcast();
  final _telemetryController = StreamController<BotTelemetry>.broadcast();
  final _devicesController =
      StreamController<List<DiscoveredBotDevice>>.broadcast();
  final _errorController = StreamController<String>.broadcast();

  Stream<BleConnectionStatus> get statusStream => _statusController.stream;
  Stream<BotTelemetry> get telemetryStream => _telemetryController.stream;
  Stream<List<DiscoveredBotDevice>> get devicesStream =>
      _devicesController.stream;
  Stream<String> get errorStream => _errorController.stream;

  BleConnectionStatus _status = BleConnectionStatus.demo;
  BleConnectionStatus get status => _status;

  BluetoothDevice? _connectedDevice;
  BluetoothCharacteristic? _cmdChar;
  BluetoothCharacteristic? _telemChar;
  StreamSubscription<List<int>>? _telemSub;
  StreamSubscription<BluetoothConnectionState>? _connSub;
  StreamSubscription<List<ScanResult>>? _scanSub;

  Timer? _keepAliveTimer;
  Timer? _demoTimer;
  int _lastLeftPct = 0;
  int _lastRightPct = 0;
  bool _lastEstop = false;
  bool _demoMode = true;
  int _demoTicks = 0;

  void setDemoMode(bool enabled) {
    _demoMode = enabled;
    if (enabled) {
      unawaited(disconnect());
      _updateStatus(BleConnectionStatus.demo);
      _startDemoTelemetry();
    } else {
      _demoTimer?.cancel();
      _demoTimer = null;
      _updateStatus(BleConnectionStatus.disconnected);
    }
  }

  void _startDemoTelemetry() {
    _demoTimer?.cancel();
    _demoTimer = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (!_demoMode) {
        return;
      }
      _demoTicks++;
      final wave = (math.sin(_demoTicks * 0.15) * 140).round();
      final frontMm = (620 + wave).clamp(220, 1200);
      final rearMm = (780 - wave).clamp(240, 1400);
      _telemetryController.add(
        BotTelemetry(
          frontMm: frontMm,
          rearMm: rearMm,
          safetyFlags:
              BleProtocol.flagFrontTofOk |
              BleProtocol.flagRearTofOk |
              (_lastEstop ? BleProtocol.flagEstopActive : 0),
          uptime100ms: (_demoTicks * 2) & 0xFFFF,
        ),
      );
    });
  }

  Future<void> startScan() async {
    if (_demoMode) {
      return;
    }
    _updateStatus(BleConnectionStatus.scanning);
    final found = <String, DiscoveredBotDevice>{};
    await _scanSub?.cancel();
    _scanSub = FlutterBluePlus.scanResults.listen((results) {
      for (final r in results) {
        final name = r.device.platformName.isNotEmpty
            ? r.device.platformName
            : r.advertisementData.advName;
        if (name.isEmpty) {
          continue;
        }
        found[r.device.remoteId.str] = DiscoveredBotDevice(
          id: r.device.remoteId.str,
          name: name,
          rssi: r.rssi,
          device: r.device,
        );
      }
      final sorted = found.values.toList()
        ..sort((a, b) {
          final aMatch = a.name.contains('AI-Bot') ? 0 : 1;
          final bMatch = b.name.contains('AI-Bot') ? 0 : 1;
          if (aMatch != bMatch) {
            return aMatch.compareTo(bMatch);
          }
          return b.rssi.compareTo(a.rssi);
        });
      _devicesController.add(sorted);
    });

    try {
      await FlutterBluePlus.startScan(
        timeout: const Duration(seconds: 6),
        withServices: [Guid(BleProtocol.serviceUuid)],
      );
    } on Object catch (e) {
      _errorController.add('BLE スキャン失敗（Bluetooth・権限を確認）: $e');
      _updateStatus(BleConnectionStatus.disconnected);
      return;
    }
    if (_status == BleConnectionStatus.scanning) {
      _updateStatus(BleConnectionStatus.disconnected);
    }
  }

  Future<void> connect(BluetoothDevice device) async {
    _demoMode = false;
    _demoTimer?.cancel();
    await FlutterBluePlus.stopScan();
    _updateStatus(BleConnectionStatus.connecting);

    await _connSub?.cancel();
    _connectedDevice = device;
    _connSub = device.connectionState.listen((state) {
      if (state == BluetoothConnectionState.disconnected && !_demoMode) {
        _keepAliveTimer?.cancel();
        _cmdChar = null;
        _telemChar = null;
        _updateStatus(BleConnectionStatus.disconnected);
      }
    });

    try {
      await device.connect(timeout: const Duration(seconds: 10));
      final services = await device.discoverServices();
      for (final service in services) {
        if (service.uuid.toString().toLowerCase() != BleProtocol.serviceUuid) {
          continue;
        }
        for (final c in service.characteristics) {
          final uuid = c.uuid.toString().toLowerCase();
          if (uuid == BleProtocol.commandCharUuid) {
            _cmdChar = c;
          } else if (uuid == BleProtocol.telemetryCharUuid) {
            _telemChar = c;
          }
        }
      }

      if (_cmdChar == null) {
        _errorController.add('BLE 接続失敗: 対象キャラクタリスティックが見つかりません');
        await disconnect();
        return;
      }

      if (_telemChar != null) {
        await _telemChar!.setNotifyValue(true);
        await _telemSub?.cancel();
        _telemSub = _telemChar!.onValueReceived.listen((bytes) {
          final parsed = BleProtocol.decodeTelemetry(bytes);
          if (parsed != null) {
            _telemetryController.add(parsed);
          }
        });
      }

      _updateStatus(BleConnectionStatus.connected);
      _startKeepAlive();
    } on Object catch (e) {
      _errorController.add('BLE 接続失敗: $e');
      await disconnect();
    }
  }

  void _startKeepAlive() {
    _keepAliveTimer?.cancel();
    _keepAliveTimer = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (_status == BleConnectionStatus.connected) {
        unawaited(
          _writeRaw(
            leftPct: _lastLeftPct,
            rightPct: _lastRightPct,
            emergencyStop: _lastEstop,
          ),
        );
      }
    });
  }

  Future<void> sendMotor({
    required int leftPct,
    required int rightPct,
    bool emergencyStop = false,
    bool bypassTofGuard = false,
  }) async {
    _lastLeftPct = leftPct.clamp(-100, 100);
    _lastRightPct = rightPct.clamp(-100, 100);
    _lastEstop = emergencyStop;
    if (_demoMode || _status != BleConnectionStatus.connected) {
      return;
    }
    await _writeRaw(
      leftPct: _lastLeftPct,
      rightPct: _lastRightPct,
      emergencyStop: emergencyStop,
      bypassTofGuard: bypassTofGuard,
    );
  }

  Future<void> _writeRaw({
    required int leftPct,
    required int rightPct,
    bool emergencyStop = false,
    bool bypassTofGuard = false,
  }) async {
    final char = _cmdChar;
    if (char == null) {
      return;
    }
    final payload = BleProtocol.encodeCommand(
      leftPct: leftPct,
      rightPct: rightPct,
      emergencyStop: emergencyStop,
      bypassTofGuard: bypassTofGuard,
    );
    try {
      await char.write(
        payload,
        withoutResponse: char.properties.writeWithoutResponse,
      );
    } on Object catch (_) {
      // 次回の keep-alive / disconnect コールバックで処理
    }
  }

  Future<void> disconnect() async {
    _keepAliveTimer?.cancel();
    _keepAliveTimer = null;
    await _telemSub?.cancel();
    _telemSub = null;
    await _connSub?.cancel();
    _connSub = null;
    _cmdChar = null;
    _telemChar = null;
    try {
      await _connectedDevice?.disconnect();
    } on Object catch (_) {
      // 既に切断済み
    }
    _connectedDevice = null;
    if (!_demoMode) {
      _updateStatus(BleConnectionStatus.disconnected);
    }
  }

  void _updateStatus(BleConnectionStatus next) {
    _status = next;
    _statusController.add(next);
  }

  Future<void> dispose() async {
    _demoTimer?.cancel();
    _keepAliveTimer?.cancel();
    await _scanSub?.cancel();
    await disconnect();
    await _statusController.close();
    await _telemetryController.close();
    await _devicesController.close();
    await _errorController.close();
  }
}
