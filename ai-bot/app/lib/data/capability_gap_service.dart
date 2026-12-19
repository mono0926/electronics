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
    r'(?<!\d)0\d{1,4}[-\s]?\d{1,4}[-\s]?\d{3,4}(?!\d)',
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

  /// 公開リポジトリへの Issue 投稿前に家族名（大小文字/かなカナ/空白ゆらぎ含む）・
  /// メール・電話番号・シークレットトークン文字列・実行時シークレット実値を除去する。
  static String sanitizeForPublicIssue(
    String text, {
    List<String> privateNames = const [],
    List<String> extraSecrets = const [],
  }) {
    var sanitized = text
        .replaceAll(_secretTokenPattern, '[REDACTED_TOKEN]')
        .replaceAll(_emailPattern, '[REDACTED_EMAIL]')
        .replaceAll(_phonePattern, '[REDACTED_PHONE]');

    final secretTargets = [
      for (final secret in extraSecrets)
        if (secret.trim().length >= 4) secret.trim(),
    ]..sort((a, b) => b.length.compareTo(a.length));
    for (final secret in secretTargets) {
      sanitized = sanitized.replaceAll(secret, '[REDACTED_TOKEN]');
    }

    final expandedNames = <String>{};
    for (final raw in privateNames) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) {
        continue;
      }
      _collectNameVariants(trimmed, expandedNames);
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

  static void _collectNameVariants(String raw, Set<String> out) {
    void addIfValid(String candidate) {
      final c = candidate.trim();
      if (c.length >= 2) {
        out.add(c);
        final hira = _toHiragana(c);
        if (hira != c) {
          out.add(hira);
        }
        final kata = _toKatakana(c);
        if (kata != c) {
          out.add(kata);
        }
      }
    }

    addIfValid(raw);
    final spaceless = raw.replaceAll(RegExp(r'[\s　]+'), '');
    addIfValid(spaceless);
    raw.split(RegExp(r'[\s　・,、/()（）]+')).forEach(addIfValid);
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
    List<String> extraSecrets = const [],
    bool includeLabels = true,
  }) {
    final safeTitle = sanitizeForPublicIssue(
      gap.title.trim(),
      privateNames: privateNames,
      extraSecrets: extraSecrets,
    );
    final safeChar = sanitizeForPublicIssue(
      characterName.trim(),
      privateNames: privateNames,
      extraSecrets: extraSecrets,
    );
    final safeRequest = sanitizeForPublicIssue(
      gap.userRequest.trim(),
      privateNames: privateNames,
      extraSecrets: extraSecrets,
    );
    final safeImprovised = sanitizeForPublicIssue(
      gap.improvisedAction.trim(),
      privateNames: privateNames,
      extraSecrets: extraSecrets,
    );
    final safeProposed = sanitizeForPublicIssue(
      gap.proposedImplementation.trim(),
      privateNames: privateNames,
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
