enum StartupPage {
  recommended('recommend', '推荐', '首页推荐内容'),
  mine('mine', '我的', '我的音乐、歌单与云盘'),
  rank('rank', '排行榜', '各类榜单'),
  radio('radio', '电台', '电台与播客'),
  favorite('favorite', '收藏', '极简收藏歌曲页'),
  download('download', '下载', '已下载的歌曲');

  const StartupPage(this.storageValue, this.label, this.description);

  final String storageValue;

  final String label;

  final String description;

  int get shellIndex => switch (this) {
    StartupPage.mine => 0,
    StartupPage.recommended => 1,
    StartupPage.favorite => 1,
    StartupPage.download => 1,
    StartupPage.rank => 2,
    StartupPage.radio => 3,
  };

  static const md3Options = [recommended, mine, rank, radio];

  static const coolOptions = [favorite, download, recommended, mine];

  int get coolTab => switch (this) {
    StartupPage.mine => 1,
    StartupPage.recommended => 2,
    _ => 0,
  };

  bool get coolDownload => this == StartupPage.download;

  int get desktopHomeTab => switch (this) {
    StartupPage.rank => 1,
    StartupPage.radio => 2,
    _ => 0,
  };

  static StartupPage fromStorageValue(
    String? value, {
    StartupPage fallback = StartupPage.recommended,
  }) => values.firstWhere(
    (page) => page.storageValue == value,
    orElse: () => fallback,
  );
}
