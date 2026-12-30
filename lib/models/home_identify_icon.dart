enum HomeIdentifyIconStyle {
  waveform('waveform', '波形图标', '与搜索页、桌面顶栏一致'),
  brandLogo('brand_logo', '品牌 Logo', 'CoolQuack 图标');

  const HomeIdentifyIconStyle(this.storageValue, this.label, this.description);

  final String storageValue;
  final String label;
  final String description;

  static HomeIdentifyIconStyle fromStorageValue(String? raw) {
    for (final value in values) {
      if (value.storageValue == raw) return value;
    }
    return HomeIdentifyIconStyle.waveform;
  }
}
