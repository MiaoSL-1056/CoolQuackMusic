enum CarPlayerLayout {
  immersive(
    storageValue: 'immersive',
    label: '沉浸',
    description: '大封面 + 全屏歌词，顶栏极简（md3Music 风）',
  ),

  split(storageValue: 'split', label: '分栏', description: '左封面右歌词，歌名压在歌词上方');

  const CarPlayerLayout({
    required this.storageValue,
    required this.label,
    required this.description,
  });

  final String storageValue;
  final String label;
  final String description;

  static CarPlayerLayout fromStorageValue(String? value) {
    for (final layout in values) {
      if (layout.storageValue == value) return layout;
    }
    return CarPlayerLayout.immersive;
  }
}

bool useImmersiveCarPlayerLayout({
  required bool isDesktopFormFactor,
  required bool carModeEnabled,
  required CarPlayerLayout layout,
}) {
  return !isDesktopFormFactor &&
      carModeEnabled &&
      layout == CarPlayerLayout.immersive;
}
