library;

import 'package:coolquack_music/widgets/apple_lyrics/models/lyric_line.dart';

enum DuetAlignment { defaultAlign, left, right, center }

class DuetResult {
  final List<LyricLine> cleanedLines;

  final List<DuetAlignment> alignments;

  DuetResult(this.cleanedLines, this.alignments);
}

class DuetLayout {
  DuetLayout._();

  static final RegExp _prefixRegExp = RegExp(r'^(男|女|合)[：:]\s*');

  static final RegExp _singerMarkerRegExp = RegExp(r'^.+?[：:]\s*$');

  static final RegExp _creditsRegExp = RegExp(
    r'^\s*(lyrics\s*by|composed\s*by|produced\s*by|music\s*by|words\s*by|'
    r'arranged\s*by|mixed\s*by|recorded\s*by|written\s*by|'
    r'作词|作曲|编曲|混音|录音|制作人|制作|词：|曲：|编曲：|混音：|录音：|'
    r'cover|vocal|guitar|bass|drum|keyboard|piano|string)',
    caseSensitive: false,
  );

  static bool _isPureGenderMarker(String text) {
    return _prefixRegExp.hasMatch(text) &&
        text.replaceFirst(_prefixRegExp, '').trim().isEmpty;
  }

  static String? _genderMarker(String text) {
    if (!_isPureGenderMarker(text)) return null;
    return _prefixRegExp.firstMatch(text)?.group(1);
  }

  static bool _isCreditsLine(String text) {
    return _creditsRegExp.hasMatch(text);
  }

  static List<String>? _singerMarker(String text) {
    if (_prefixRegExp.hasMatch(text)) return null;

    if (_isCreditsLine(text)) return null;

    final m = _singerMarkerRegExp.firstMatch(text);
    if (m == null) return null;

    final colonIdx = text.lastIndexOf('：');
    final colonIdx2 = text.lastIndexOf(':');
    final idx = colonIdx > colonIdx2 ? colonIdx : colonIdx2;
    if (idx <= 0) return null;
    final namesPart = text.substring(0, idx).trim();
    if (namesPart.isEmpty) return null;

    final singers = namesPart
        .split('/')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    return singers.isNotEmpty ? singers : null;
  }

  static DuetResult process(List<LyricLine> lines, bool enabled) {
    if (!enabled) {
      return DuetResult(
        List.of(lines),
        List.filled(lines.length, DuetAlignment.defaultAlign),
      );
    }

    final agentIds = <String>{}
      ..addAll(lines.map((l) => l.agentId).whereType<String>());
    if (agentIds.isNotEmpty) {
      int mapped = 0;
      final agentToAlign = <String, DuetAlignment>{};
      for (final id in agentIds) {
        final align = mapped == 0
            ? DuetAlignment.left
            : (mapped == 1 ? DuetAlignment.right : DuetAlignment.center);
        agentToAlign[id] = align;
        mapped++;
      }
      return DuetResult(
        List.of(lines),
        lines
            .map((l) => agentToAlign[l.agentId] ?? DuetAlignment.defaultAlign)
            .toList(),
      );
    }

    String? firstGender;
    String? leftSinger;
    String? rightSinger;
    for (final line in lines) {
      final text = line.text;

      final gender = _genderMarker(text);
      if (gender != null) {
        if (gender == '男' || gender == '女') {
          firstGender ??= gender;
        }
        continue;
      }

      final m = _prefixRegExp.firstMatch(text);
      if (m != null) {
        final g = m.group(1);
        if (g == '男' || g == '女') {
          firstGender ??= g;
        }
        continue;
      }

      final singers = _singerMarker(text);
      if (singers != null) {
        if (singers.length == 1) {
          if (leftSinger == null) {
            leftSinger = singers[0];
          } else if (rightSinger == null && singers[0] != leftSinger) {
            rightSinger = singers[0];
          }
        }

        continue;
      }
    }

    final String leftGender = firstGender ?? '男';
    final String rightGender = leftGender == '男' ? '女' : '男';

    final cleaned = <LyricLine>[];
    final aligns = <DuetAlignment>[];

    String? activeGender;
    List<String>? activeSingersForAlign;

    for (final line in lines) {
      final text = line.text;

      final gender = _genderMarker(text);
      if (gender != null) {
        activeGender = gender;
        activeSingersForAlign = null;
        cleaned.add(
          line.copyWith(
            text: '',
            words: const [],
            clearTranslation: true,
            clearRoma: true,
          ),
        );
        aligns.add(_genderToAlign(gender, leftGender, rightGender));
        continue;
      }

      final m = _prefixRegExp.firstMatch(text);
      if (m != null) {
        final g = m.group(1)!;
        activeGender = g;
        activeSingersForAlign = null;
        final cleanedText = text.substring(m.end);
        final cleanedWords = _stripPrefixWords(line.words, m.end);
        final newTrans = _stripPrefix(line.translation);
        final newRoma = _stripPrefix(line.roma);
        final clearTrans = newTrans != null && newTrans.isEmpty;
        final clearRoma = newRoma != null && newRoma.isEmpty;
        cleaned.add(
          line.copyWith(
            text: cleanedText,
            words: cleanedWords,
            translation: clearTrans ? null : newTrans,
            clearTranslation: clearTrans,
            roma: clearRoma ? null : newRoma,
            clearRoma: clearRoma,
          ),
        );
        aligns.add(_genderToAlign(g, leftGender, rightGender));
        continue;
      }

      final singers = _singerMarker(text);
      if (singers != null) {
        activeSingersForAlign = singers;
        activeGender = null;

        cleaned.add(
          line.copyWith(
            text: '',
            words: const [],
            clearTranslation: true,
            clearRoma: true,
          ),
        );
        aligns.add(_singersToAlign(singers, leftSinger, rightSinger));
        continue;
      }

      cleaned.add(line);
      if (activeGender != null) {
        aligns.add(_genderToAlign(activeGender, leftGender, rightGender));
      } else if (activeSingersForAlign != null) {
        aligns.add(
          _singersToAlign(activeSingersForAlign, leftSinger, rightSinger),
        );
      } else {
        aligns.add(DuetAlignment.defaultAlign);
      }
    }
    return DuetResult(cleaned, aligns);
  }

  static DuetAlignment _genderToAlign(
    String gender,
    String leftGender,
    String rightGender,
  ) {
    if (gender == '合') return DuetAlignment.center;
    if (gender == leftGender) return DuetAlignment.left;
    if (gender == rightGender) return DuetAlignment.right;
    return DuetAlignment.defaultAlign;
  }

  static DuetAlignment _singersToAlign(
    List<String> singers,
    String? leftSinger,
    String? rightSinger,
  ) {
    if (singers.length > 1) return DuetAlignment.center;
    final s = singers[0];
    if (leftSinger != null && s == leftSinger) return DuetAlignment.left;
    if (rightSinger != null && s == rightSinger) return DuetAlignment.right;

    return DuetAlignment.center;
  }

  static List<LyricWord> _stripPrefixWords(
    List<LyricWord> words,
    int prefixCharCount,
  ) {
    if (words.isEmpty || prefixCharCount <= 0) return words;
    int consumed = 0;
    for (int i = 0; i < words.length; i++) {
      final w = words[i];
      final len = w.text.length;
      if (consumed + len > prefixCharCount) {
        final remain = prefixCharCount - consumed;
        if (remain > 0 && remain < len) {
          final tail = w.text.substring(remain);
          return <LyricWord>[
            LyricWord(startTime: w.startTime, duration: w.duration, text: tail),
            ...words.sublist(i + 1),
          ];
        }

        break;
      }
      consumed += len;
      if (consumed == prefixCharCount) {
        return words.sublist(i + 1);
      }
    }
    return words;
  }

  static String? _stripPrefix(String? text) {
    if (text == null) return null;
    return text.replaceFirst(_prefixRegExp, '');
  }
}
