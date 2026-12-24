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
  final BluetoothDevice Function(String deviceId)? deviceFromIdFn,
  final void Function(String deviceId)? onConnectedDeviceId,
}) {
  final _statusController = StreamController<BleConnectionStatus>.broadcast();
  final _telemetryController = StreamController<BotTelemetry>.broadcast();
  final _devicesController =
      StreamController<List<DiscoveredBotDevice>>.broadcast();
  final _errorController = StreamController<String>.broadcast();
  final _calibrationController = StreamController<BotCalibration>.broadcast();

  Stream<BleConnectionStatus> get statusStream => _statusController.stream;
  Stream<BotTelemetry> get telemetryStream => _telemetryController.stream;
  Stream<List<DiscoveredBotDevice>> get devicesStream =>
      _devicesController.stream;
  Stream<String> get errorStream => _errorController.stream;
  Stream<BotCalibration> get calibrationStream =>
      _calibrationController.stream;

  BleConnectionStatus _status = BleConnectionStatus.demo;
  BleConnectionStatus get status => _status;

  BotCalibration _calibration = BotCalibration.defaults;
  BotCalibration get currentCalibration => _calibration;

  BluetoothDevice? _connectedDevice;
  BluetoothDevice? _autoConnectTarget;
  BluetoothCharacteristic? _cmdChar;
  BluetoothCharacteristic? _telemChar;
  BluetoothCharacteristic? _authChar;
  BluetoothCharacteristic? _calibChar;

  bool get supportsHardwareCalibration => _demoMode || _calibChar != null;
  String _authPin = BleProtocol.defaultBlePin;
  String? _preferredDeviceId;
  StreamSubscription<List<int>>? _telemSub;
  StreamSubscription<BluetoothConnectionState>? _connSub;
  StreamSubscription<List<ScanResult>>? _scanSub;
  StreamSubscription<BluetoothAdapterState>? _adapterSub;
  BluetoothAdapterState? _latestAdapterState;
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
  bool _autoReconnectSuspended = false;
  bool _isAutoConnecting = false;
  bool _disposed = false;
  int _demoTicks = 0;
  int _scanEpoch = 0;
  int _autoConnectEpoch = 0;

  DateTime _now() => (clock ?? DateTime.now)();

  /// OS 待ち受け（`autoConnect: true`）対象の既知デバイス ID を設定する。
  void setPreferredDeviceId(String? deviceId) {
    final trimmed = deviceId?.trim();
    _preferredDeviceId = (trimmed == null || trimmed.isEmpty) ? null : trimmed;
    if (_preferredDeviceId != null &&
        !_demoMode &&
        !_disposed &&
        !_autoReconnectSuspended &&
        _status == BleConnectionStatus.disconnected) {
      _startAutoReconnectIfEligible();
    }
  }

  /// 現在 `autoConnect: true` による OS 待ち受け中か（テスト・診断用）。
  @visibleForTesting
  bool get isAutoConnecting => _isAutoConnecting;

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

  Future<void> _cancelScanSub() async {
    final sub = _scanSub;
    _scanSub = null;
    await sub?.cancel();
  }

  void _failScanIfActive(int epoch, Object error) {
    if (!_disposed && !_demoMode && epoch == _scanEpoch) {
      _emitError('BLE スキャン失敗（Bluetooth・権限を確認）: $error');
      _updateStatus(BleConnectionStatus.disconnected);
    }
  }

  void setDemoMode(bool enabled) {
    _demoMode = enabled;
    if (enabled) {
      _autoReconnectSuspended = true;
      unawaited(_cancelAutoReconnect());
      final wasScanning = _status == BleConnectionStatus.scanning;
      _scanEpoch++;
      _abortActiveWaits();
      unawaited(_cancelScanSub());
      if (wasScanning) {
        unawaited(_safeStopScan());
      }
      unawaited(disconnect());
      _updateStatus(BleConnectionStatus.demo);
      _startDemoTelemetry();
    } else {
      _autoReconnectSuspended = false;
      _demoTimer?.cancel();
      _demoTimer = null;
      _updateStatus(BleConnectionStatus.disconnected);
      _startAutoReconnectIfEligible();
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
      final frontMm = (620 + wave + _calibration.frontOffsetMm).clamp(
        1,
        2000,
      );
      final rearMm = (780 - wave + _calibration.rearOffsetMm).clamp(1, 2000);
      const cliffFrontMm = 42;
      const cliffRearMm = 45;
      final lastAt = _lastCommandAt;
      if (_lastEstop &&
          (lastAt == null ||
              _now().difference(lastAt) > commandLeaseDuration)) {
        _lastEstop = false;
      }
      _telemetryController.add(
        BotTelemetry(
          frontMm: frontMm,
          rearMm: rearMm,
          cliffFrontMm: cliffFrontMm,
          cliffRearMm: cliffRearMm,
          safetyFlags:
              BleProtocol.flagFrontTofOk |
              BleProtocol.flagRearTofOk |
              (_lastEstop ? BleProtocol.flagEstopActive : 0) |
              (cliffFrontMm > _calibration.cliffFrontStopMm
                  ? BleProtocol.flagCliffFront
                  : 0) |
              (cliffRearMm > _calibration.cliffRearStopMm
                  ? BleProtocol.flagCliffRear
                  : 0),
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
    await _cancelAutoReconnect();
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
      _failScanIfActive(epoch, e);
      return;
    }
    if (_disposed || _demoMode || epoch != _scanEpoch) {
      await _cancelScanSub();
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
      await _cancelScanSub();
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
        unawaited(_cancelScanSub());
        if (!_disposed && !_demoMode && epoch == _scanEpoch) {
          _scanEpoch++;
          _abortActiveWaits();
          _failScanIfActive(epoch + 1, e);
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
      await _cancelScanSub();
      _failScanIfActive(epoch, e);
      return;
    }

    if (_disposed || _demoMode || epoch != _scanEpoch) {
      await _cancelScanSub();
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

    await _cancelScanSub();
    if (_disposed || _demoMode || epoch != _scanEpoch) {
      await _cancelScanSub();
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

  void _ensureAdapterStateListener() {
    if (_disposed || _adapterSub != null) {
      return;
    }
    // テストで deviceFromIdFn のみ差し替えられている場合は静的チャネルに触れない。
    if (adapterStateStream == null && deviceFromIdFn != null) {
      return;
    }
    final stream = adapterStateStream?.call() ?? FlutterBluePlus.adapterState;
    _adapterSub = stream.listen(
      (state) {
        _latestAdapterState = state;
        if (state == BluetoothAdapterState.on &&
            !_disposed &&
            !_demoMode &&
            !_autoReconnectSuspended &&
            !_isAutoConnecting &&
            _status == BleConnectionStatus.disconnected) {
          _startAutoReconnectIfEligible();
        }
      },
      onError: (Object _) {},
    );
  }

  void _startAutoReconnectIfEligible() {
    final targetId = _preferredDeviceId;
    if (targetId == null ||
        targetId.isEmpty ||
        _demoMode ||
        _disposed ||
        _autoReconnectSuspended ||
        _isAutoConnecting ||
        _status == BleConnectionStatus.connected ||
        _status == BleConnectionStatus.connecting ||
        _status == BleConnectionStatus.scanning) {
      return;
    }

    _ensureAdapterStateListener();
    if ((adapterStateStream != null || deviceFromIdFn == null) &&
        _latestAdapterState != null &&
        _latestAdapterState != BluetoothAdapterState.on) {
      return;
    }

    final epoch = ++_autoConnectEpoch;
    _isAutoConnecting = true;
    final device = (deviceFromIdFn ?? BluetoothDevice.fromId)(targetId);
    _autoConnectTarget = device;
    var initializing = false;

    unawaited(_connSub?.cancel());
    _connSub = device.connectionState.listen((state) {
      if (_disposed ||
          _demoMode ||
          _autoReconnectSuspended ||
          epoch != _autoConnectEpoch) {
        return;
      }
      if (state == BluetoothConnectionState.connected && !initializing) {
        initializing = true;
        _isAutoConnecting = false;
        _autoConnectTarget = null;
        _connectedDevice = device;
        _updateStatus(BleConnectionStatus.connecting);
        unawaited(
          _initializeConnectedDevice(device, autoReconnectEpoch: epoch),
        );
      } else if (state == BluetoothConnectionState.disconnected &&
          initializing) {
        _handleUnexpectedDisconnect();
      }
    });

    unawaited(
      device
          .connect(mtu: null, autoConnect: true)
          .catchError((Object _) {
            if (epoch == _autoConnectEpoch) {
              _isAutoConnecting = false;
              _autoConnectTarget = null;
            }
          }),
    );
  }

  Future<void> _cancelAutoReconnect() async {
    final target = _autoConnectTarget;
    _autoConnectEpoch++;
    _isAutoConnecting = false;
    _autoConnectTarget = null;
    if (target != null && target != _connectedDevice) {
      await _connSub?.cancel();
      _connSub = null;
      try {
        await target.disconnect();
      } on Object catch (_) {
        // 待ち受け解除済み・ネイティブ未初期化時は無視
      }
    }
  }

  void _handleUnexpectedDisconnect() {
    _keepAliveTimer?.cancel();
    _keepAliveTimer = null;
    _cmdChar = null;
    _telemChar = null;
    _authChar = null;
    _calibChar = null;
    _resetLatchedCommand();
    _updateStatus(BleConnectionStatus.disconnected);
    _startAutoReconnectIfEligible();
  }

  Future<void> connect(BluetoothDevice device) async {
    _demoMode = false;
    _autoReconnectSuspended = false;
    _resetLatchedCommand();
    _scanEpoch++;
    await _cancelAutoReconnect();
    _abortActiveWaits();
    _demoTimer?.cancel();
    await _safeStopScan();
    await _scanSub?.cancel();
    _scanSub = null;
    _updateStatus(BleConnectionStatus.connecting);

    final epoch = ++_autoConnectEpoch;
    await _connSub?.cancel();
    _connectedDevice = device;
    _connSub = device.connectionState.listen((state) {
      if (state == BluetoothConnectionState.disconnected &&
          !_demoMode &&
          !_autoReconnectSuspended &&
          epoch == _autoConnectEpoch) {
        _handleUnexpectedDisconnect();
      }
    });

    try {
      await device.connect(timeout: const Duration(seconds: 10));
    } on Object catch (e) {
      _errorController.add('BLE 接続失敗: $e');
      await _disconnectInternal(suspendAutoReconnect: false);
      return;
    }

    await _initializeConnectedDevice(device, autoReconnectEpoch: epoch);
  }

  Future<void> _initializeConnectedDevice(
    BluetoothDevice device, {
    required int autoReconnectEpoch,
  }) async {
    try {
      if (_disposed || _demoMode || autoReconnectEpoch != _autoConnectEpoch) {
        return;
      }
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
          } else if (uuid == BleProtocol.calibrationCharUuid) {
            _calibChar = c;
          }
        }
      }

      if (_cmdChar == null || _authChar == null) {
        _errorController.add(
          'BLE 接続失敗: 対象キャラクタリスティックが見つかりません（ファーム更新を確認）',
        );
        await _disconnectInternal(suspendAutoReconnect: true);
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
        await _disconnectInternal(suspendAutoReconnect: true);
        return;
      }

      if (_calibChar != null) {
        try {
          final rawCalib = await _calibChar!.read();
          final decoded = BleProtocol.decodeCalibration(rawCalib);
          if (decoded != null) {
            _calibration = decoded;
            if (!_disposed && !_calibrationController.isClosed) {
              _calibrationController.add(decoded);
            }
          }
        } on Object catch (_) {
          // キャリブレーション未対応または読取失敗時はデフォルト値を維持
        }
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

      final deviceId = device.remoteId.str;
      if (deviceId.isNotEmpty) {
        _preferredDeviceId = deviceId;
        onConnectedDeviceId?.call(deviceId);
      }

      // 再接続直後に旧指令が蘇生しないよう必ずゼロへ初期化してから開始
      _resetLatchedCommand();
      _updateStatus(BleConnectionStatus.connected);
      _startKeepAlive();
    } on Object catch (e) {
      _errorController.add('BLE 接続失敗: $e');
      await _disconnectInternal(suspendAutoReconnect: false);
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
        // 無効化してしまうため、安全側 (0, 0) へ自動フォールバックする。
        // 150ms 短絡ブレーキ完了後（350ms リース超過）は ESTOP ラッチも解除し、
        // 次回の会話コマンドが isEstopActive ガードで永久デッドロックしないようにする。
        _lastLeftPct = 0;
        _lastRightPct = 0;
        _lastEstop = false;
        _lastBypassTofGuard = false;
        _lastCommandAt = null;
        unawaited(
          _writeRaw(leftPct: 0, rightPct: 0),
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

  /// ESP32 の NVS（またはデモモード状態）へキャリブレーション値を書き込む。
  Future<bool> writeCalibration(
    BotCalibration calib, {
    bool resetToDefaults = false,
  }) async {
    final target = resetToDefaults ? BotCalibration.defaults : calib.clamped();
    if (_demoMode) {
      _calibration = target;
      if (!_disposed && !_calibrationController.isClosed) {
        _calibrationController.add(target);
      }
      return true;
    }
    final char = _calibChar;
    if (_status != BleConnectionStatus.connected || char == null) {
      return false;
    }
    try {
      final payload = BleProtocol.encodeCalibration(
        target,
        resetToDefaults: resetToDefaults,
      );
      await char.write(payload);
      _calibration = target;
      if (!_disposed && !_calibrationController.isClosed) {
        _calibrationController.add(target);
      }
      return true;
    } on Object catch (e) {
      _emitError('BLE キャリブレーション書込失敗: $e');
      return false;
    }
  }

  Future<void> disconnect() => _disconnectInternal(suspendAutoReconnect: true);

  Future<void> _disconnectInternal({
    required bool suspendAutoReconnect,
  }) async {
    if (suspendAutoReconnect) {
      _autoReconnectSuspended = true;
    }
    await _cancelAutoReconnect();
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
    _calibChar = null;
    try {
      await _connectedDevice?.disconnect();
    } on Object catch (_) {
      // 既に切断済み
    }
    _connectedDevice = null;
    if (!_demoMode) {
      _updateStatus(BleConnectionStatus.disconnected);
      if (!suspendAutoReconnect) {
        _startAutoReconnectIfEligible();
      }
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
    await _adapterSub?.cancel();
    _adapterSub = null;
    await disconnect();
    await _statusController.close();
    await _telemetryController.close();
    await _devicesController.close();
    await _errorController.close();
    await _calibrationController.close();
  }
}
