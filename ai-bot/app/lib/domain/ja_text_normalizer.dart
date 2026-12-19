/// 日本語テキストの正規化（全角カタカナ→ひらがな、小書き母音・記号除去）を提供する共通ユーティリティ。
class const JaTextNormalizer._() {
  static final RegExp stripChars = RegExp(
    r'[\s、。．，,.!！?？\-ー・〜~♪★☆「」『』()（）\[\]【】]',
  );

  /// カタカナ・小書き母音・空白・記号を正規化して比較しやすい小文字ひらがな列を返す。
  static String normalize(String input) {
    final buf = StringBuffer();
    for (final rune in input.runes) {
      final ch = String.fromCharCode(rune);
      if (stripChars.hasMatch(ch)) {
        continue;
      }
      var code = rune;
      // 全角カタカナ (ァ..ヶ) -> ひらがな (ぁ..ゖ)
      if (code >= 0x30A1 && code <= 0x30F6) {
        code -= 0x60;
      }
      final mapped = switch (code) {
        0x3041 => 'あ',
        0x3043 => 'い',
        0x3045 => 'う',
        0x3047 => 'え',
        0x3049 => 'お',
        _ => String.fromCharCode(code).toLowerCase(),
      };
      buf.write(mapped);
    }
    return buf.toString();
  }

  /// 文字列の先頭・末尾から空白や句読点・記号を除去する。
  static String trimEdgePunctuation(String text) {
    var start = 0;
    var end = text.length;
    while (start < end && stripChars.hasMatch(text[start])) {
      start++;
    }
    while (end > start && stripChars.hasMatch(text[end - 1])) {
      end--;
    }
    return text.substring(start, end);
  }
}
