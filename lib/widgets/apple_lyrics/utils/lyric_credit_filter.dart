library;

import 'package:coolquack_music/widgets/apple_lyrics/models/lyric_line.dart';

import '../layout/lyric_preferences.dart';

class LyricCreditFilter {
  LyricCreditFilter._();

  static const String defaultPattern =
      '^(作词|作曲|编曲|制作人|录音|混音|母带|出品|发行|企划|监制|和声|'
      '吉他|贝斯|鼓|键盘|弦乐|词|曲|编|唱片|OP|SP|原唱|翻唱|许可|音乐人|'
      '纯音乐|宣推|协作推广|策划|统筹|营销|推广|制作|配唱|和音|弦乐编写|'
      '人声录音|人声编辑)[：:]'
      '|^(Lyrics|Composed|Produced|Written|Arranged|Mixed|Mastered|'
      'Recorded|Performed) by[：:]'
      '|^[『「【].*[』」】]\$'
      '|未经著作权人许可|不得翻唱|翻录或使用|听歌就在';

  static final RegExp _artistTitleLine = RegExp(r'^\S.{0,60}\s*-\s*\S');

  static final RegExp _genericCreditLine = RegExp(r'^[^：:]{1,16}\s*[：:]\s*\S');

  static String? _cachedPatternSource;

  static RegExp? _cachedRegex;

  static RegExp? _fallbackRegex;

  static RegExp _regexFor(String pattern) {
    final source = pattern.trim();
    if (_cachedPatternSource == source && _cachedRegex != null) {
      return _cachedRegex!;
    }
    RegExp compiled;
    try {
      compiled = RegExp(
        source.isEmpty ? defaultPattern : source,
        caseSensitive: false,
      );
    } catch (_) {
      compiled = _fallbackRegex ??= RegExp(
        defaultPattern,
        caseSensitive: false,
      );
    }
    _cachedPatternSource = source;
    _cachedRegex = compiled;
    return compiled;
  }

  static bool get enabled => LyricPreferences.instance.hideLyricCredits;

  static bool isFilteredLine(String text) {
    if (!enabled) return false;
    return matchesCreditText(text);
  }

  static bool matchesCreditText(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return false;
    return _regexFor(LyricPreferences.instance.creditPattern).hasMatch(trimmed);
  }

  static bool matchesArtistTitleForm(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return false;
    return _artistTitleLine.hasMatch(trimmed);
  }

  static List<LyricLine> filterLines(List<LyricLine> lines) {
    if (!enabled || lines.isEmpty) return lines;
    final regex = _regexFor(LyricPreferences.instance.creditPattern);
    final headEnd = _headCreditBlockEnd(lines, regex);
    for (var i = headEnd; i < lines.length; i++) {
      if (_matches(lines[i], regex)) {
        return [
          ...lines.sublist(0, headEnd),
          for (var i = headEnd; i < lines.length; i++)
            if (!_matches(lines[i], regex)) lines[i],
        ];
      }
    }

    if (headEnd == 0) return lines;
    return lines.sublist(headEnd);
  }

  static int _headCreditBlockEnd(List<LyricLine> lines, RegExp regex) {
    var first = 0;
    while (first < lines.length && lines[first].text.trim().isEmpty) {
      first++;
    }
    if (first >= lines.length) return 0;
    if (!_artistTitleLine.hasMatch(lines[first].text.trim())) return 0;

    var next = first + 1;
    while (next < lines.length && lines[next].text.trim().isEmpty) {
      next++;
    }
    if (next >= lines.length) return 0;
    final nextText = lines[next].text.trim();
    if (!_genericCreditLine.hasMatch(nextText) && !regex.hasMatch(nextText)) {
      return 0;
    }

    var end = first;
    for (var k = first; k < lines.length; k++) {
      final t = lines[k].text.trim();
      if (t.isEmpty) continue;
      if (_artistTitleLine.hasMatch(t) ||
          _genericCreditLine.hasMatch(t) ||
          regex.hasMatch(t)) {
        end = k + 1;
      } else {
        break;
      }
    }
    return end;
  }

  static bool _matches(LyricLine line, RegExp regex) {
    final trimmed = line.text.trim();
    return trimmed.isNotEmpty && regex.hasMatch(trimmed);
  }

  static bool isValidPattern(String pattern) {
    final source = pattern.trim();
    if (source.isEmpty) return true;
    try {
      RegExp(source);
      return true;
    } catch (_) {
      return false;
    }
  }
}
