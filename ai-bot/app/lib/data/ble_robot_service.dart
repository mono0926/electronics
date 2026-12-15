import 'dart:async';
import 'dart:math' as math;

import 'package:ai_bot_app/domain/ble_protocol.dart';
import 'package:ai_bot_app/domain/robot_state.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

class const DiscoveredBotDevice({
  required final String id,
  required final String name,
  required final int rssi,
  required final BluetoothDevice device,
});

/// ESP32 との BLE 通信、およびパーツ未接続時用のデモシミュレーターを提供する。
class BleRobotService({
  final Future<bool> Function()? isSupportedCheck,
  final Stream<BluetoothAdapterState> Function()? adapterStateStream,
  final Stream<bool> Function()? isScanningStream,
  final Stream<List<ScanResult>> Function()? scanResultsStream,
  final Future<void> Function({
    required List<Guid> withServices,
    required Duration timeout,
  })?
  startScanFn,
  final Future<void> Function()? stopScanFn,
  final Duration adapterReadyTimeout = const Duration(seconds: 15),
  final Duration scanTimeout = const Duration(seconds: 6),
  final Duration commandLeaseDuration = const Duration(milliseconds: 450),
  final Duration keepAliveInterval = const Duration(milliseconds: 100),
  final DateTime Function()? clock,
  final Future<void> Function(Uint8List payload)? writePayloadFn,
}) {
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
  BluetoothCharacteristic? _authChar;
  String _authPin = BleProtocol.defaultBlePin;
  StreamSubscription<List<int>>? _telemSub;
  StreamSubscription<BluetoothConnectionState>? _connSub;
  StreamSubscription<List<ScanResult>>? _scanSub;
  final Set<void Function()> _activeWaitCancels = <void Function()>{};

  Timer? _keepAliveTimer;
  Timer? _demoTimer;
  int _lastLeftPct = 0;
  int _lastRightPct = 0;
  bool _lastEstop = false;
  bool _lastBypassTofGuard = false;
  DateTime? _lastCommandAt;
  Future<void> Function(Uint8List payload)? _testWriteFn;
  bool _demoMode = true;
  bool _disposed = false;
  int _demoTicks = 0;
  int _scanEpoch = 0;

  DateTime _now() => (clock ?? DateTime.now)();

  void setAuthPin(String pin) {
    final trimmed = pin.trim();
    _authPin = trimmed.isEmpty ? BleProtocol.defaultBlePin : trimmed;
  }

  void _resetLatchedCommand() {
    _lastLeftPct = 0;
    _lastRightPct = 0;
    _lastEstop = false;
    _lastBypassTofGuard = false;
    _lastCommandAt = null;
  }

  /// テスト専用：仮想 BLE トランスポートで接続状態を確立し keep-alive を開始する。
  @visibleForTesting
  void connectForTest({
    required Future<void> Function(Uint8List payload) onWrite,
  }) {
    _demoMode = false;
    _demoTimer?.cancel();
    _resetLatchedCommand();
    _testWriteFn = onWrite;
    _updateStatus(BleConnectionStatus.connected);
    _startKeepAlive();
  }

  /// テスト専用：BLE リンク切断を模擬し、保持指令を安全リセットする。
  @visibleForTesting
  void simulateLinkDisconnectForTest() {
    _keepAliveTimer?.cancel();
    _keepAliveTimer = null;
    _cmdChar = null;
    _telemChar = null;
    _authChar = null;
    _testWriteFn = null;
    _resetLatchedCommand();
    _updateStatus(BleConnectionStatus.disconnected);
  }

  /// テスト専用：チャレンジ応答ハンドシェイクの成否を検証する。
  @visibleForTesting
  Future<bool> performAuthHandshakeForTest({
    required Future<List<int>> Function() readAuth,
    required Future<void> Function(List<int> bytes) writeAuth,
  }) => _performAuthHandshake(readAuth: readAuth, writeAuth: writeAuth);

  Future<bool> _performAuthHandshake({
    required Future<List<int>> Function() readAuth,
    required Future<void> Function(List<int> bytes) writeAuth,
  }) async {
    final nonce = await readAuth();
    if (nonce.length < BleProtocol.authNonceLength) {
      return false;
    }
    final response = BleProtocol.computeAuthResponse(
      nonce: nonce.sublist(0, BleProtocol.authNonceLength),
      pin: _authPin,
    );
    await writeAuth(response);
    final verify = await readAuth();
    return verify.isNotEmpty && verify.first == BleProtocol.authResultOk;
  }

  void setDemoMode(bool enabled) {
    _demoMode = enabled;
    if (enabled) {
      final wasScanning = _status == BleConnectionStatus.scanning;
      _scanEpoch++;
      _abortActiveWaits();
      unawaited(_scanSub?.cancel());
      _scanSub = null;
      if (wasScanning) {
        unawaited(_safeStopScan());
      }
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
          cliffFrontMm: 42,
          cliffRearMm: 45,
          safetyFlags:
              BleProtocol.flagFrontTofOk |
              BleProtocol.flagRearTofOk |
              (_lastEstop ? BleProtocol.flagEstopActive : 0),
          safetyFlags2:
              BleProtocol.flag2CliffFrontOk | BleProtocol.flag2CliffRearOk,
          uptime100ms: (_demoTicks * 2) & 0xFFFF,
          receivedAt: _now(),
        ),
      );
    });
  }

  Future<void> startScan() async {
    if (_demoMode ||
        _disposed ||
        _status == BleConnectionStatus.scanning ||
        _status == BleConnectionStatus.connecting) {
      return;
    }
    if (_status == BleConnectionStatus.connected) {
      _emitError('BLE 接続済みです。再スキャンする前に切断してください');
      return;
    }
    final epoch = ++_scanEpoch;
    _updateStatus(BleConnectionStatus.scanning);
    if (!_devicesController.isClosed) {
      _devicesController.add(const []);
    }

    bool supported;
    try {
      supported =
          await (isSupportedCheck?.call() ?? FlutterBluePlus.isSupported);
    } on Object catch (e) {
      if (!_disposed && !_demoMode && epoch == _scanEpoch) {
        _emitError('BLE スキャン失敗（Bluetooth・権限を確認）: $e');
        _updateStatus(BleConnectionStatus.disconnected);
      }
      return;
    }
    if (_disposed || _demoMode || epoch != _scanEpoch) {
      await _scanSub?.cancel();
      _scanSub = null;
      return;
    }
    if (!supported) {
      _emitError('BLE スキャン失敗: この端末は Bluetooth (BLE) に非対応です');
      _updateStatus(BleConnectionStatus.disconnected);
      return;
    }

    final adapterStream =
        adapterStateStream?.call() ?? FlutterBluePlus.adapterState;
    final adapterState =
        await _awaitFirstWithAbort<BluetoothAdapterState>(
          adapterStream,
          test: (s) =>
              s != BluetoothAdapterState.unknown &&
              s != BluetoothAdapterState.turningOn,
          timeout: adapterReadyTimeout,
          epoch: epoch,
        ) ??
        BluetoothAdapterState.unknown;
    if (_disposed || _demoMode || epoch != _scanEpoch) {
      await _scanSub?.cancel();
      _scanSub = null;
      return;
    }
    if (adapterState != BluetoothAdapterState.on) {
      final msg = switch (adapterState) {
        BluetoothAdapterState.unauthorized =>
          'BLE スキャン失敗: Bluetooth の権限が拒否されています。iPhone の「設定」から許可してください',
        BluetoothAdapterState.off || BluetoothAdapterState.turningOff =>
          'BLE スキャン失敗: iPhone の Bluetooth をオンにしてください',
        BluetoothAdapterState.unavailable => 'BLE スキャン失敗: Bluetooth が利用できません',
        BluetoothAdapterState.unknown || BluetoothAdapterState.turningOn =>
          'BLE スキャン失敗: Bluetooth の初期化が完了しませんでした。iPhone の設定で '
              'Bluetooth と権限を確認し、もう一度お試しください',
        BluetoothAdapterState.on => '',
      };
      _emitError(msg);
      _updateStatus(BleConnectionStatus.disconnected);
      return;
    }

    final found = <String, DiscoveredBotDevice>{};
    await _scanSub?.cancel();
    final resultsStream =
        scanResultsStream?.call() ?? FlutterBluePlus.scanResults;
    _scanSub = resultsStream.listen(
      (results) {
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
        if (!_devicesController.isClosed) {
          _devicesController.add(sorted);
        }
      },
      onError: (Object e, StackTrace _) {
        final sub = _scanSub;
        _scanSub = null;
        unawaited(sub?.cancel());
        if (!_disposed && !_demoMode && epoch == _scanEpoch) {
          _scanEpoch++;
          _abortActiveWaits();
          _emitError('BLE スキャン失敗（Bluetooth・権限を確認）: $e');
          _updateStatus(BleConnectionStatus.disconnected);
        }
      },
      cancelOnError: true,
    );

    try {
      final customScan = startScanFn;
      if (customScan != null) {
        await customScan(
          timeout: scanTimeout,
          withServices: [Guid(BleProtocol.serviceUuid)],
        );
      } else {
        await FlutterBluePlus.startScan(
          timeout: scanTimeout,
          withServices: [Guid(BleProtocol.serviceUuid)],
        );
      }
    } on Object catch (e) {
      await _scanSub?.cancel();
      _scanSub = null;
      if (!_disposed && !_demoMode && epoch == _scanEpoch) {
        _emitError('BLE スキャン失敗（Bluetooth・権限を確認）: $e');
        _updateStatus(BleConnectionStatus.disconnected);
      }
      return;
    }

    if (_disposed || _demoMode || epoch != _scanEpoch) {
      await _scanSub?.cancel();
      _scanSub = null;
      return;
    }

    final scanningStream =
        isScanningStream?.call() ?? FlutterBluePlus.isScanning;
    await _awaitFirstWithAbort<bool>(
      scanningStream,
      test: (scanning) => !scanning,
      timeout: scanTimeout + const Duration(seconds: 2),
      epoch: epoch,
    );

    await _scanSub?.cancel();
    _scanSub = null;
    if (_disposed || _demoMode || epoch != _scanEpoch) {
      await _scanSub?.cancel();
      _scanSub = null;
      return;
    }
    if (_status == BleConnectionStatus.scanning) {
      _updateStatus(BleConnectionStatus.disconnected);
      if (found.isEmpty) {
        _emitError(
          'BLE スキャン完了: ${BleProtocol.deviceName} が見つかりませんでした'
          '（ESP32 の電源を確認してください）',
        );
      }
    }
  }

  Future<void> connect(BluetoothDevice device) async {
    _demoMode = false;
    _resetLatchedCommand();
    _scanEpoch++;
    _abortActiveWaits();
    _demoTimer?.cancel();
    await _safeStopScan();
    await _scanSub?.cancel();
    _scanSub = null;
    _updateStatus(BleConnectionStatus.connecting);

    await _connSub?.cancel();
    _connectedDevice = device;
    _connSub = device.connectionState.listen((state) {
      if (state == BluetoothConnectionState.disconnected && !_demoMode) {
        _keepAliveTimer?.cancel();
        _keepAliveTimer = null;
        _cmdChar = null;
        _telemChar = null;
        _authChar = null;
        _resetLatchedCommand();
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
          } else if (uuid == BleProtocol.authCharUuid) {
            _authChar = c;
          }
        }
      }

      if (_cmdChar == null || _authChar == null) {
        _errorController.add(
          'BLE 接続失敗: 対象キャラクタリスティックが見つかりません（ファーム更新を確認）',
        );
        await disconnect();
        return;
      }

      final authChar = _authChar!;
      final authed = await _performAuthHandshake(
        readAuth: authChar.read,
        writeAuth: authChar.write,
      );
      if (!authed) {
        _errorController.add(
          'BLE 認証失敗: PIN が一致しません（設定画面の BLE 認証 PIN を確認してください）',
        );
        await disconnect();
        return;
      }

      if (_telemChar != null) {
        await _telemChar!.setNotifyValue(true);
        await _telemSub?.cancel();
        _telemSub = _telemChar!.onValueReceived.listen((bytes) {
          final parsed = BleProtocol.decodeTelemetry(
            bytes,
            receivedAt: _now(),
          );
          if (parsed != null) {
            _telemetryController.add(parsed);
          }
        });
      }

      // 再接続直後に旧指令が蘇生しないよう必ずゼロへ初期化してから開始
      _resetLatchedCommand();
      _updateStatus(BleConnectionStatus.connected);
      _startKeepAlive();
    } on Object catch (e) {
      _errorController.add('BLE 接続失敗: $e');
      await disconnect();
    }
  }

  void _startKeepAlive() {
    _keepAliveTimer?.cancel();
    _keepAliveTimer = Timer.periodic(keepAliveInterval, (_) {
      if (_status != BleConnectionStatus.connected) {
        return;
      }
      final lastAt = _lastCommandAt;
      final isFresh =
          lastAt != null && _now().difference(lastAt) <= commandLeaseDuration;
      if (!isFresh) {
        // 鮮度期限切れ: 明示更新がないまま再送を続けるとファーム側ウォッチドッグを
        // 無効化してしまうため、安全側 (0, 0) へ自動フォールバックする
        _lastLeftPct = 0;
        _lastRightPct = 0;
        _lastBypassTofGuard = false;
        _lastCommandAt = null;
        unawaited(
          _writeRaw(leftPct: 0, rightPct: 0, emergencyStop: _lastEstop),
        );
        return;
      }
      unawaited(
        _writeRaw(
          leftPct: _lastLeftPct,
          rightPct: _lastRightPct,
          emergencyStop: _lastEstop,
          bypassTofGuard: _lastBypassTofGuard,
        ),
      );
    });
  }

  Future<void> sendMotor({
    required int leftPct,
    required int rightPct,
    bool emergencyStop = false,
    bool bypassTofGuard = false,
  }) async {
    if (_demoMode || _status != BleConnectionStatus.connected) {
      _resetLatchedCommand();
      return;
    }
    _lastLeftPct = emergencyStop ? 0 : leftPct.clamp(-100, 100);
    _lastRightPct = emergencyStop ? 0 : rightPct.clamp(-100, 100);
    _lastEstop = emergencyStop;
    _lastBypassTofGuard = !emergencyStop && bypassTofGuard;
    _lastCommandAt = _now();
    await _writeRaw(
      leftPct: _lastLeftPct,
      rightPct: _lastRightPct,
      emergencyStop: emergencyStop,
      bypassTofGuard: _lastBypassTofGuard,
    );
  }

  Future<void> _writeRaw({
    required int leftPct,
    required int rightPct,
    bool emergencyStop = false,
    bool bypassTofGuard = false,
  }) async {
    final payload = BleProtocol.encodeCommand(
      leftPct: leftPct,
      rightPct: rightPct,
      emergencyStop: emergencyStop,
      bypassTofGuard: bypassTofGuard,
    );
    final customWrite = _testWriteFn ?? writePayloadFn;
    if (customWrite != null) {
      try {
        await customWrite(payload);
      } on Object catch (_) {}
      return;
    }
    final char = _cmdChar;
    if (char == null) {
      return;
    }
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
    _resetLatchedCommand();
    _testWriteFn = null;
    await _telemSub?.cancel();
    _telemSub = null;
    await _connSub?.cancel();
    _connSub = null;
    _cmdChar = null;
    _telemChar = null;
    _authChar = null;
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
    if (!_disposed && !_statusController.isClosed) {
      _statusController.add(next);
    }
  }

  void _emitError(String message) {
    if (!_disposed && !_errorController.isClosed) {
      _errorController.add(message);
    }
  }

  void _abortActiveWaits() {
    for (final cancel in _activeWaitCancels.toList()) {
      cancel();
    }
  }

  Future<T?> _awaitFirstWithAbort<T>(
    Stream<T> stream, {
    required bool Function(T value) test,
    required Duration timeout,
    required int epoch,
  }) {
    final completer = Completer<T?>();
    StreamSubscription<T>? sub;
    Timer? timer;
    var done = false;

    late final void Function() cancelWait;
    void finish(T? val) {
      if (done) {
        return;
      }
      done = true;
      timer?.cancel();
      if (sub != null) {
        unawaited(sub!.cancel());
        sub = null;
      }
      _activeWaitCancels.remove(cancelWait);
      if (!completer.isCompleted) {
        completer.complete(val);
      }
    }

    cancelWait = () => finish(null);
    _activeWaitCancels.add(cancelWait);

    timer = Timer(timeout, () => finish(null));
    final createdSub = stream.listen(
      (event) {
        if (_disposed || epoch != _scanEpoch) {
          finish(null);
          return;
        }
        if (test(event)) {
          finish(event);
        }
      },
      onError: (_) => finish(null),
      onDone: () => finish(null),
    );
    if (done) {
      unawaited(createdSub.cancel());
    } else {
      sub = createdSub;
    }
    return completer.future;
  }

  Future<void> _safeStopScan() async {
    try {
      await (stopScanFn?.call() ?? FlutterBluePlus.stopScan());
    } on Object catch (_) {
      // ネイティブ未初期化・停止済み時は無視
    }
  }

  Future<void> dispose() async {
    final wasScanning = _status == BleConnectionStatus.scanning;
    _disposed = true;
    _scanEpoch++;
    _abortActiveWaits();
    _demoTimer?.cancel();
    _keepAliveTimer?.cancel();
    if (wasScanning) {
      await _safeStopScan();
    }
    await _scanSub?.cancel();
    await disconnect();
    await _statusController.close();
    await _telemetryController.close();
    await _devicesController.close();
    await _errorController.close();
  }
}
