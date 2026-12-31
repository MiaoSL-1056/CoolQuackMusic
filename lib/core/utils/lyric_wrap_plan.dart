library;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/painting.dart';

import 'package:coolquack_music/widgets/apple_lyrics/models/lyric_line.dart';
import 'lyric_line_balance.dart';

enum LyricUnitSpace { words, segments, painterWrap }

class LyricWrapPlan {
  const LyricWrapPlan({
    required this.rowStarts,
    required this.rowTexts,
    required this.rowWidths,
    required this.unitSpace,
  });

  final List<int> rowStarts;

  final List<String> rowTexts;

  final List<double> rowWidths;

  final LyricUnitSpace unitSpace;

  int get rowCount => rowTexts.length;

  bool get isMultiLine => rowTexts.length > 1;

  int rowIndexOfUnit(int unitIndex) {
    if (unitSpace == LyricUnitSpace.painterWrap) return 0;
    for (int r = rowStarts.length - 1; r >= 0; r--) {
      if (unitIndex >= rowStarts[r]) return r;
    }
    return 0;
  }
}

class LyricWrapPlanner {
  LyricWrapPlanner._();

  static final Map<String, LyricWrapPlan> _cache = <String, LyricWrapPlan>{};

  static const int _maxCacheEntries = 1024;

  static final Map<String, double> _unitWidthCache = <String, double>{};
  static const int _maxUnitWidthCacheEntries = 4096;

  @visibleForTesting
  static void clearCache() {
    _cache.clear();
    _unitWidthCache.clear();
  }

  static LyricWrapPlan? _lookup(String key) {
    final LyricWrapPlan? hit = _cache.remove(key);
    if (hit != null) _cache[key] = hit;
    return hit;
  }

  static LyricWrapPlan forLine(
    LyricLine line,
    TextStyle style,
    double maxWidth, {
    required bool balanced,
  }) {
    if (line.words.isNotEmpty) {
      return forUnits(
        line.words.map((LyricWord w) => w.text).toList(growable: false),
        style,
        maxWidth,
        balanced: balanced,
        space: LyricUnitSpace.words,
      );
    }
    return forText(line.text, style, maxWidth, balanced: balanced);
  }

  static LyricWrapPlan forText(
    String text,
    TextStyle style,
    double maxWidth, {
    required bool balanced,
  }) {
    if (!balanced) return _painterWrap(text, style, maxWidth);
    return forUnits(
      segmentLyricUnits(text),
      style,
      maxWidth,
      balanced: true,
      space: LyricUnitSpace.segments,
    );
  }

  static LyricWrapPlan forUnits(
    List<String> unitTexts,
    TextStyle style,
    double maxWidth, {
    required bool balanced,
    required LyricUnitSpace space,
  }) {
    final String key =
        'U|${space.index}|$balanced|${_widthKey(maxWidth)}|'
        '${_styleKey(style)}|${_unitsKeyPart(unitTexts)}';
    final LyricWrapPlan? cached = _lookup(key);
    if (cached != null) return cached;

    final List<BalanceUnit> units = <BalanceUnit>[];
    final String metricKey = _styleKey(style);
    TextPainter? painter;
    for (final String t in unitTexts) {
      final String widthKey = '$t\u0002$metricKey';
      double? w = _unitWidthCache[widthKey];
      if (w == null) {
        final TextPainter p = painter ??= TextPainter(
          textDirection: TextDirection.ltr,
        );
        p.text = TextSpan(text: t, style: style);
        p.layout();
        w = p.width;
        _rememberUnitWidth(widthKey, w);
      }
      units.add(BalanceUnit(text: t, width: w, isSpace: t.trim().isEmpty));
    }
    painter?.dispose();

    final List<int> starts = balanced
        ? balancedRowStarts(units, maxWidth)
        : greedyRowStarts(units, maxWidth);
    final LyricWrapPlan plan = _buildPlan(units, starts, space);
    _remember(key, plan);
    return plan;
  }

  static LyricWrapPlan _painterWrap(
    String text,
    TextStyle style,
    double maxWidth,
  ) {
    final String key =
        'P|${_widthKey(maxWidth)}|${_styleKey(style)}|${text.length}:$text';
    final LyricWrapPlan? cached = _lookup(key);
    if (cached != null) return cached;

    final TextPainter painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
    );
    if (maxWidth.isFinite && maxWidth > 0) {
      painter.layout(maxWidth: maxWidth);
    } else {
      painter.layout();
    }

    final List<int> starts = <int>[0];
    final List<String> rowTexts = <String>[];
    final List<double> rowWidths = <double>[];
    int pos = 0;
    while (pos < text.length) {
      final boundary = painter.getLineBoundary(TextPosition(offset: pos));
      final int end = boundary.end;
      if (end <= pos) break;
      final String rowText = text.substring(pos, end);
      rowTexts.add(rowText);
      rowWidths.add(_measureSingleLineWidth(rowText, style));
      pos = end;
      if (pos < text.length) starts.add(pos);
    }
    painter.dispose();
    if (rowTexts.isEmpty) {
      rowTexts.add(text);
      rowWidths.add(_measureSingleLineWidth(text, style));
    }

    final LyricWrapPlan plan = LyricWrapPlan(
      rowStarts: starts,
      rowTexts: rowTexts,
      rowWidths: rowWidths,
      unitSpace: LyricUnitSpace.painterWrap,
    );
    _remember(key, plan);
    return plan;
  }

  static LyricWrapPlan _buildPlan(
    List<BalanceUnit> units,
    List<int> starts,
    LyricUnitSpace space,
  ) {
    final List<String> rowTexts = <String>[];
    final List<double> rowWidths = <double>[];
    for (int r = 0; r < starts.length; r++) {
      final int s = starts[r];
      final int e = r + 1 < starts.length ? starts[r + 1] : units.length;
      final StringBuffer sb = StringBuffer();
      double w = 0;
      for (int i = s; i < e; i++) {
        sb.write(units[i].text);
        w += units[i].width;
      }
      rowTexts.add(sb.toString());
      rowWidths.add(w);
    }
    if (rowTexts.isEmpty) {
      rowTexts.add('');
      rowWidths.add(0);
    }
    return LyricWrapPlan(
      rowStarts: starts,
      rowTexts: rowTexts,
      rowWidths: rowWidths,
      unitSpace: space,
    );
  }

  static double _measureSingleLineWidth(String text, TextStyle style) {
    final TextPainter painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: double.infinity);
    final double width = painter.width;
    painter.dispose();
    return width;
  }

  static void _remember(String key, LyricWrapPlan plan) {
    _cache.remove(key);
    if (_cache.length >= _maxCacheEntries) {
      _cache.remove(_cache.keys.first);
    }
    _cache[key] = plan;
  }

  static void _rememberUnitWidth(String key, double width) {
    if (_unitWidthCache.length >= _maxUnitWidthCacheEntries) {
      _unitWidthCache.remove(_unitWidthCache.keys.first);
    }
    _unitWidthCache[key] = width;
  }

  static String _styleKey(TextStyle style) =>
      '${style.fontSize}|${style.fontWeight?.value}|${style.fontFamily}|'
      '${style.height}|${style.letterSpacing}';

  static String _widthKey(double maxWidth) =>
      maxWidth.isFinite ? maxWidth.toStringAsFixed(1) : 'inf';

  static String _unitsKeyPart(List<String> unitTexts) {
    final StringBuffer sb = StringBuffer('${unitTexts.length}#');
    for (final String t in unitTexts) {
      sb.write(t);
      sb.writeCharCode(0x02);
    }
    return sb.toString();
  }
}
