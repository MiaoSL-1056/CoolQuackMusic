library;

import 'package:flutter/foundation.dart' show immutable;

@immutable
class BalanceUnit {
  const BalanceUnit({
    required this.text,
    required this.width,
    this.isSpace = false,
  });

  final String text;

  final double width;

  final bool isSpace;
}

const double _overflowPenaltyMultiplier = 1000;

const double _cjkBreakPenaltyRatio = 0.15;

const double _normalBreakPenaltyRatio = 0.5;

const double _spaceBreakRewardRatio = 0.4;

const double _punctuationBreakRewardRatio = 0.6;

final RegExp _trailingPunctuationRegex = RegExp(
  r'[,.;:!?，。；：！？、）】》」』’”)’}\]…]$',
);

bool isCjkCodePoint(int rune) =>
    (rune >= 0x3040 && rune <= 0x30ff) ||
    (rune >= 0x3400 && rune <= 0x4dbf) ||
    (rune >= 0x4e00 && rune <= 0x9fff) ||
    (rune >= 0xac00 && rune <= 0xd7af) ||
    (rune >= 0xf900 && rune <= 0xfaff);

enum _UnitKind { cjk, latin, space, punctuation, combining, other }

_UnitKind _kindOfRune(int rune) {
  if (rune == 0x20 ||
      rune == 0x09 ||
      rune == 0x0a ||
      rune == 0x0d ||
      (rune >= 0x2000 && rune <= 0x200b) ||
      rune == 0x3000) {
    return _UnitKind.space;
  }

  if ((rune >= 0x0300 && rune <= 0x036f) || rune == 0x200d) {
    return _UnitKind.combining;
  }
  if (isCjkCodePoint(rune)) return _UnitKind.cjk;
  final bool isLatinLetterOrDigit =
      (rune >= 0x41 && rune <= 0x5a) ||
      (rune >= 0x61 && rune <= 0x7a) ||
      (rune >= 0x30 && rune <= 0x39) ||
      (rune >= 0xc0 && rune <= 0x24f) ||
      rune == 0x27 ||
      rune == 0x2019 ||
      rune == 0x2d;
  if (isLatinLetterOrDigit) return _UnitKind.latin;
  if (_trailingPunctuationRegex.hasMatch(String.fromCharCode(rune))) {
    return _UnitKind.punctuation;
  }
  return _UnitKind.other;
}

List<String> segmentLyricUnits(String text) {
  final List<String> units = <String>[];
  final StringBuffer buffer = StringBuffer();
  _UnitKind? kind;
  for (final int rune in text.runes) {
    final _UnitKind k = _kindOfRune(rune);
    final bool attachToPrevious =
        (k == _UnitKind.punctuation || k == _UnitKind.combining) &&
        buffer.isNotEmpty &&
        kind != _UnitKind.space;
    if (attachToPrevious) {
      buffer.writeCharCode(rune);
      continue;
    }

    final bool startNew =
        buffer.isEmpty ||
        kind != k ||
        k == _UnitKind.cjk ||
        k == _UnitKind.other;
    if (startNew) {
      if (buffer.isNotEmpty) units.add(buffer.toString());
      buffer.clear();
      kind = k;
    }
    buffer.writeCharCode(rune);
  }
  if (buffer.isNotEmpty) units.add(buffer.toString());
  return units;
}

List<int> greedyRowStarts(List<BalanceUnit> units, double maxWidth) {
  final List<int> starts = <int>[0];
  if (units.isEmpty || !maxWidth.isFinite || maxWidth <= 0) return starts;
  double dx = 0;
  for (int i = 0; i < units.length; i++) {
    final double w = units[i].width;
    if (dx + w > maxWidth && dx > 0) {
      starts.add(i);
      dx = 0;
    }
    dx += w;
  }
  return starts;
}

List<int> balancedRowStarts(List<BalanceUnit> units, double maxWidth) {
  final int n = units.length;
  if (n == 0 || !maxWidth.isFinite || maxWidth <= 0) return <int>[0];

  final List<double> prefixWidth = List<double>.filled(n + 1, 0);
  for (int i = 0; i < n; i++) {
    prefixWidth[i + 1] = prefixWidth[i] + units[i].width;
  }

  if (prefixWidth[n] <= maxWidth) return <int>[0];

  final double penCjk =
      maxWidth * maxWidth * _cjkBreakPenaltyRatio * _cjkBreakPenaltyRatio;
  final double penNormal =
      maxWidth * maxWidth * _normalBreakPenaltyRatio * _normalBreakPenaltyRatio;
  final double rewardSpace =
      -(maxWidth * maxWidth * _spaceBreakRewardRatio * _spaceBreakRewardRatio);
  final double rewardPunctuation =
      -(maxWidth *
          maxWidth *
          _punctuationBreakRewardRatio *
          _punctuationBreakRewardRatio);

  final List<double> dp = List<double>.filled(n + 1, double.infinity);
  final List<int> next = List<int>.filled(n + 1, -1);
  dp[n] = 0;

  for (int i = n - 1; i >= 0; i--) {
    for (int j = i + 1; j <= n; j++) {
      final double w = prefixWidth[j] - prefixWidth[i];
      double lineCost;
      if (w > maxWidth) {
        if (j != i + 1) break;
        final double over = w - maxWidth;
        lineCost = _overflowPenaltyMultiplier * over * over;
      } else {
        final double slack = maxWidth - w;
        lineCost = slack * slack;
      }

      double breakPenalty = 0;
      if (j < n) {
        final BalanceUnit prev = units[j - 1];
        if (_trailingPunctuationRegex.hasMatch(prev.text)) {
          breakPenalty = rewardPunctuation;
        } else if (prev.isSpace) {
          breakPenalty = rewardSpace;
        } else if (isCjkCodePoint(prev.text.runes.last) ||
            isCjkCodePoint(units[j].text.runes.first)) {
          breakPenalty = penCjk;
        } else {
          breakPenalty = penNormal;
        }
      }

      final double total = lineCost + breakPenalty + dp[j];
      if (total < dp[i]) {
        dp[i] = total;
        next[i] = j;
      }
    }
  }

  final List<int> starts = <int>[0];
  int curr = 0;
  while (curr < n && next[curr] > curr && next[curr] < n) {
    curr = next[curr];
    starts.add(curr);
  }
  return starts;
}
