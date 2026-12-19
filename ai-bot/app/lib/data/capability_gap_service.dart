import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ai_bot_app/domain/bot_memory.dart';
import 'package:ai_bot_app/domain/robot_state.dart';

/// HTTP レスポンスの軽量表現（テスト用差し替えフック兼用）。
typedef CapabilityGapHttpResponse = ({int statusCode, String body});

/// 未対応アクション要求をサニタイズして GitHub Issue へ自動起票する自己進化サービス。
class CapabilityGapService({
  Future<CapabilityGapHttpResponse> Function(
    Uri uri,
    Map<String, String> headers,
  )?
  getJson,
  Future<CapabilityGapHttpResponse> Function(
    Uri uri,
    Map<String, String> headers,
    String body,
  )?
  postJson,
}) {
  static final RegExp _secretTokenPattern = RegExp(
    r'(?:gh[pousr]_[A-Za-z0-9_]+|github_pat_[A-Za-z0-9_]+|'
    r'AIza[0-9A-Za-z_-]+|ya29\.[0-9A-Za-z._-]+|'
    r'auth_tokens/[A-Za-z0-9._\-/]+|Bearer\s+[A-Za-z0-9._\-~+/]+=*)',
    caseSensitive: false,
  );
  static final RegExp _emailPattern = RegExp(
    r'[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}',
  );
  static final RegExp _phonePattern = RegExp(
    r'(?<!\d)(?:\+81[-\s]?0?\d{1,4}|0\d{1,4})(?:[-\s(]?\d{1,4}\)?[-\s]?\d{3,4})(?!\d)',
  );

  static const _halfWidthKataBase =
      'ヲァィゥェォャュョッーアイウエオカキクケコサシスセソタチツテトナニヌネノハヒフヘホマミムメモヤユヨラリルレロワン';

  /// NFD 結合濁点/半濁点・半角カナ・全角英数記号を正規化し、表記ゆらぎによる PII 検出回避を防ぐ。
  static String _normalizeForSanitization(String input) {
    final buf = StringBuffer();
    final units = input.runes.toList();
    for (var i = 0; i < units.length; i++) {
      final r = units[i];
      // NFD 結合濁点 (U+3099) / 半濁点 (U+309A) を直前の仮名へ合成
      if ((r == 0x3099 || r == 0x309A) && buf.isNotEmpty) {
        final s = buf.toString();
        final lastRune = s.runes.last;
        final combined = _combineVoiceMark(lastRune, isHandakuten: r == 0x309A);
        if (combined != null) {
          final prefix = String.fromCharCodes(s.runes.take(s.runes.length - 1));
          buf
            ..clear()
            ..write(prefix)
            ..writeCharCode(combined);
          continue;
        }
      }
      // 半角カタカナ (U+FF66..U+FF9D) + 続く半角濁点/半濁点 (U+FF9E/U+FF9F)
      if (r >= 0xFF66 && r <= 0xFF9D) {
        var fullRune = _halfWidthKataBase.runes.elementAt(r - 0xFF66);
        if (i + 1 < units.length &&
            (units[i + 1] == 0xFF9E || units[i + 1] == 0xFF9F)) {
          final combined = _combineVoiceMark(
            fullRune,
            isHandakuten: units[i + 1] == 0xFF9F,
          );
          if (combined != null) {
            fullRune = combined;
            i++;
          }
        }
        buf.writeCharCode(fullRune);
        continue;
      }
      // 全角英数字およびメール/電話に使う全角記号 (0-9, A-Z, a-z, @, ., -, +, _)
      if ((r >= 0xFF10 && r <= 0xFF19) ||
          (r >= 0xFF21 && r <= 0xFF3A) ||
          (r >= 0xFF41 && r <= 0xFF5A) ||
          r == 0xFF20 ||
          r == 0xFF0E ||
          r == 0xFF0D ||
          r == 0xFF0B ||
          r == 0xFF3F) {
        buf.writeCharCode(r - 0xFEE0);
        continue;
      }
      buf.writeCharCode(r);
    }
    return buf.toString();
  }

  static int? _combineVoiceMark(int base, {required bool isHandakuten}) {
    if (isHandakuten) {
      // は行 (306F..307B step 3) / ハ行 (30CF..30DB step 3)
      if ((base >= 0x306F && base <= 0x307B && (base - 0x306F) % 3 == 0) ||
          (base >= 0x30CF && base <= 0x30DB && (base - 0x30CF) % 3 == 0)) {
        return base + 2;
      }
      return null;
    }
    // か行・さ行・た行 (ひらがな/カタカナ)
    if ((base >= 0x304B && base <= 0x3061 && base.isOdd) ||
        (base >= 0x3064 && base <= 0x3068 && base.isEven) ||
        (base >= 0x306F && base <= 0x307B && (base - 0x306F) % 3 == 0) ||
        (base >= 0x30AB && base <= 0x30C1 && base.isOdd) ||
        (base >= 0x30C4 && base <= 0x30C8 && base.isEven) ||
        (base >= 0x30CF && base <= 0x30DB && (base - 0x30CF) % 3 == 0)) {
      return base + 1;
    }
    if (base == 0x3046) {
      return 0x3094; // う -> ゔ
    }
    if (base == 0x30A6) {
      return 0x30F4; // ウ -> ヴ
    }
    return null;
  }

  static final RegExp _jpHonorificSuffix = RegExp(
    r'(?:ちゃん|くん|さん|さま|様|殿|先生|ですよ|です|だよ|だね|だ)$',
  );

  static bool isValidRepo(String repo) => RobotSettings.isValidGitHubRepo(repo);

  final Future<CapabilityGapHttpResponse> Function(
    Uri uri,
    Map<String, String> headers,
  )
  _getJson = getJson ?? _defaultGetJson;

  final Future<CapabilityGapHttpResponse> Function(
    Uri uri,
    Map<String, String> headers,
    String body,
  )
  _postJson = postJson ?? _defaultPostJson;

  /// 公開リポジトリへの Issue 投稿前に家族名（大小文字/かなカナ/半角・全角/敬称/1文字登録名含む）・
  /// メール・電話番号・シークレットトークン文字列・実行時シークレット実値を除去する。
  static String sanitizeForPublicIssue(
    String text, {
    List<String> privateNames = const [],
    List<String> exactPrivateNames = const [],
    List<String> extraSecrets = const [],
  }) {
    var sanitized = _normalizeForSanitization(text)
        .replaceAll(_secretTokenPattern, '[REDACTED_TOKEN]')
        .replaceAll(_emailPattern, '[REDACTED_EMAIL]')
        .replaceAll(_phonePattern, '[REDACTED_PHONE]');

    final secretTargets = [
      for (final secret in extraSecrets)
        if (secret.trim().length >= 4) _normalizeForSanitization(secret.trim()),
    ]..sort((a, b) => b.length.compareTo(a.length));
    for (final secret in secretTargets) {
      sanitized = sanitized.replaceAll(
        RegExp(RegExp.escape(secret), caseSensitive: false),
        '[REDACTED_TOKEN]',
      );
    }

    final expandedNames = <String>{};
    for (final raw in exactPrivateNames) {
      final norm = _normalizeForSanitization(raw).trim();
      if (norm.isNotEmpty) {
        _collectExactNameVariants(norm, expandedNames);
      }
    }
    for (final raw in privateNames) {
      final norm = _normalizeForSanitization(raw).trim();
      if (norm.isEmpty) {
        continue;
      }
      _collectFuzzyNameVariants(norm, expandedNames);
    }
    final sortedNames = expandedNames.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    for (final name in sortedNames) {
      sanitized = sanitized.replaceAll(
        RegExp(RegExp.escape(name), caseSensitive: false),
        '[家族]',
      );
    }
    return sanitized;
  }

  static void _addKanaVariants(
    String item,
    Set<String> out, {
    required int minLen,
  }) {
    final trimmed = item.trim();
    if (trimmed.runes.length < minLen) {
      return;
    }
    out.add(trimmed);
    final hira = _toHiragana(trimmed);
    if (hira != trimmed) {
      out.add(hira);
    }
    final kata = _toKatakana(trimmed);
    if (kata != trimmed) {
      out.add(kata);
    }
  }

  static String _stripHonorificsIteratively(String raw) {
    var current = raw.trim();
    while (current.isNotEmpty) {
      final next = current.replaceAll(_jpHonorificSuffix, '').trim();
      if (next == current || next.isEmpty) {
        break;
      }
      current = next;
    }
    return current;
  }

  /// 明示登録名（顔登録・現在認識中の家族名）向け：
  /// 日本語助詞での 1 文字分割を行わず（「はな」「はる」「ともき」等による本文破壊を防止）、
  /// 未分割の登録名全体のみ 1 文字（例: 「葵」）を許可し、空白・記号断片は 2 文字以上を要求する。
  static void _collectExactNameVariants(String raw, Set<String> out) {
    _addKanaVariants(raw, out, minLen: 1);
    final strippedFull = _stripHonorificsIteratively(raw);
    if (strippedFull != raw) {
      _addKanaVariants(strippedFull, out, minLen: 1);
    }
    final spaceless = raw.replaceAll(RegExp(r'[\s　]+'), '');
    if (spaceless != raw) {
      _addKanaVariants(spaceless, out, minLen: 1);
    }
    for (final token in raw.split(RegExp(r'[\s　・,、。:：/()（）「」『』]+'))) {
      _addKanaVariants(token, out, minLen: 2);
      final stripped = _stripHonorificsIteratively(token);
      if (stripped != token) {
        _addKanaVariants(stripped, out, minLen: 2);
      }
    }
  }

  /// プロフィール文章等からの抽出向け：助詞（「の」含む）と記号で分割し 2 文字以上の語幹を登録する。
  static void _collectFuzzyNameVariants(String raw, Set<String> out) {
    void addToken(String candidate) {
      final c = candidate.trim();
      if (c.isEmpty) {
        return;
      }
      _addKanaVariants(c, out, minLen: 2);
      final stripped = _stripHonorificsIteratively(c);
      if (stripped != c) {
        _addKanaVariants(stripped, out, minLen: 2);
      }
    }

    addToken(raw);
    final spaceless = raw.replaceAll(RegExp(r'[\s　]+'), '');
    addToken(spaceless);
    raw
        .split(RegExp(r'[\s　・,、。:：/()（）「」『』のともはがをにで]+'))
        .forEach(addToken);
  }

  static String _toHiragana(String input) {
    final codes = <int>[];
    for (final r in input.runes) {
      codes.add((r >= 0x30A1 && r <= 0x30F6) ? r - 0x60 : r);
    }
    return String.fromCharCodes(codes);
  }

  static String _toKatakana(String input) {
    final codes = <int>[];
    for (final r in input.runes) {
      codes.add((r >= 0x3041 && r <= 0x3096) ? r + 0x60 : r);
    }
    return String.fromCharCodes(codes);
  }

  /// サニタイズ済みの GitHub Issue 作成ペイロードを構築する。
  static Map<String, dynamic> buildIssuePayload({
    required CapabilityGapRecord gap,
    required String characterName,
    List<String> privateNames = const [],
    List<String> exactPrivateNames = const [],
    List<String> extraSecrets = const [],
    bool includeLabels = true,
  }) {
    final safeTitle = sanitizeForPublicIssue(
      gap.title.trim(),
      privateNames: privateNames,
      exactPrivateNames: exactPrivateNames,
      extraSecrets: extraSecrets,
    );
    final safeChar = sanitizeForPublicIssue(
      characterName.trim(),
      privateNames: privateNames,
      exactPrivateNames: exactPrivateNames,
      extraSecrets: extraSecrets,
    );
    final safeRequest = sanitizeForPublicIssue(
      gap.userRequest.trim(),
      privateNames: privateNames,
      exactPrivateNames: exactPrivateNames,
      extraSecrets: extraSecrets,
    );
    final safeImprovised = sanitizeForPublicIssue(
      gap.improvisedAction.trim(),
      privateNames: privateNames,
      exactPrivateNames: exactPrivateNames,
      extraSecrets: extraSecrets,
    );
    final safeProposed = sanitizeForPublicIssue(
      gap.proposedImplementation.trim(),
      privateNames: privateNames,
      exactPrivateNames: exactPrivateNames,
      extraSecrets: extraSecrets,
    );

    final body =
        StringBuffer()
          ..writeln('## 概要')
          ..writeln(
            'キャラクター `$safeChar` が未対応のアクション要求を検知し、自己進化 Issue として記録しました。',
          )
          ..writeln()
          ..writeln('- 記録日時: `${gap.createdAt.toIso8601String()}`')
          ..writeln()
          ..writeln('## ユーザー要求')
          ..writeln(safeRequest.isEmpty ? '（記録なし）' : safeRequest)
          ..writeln()
          ..writeln('## その場の代替アクション')
          ..writeln(safeImprovised.isEmpty ? '（記録なし）' : safeImprovised)
          ..writeln()
          ..writeln('## 提案される実装アイデア')
          ..writeln(safeProposed.isEmpty ? '（検討中）' : safeProposed)
          ..writeln()
          ..writeln('---')
          ..writeln('*AI Bot アプリによる自動生成（家族名・認証トークンは自動サニタイズ済み）*');

    return {
      'title': '[AI Bot 自己進化] 未対応アクション要求: $safeTitle',
      'body': body.toString().trimRight(),
      if (includeLabels) 'labels': ['ai-bot', 'enhancement'],
    };
  }

  /// 指定された GitHub リポジトリへ認証接続できるか確認する。
  Future<({bool ok, String message})> testConnection({
    required String token,
    required String repo,
  }) async {
    final trimmedToken = token.trim();
    final trimmedRepo = repo.trim();
    if (trimmedToken.isEmpty) {
      return (ok: false, message: 'GitHub トークンが未入力です');
    }
    if (!isValidRepo(trimmedRepo)) {
      return (ok: false, message: 'リポジトリ形式は owner/repo で指定してください');
    }
    final parts = trimmedRepo.split('/');
    try {
      final uri = Uri.https('api.github.com', '/repos/${parts[0]}/${parts[1]}');
      final response = await _getJson(uri, _buildHeaders(trimmedToken));
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return (ok: true, message: 'GitHub 接続OK ($trimmedRepo)');
      }
      return (
        ok: false,
        message: 'GitHub 接続失敗 (HTTP ${response.statusCode})',
      );
    } on Object catch (e) {
      return (ok: false, message: 'GitHub 接続エラー (${e.runtimeType})');
    }
  }

  /// 未対応アクション要求を GitHub Issue として起票する。
  /// ラベル未作成による HTTP 422 の場合はラベルなしで 1 回だけリトライする。
  Future<({bool filed, String? issueUrl, int? issueNumber, String message})>
  fileCapabilityGap({
    required String token,
    required String repo,
    required CapabilityGapRecord gap,
    required String characterName,
    List<String> privateNames = const [],
    List<String> exactPrivateNames = const [],
    List<String> extraSecrets = const [],
  }) async {
    final trimmedToken = token.trim();
    final trimmedRepo = repo.trim();
    if (trimmedToken.isEmpty) {
      return (
        filed: false,
        issueUrl: null,
        issueNumber: null,
        message: 'GitHub トークンが未設定のためローカル保存しました',
      );
    }
    if (!isValidRepo(trimmedRepo)) {
      return (
        filed: false,
        issueUrl: null,
        issueNumber: null,
        message: 'リポジトリ形式が不正のためローカル保存しました',
      );
    }
    final allSecrets = [trimmedToken, ...extraSecrets];
    final parts = trimmedRepo.split('/');

    try {
      final uri = Uri.https(
        'api.github.com',
        '/repos/${parts[0]}/${parts[1]}/issues',
      );
      final headers = {
        ..._buildHeaders(trimmedToken),
        'content-type': 'application/json',
      };

      var response = await _postJson(
        uri,
        headers,
        jsonEncode(
          buildIssuePayload(
            gap: gap,
            characterName: characterName,
            privateNames: privateNames,
            exactPrivateNames: exactPrivateNames,
            extraSecrets: allSecrets,
          ),
        ),
      );

      if (response.statusCode == 422) {
        response = await _postJson(
          uri,
          headers,
          jsonEncode(
            buildIssuePayload(
              gap: gap,
              characterName: characterName,
              privateNames: privateNames,
              exactPrivateNames: exactPrivateNames,
              extraSecrets: allSecrets,
              includeLabels: false,
            ),
          ),
        );
      }

      if (response.statusCode < 200 || response.statusCode >= 300) {
        return (
          filed: false,
          issueUrl: null,
          issueNumber: null,
          message: 'Issue 起票失敗 (HTTP ${response.statusCode})',
        );
      }

      final decoded = jsonDecode(response.body);
      final issueUrl = decoded is Map<String, dynamic>
          ? decoded['html_url'] as String?
          : null;
      final issueNumber = decoded is Map<String, dynamic>
          ? (decoded['number'] as num?)?.toInt()
          : null;

      return (
        filed: true,
        issueUrl: issueUrl,
        issueNumber: issueNumber,
        message: issueNumber != null
            ? 'Issue #$issueNumber を起票しました'
            : 'Issue を起票しました',
      );
    } on Object catch (e) {
      return (
        filed: false,
        issueUrl: null,
        issueNumber: null,
        message: 'Issue 起票エラー (${e.runtimeType})',
      );
    }
  }

  static Map<String, String> _buildHeaders(String token) => {
    'Authorization': 'Bearer $token',
    'Accept': 'application/vnd.github+json',
    'X-GitHub-Api-Version': '2022-11-28',
    'User-Agent': 'ai-bot-app',
  };

  static Future<CapabilityGapHttpResponse> _defaultGetJson(
    Uri uri,
    Map<String, String> headers,
  ) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final request = await client
          .getUrl(uri)
          .timeout(const Duration(seconds: 15));
      request.followRedirects = false;
      headers.forEach(request.headers.set);
      final response = await request.close().timeout(
        const Duration(seconds: 20),
      );
      final body = await utf8.decoder
          .bind(response)
          .join()
          .timeout(const Duration(seconds: 20));
      return (statusCode: response.statusCode, body: body);
    } finally {
      client.close(force: true);
    }
  }

  static Future<CapabilityGapHttpResponse> _defaultPostJson(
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
        const Duration(seconds: 20),
      );
      final responseBody = await utf8.decoder
          .bind(response)
          .join()
          .timeout(const Duration(seconds: 20));
      return (statusCode: response.statusCode, body: responseBody);
    } finally {
      client.close(force: true);
    }
  }
}
