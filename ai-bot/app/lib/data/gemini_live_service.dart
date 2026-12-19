import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:ai_bot_app/data/gemini_live_protocol.dart';
import 'package:ai_bot_app/domain/robot_state.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

/// Gemini Live API との WebSocket 双方向セッションを管理するサービス。
class GeminiLiveService({
  WebSocketChannel Function(Uri uri)? channelFactory,
}) {
  final WebSocketChannel Function(Uri uri) _channelFactory =
      channelFactory ?? WebSocketChannel.connect;
  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _sub;
  final _eventsController = StreamController<GeminiLiveServerEvent>.broadcast();
  final _connectionController = StreamController<bool>.broadcast();
  final _errorController = StreamController<String>.broadcast();

  Stream<GeminiLiveServerEvent> get events => _eventsController.stream;
  Stream<bool> get connectionStream => _connectionController.stream;
  Stream<String> get errorStream => _errorController.stream;

  bool _isConnected = false;
  bool get isConnected => _isConnected;
  Completer<bool>? _setupCompleter;
  String? _latestResumptionHandle;
  int _connectEpoch = 0;
  bool _intentionalDisconnect = false;
  bool _proactiveVideoEnabled = true;
  String? _liveContextBlock;

  String? get latestResumptionHandle => _latestResumptionHandle;

  void configureSessionOptions({
    bool? proactiveVideoEnabled,
    String? liveContextBlock,
  }) {
    if (proactiveVideoEnabled != null) {
      _proactiveVideoEnabled = proactiveVideoEnabled;
    }
    _liveContextBlock = liveContextBlock;
  }

  void clearResumptionHandle() {
    _latestResumptionHandle = null;
  }

  Future<bool> connect({
    String apiKey = '',
    String ephemeralToken = '',
    String modelName = GeminiLiveProtocol.defaultModelName,
    String? memoryPromptBlock,
    String? resumptionHandle,
    FaceStyle faceStyle = FaceStyle.catRive,
  }) async {
    await disconnect();
    if (apiKey.trim().isEmpty && ephemeralToken.trim().isEmpty) {
      _errorController.add('Gemini API キーまたは Ephemeral Token が未設定です');
      return false;
    }

    final epoch = ++_connectEpoch;
    _intentionalDisconnect = false;
    final uri = GeminiLiveProtocol.buildWebSocketUri(
      apiKey: apiKey,
      ephemeralToken: ephemeralToken,
    );

    final setupCompleter = Completer<bool>();
    _setupCompleter = setupCompleter;

    try {
      final channel = _channelFactory(uri);
      await channel.ready;
      if (epoch != _connectEpoch || _intentionalDisconnect) {
        try {
          await channel.sink.close();
        } on Object catch (_) {}
        return false;
      }
      _channel = channel;

      _sub = channel.stream.listen(
        (raw) {
          if (epoch != _connectEpoch) {
            return;
          }
          String? text;
          if (raw is String) {
            text = raw;
          } else if (raw is List<int>) {
            text = utf8.decode(raw);
          }
          if (text == null) {
            return;
          }
          try {
            final event = GeminiLiveProtocol.parseServerMessage(text);
            if (event.resumptionResumable &&
                (event.resumptionHandle?.isNotEmpty ?? false)) {
              _latestResumptionHandle = event.resumptionHandle;
            }
            if (event.setupComplete && !setupCompleter.isCompleted) {
              _isConnected = true;
              _connectionController.add(true);
              setupCompleter.complete(true);
            }
            _eventsController.add(event);
          } on Object catch (e) {
            _errorController.add('Live API メッセージ解析失敗: $e');
          }
        },
        onError: (Object err) {
          if (epoch != _connectEpoch) {
            return;
          }
          _errorController.add('Live API 通信エラー: $err');
          if (!setupCompleter.isCompleted) {
            setupCompleter.complete(false);
          }
          unawaited(_closeFromPeer(epoch));
        },
        onDone: () {
          if (epoch != _connectEpoch) {
            return;
          }
          final code = channel.closeCode;
          final reason = channel.closeReason?.trim() ?? '';
          final detail = [
            if (code != null) 'code=$code',
            if (reason.isNotEmpty) reason,
          ].join(' ');
          if (!setupCompleter.isCompleted) {
            _errorController.add(
              detail.isEmpty
                  ? 'setupComplete 受信前に Live API 接続が終了しました'
                  : 'setupComplete 受信前に Live API 接続が終了しました ($detail)',
            );
            setupCompleter.complete(false);
          } else if (!_intentionalDisconnect &&
              ((code != null && code != 1000) || reason.isNotEmpty)) {
            _errorController.add(
              detail.isEmpty
                  ? 'Live API 接続が終了しました'
                  : 'Live API 接続が終了しました ($detail)',
            );
          }
          unawaited(_closeFromPeer(epoch));
        },
      );

      final setup = GeminiLiveProtocol.buildSetupMessage(
        modelName: modelName,
        memoryPromptBlock: memoryPromptBlock,
        liveContextBlock: _liveContextBlock,
        resumptionHandle: resumptionHandle,
        faceStyle: faceStyle,
        proactiveVideoEnabled: _proactiveVideoEnabled,
      );
      if (!_sendRawPayload(channel, setup, epoch)) {
        if (!setupCompleter.isCompleted) {
          setupCompleter.complete(false);
        }
        await disconnect();
        return false;
      }

      final ready = await setupCompleter.future.timeout(
        const Duration(seconds: 10),
        onTimeout: () {
          if (epoch == _connectEpoch) {
            _errorController.add(
              'Gemini Live API の初期化 (setupComplete) がタイムアウトしました',
            );
          }
          return false;
        },
      );
      if (identical(_setupCompleter, setupCompleter)) {
        _setupCompleter = null;
      }
      if (!ready || epoch != _connectEpoch) {
        await disconnect();
        return false;
      }
      return true;
    } on Object catch (e) {
      if (identical(_setupCompleter, setupCompleter)) {
        _setupCompleter = null;
      }
      if (!setupCompleter.isCompleted) {
        setupCompleter.complete(false);
      }
      if (!_intentionalDisconnect && epoch == _connectEpoch) {
        _errorController.add('Live API 接続失敗: $e');
      }
      await disconnect();
      return false;
    }
  }

  bool _sendRawPayload(
    WebSocketChannel channel,
    Map<String, dynamic> payload,
    int epoch,
  ) {
    try {
      channel.sink.add(jsonEncode(payload));
      return true;
    } on Object catch (e) {
      if (!_intentionalDisconnect && epoch == _connectEpoch) {
        _errorController.add('Live API 送信エラー: $e');
      }
      return false;
    }
  }

  void _safeSend(Map<String, dynamic> payload) {
    final ch = _channel;
    if (!_isConnected || ch == null) {
      return;
    }
    final epoch = _connectEpoch;
    if (!_sendRawPayload(ch, payload, epoch)) {
      unawaited(_closeFromPeer(epoch));
    }
  }

  void sendAudioPcm16k(Uint8List pcmBytes) {
    if (!_isConnected || _channel == null || pcmBytes.isEmpty) {
      return;
    }
    _safeSend(GeminiLiveProtocol.buildRealtimeAudioMessage(pcmBytes));
  }

  void sendVideoFrameJpeg(Uint8List jpegBytes) {
    if (!_isConnected || _channel == null || jpegBytes.isEmpty) {
      return;
    }
    _safeSend(GeminiLiveProtocol.buildRealtimeVideoMessage(jpegBytes));
  }

  void sendText(String text) {
    if (!_isConnected || _channel == null || text.trim().isEmpty) {
      return;
    }
    _safeSend(GeminiLiveProtocol.buildRealtimeTextMessage(text));
  }

  void sendContextNote(String text, {bool turnComplete = false}) {
    if (!_isConnected || _channel == null || text.trim().isEmpty) {
      return;
    }
    _safeSend(
      GeminiLiveProtocol.buildClientContentMessage(
        text: text,
        turnComplete: turnComplete,
      ),
    );
  }

  void sendToolResponse({
    required String id,
    required String name,
    required Map<String, dynamic> result,
  }) {
    if (!_isConnected || _channel == null) {
      return;
    }
    _safeSend(
      GeminiLiveProtocol.buildToolResponseMessage(
        id: id,
        name: name,
        result: result,
      ),
    );
  }

  Future<void> _closeFromPeer(int epoch) async {
    if (epoch != _connectEpoch) {
      return;
    }
    await _closeInternal(intentional: false);
  }

  Future<void> disconnect() => _closeInternal(intentional: true);

  Future<void> _closeInternal({required bool intentional}) async {
    _connectEpoch++;
    if (intentional) {
      _intentionalDisconnect = true;
    }
    final completer = _setupCompleter;
    _setupCompleter = null;
    if (completer != null && !completer.isCompleted) {
      completer.complete(false);
    }
    final wasConnected = _isConnected;
    _isConnected = false;
    await _sub?.cancel();
    _sub = null;
    try {
      await _channel?.sink.close();
    } on Object catch (_) {
      // ignore close errors
    }
    _channel = null;
    if (wasConnected && !_connectionController.isClosed) {
      _connectionController.add(false);
    }
  }

  Future<void> dispose() async {
    await disconnect();
    await _eventsController.close();
    await _connectionController.close();
    await _errorController.close();
  }
}
