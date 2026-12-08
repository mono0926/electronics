import 'package:ai_bot_app/domain/bot_memory.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// 暗号化永続ストレージを抽象化するキーバリューストア。
abstract interface class MemoryKeyValueStore() {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

/// iOS Keychain (`FlutterSecureStorage`) による永続ストア実装。
class SecureMemoryStore([FlutterSecureStorage? storage])
    implements MemoryKeyValueStore {
  final FlutterSecureStorage _storage = storage ?? const FlutterSecureStorage();

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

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

  Future<BotMemorySnapshot> load() async {
    try {
      final raw = await _store.read(_storageKey);
      if (raw == null || raw.trim().isEmpty) {
        return BotMemorySnapshot.empty;
      }
      return BotMemorySnapshot.fromJsonString(raw);
    } on Object catch (_) {
      return BotMemorySnapshot.empty;
    }
  }

  Future<void> save(BotMemorySnapshot snapshot) async {
    await _store.write(_storageKey, snapshot.toJsonString());
  }

  Future<void> clear() async {
    await _store.delete(_storageKey);
  }
}
