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

/// ARKit 空間座標に紐づくお気に入りスポット（キッチン・ソファ前など）。
class const SavedPlace({
  required final String id,
  required final String name,
  required final double x,
  required final double z,
  final String note = '',
  required final DateTime savedAt,
}) {
  factory fromJson(Map<String, dynamic> json) {
    return SavedPlace(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      x: (json['x'] as num?)?.toDouble() ?? 0.0,
      z: (json['z'] as num?)?.toDouble() ?? 0.0,
      note: json['note'] as String? ?? '',
      savedAt:
          DateTime.tryParse(json['savedAt'] as String? ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'x': x,
    'z': z,
    'note': note,
    'savedAt': savedAt.toIso8601String(),
  };
}

/// なでなで・会話・遊びを通じて深まるロボットとの「絆」プロフィール。
class const CompanionBondProfile({
  final int xp = 0,
  final int petCount = 0,
  final int playCount = 0,
  final int conversationCount = 0,
  final int showAndTellCount = 0,
  final DateTime? lastInteractionAt,
}) {
  factory fromJson(Map<String, dynamic> json) {
    return CompanionBondProfile(
      xp: ((json['xp'] as num?)?.toInt() ?? 0).clamp(0, 100000),
      petCount: ((json['petCount'] as num?)?.toInt() ?? 0).clamp(0, 100000),
      playCount: ((json['playCount'] as num?)?.toInt() ?? 0).clamp(0, 100000),
      conversationCount:
          ((json['conversationCount'] as num?)?.toInt() ?? 0).clamp(0, 100000),
      showAndTellCount:
          ((json['showAndTellCount'] as num?)?.toInt() ?? 0).clamp(0, 100000),
      lastInteractionAt: DateTime.tryParse(
        json['lastInteractionAt'] as String? ?? '',
      ),
    );
  }

  static const int xpPerLevel = 40;

  int get level => (xp ~/ xpPerLevel + 1).clamp(1, 20);

  double get levelProgress => (xp % xpPerLevel) / xpPerLevel;

  String get rankTitle => switch (level) {
    1 => 'はじめましての相棒',
    2 => 'なかよし見習い',
    3 || 4 => 'おしゃべり仲間',
    5 || 6 => 'なかよしフレンド',
    7 || 8 || 9 => 'とくべつな大親友',
    _ => 'ずっと一緒のファミリー',
  };

  CompanionBondProfile addInteraction({
    int xpDelta = 0,
    int petDelta = 0,
    int playDelta = 0,
    int conversationDelta = 0,
    int showAndTellDelta = 0,
    DateTime? now,
  }) {
    return CompanionBondProfile(
      xp: (xp + xpDelta).clamp(0, 100000),
      petCount: (petCount + petDelta).clamp(0, 100000),
      playCount: (playCount + playDelta).clamp(0, 100000),
      conversationCount: (conversationCount + conversationDelta).clamp(
        0,
        100000,
      ),
      showAndTellCount: (showAndTellCount + showAndTellDelta).clamp(0, 100000),
      lastInteractionAt: now ?? lastInteractionAt,
    );
  }

  Map<String, dynamic> toJson() => {
    'xp': xp,
    'petCount': petCount,
    'playCount': playCount,
    'conversationCount': conversationCount,
    'showAndTellCount': showAndTellCount,
    if (lastInteractionAt != null)
      'lastInteractionAt': lastInteractionAt!.toIso8601String(),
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

/// 端末内に暗号化保存される AI Bot の長期記憶・直近会話・お気に入り場所・絆データ。
class const BotMemorySnapshot({
  final List<MemoryFact> facts = const [],
  final List<ConversationTurn> recentTurns = const [],
  final List<SavedPlace> places = const [],
  final CompanionBondProfile bond = const CompanionBondProfile(),
}) {
  factory fromJsonString(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return empty;
      }
      final rawFacts = decoded['facts'];
      final rawTurns = decoded['recentTurns'];
      final rawPlaces = decoded['places'];
      final rawBond = decoded['bond'];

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

      final places = <SavedPlace>[
        if (rawPlaces is List)
          for (final item in rawPlaces)
            if (item is Map<String, dynamic>) SavedPlace.fromJson(item),
      ].where((p) => p.name.trim().isNotEmpty).toList();

      final bond = rawBond is Map<String, dynamic>
          ? CompanionBondProfile.fromJson(rawBond)
          : const CompanionBondProfile();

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
        places: List.unmodifiable(
          places.length > maxPlaces
              ? places.sublist(places.length - maxPlaces)
              : places,
        ),
        bond: bond,
      );
    } on Object catch (_) {
      return empty;
    }
  }

  static const empty = BotMemorySnapshot();
  static const maxFacts = 40;
  static const maxRecentTurns = 16;
  static const maxPlaces = 20;

  String toJsonString() => jsonEncode({
    'facts': [for (final f in facts) f.toJson()],
    'recentTurns': [for (final t in recentTurns) t.toJson()],
    'places': [for (final p in places) p.toJson()],
    'bond': bond.toJson(),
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
      places: places,
      bond: bond,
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
        places: places,
        bond: bond,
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
      places: places,
      bond: bond,
    );
  }

  BotMemorySnapshot savePlace({
    required String name,
    required double x,
    required double z,
    String note = '',
    DateTime? now,
  }) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      return this;
    }
    final ts = now ?? DateTime.now();
    final lowerTarget = trimmed.toLowerCase();
    final updated = <SavedPlace>[];
    var replaced = false;
    for (final p in places) {
      if (p.name.trim().toLowerCase() == lowerTarget) {
        updated.add(
          SavedPlace(
            id: p.id,
            name: trimmed,
            x: x,
            z: z,
            note: note.trim(),
            savedAt: ts,
          ),
        );
        replaced = true;
      } else {
        updated.add(p);
      }
    }
    if (!replaced) {
      updated.add(
        SavedPlace(
          id: 'place_${ts.microsecondsSinceEpoch}',
          name: trimmed,
          x: x,
          z: z,
          note: note.trim(),
          savedAt: ts,
        ),
      );
    }
    final capped = updated.length > maxPlaces
        ? updated.sublist(updated.length - maxPlaces)
        : updated;
    return BotMemorySnapshot(
      facts: facts,
      recentTurns: recentTurns,
      places: List.unmodifiable(capped),
      bond: bond,
    );
  }

  SavedPlace? findPlaceByName(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) {
      return null;
    }
    for (final p in places) {
      if (p.name.trim().toLowerCase() == q) {
        return p;
      }
    }
    for (final p in places) {
      final nameLower = p.name.trim().toLowerCase();
      if (nameLower.contains(q) || q.contains(nameLower)) {
        return p;
      }
    }
    return null;
  }

  BotMemorySnapshot removePlaceById(String id) {
    final kept = places.where((p) => p.id != id).toList();
    if (kept.length == places.length) {
      return this;
    }
    return BotMemorySnapshot(
      facts: facts,
      recentTurns: recentTurns,
      places: List.unmodifiable(kept),
      bond: bond,
    );
  }

  BotMemorySnapshot recordInteraction({
    int xpDelta = 0,
    int petDelta = 0,
    int playDelta = 0,
    int conversationDelta = 0,
    int showAndTellDelta = 0,
    DateTime? now,
  }) {
    return BotMemorySnapshot(
      facts: facts,
      recentTurns: recentTurns,
      places: places,
      bond: bond.addInteraction(
        xpDelta: xpDelta,
        petDelta: petDelta,
        playDelta: playDelta,
        conversationDelta: conversationDelta,
        showAndTellDelta: showAndTellDelta,
        now: now ?? DateTime.now(),
      ),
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
      places: places,
      bond: bond,
    );
  }

  String buildPromptMemoryBlock({String assistantName = 'AI Bot'}) {
    final hasAny =
        facts.isNotEmpty ||
        recentTurns.isNotEmpty ||
        places.isNotEmpty ||
        bond.xp > 0;
    if (!hasAny) {
      return '';
    }
    final buf = StringBuffer();
    if (bond.xp > 0) {
      buf.writeln(
        '【絆レベル】Lv.${bond.level}（${bond.rankTitle} / '
        'なでなで${bond.petCount}回・あそび${bond.playCount}回）',
      );
    }
    if (facts.isNotEmpty) {
      if (buf.isNotEmpty) {
        buf.writeln();
      }
      buf.writeln('【これまでの記憶（ユーザーや家族について覚えていること）】');
      for (final fact in facts) {
        buf.writeln('- [${fact.category}] ${fact.content}');
      }
    }
    if (places.isNotEmpty) {
      if (buf.isNotEmpty) {
        buf.writeln();
      }
      buf.writeln('【覚えているお部屋のスポット】');
      for (final place in places) {
        final notePart = place.note.isEmpty ? '' : '（${place.note}）';
        buf.writeln(
          '- ${place.name}$notePart: '
          '(${place.x.toStringAsFixed(2)}m, ${place.z.toStringAsFixed(2)}m)',
        );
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
