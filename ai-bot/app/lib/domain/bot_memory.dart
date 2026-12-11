import 'dart:convert';

/// ユーザーが共有した好み・家族情報・エピソード等の長期記憶項目。
class const MemoryFact({
  required final String id,
  required final String category,
  required final String content,
  required final DateTime createdAt,
}) {
  factory fromJson(Map<String, dynamic> json) {
    return MemoryFact(
      id: json['id'] as String? ?? '',
      category: json['category'] as String? ?? 'episode',
      content: json['content'] as String? ?? '',
      createdAt:
          DateTime.tryParse(json['createdAt'] as String? ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'category': category,
    'content': content,
    'createdAt': createdAt.toIso8601String(),
  };
}

/// セッションをまたいで引き継ぐ直近会話の文字起こしターン。
class const ConversationTurn({
  required final String role,
  required final String text,
  required final DateTime timestamp,
}) {
  factory fromJson(Map<String, dynamic> json) {
    return ConversationTurn(
      role: json['role'] as String? ?? 'user',
      text: json['text'] as String? ?? '',
      timestamp:
          DateTime.tryParse(json['timestamp'] as String? ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
    );
  }

  Map<String, dynamic> toJson() => {
    'role': role,
    'text': text,
    'timestamp': timestamp.toIso8601String(),
  };
}

/// 端末内に暗号化保存される AI Bot の長期記憶・直近会話スナップショット。
class const BotMemorySnapshot({
  final List<MemoryFact> facts = const [],
  final List<ConversationTurn> recentTurns = const [],
}) {
  factory fromJsonString(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return empty;
      }
      final rawFacts = decoded['facts'];
      final rawTurns = decoded['recentTurns'];

      final facts = <MemoryFact>[
        if (rawFacts is List)
          for (final item in rawFacts)
            if (item is Map<String, dynamic>) MemoryFact.fromJson(item),
      ].where((f) => f.content.trim().isNotEmpty).toList();

      final turns = <ConversationTurn>[
        if (rawTurns is List)
          for (final item in rawTurns)
            if (item is Map<String, dynamic>) ConversationTurn.fromJson(item),
      ].where((t) => t.text.trim().isNotEmpty).toList();

      return BotMemorySnapshot(
        facts: List.unmodifiable(
          facts.length > maxFacts
              ? facts.sublist(facts.length - maxFacts)
              : facts,
        ),
        recentTurns: List.unmodifiable(
          turns.length > maxRecentTurns
              ? turns.sublist(turns.length - maxRecentTurns)
              : turns,
        ),
      );
    } on Object catch (_) {
      return empty;
    }
  }

  static const empty = BotMemorySnapshot();
  static const maxFacts = 40;
  static const maxRecentTurns = 16;

  String toJsonString() => jsonEncode({
    'facts': [for (final f in facts) f.toJson()],
    'recentTurns': [for (final t in recentTurns) t.toJson()],
  });

  BotMemorySnapshot addFact({
    required String category,
    required String content,
    DateTime? now,
  }) {
    final trimmed = content.trim();
    if (trimmed.isEmpty) {
      return this;
    }
    final normalizedCategory = category.trim().isEmpty
        ? 'episode'
        : category.trim();
    final ts = now ?? DateTime.now();
    final lowerTarget = trimmed.toLowerCase();

    final updated = <MemoryFact>[];
    var replaced = false;
    for (final fact in facts) {
      if (fact.content.trim().toLowerCase() == lowerTarget) {
        updated.add(
          MemoryFact(
            id: fact.id,
            category: normalizedCategory,
            content: trimmed,
            createdAt: ts,
          ),
        );
        replaced = true;
      } else {
        updated.add(fact);
      }
    }
    if (!replaced) {
      updated.add(
        MemoryFact(
          id: 'mem_${ts.microsecondsSinceEpoch}',
          category: normalizedCategory,
          content: trimmed,
          createdAt: ts,
        ),
      );
    }

    final capped = updated.length > maxFacts
        ? updated.sublist(updated.length - maxFacts)
        : updated;

    return BotMemorySnapshot(
      facts: List.unmodifiable(capped),
      recentTurns: recentTurns,
    );
  }

  ({BotMemorySnapshot snapshot, int removedCount}) forgetFacts(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) {
      return (snapshot: this, removedCount: 0);
    }
    final kept = <MemoryFact>[];
    var removed = 0;
    for (final fact in facts) {
      final matches =
          fact.content.toLowerCase().contains(q) ||
          fact.category.toLowerCase().contains(q);
      if (matches) {
        removed++;
      } else {
        kept.add(fact);
      }
    }
    if (removed == 0) {
      return (snapshot: this, removedCount: 0);
    }
    return (
      snapshot: BotMemorySnapshot(
        facts: List.unmodifiable(kept),
        recentTurns: recentTurns,
      ),
      removedCount: removed,
    );
  }

  BotMemorySnapshot removeFactById(String id) {
    final kept = facts.where((f) => f.id != id).toList();
    if (kept.length == facts.length) {
      return this;
    }
    return BotMemorySnapshot(
      facts: List.unmodifiable(kept),
      recentTurns: recentTurns,
    );
  }

  BotMemorySnapshot appendTurn({
    required String role,
    required String text,
    DateTime? now,
  }) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      return this;
    }
    final ts = now ?? DateTime.now();
    final next = [
      ...recentTurns,
      ConversationTurn(role: role, text: trimmed, timestamp: ts),
    ];
    final capped = next.length > maxRecentTurns
        ? next.sublist(next.length - maxRecentTurns)
        : next;
    return BotMemorySnapshot(
      facts: facts,
      recentTurns: List.unmodifiable(capped),
    );
  }

  String buildPromptMemoryBlock({String assistantName = 'AI Bot'}) {
    if (facts.isEmpty && recentTurns.isEmpty) {
      return '';
    }
    final buf = StringBuffer();
    if (facts.isNotEmpty) {
      buf.writeln('【これまでの記憶（ユーザーや家族について覚えていること）】');
      for (final fact in facts) {
        buf.writeln('- [${fact.category}] ${fact.content}');
      }
    }
    if (recentTurns.isNotEmpty) {
      if (buf.isNotEmpty) {
        buf.writeln();
      }
      buf.writeln('【前回の会話のあらすじ】');
      for (final turn in recentTurns) {
        final speaker = turn.role == 'user' ? 'ユーザー' : assistantName;
        buf.writeln('- $speaker: ${turn.text}');
      }
    }
    return buf.toString().trimRight();
  }
}
