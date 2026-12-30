enum LyricMotionStyle {
  standard(
    storageValue: 'standard',
    label: '标准',
    description: '逐字高亮扫过，当前句放大加粗，性能最好',
  ),

  lively(
    storageValue: 'lively',
    label: '灵动',
    description: '当前句放大回弹、上下行模糊渐隐与逐字扫光（Apple Music 风）',
  ),

  depth(
    storageValue: 'depth',
    label: '景深',
    description: '非当前行随距离逐行加重模糊，无弹性放大（较吃性能）',
  );

  const LyricMotionStyle({
    required this.storageValue,
    required this.label,
    required this.description,
  });

  final String storageValue;
  final String label;
  final String description;

  static LyricMotionStyle fromStorageValue(String? value) {
    for (final style in values) {
      if (style.storageValue == value) return style;
    }
    return LyricMotionStyle.standard;
  }
}
