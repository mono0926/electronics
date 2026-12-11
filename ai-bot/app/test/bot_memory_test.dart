import 'package:ai_bot_app/data/memory_repository.dart';
import 'package:ai_bot_app/domain/bot_memory.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('BotMemorySnapshot & MemoryRepository', () {
    test('adds, deduplicates, caps, and forgets facts', () {
      var snap = BotMemorySnapshot.empty;
      snap = snap.addFact(
        category: 'profile',
        content: '好きな電車は新幹線はやぶさ',
        now: DateTime(2026, 12, 8, 10),
      );
      snap = snap.addFact(
        category: 'preference',
        content: '  好きな電車は新幹線はやぶさ  ',
        now: DateTime(2026, 12, 8, 11),
      );
      expect(snap.facts.length, 1);
      expect(snap.facts.first.category, 'preference');

      for (var i = 0; i < BotMemorySnapshot.maxFacts + 5; i++) {
        snap = snap.addFact(
          category: 'episode',
          content: 'メモ_$i',
          now: DateTime(2026, 12, 8, 12, 0, i),
        );
      }
      expect(snap.facts.length, BotMemorySnapshot.maxFacts);
      expect(snap.facts.any((f) => f.content == '好きな電車は新幹線はやぶさ'), isFalse);

      final forgotten = snap.forgetFacts('メモ_4');
      expect(forgotten.removedCount, greaterThan(0));
      expect(
        forgotten.snapshot.facts.any((f) => f.content.contains('メモ_4')),
        isFalse,
      );
    });

    test('serializes JSON round-trip and builds prompt block', () async {
      final repo = MemoryRepository(InMemoryKeyValueStore());
      final snap = BotMemorySnapshot.empty
          .addFact(category: 'profile', content: 'ロボットに話しかけるのが大好き')
          .appendTurn(role: 'user', text: '後ろからついてきてね')
          .appendTurn(role: 'assistant', text: 'うん、わかったよ！');

      await repo.save(snap);
      final loaded = await repo.load();

      expect(loaded.facts.length, 1);
      expect(loaded.recentTurns.length, 2);
      final block = loaded.buildPromptMemoryBlock(assistantName: 'みぃちゃん');
      expect(block, contains('【これまでの記憶（ユーザーや家族について覚えていること）】'));
      expect(block, contains('ロボットに話しかけるのが大好き'));
      expect(block, contains('【前回の会話のあらすじ】'));
      expect(block, contains('ユーザー: 後ろからついてきてね'));
      expect(block, contains('みぃちゃん: うん、わかったよ！'));

      await repo.clear();
      expect((await repo.load()).facts, isEmpty);
    });

    test('handles malformed JSON safely', () {
      final broken = BotMemorySnapshot.fromJsonString('{not-valid-json');
      expect(broken.facts, isEmpty);
      expect(broken.recentTurns, isEmpty);
    });
  });
}
