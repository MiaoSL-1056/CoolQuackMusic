library;

import 'dart:math';

import 'package:flutter/foundation.dart';

import 'package:coolquack_music/widgets/apple_lyrics/layout/lyric_preferences.dart';
import 'package:coolquack_music/widgets/apple_lyrics/models/lyric_line.dart';
import 'package:coolquack_music/widgets/apple_lyrics/utils/lyric_credit_filter.dart';

@immutable
class EmphasizeState {
  final double scale;

  final double glowLevel;

  final double shadowBlurEm;

  final double offsetXEm;

  final double offsetYEm;

  final double floatYEm;

  const EmphasizeState({
    required this.scale,
    required this.glowLevel,
    required this.shadowBlurEm,
    this.offsetXEm = 0,
    this.offsetYEm = 0,
    this.floatYEm = 0,
  });

  static const EmphasizeState idle = EmphasizeState(
    scale: 1.0,
    glowLevel: 0,
    shadowBlurEm: 0,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is EmphasizeState &&
          runtimeType == other.runtimeType &&
          scale == other.scale &&
          glowLevel == other.glowLevel &&
          shadowBlurEm == other.shadowBlurEm &&
          offsetXEm == other.offsetXEm &&
          offsetYEm == other.offsetYEm &&
          floatYEm == other.floatYEm;

  @override
  int get hashCode => Object.hash(
    scale,
    glowLevel,
    shadowBlurEm,
    offsetXEm,
    offsetYEm,
    floatYEm,
  );

  @override
  String toString() =>
      'EmphasizeState(scale: $scale, glowLevel: $glowLevel, '
      'shadowBlurEm: $shadowBlurEm, offsetXEm: $offsetXEm, '
      'offsetYEm: $offsetYEm, floatYEm: $floatYEm)';
}

@immutable
class EmphasizePhases {
  final double bumpPhase;
  final double floatPhase;

  const EmphasizePhases({required this.bumpPhase, required this.floatPhase});
}

class EmphasizeEffect {
  EmphasizeEffect();

  static const int _durationThresholdMs = 500;

  static const int _lyricsSampleMin = 20;

  static const int _nonCjkMaxLength = 7;

  static final RegExp _letterOrNumberRegex = RegExp(
    r'[\p{L}\p{N}]',
    unicode: true,
  );

  static final RegExp _singerLabelWithColonRegex = RegExp(
    r'^[\s(（]*(男|女|合|童|男声|女声|合唱|男唱|女唱|男独|女独|独唱|伴唱|和声|男和|女和)[\s)）]*[:：]$',
  );

  static final RegExp _parenSingerLabelRegex = RegExp(
    r'^[(（]\s*(男|女|合|童|男声|女声|合唱|男唱|女唱|男独|女独|独唱|伴唱|和声)\s*[)）]$',
  );

  static final RegExp _multiCharSingerLabelRegex = RegExp(
    r'^(男声|女声|合唱|男唱|女唱|男独|女独|独唱|伴唱|和声|男和|女和)$',
  );

  static const List<String> _metadataLineKeywords = [
    '作词',
    '作曲',
    '词：',
    '词:',
    '曲：',
    '曲:',
    '编曲',
    '制作人',
    '混音',
    '录音',
    '母带',
    '出品',
    '监制',
    '和声',
    '演唱',
    '演奏',
    '乐团',
    '乐队',
    '原唱',
    '翻唱',
    '吉他',
    '钢琴',
    '贝斯',
    '鼓：',
    '鼓:',
    '弦乐',
    '管乐',
    '合声',
    '伴奏',
    '独唱',
    '合唱',
    'OP',
    'SP',
    '音乐总监',
    '原曲',
    '原词',
    '改编',
    '缩混',
    '统筹',
    '企划',
    '发行',
    '出版',
    '版权',
    '词曲',
    '歌词',
    '歌曲',
    '歌名',
    '歌手',
    '专辑',
    '制作',
    '编辑',
    '校对',
    'OP:',
    'OP：',
    'SP:',
    'SP：',
  ];

  static const double _amountScale = 0.6;

  static const double _amountCap = 1.2;

  static const double _blurScale = 0.5;

  static const double _blurCap = 0.8;

  static const double _lastWordAmountBoost = 1.6;

  static const double _lastWordBlurBoost = 1.5;

  static const double _scaleTransFactor = 0.1;

  static const double _shadowBlurEmCap = 0.3;

  static const double _staggerSpreadDivisor = 2.5;

  static const double _offsetYFactor = 0.025;

  static const double _offsetXFactor = 0.03;

  static const double _floatAmpEm = 0.05;

  static const double _floatLeadMs = 400;

  static const double _floatDurationFactor = 1.4;

  static const double _floatEdgeFadeWidth = 0.15;

  static double _floatEdgeFade(bool bumpActive, double bumpPhase) {
    if (!bumpActive) return 0;
    if (bumpPhase < _floatEdgeFadeWidth) {
      return bumpPhase / _floatEdgeFadeWidth;
    }
    if (bumpPhase > 1 - _floatEdgeFadeWidth) {
      return (1 - bumpPhase) / _floatEdgeFadeWidth;
    }
    return 1;
  }

  static const double _bezInP1 = 0.2;

  static const double _bezInP2 = 0.4;

  static const double _bezOutP1 = 0.3;

  static const double _bezOutP2 = 0.0;

  static bool shouldSkipEmphasizeForLine(LyricLine line) {
    final lineText = line.text.trim();
    if (lineText.isEmpty) return true;
    for (final keyword in _metadataLineKeywords) {
      if (lineText.startsWith(keyword)) return true;
    }
    if (LyricCreditFilter.matchesCreditText(lineText)) return true;
    if (LyricCreditFilter.matchesArtistTitleForm(lineText)) return true;
    return false;
  }

  static int resolveThresholdMs({
    List<LyricLine>? lines,
    int? songBpm,
    int fallback = _durationThresholdMs,
    double? thresholdFactor,
    GlowThresholdMode? mode,
    double? fixedThresholdMs,
  }) {
    final GlowThresholdMode effectiveMode =
        mode ?? LyricPreferences.instance.glowThresholdMode;
    if (effectiveMode == GlowThresholdMode.fixed) {
      final double fixed =
          fixedThresholdMs ?? LyricPreferences.instance.glowFixedThresholdMs;
      return fixed.round();
    }
    final double factor =
        thresholdFactor ?? LyricPreferences.instance.glowThresholdFactor;

    if (songBpm != null && songBpm > 0) {
      final double beatMs = 60000 / songBpm;
      return (beatMs * factor).round();
    }

    if (lines != null) {
      final int? median = _lyricsMedianMs(lines);
      if (median != null) return (median * factor).round();
    }

    return fallback;
  }

  static int? _lyricsMedianMs(List<LyricLine> lines) {
    final List<int> durations = <int>[];
    for (final line in lines) {
      if (!line.hasWordTiming) continue;
      if (shouldSkipEmphasizeForLine(line)) continue;
      for (final w in line.words) {
        durations.add(w.duration);
      }
    }
    if (durations.length < _lyricsSampleMin) return null;
    durations.sort();
    return durations[durations.length ~/ 2];
  }

  static bool shouldEmphasize(
    LyricWord word, {
    int thresholdMs = _durationThresholdMs,
  }) {
    if (word.duration < thresholdMs) return false;
    final text = word.text;
    if (text.isEmpty) return false;

    if (_isPureSymbol(text)) return false;

    if (_isSingerLabel(text)) return false;

    final runes = text.runes.toList();
    final hasCJK = runes.any(_isCJKCodePoint);
    if (hasCJK) {
      return true;
    }

    return runes.isNotEmpty && runes.length <= _nonCjkMaxLength;
  }

  static double duMs(LyricWord word) => max(1000.0, word.duration.toDouble());

  static const double floatDurationFactor = _floatDurationFactor;

  static EmphasizePhases phasesAt({
    required LyricWord word,
    required int currentTimeMs,
    required int wordIndex,
    required int anchorCharCount,
  }) {
    final double du = duMs(word);
    final double charDelay =
        (du / _staggerSpreadDivisor / anchorCharCount) * wordIndex;
    final double wordDe = word.startTime + charDelay;
    return EmphasizePhases(
      bumpPhase: (currentTimeMs - wordDe) / du,
      floatPhase:
          (currentTimeMs - (wordDe - _floatLeadMs)) /
          (du * _floatDurationFactor),
    );
  }

  EmphasizeState computeStateFromPhases({
    required LyricWord word,
    required double bumpPhase,
    required double floatPhase,
    required bool isLastWord,
    required int wordIndex,
    required int anchorCharCount,
    bool? charScaleEnabled,
  }) {
    if (word.duration <= 0) return EmphasizeState.idle;
    if (anchorCharCount <= 0) return EmphasizeState.idle;

    final bool bumpActive = bumpPhase >= 0 && bumpPhase <= 1;
    final bool floatActive = floatPhase >= 0 && floatPhase <= 1;

    if (!bumpActive && !floatActive) return EmphasizeState.idle;

    final double transX;
    if (bumpActive) {
      if (bumpPhase < 0.5) {
        transX = cubicBezier(bumpPhase * 2, _bezInP1, _bezInP2, 0.58, 1.0);
      } else {
        transX =
            1 -
            cubicBezier((bumpPhase - 0.5) * 2, _bezOutP1, _bezOutP2, 0.58, 1.0);
      }
    } else {
      transX = 0;
    }

    final double floatYEm = floatActive
        ? -sin(pi * floatPhase) *
              _floatAmpEm *
              _floatEdgeFade(bumpActive, bumpPhase)
        : 0;

    double amount = sqrt(word.duration / 2000);
    amount *= _amountScale;
    if (amount > _amountCap) amount = _amountCap;

    double blur = word.duration / 3000;
    blur *= _blurScale;
    if (blur > _blurCap) blur = _blurCap;

    if (isLastWord) {
      amount *= _lastWordAmountBoost;
      blur *= _lastWordBlurBoost;
    }

    final bool scaleOn =
        charScaleEnabled ?? LyricPreferences.instance.useGlowCharScale;
    final double scale = scaleOn
        ? 1 + transX * _scaleTransFactor * amount
        : 1.0;
    final double glowLevel = transX * amount;
    final double shadowBlurEm = min(_shadowBlurEmCap, blur * 0.3);
    final double offsetXEm = scaleOn
        ? -transX * _offsetXFactor * amount * (anchorCharCount / 2 - wordIndex)
        : 0.0;
    final double offsetYEm = -transX * _offsetYFactor * amount;

    return EmphasizeState(
      scale: scale,
      glowLevel: glowLevel,
      shadowBlurEm: shadowBlurEm,
      offsetXEm: offsetXEm,
      offsetYEm: offsetYEm,
      floatYEm: floatYEm,
    );
  }

  EmphasizeState computeState({
    required LyricWord word,
    required int currentTimeMs,
    required bool isLastWord,
    required int wordIndex,
    required int anchorCharCount,
    bool? charScaleEnabled,
  }) {
    final EmphasizePhases phases = phasesAt(
      word: word,
      currentTimeMs: currentTimeMs,
      wordIndex: wordIndex,
      anchorCharCount: anchorCharCount,
    );
    return computeStateFromPhases(
      word: word,
      bumpPhase: phases.bumpPhase,
      floatPhase: phases.floatPhase,
      isLastWord: isLastWord,
      wordIndex: wordIndex,
      anchorCharCount: anchorCharCount,
      charScaleEnabled: charScaleEnabled,
    );
  }

  void reset() {}

  @visibleForTesting
  static double cubicBezier(
    double t,
    double p1,
    double p2,
    double p3,
    double p4,
  ) {
    final u = 1 - t;
    return 3 * u * u * t * p1 + 3 * u * t * t * p2 + t * t * t;
  }

  static bool _isCJKCodePoint(int codePoint) {
    return (codePoint >= 0x4E00 && codePoint <= 0x9FFF) ||
        (codePoint >= 0x3040 && codePoint <= 0x309F) ||
        (codePoint >= 0x30A0 && codePoint <= 0x30FF) ||
        (codePoint >= 0x3000 && codePoint <= 0x303F) ||
        (codePoint >= 0xAC00 && codePoint <= 0xD7AF);
  }

  static bool _isPureSymbol(String text) {
    return text.isNotEmpty && !_letterOrNumberRegex.hasMatch(text);
  }

  static bool _isSingerLabel(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return false;
    return _singerLabelWithColonRegex.hasMatch(trimmed) ||
        _parenSingerLabelRegex.hasMatch(trimmed) ||
        _multiCharSingerLabelRegex.hasMatch(trimmed);
  }
}
