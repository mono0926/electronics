import 'dart:convert';
import 'dart:io';

import 'package:ai_bot_app/domain/bot_memory.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// 暗号化永続ストレージを抽象化するキーバリューストア。
abstract interface class MemoryKeyValueStore() {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

/// iOS Keychain (`FlutterSecureStorage`) による永続ストア実装。
/// 肥大化を抑えるため 512 バイト以上のペイロードは gzip + base64 圧縮保存し、
/// 旧来の無圧縮 JSON との後方互換読み込みも維持する。
class SecureMemoryStore([FlutterSecureStorage? storage])
    implements MemoryKeyValueStore {
  final FlutterSecureStorage _storage = storage ?? const FlutterSecureStorage();
  static const _gzipPrefix = 'gz1:';

  @override
  Future<String?> read(String key) async {
    final raw = await _storage.read(key: key);
    if (raw == null || !raw.startsWith(_gzipPrefix) || kIsWeb) {
      return raw;
    }
    final compressed = base64Decode(raw.substring(_gzipPrefix.length));
    return utf8.decode(gzip.decode(compressed));
  }

  @override
  Future<void> write(String key, String value) async {
    if (!kIsWeb && value.length >= 512) {
      final encoded = base64Encode(gzip.encode(utf8.encode(value)));
      await _storage.write(key: key, value: '$_gzipPrefix$encoded');
      return;
    }
    await _storage.write(key: key, value: value);
  }

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

/// ユニットテスト用インメモリストア。
class InMemoryKeyValueStore() implements MemoryKeyValueStore {
  final Map<String, String> _map = <String, String>{};

  @override
  Future<String?> read(String key) async => _map[key];

  @override
  Future<void> write(String key, String value) async {
    _map[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    _map.remove(key);
  }
}

/// 長期記憶と会話コンテキストを端末内へ安全に保存・復元するリポジトリ。
class MemoryRepository([MemoryKeyValueStore? store]) {
  final MemoryKeyValueStore _store = store ?? SecureMemoryStore();

  static const _storageKey = 'ai_bot_persistent_memory_v1';

  bool _lastLoadFailed = false;

  /// 直近の load() がストレージ例外またはトップレベル破損で失敗したかどうか。
  /// true の間は自動保存による既存データの上書き破壊を防ぐ。
  bool get lastLoadFailed => _lastLoadFailed;

  Future<BotMemorySnapshot> load() async {
    try {
      final raw = await _store.read(_storageKey);
      if (raw == null || raw.trim().isEmpty) {
        _lastLoadFailed = false;
        return BotMemorySnapshot.empty;
      }
      final parsed = BotMemorySnapshot.tryFromJsonString(raw);
      if (parsed == null) {
        _lastLoadFailed = true;
        return BotMemorySnapshot.empty;
      }
      _lastLoadFailed = false;
      return parsed;
    } on Object catch (_) {
      _lastLoadFailed = true;
      return BotMemorySnapshot.empty;
    }
  }

  Future<void> save(BotMemorySnapshot snapshot) async {
    await _store.write(_storageKey, snapshot.toJsonString());
    _lastLoadFailed = false;
  }

  Future<void> clear() async {
    await _store.delete(_storageKey);
    _lastLoadFailed = false;
  }
}
