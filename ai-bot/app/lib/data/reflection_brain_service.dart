import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ai_bot_app/domain/bot_memory.dart';

/// 熟考・記憶脳（Layer 3）が生成した思い出日記および新規記憶ファクトの結果。
class const ReflectionResult({
  required final DiaryEntry diary,
  required final List<({String category, String content})> extractedFacts,
  required final bool usedCloudModel,
});

/// Layer 3「熟考・記憶脳」。`gemini-4-hydrogen` REST `generateContent` を呼び出し、
/// 会話ログ・絆レベル・覚えた場所・特技から思い出日記と長期記憶ファクトを構造化抽出する。
class ReflectionBrainService({
  Future<String> Function(Uri uri, Map<String, String> headers, String body)?
  postJson,
}) {
  static const String modelName = 'gemini-4-hydrogen';
  static final Uri endpoint = Uri.parse(
    'https://generativelanguage.googleapis.com/v1beta/models/$modelName:generateContent',
  );

  final Future<String> Function(
    Uri uri,
    Map<String, String> headers,
    String body,
  )
  _postJson = postJson ?? _defaultPostJson;

  /// 暗黙キャッシュ最適化のため `system_instruction` を先頭に配置し、
  /// 非推奨パラメータ（`temperature` / `top_p` / `top_k` / `thinkingBudget`）を含めないリクエストボディを構築する。
  static Map<String, dynamic> buildRequestBody({
    required String systemPrompt,
    required String userPrompt,
  }) => {
    'system_instruction': {
      'parts': [
        {'text': systemPrompt},
      ],
    },
    'contents': [
      {
        'role': 'user',
        'parts': [
          {'text': userPrompt},
        ],
      },
    ],
    'generationConfig': {
      'thinkingConfig': {
        'thinkingLevel': 'LOW',
      },
      'responseMimeType': 'application/json',
      'responseSchema': {
        'type': 'OBJECT',
        'properties': {
          'diary_title': {'type': 'STRING'},
          'diary_summary': {'type': 'STRING'},
          'highlight_mood': {'type': 'STRING'},
          'extracted_facts': {
            'type': 'ARRAY',
            'items': {
              'type': 'OBJECT',
              'properties': {
                'category': {'type': 'STRING'},
                'content': {'type': 'STRING'},
              },
              'required': ['category', 'content'],
            },
          },
          'family_notes': {
            'type': 'ARRAY',
            'items': {'type': 'STRING'},
          },
        },
        'required': [
          'diary_title',
          'diary_summary',
          'highlight_mood',
          'extracted_facts',
          'family_notes',
        ],
      },
    },
  };

  /// API キー未設定時・オフライン時・通信失敗時にローカル記憶から思い出日記を生成する。
  static ReflectionResult generateOfflineDiary({
    required String assistantName,
    required BotMemorySnapshot memory,
    List<String> enrolledFamilyNames = const [],
    DateTime? now,
  }) {
    final ts = now ?? DateTime.now();
    final dateKey = _formatDateKey(ts);
    final bond = memory.bond;
    final cleanNames = _cleanNames(enrolledFamilyNames);

    final highlights = <String>[];
    if (cleanNames.isNotEmpty) {
      highlights.add('${cleanNames.join('・')}と一緒の時間を過ごしたよ');
    }
    if (bond.petCount > 0 || bond.playCount > 0) {
      highlights.add(
        'なでなで${bond.petCount}回・あそび${bond.playCount}回で'
        '絆Lv.${bond.level}（${bond.rankTitle}）になったよ',
      );
    }
    if (memory.recentTurns.isNotEmpty) {
      final userTurns = memory.recentTurns
          .where((t) => t.role == 'user')
          .toList();
      if (userTurns.isNotEmpty) {
        final snippet = _truncate(userTurns.last.text, 28);
        highlights.add('「$snippet」ってお話できたのが嬉しかったな');
      } else {
        highlights.add('たくさんおしゃべりして心がぽかぽかしたよ');
      }
    }
    if (memory.places.isNotEmpty) {
      final placeNames = memory.places.map((p) => p.name).take(2).join('・');
      highlights.add('お部屋の「$placeNames」もちゃんと覚えてるよ');
    }
    if (memory.skills.isNotEmpty) {
      final skillNames = memory.skills.map((s) => s.name).take(2).join('・');
      highlights.add('特技の「$skillNames」もいつでも披露できそう');
    }

    final summary = highlights.isEmpty
        ? '今日は$assistantNameとしてのんびりおうちを見守ったよ。明日はもっとたくさん遊んだりおしゃべりしたいな！'
        : '${highlights.join('。')}。明日もみんなと楽しく過ごせますように！';

    final title = memory.skills.isNotEmpty
        ? '特技と笑顔の思い出'
        : (memory.recentTurns.isNotEmpty ? 'たくさんおしゃべりできた日' : 'ぽかぽか見守り日記');

    final familyNotes = <String>[
      if (cleanNames.isNotEmpty)
        '登録済みの家族: ${cleanNames.join('、')}'
      else
        '家族の顔を登録すると名前で呼びかけやすくなるよ',
      if (memory.places.isNotEmpty) '覚えているスポット数: ${memory.places.length}か所',
      if (memory.skills.isNotEmpty) '覚えている特技数: ${memory.skills.length}個',
    ];

    final highlightMood = bond.playCount > bond.petCount ? 'excited' : 'happy';

    return ReflectionResult(
      diary: DiaryEntry(
        id: 'diary_$dateKey',
        dateKey: dateKey,
        title: title,
        summary: summary,
        highlightMood: highlightMood,
        familyNotes: List.unmodifiable(familyNotes),
        createdAt: ts,
      ),
      extractedFacts: const [],
      usedCloudModel: false,
    );
  }

  /// 会話ログと現在の記憶から日記と長期記憶ファクトを生成する。
  /// API キー未設定または HTTP/JSON エラー時はローカル生成へフォールバックする。
  Future<ReflectionResult> reflectAndCreateDiary({
    required String apiKey,
    required String assistantName,
    required BotMemorySnapshot memory,
    List<String> enrolledFamilyNames = const [],
    DateTime? now,
  }) async {
    final ts = now ?? DateTime.now();
    final trimmedKey = apiKey.trim();
    if (trimmedKey.isEmpty) {
      return generateOfflineDiary(
        assistantName: assistantName,
        memory: memory,
        enrolledFamilyNames: enrolledFamilyNames,
        now: ts,
      );
    }

    try {
      final dateKey = _formatDateKey(ts);
      final systemPrompt =
          'あなたは家庭用コンパニオンロボット「$assistantName」の熟考・記憶脳です。'
          '与えられた会話履歴・絆情報・お部屋のスポット・特技をもとに、'
          '今日1日を温かく可愛らしい日本語で振り返る思い出日記と、'
          '今後も覚えておくべき家族の好みやエピソード（最大5件）をJSON形式で出力してください。'
          '入力に含まれない事実は創作しないでください。';

      final userPrompt = _buildUserPrompt(
        dateKey: dateKey,
        memory: memory,
        enrolledFamilyNames: _cleanNames(enrolledFamilyNames),
      );

      final requestJson = jsonEncode(
        buildRequestBody(
          systemPrompt: systemPrompt,
          userPrompt: userPrompt,
        ),
      );

      final headers = <String, String>{
        'x-goog-api-key': trimmedKey,
        'content-type': 'application/json',
      };

      final rawResponse = await _postJson(endpoint, headers, requestJson);
      final parsed = _parseCloudResponse(
        rawResponse: rawResponse,
        dateKey: dateKey,
        now: ts,
      );
      if (parsed == null) {
        return generateOfflineDiary(
          assistantName: assistantName,
          memory: memory,
          enrolledFamilyNames: enrolledFamilyNames,
          now: ts,
        );
      }
      return parsed;
    } on Object catch (_) {
      return generateOfflineDiary(
        assistantName: assistantName,
        memory: memory,
        enrolledFamilyNames: enrolledFamilyNames,
        now: ts,
      );
    }
  }

  static String _buildUserPrompt({
    required String dateKey,
    required BotMemorySnapshot memory,
    required List<String> enrolledFamilyNames,
  }) {
    final buf = StringBuffer()..writeln('日付: $dateKey');
    if (enrolledFamilyNames.isNotEmpty) {
      buf.writeln('登録済みの家族: ${enrolledFamilyNames.join('、')}');
    }
    buf.writeln(
      '絆ステータス: Lv.${memory.bond.level}（${memory.bond.rankTitle}） '
      'なでなで${memory.bond.petCount}回 / あそび${memory.bond.playCount}回 / '
      '会話${memory.bond.conversationCount}回',
    );
    if (memory.places.isNotEmpty) {
      buf.writeln(
        '覚えているスポット: ${memory.places.map((p) => p.name).join('、')}',
      );
    }
    if (memory.skills.isNotEmpty) {
      buf.writeln(
        '覚えている特技: ${memory.skills.map((s) => s.name).join('、')}',
      );
    }
    if (memory.facts.isNotEmpty) {
      buf.writeln('既存の長期記憶:');
      for (final fact in memory.facts.take(20)) {
        buf.writeln('- [${fact.category}] ${fact.content}');
      }
    }
    if (memory.recentTurns.isNotEmpty) {
      buf.writeln('直近の会話:');
      for (final turn in memory.recentTurns) {
        final speaker = turn.role == 'user' ? 'ユーザー' : 'ロボット';
        buf.writeln('- $speaker: ${turn.text}');
      }
    }
    return buf.toString().trimRight();
  }

  static ReflectionResult? _parseCloudResponse({
    required String rawResponse,
    required String dateKey,
    required DateTime now,
  }) {
    final decoded = jsonDecode(rawResponse);
    if (decoded is! Map<String, dynamic>) {
      return null;
    }
    final candidates = decoded['candidates'];
    if (candidates is! List || candidates.isEmpty) {
      return null;
    }
    final first = candidates.first;
    if (first is! Map<String, dynamic>) {
      return null;
    }
    final content = first['content'];
    if (content is! Map<String, dynamic>) {
      return null;
    }
    final parts = content['parts'];
    if (parts is! List || parts.isEmpty) {
      return null;
    }
    final textBuffer = StringBuffer();
    for (final part in parts) {
      if (part is Map<String, dynamic>) {
        // Gemini 4 の思考パート（thought: true）を除外して構造化 JSON 本文のみを連結する
        if (part['thought'] == true) {
          continue;
        }
        final text = part['text'];
        if (text is String && text.isNotEmpty) {
          textBuffer.write(text);
        }
      }
    }
    final payloadText = textBuffer.toString().trim();
    if (payloadText.isEmpty) {
      return null;
    }
    final payload = jsonDecode(payloadText);
    if (payload is! Map<String, dynamic>) {
      return null;
    }

    final title = _truncate(payload['diary_title'] as String? ?? '', 60);
    final summary = _truncate(payload['diary_summary'] as String? ?? '', 360);
    if (summary.isEmpty) {
      return null;
    }
    const allowedMoods = {'happy', 'curious', 'sleepy', 'surprised', 'neutral'};
    final rawMood = (payload['highlight_mood'] as String? ?? 'happy')
        .trim()
        .toLowerCase();
    final mood = allowedMoods.contains(rawMood) ? rawMood : 'happy';

    final familyNotes = <String>[];
    final rawNotes = payload['family_notes'];
    if (rawNotes is List) {
      for (final note in rawNotes) {
        if (familyNotes.length >= 8) {
          break;
        }
        if (note is String && note.trim().isNotEmpty) {
          familyNotes.add(_truncate(note, 100));
        }
      }
    }

    const allowedCategories = {'profile', 'preference', 'episode', 'rule'};
    final extractedFacts = <({String category, String content})>[];
    final rawFacts = payload['extracted_facts'];
    if (rawFacts is List) {
      for (final item in rawFacts) {
        if (extractedFacts.length >= 5) {
          break;
        }
        if (item is Map) {
          final factContent = _truncate(
            item['content'] as String? ?? '',
            160,
          );
          if (factContent.isEmpty) {
            continue;
          }
          final rawCategory = (item['category'] as String? ?? 'episode')
              .trim()
              .toLowerCase();
          final safeCategory = allowedCategories.contains(rawCategory)
              ? rawCategory
              : 'episode';
          extractedFacts.add((
            category: safeCategory,
            content: factContent,
          ));
        }
      }
    }

    return ReflectionResult(
      diary: DiaryEntry(
        id: 'diary_$dateKey',
        dateKey: dateKey,
        title: title.isEmpty ? '$dateKey の思い出' : title,
        summary: summary,
        highlightMood: mood.isEmpty ? 'happy' : mood,
        familyNotes: List.unmodifiable(familyNotes),
        createdAt: now,
      ),
      extractedFacts: List.unmodifiable(extractedFacts),
      usedCloudModel: true,
    );
  }

  static Future<String> _defaultPostJson(
    Uri uri,
    Map<String, String> headers,
    String body,
  ) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final request = await client
          .postUrl(uri)
          .timeout(const Duration(seconds: 15));
      request.followRedirects = false;
      headers.forEach(request.headers.set);
      request.add(utf8.encode(body));
      final response = await request.close().timeout(
        const Duration(seconds: 30),
      );
      final responseBody = await utf8.decoder
          .bind(response)
          .join()
          .timeout(const Duration(seconds: 30));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException(
          'Reflection API failed with status ${response.statusCode}',
          uri: uri,
        );
      }
      return responseBody;
    } finally {
      client.close(force: true);
    }
  }

  static String _formatDateKey(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static List<String> _cleanNames(List<String> names) => [
    for (final name in names)
      if (name.trim().isNotEmpty) name.trim(),
  ];

  static String _truncate(String input, int maxChars) {
    final trimmed = input.trim().replaceAll('\n', ' ');
    if (trimmed.runes.length <= maxChars) {
      return trimmed;
    }
    return '${String.fromCharCodes(trimmed.runes.take(maxChars))}…';
  }
}
