import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter/widgets.dart'
    show CrossAxisAlignment, FontWeight, TextAlign;

enum LyricFontWeight {
  standard(
    storageValue: 'standard',
    label: '标准',
    description: '当前句 900 / 其余行 700，默认观感',
    active: FontWeight.w900,
    inactive: FontWeight.w700,
  ),
  lighter(
    storageValue: 'lighter',
    label: '偏细',
    description: '当前句 800 / 其余行 600，画面更轻',
    active: FontWeight.w800,
    inactive: FontWeight.w600,
  ),
  lightest(
    storageValue: 'lightest',
    label: '更细',
    description: '当前句 700 / 其余行 500，最不抢画面',
    active: FontWeight.w700,
    inactive: FontWeight.w500,
  );

  const LyricFontWeight({
    required this.storageValue,
    required this.label,
    required this.description,
    required this.active,
    required this.inactive,
  });

  final String storageValue;
  final String label;
  final String description;

  final FontWeight active;

  final FontWeight inactive;

  static LyricFontWeight fromStorageValue(String? value) {
    for (final weight in values) {
      if (weight.storageValue == value) return weight;
    }
    return LyricFontWeight.standard;
  }
}

enum LyricTextAlignment {
  left(
    storageValue: 'left',
    label: '向左',
    textAlign: TextAlign.left,
    crossAxisAlignment: CrossAxisAlignment.start,
  ),
  center(
    storageValue: 'center',
    label: '居中',
    textAlign: TextAlign.center,
    crossAxisAlignment: CrossAxisAlignment.center,
  ),
  right(
    storageValue: 'right',
    label: '向右',
    textAlign: TextAlign.right,
    crossAxisAlignment: CrossAxisAlignment.end,
  );

  const LyricTextAlignment({
    required this.storageValue,
    required this.label,
    required this.textAlign,
    required this.crossAxisAlignment,
  });

  final String storageValue;
  final String label;
  final TextAlign textAlign;
  final CrossAxisAlignment crossAxisAlignment;

  static LyricTextAlignment fromStorageValue(String? value) {
    for (final alignment in values) {
      if (alignment.storageValue == value) return alignment;
    }
    return LyricTextAlignment.left;
  }
}

enum LyricLineSpacing {
  compact(
    storageValue: 'compact',
    label: '紧凑',
    description: '同一屏放下更多歌词',
    factor: 0.78,
  ),
  standard(
    storageValue: 'standard',
    label: '标准',
    description: '默认间距',
    factor: 1.0,
  ),
  loose(
    storageValue: 'loose',
    label: '宽松',
    description: '行与行更舒展，远看不易跳行',
    factor: 1.32,
  );

  const LyricLineSpacing({
    required this.storageValue,
    required this.label,
    required this.description,
    required this.factor,
  });

  final String storageValue;
  final String label;
  final String description;

  final double factor;

  static LyricLineSpacing fromStorageValue(String? value) {
    for (final spacing in values) {
      if (spacing.storageValue == value) return spacing;
    }
    return LyricLineSpacing.standard;
  }
}

@immutable
class LyricAppearance {
  const LyricAppearance({
    this.fontWeight = LyricFontWeight.standard,
    this.alignment = LyricTextAlignment.left,
    this.lineSpacing = LyricLineSpacing.standard,
  });

  final LyricFontWeight fontWeight;
  final LyricTextAlignment alignment;
  final LyricLineSpacing lineSpacing;

  static const defaults = LyricAppearance();

  LyricAppearance copyWith({
    LyricFontWeight? fontWeight,
    LyricTextAlignment? alignment,
    LyricLineSpacing? lineSpacing,
  }) {
    return LyricAppearance(
      fontWeight: fontWeight ?? this.fontWeight,
      alignment: alignment ?? this.alignment,
      lineSpacing: lineSpacing ?? this.lineSpacing,
    );
  }

  String encode() =>
      '${fontWeight.storageValue}|${alignment.storageValue}|'
      '${lineSpacing.storageValue}';

  static LyricAppearance decode(String? raw) {
    if (raw == null || raw.isEmpty) return defaults;
    final parts = raw.split('|');
    return LyricAppearance(
      fontWeight: LyricFontWeight.fromStorageValue(
        parts.isNotEmpty ? parts[0] : null,
      ),
      alignment: LyricTextAlignment.fromStorageValue(
        parts.length > 1 ? parts[1] : null,
      ),
      lineSpacing: LyricLineSpacing.fromStorageValue(
        parts.length > 2 ? parts[2] : null,
      ),
    );
  }

  double scaleLineGap(double base) => base * lineSpacing.factor;

  @override
  bool operator ==(Object other) =>
      other is LyricAppearance &&
      other.fontWeight == fontWeight &&
      other.alignment == alignment &&
      other.lineSpacing == lineSpacing;

  @override
  int get hashCode => Object.hash(fontWeight, alignment, lineSpacing);
}
