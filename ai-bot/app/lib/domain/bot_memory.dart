import 'dart:convert';

import 'package:ai_bot_app/domain/custom_behavior.dart';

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

/// AI が動的合成して名前を付けて覚えたオリジナル特技。
class const LearnedSkill({
  required final String id,
  required final String name,
  required final String description,
  required final CustomBehaviorPlan plan,
  required final DateTime learnedAt,
}) {
  factory fromJson(Map<String, dynamic> json) {
    final rawPlan = json['plan'];
    final plan = rawPlan is Map
        ? CustomBehaviorPlan.fromMap(Map<String, dynamic>.from(rawPlan))
        : CustomBehaviorPlan.fromMap({'name': json['name'] as String? ?? ''});
    return LearnedSkill(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? plan.name,
      description: json['description'] as String? ?? plan.description,
      plan: plan,
      learnedAt:
          DateTime.tryParse(json['learnedAt'] as String? ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'description': description,
    'plan': plan.toJson(),
    'learnedAt': learnedAt.toIso8601String(),
  };
}

/// 熟考脳（Gemini Helium / ローカルフォールバック）が生成した思い出日記エントリ。
class const DiaryEntry({
  required final String id,
  required final String dateKey,
  required final String title,
  required final String summary,
  final String highlightMood = 'happy',
  final List<String> familyNotes = const [],
  required final DateTime createdAt,
}) {
  factory fromJson(Map<String, dynamic> json) {
    final rawNotes = json['familyNotes'];
    return DiaryEntry(
      id: json['id'] as String? ?? '',
      dateKey: json['dateKey'] as String? ?? '',
      title: json['title'] as String? ?? '',
      summary: json['summary'] as String? ?? '',
      highlightMood: json['highlightMood'] as String? ?? 'happy',
      familyNotes: rawNotes is List
          ? List.unmodifiable([
              for (final n in rawNotes)
                if (n is String && n.trim().isNotEmpty) n.trim(),
            ])
          : const [],
      createdAt:
          DateTime.tryParse(json['createdAt'] as String? ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'dateKey': dateKey,
    'title': title,
    'summary': summary,
    'highlightMood': highlightMood,
    'familyNotes': familyNotes,
    'createdAt': createdAt.toIso8601String(),
  };
}

/// 未対応アクション要求の記録（GitHub Issue 自動起票・ローカルキュー兼用）。
class const CapabilityGapRecord({
  required final String id,
  required final String title,
  required final String userRequest,
  required final String improvisedAction,
  required final String proposedImplementation,
  required final DateTime createdAt,
  final String? issueUrl,
  final int? issueNumber,
}) {
  factory fromJson(Map<String, dynamic> json) {
    return CapabilityGapRecord(
      id: json['id'] as String? ?? '',
      title: json['title'] as String? ?? '',
      userRequest: json['userRequest'] as String? ?? '',
      improvisedAction: json['improvisedAction'] as String? ?? '',
      proposedImplementation: json['proposedImplementation'] as String? ?? '',
      createdAt:
          DateTime.tryParse(json['createdAt'] as String? ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
      issueUrl: json['issueUrl'] as String?,
      issueNumber: (json['issueNumber'] as num?)?.toInt(),
    );
  }

  bool get isFiled => issueUrl != null && issueUrl!.isNotEmpty;

  CapabilityGapRecord copyWithFiled({
    required String issueUrl,
    required int issueNumber,
  }) {
    return CapabilityGapRecord(
      id: id,
      title: title,
      userRequest: userRequest,
      improvisedAction: improvisedAction,
      proposedImplementation: proposedImplementation,
      createdAt: createdAt,
      issueUrl: issueUrl,
      issueNumber: issueNumber,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'userRequest': userRequest,
    'improvisedAction': improvisedAction,
    'proposedImplementation': proposedImplementation,
    'createdAt': createdAt.toIso8601String(),
    if (issueUrl != null) 'issueUrl': issueUrl,
    if (issueNumber != null) 'issueNumber': issueNumber,
  };
}

/// 端末内に暗号化保存される AI Bot の長期記憶・直近会話・お気に入り場所・絆・特技・日記・未対応要望データ。
class const BotMemorySnapshot({
  final List<MemoryFact> facts = const [],
  final List<ConversationTurn> recentTurns = const [],
  final List<SavedPlace> places = const [],
  final CompanionBondProfile bond = const CompanionBondProfile(),
  final List<LearnedSkill> skills = const [],
  final List<DiaryEntry> diaryEntries = const [],
  final List<CapabilityGapRecord> capabilityGaps = const [],
}) {
  factory fromJsonString(String raw) => tryFromJsonString(raw) ?? empty;

  /// JSON 文字列を厳格に解析し、トップレベル破損時は null を返す（読み込み異常の検知用）。
  static BotMemorySnapshot? tryFromJsonString(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return null;
      }
      final rawFacts = decoded['facts'];
      final rawTurns = decoded['recentTurns'];
      final rawPlaces = decoded['places'];
      final rawBond = decoded['bond'];
      final rawSkills = decoded['skills'];
      final rawDiary = decoded['diaryEntries'];
      final rawGaps = decoded['capabilityGaps'];

      List<T> parseList<T>(
        Object? rawList,
        T Function(Map<String, dynamic>) parser,
      ) {
        if (rawList is! List) {
          return <T>[];
        }
        final out = <T>[];
        for (final item in rawList) {
          if (item is! Map) {
            continue;
          }
          try {
            out.add(parser(Map<String, dynamic>.from(item)));
          } on Object catch (_) {
            // 1件の破損レコードで全記憶を消失させない
          }
        }
        return out;
      }

      final facts = parseList(
        rawFacts,
        MemoryFact.fromJson,
      ).where((f) => f.content.trim().isNotEmpty).toList();

      final turns = parseList(
        rawTurns,
        ConversationTurn.fromJson,
      ).where((t) => t.text.trim().isNotEmpty).toList();

      final places = parseList(
        rawPlaces,
        SavedPlace.fromJson,
      ).where((p) => p.name.trim().isNotEmpty).toList();

      CompanionBondProfile bond;
      try {
        bond = rawBond is Map
            ? CompanionBondProfile.fromJson(Map<String, dynamic>.from(rawBond))
            : const CompanionBondProfile();
      } on Object catch (_) {
        bond = const CompanionBondProfile();
      }

      final skills = parseList(
        rawSkills,
        LearnedSkill.fromJson,
      ).where((s) => s.name.trim().isNotEmpty).toList();

      final diary = parseList(
        rawDiary,
        DiaryEntry.fromJson,
      ).where((d) => d.summary.trim().isNotEmpty).toList();

      final gaps = parseList(
        rawGaps,
        CapabilityGapRecord.fromJson,
      ).where((g) => g.title.trim().isNotEmpty).toList();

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
        skills: List.unmodifiable(
          skills.length > maxSkills
              ? skills.sublist(skills.length - maxSkills)
              : skills,
        ),
        diaryEntries: List.unmodifiable(
          diary.length > maxDiaryEntries
              ? diary.sublist(diary.length - maxDiaryEntries)
              : diary,
        ),
        capabilityGaps: List.unmodifiable(
          gaps.length > maxCapabilityGaps
              ? gaps.sublist(gaps.length - maxCapabilityGaps)
              : gaps,
        ),
      );
    } on Object catch (_) {
      return null;
    }
  }

  static const empty = BotMemorySnapshot();
  static const maxFacts = 40;
  static const maxRecentTurns = 16;
  static const maxPlaces = 20;
  static const maxSkills = 20;
  static const maxDiaryEntries = 14;
  static const maxCapabilityGaps = 30;
  static const maxPromptBlockChars = 3600;
  static int _idCounter = 0;

  static String _nextId(String prefix, DateTime ts) {
    _idCounter++;
    return '${prefix}_${ts.microsecondsSinceEpoch}_$_idCounter';
  }

  static String _cleanField(String raw, int maxChars) {
    final normalized = raw
        .replaceAll(RegExp(r'[\r\n\t]+'), ' ')
        .replaceAll(RegExp(r'[\x00-\x1F\x7F]'), '')
        .trim();
    if (normalized.runes.length <= maxChars) {
      return normalized;
    }
    return String.fromCharCodes(normalized.runes.take(maxChars));
  }

  /// CapabilityGap のタイトルを保存時・重複判定時・検索時で統一正規化する。
  static String normalizeCapabilityGapTitle(String raw) =>
      _cleanField(raw, 100);

  BotMemorySnapshot _with({
    List<MemoryFact>? facts,
    List<ConversationTurn>? recentTurns,
    List<SavedPlace>? places,
    CompanionBondProfile? bond,
    List<LearnedSkill>? skills,
    List<DiaryEntry>? diaryEntries,
    List<CapabilityGapRecord>? capabilityGaps,
  }) {
    return BotMemorySnapshot(
      facts: facts ?? this.facts,
      recentTurns: recentTurns ?? this.recentTurns,
      places: places ?? this.places,
      bond: bond ?? this.bond,
      skills: skills ?? this.skills,
      diaryEntries: diaryEntries ?? this.diaryEntries,
      capabilityGaps: capabilityGaps ?? this.capabilityGaps,
    );
  }

  String toJsonString() => jsonEncode({
    'facts': [for (final f in facts) f.toJson()],
    'recentTurns': [for (final t in recentTurns) t.toJson()],
    'places': [for (final p in places) p.toJson()],
    'bond': bond.toJson(),
    'skills': [for (final s in skills) s.toJson()],
    'diaryEntries': [for (final d in diaryEntries) d.toJson()],
    'capabilityGaps': [for (final g in capabilityGaps) g.toJson()],
  });

  BotMemorySnapshot addFact({
    required String category,
    required String content,
    DateTime? now,
  }) {
    final trimmed = _cleanField(content, 200);
    if (trimmed.isEmpty) {
      return this;
    }
    final cleanCat = _cleanField(category, 24).toLowerCase();
    final normalizedCategory = cleanCat.isEmpty ? 'episode' : cleanCat;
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
          id: _nextId('mem', ts),
          category: normalizedCategory,
          content: trimmed,
          createdAt: ts,
        ),
      );
    }

    final capped = updated.length > maxFacts
        ? updated.sublist(updated.length - maxFacts)
        : updated;

    return _with(facts: List.unmodifiable(capped));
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
      snapshot: _with(facts: List.unmodifiable(kept)),
      removedCount: removed,
    );
  }

  BotMemorySnapshot removeFactById(String id) {
    final kept = facts.where((f) => f.id != id).toList();
    if (kept.length == facts.length) {
      return this;
    }
    return _with(facts: List.unmodifiable(kept));
  }

  BotMemorySnapshot savePlace({
    required String name,
    required double x,
    required double z,
    String note = '',
    DateTime? now,
  }) {
    final trimmed = _cleanField(name, 48);
    if (trimmed.isEmpty) {
      return this;
    }
    final safeNote = _cleanField(note, 120);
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
            note: safeNote,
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
          id: _nextId('place', ts),
          name: trimmed,
          x: x,
          z: z,
          note: safeNote,
          savedAt: ts,
        ),
      );
    }
    final capped = updated.length > maxPlaces
        ? updated.sublist(updated.length - maxPlaces)
        : updated;
    return _with(places: List.unmodifiable(capped));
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
    return _with(places: List.unmodifiable(kept));
  }

  BotMemorySnapshot saveSkill(
    CustomBehaviorPlan plan, {
    DateTime? now,
  }) {
    final trimmed = plan.name.trim();
    if (trimmed.isEmpty) {
      return this;
    }
    final ts = now ?? DateTime.now();
    final lowerTarget = trimmed.toLowerCase();
    final updated = <LearnedSkill>[];
    var replaced = false;
    for (final s in skills) {
      if (s.name.trim().toLowerCase() == lowerTarget) {
        updated.add(
          LearnedSkill(
            id: s.id,
            name: trimmed,
            description: plan.description.isNotEmpty
                ? plan.description
                : s.description,
            plan: plan,
            learnedAt: ts,
          ),
        );
        replaced = true;
      } else {
        updated.add(s);
      }
    }
    if (!replaced) {
      updated.add(
        LearnedSkill(
          id: _nextId('skill', ts),
          name: trimmed,
          description: _cleanField(plan.description, 160),
          plan: plan,
          learnedAt: ts,
        ),
      );
    }
    final capped = updated.length > maxSkills
        ? updated.sublist(updated.length - maxSkills)
        : updated;
    return _with(skills: List.unmodifiable(capped));
  }

  LearnedSkill? findSkillByName(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) {
      return null;
    }
    for (final s in skills) {
      if (s.name.trim().toLowerCase() == q) {
        return s;
      }
    }
    for (final s in skills) {
      final nameLower = s.name.trim().toLowerCase();
      if (nameLower.contains(q) || q.contains(nameLower)) {
        return s;
      }
    }
    return null;
  }

  BotMemorySnapshot removeSkillById(String id) {
    final kept = skills.where((s) => s.id != id).toList();
    if (kept.length == skills.length) {
      return this;
    }
    return _with(skills: List.unmodifiable(kept));
  }

  BotMemorySnapshot addDiaryEntry(DiaryEntry entry) {
    if (entry.summary.trim().isEmpty) {
      return this;
    }
    final updated = <DiaryEntry>[
      for (final d in diaryEntries)
        if (d.id != entry.id && d.dateKey != entry.dateKey) d,
      entry,
    ];
    final capped = updated.length > maxDiaryEntries
        ? updated.sublist(updated.length - maxDiaryEntries)
        : updated;
    return _with(diaryEntries: List.unmodifiable(capped));
  }

  BotMemorySnapshot recordCapabilityGap({
    required String title,
    required String userRequest,
    required String improvisedAction,
    required String proposedImplementation,
    String? issueUrl,
    int? issueNumber,
    DateTime? now,
  }) {
    final cleanTitle = normalizeCapabilityGapTitle(title);
    if (cleanTitle.isEmpty) {
      return this;
    }
    final ts = now ?? DateTime.now();
    final lowerTarget = cleanTitle.toLowerCase();
    for (final existing in capabilityGaps) {
      if (existing.title.trim().toLowerCase() == lowerTarget) {
        if (issueUrl != null && !existing.isFiled) {
          return markCapabilityGapFiled(
            id: existing.id,
            issueUrl: issueUrl,
            issueNumber: issueNumber ?? 0,
          );
        }
        return this;
      }
    }
    final next = [
      ...capabilityGaps,
      CapabilityGapRecord(
        id: _nextId('gap', ts),
        title: cleanTitle,
        userRequest: _cleanField(userRequest, 240),
        improvisedAction: _cleanField(improvisedAction, 240),
        proposedImplementation: _cleanField(proposedImplementation, 240),
        createdAt: ts,
        issueUrl: issueUrl,
        issueNumber: issueNumber,
      ),
    ];
    final capped = next.length > maxCapabilityGaps
        ? next.sublist(next.length - maxCapabilityGaps)
        : next;
    return _with(capabilityGaps: List.unmodifiable(capped));
  }

  BotMemorySnapshot markCapabilityGapFiled({
    required String id,
    required String issueUrl,
    required int issueNumber,
  }) {
    final updated = [
      for (final g in capabilityGaps)
        g.id == id
            ? g.copyWithFiled(issueUrl: issueUrl, issueNumber: issueNumber)
            : g,
    ];
    return _with(capabilityGaps: List.unmodifiable(updated));
  }

  BotMemorySnapshot removeCapabilityGapById(String id) {
    final kept = capabilityGaps.where((g) => g.id != id).toList();
    if (kept.length == capabilityGaps.length) {
      return this;
    }
    return _with(capabilityGaps: List.unmodifiable(kept));
  }

  BotMemorySnapshot recordInteraction({
    int xpDelta = 0,
    int petDelta = 0,
    int playDelta = 0,
    int conversationDelta = 0,
    int showAndTellDelta = 0,
    DateTime? now,
  }) {
    return _with(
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
    final trimmed = _cleanField(text, 300);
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
    return _with(recentTurns: List.unmodifiable(capped));
  }

  /// 長期記憶（facts）と直近会話のみを消去し、特技・日記・スポット・絆・進化メモは保持する。
  BotMemorySnapshot clearFactsAndTurns() =>
      _with(facts: const [], recentTurns: const []);

  String buildPromptMemoryBlock({String assistantName = 'AI Bot'}) {
    final hasAny =
        facts.isNotEmpty ||
        recentTurns.isNotEmpty ||
        places.isNotEmpty ||
        skills.isNotEmpty ||
        diaryEntries.isNotEmpty ||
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
    // 直近会話・直近3日分の日記を先頭側に優先配置し、長期記憶が多くても文脈が切れないようにする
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
    if (diaryEntries.isNotEmpty) {
      if (buf.isNotEmpty) {
        buf.writeln();
      }
      final recentDiaries = diaryEntries.length > 3
          ? diaryEntries.sublist(diaryEntries.length - 3)
          : diaryEntries;
      buf.writeln('【直近の思い出日記】');
      for (final entry in recentDiaries) {
        buf.writeln('- (${entry.dateKey}) ${entry.title}: ${entry.summary}');
      }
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
    if (skills.isNotEmpty) {
      if (buf.isNotEmpty) {
        buf.writeln();
      }
      buf.writeln('【覚えているオリジナル特技（perform_learned_skill で即実演可能）】');
      for (final skill in skills) {
        final desc = skill.description.isEmpty ? '' : '（${skill.description}）';
        buf.writeln('- ${skill.name}$desc');
      }
    }
    final result = buf.toString().trimRight();
    if (result.runes.length <= maxPromptBlockChars) {
      return result;
    }
    return '${String.fromCharCodes(result.runes.take(maxPromptBlockChars))}…';
  }
}
