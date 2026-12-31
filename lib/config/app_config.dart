class AppConfig {
  const AppConfig._();

  static const appName = 'CoolQuack';
  static const appVersion = 'NYE.B';

  /// 内部语义化版本，供更新比较与构建使用（界面显示用 appVersion）。
  static const appVersionSemver = '2.3.1';

  static const appVersionCode = '20014';

  static const kugouUserAgent =
      'Android15-1070-11083-46-0-DiscoveryDRADProtocol-wifi';

  static const renderer = String.fromEnvironment(
    'APP_RENDERER',
    defaultValue: 'impeller',
  );

  static const abi = String.fromEnvironment('APP_ABI', defaultValue: 'arm64');

  static String get rendererLabel => renderer == 'skia' ? 'Skia' : 'Impeller';

  static const debugLyrics = bool.fromEnvironment(
    'COOLQUACK_DEBUG_LYRICS',
    defaultValue: bool.fromEnvironment(
      'KA_MUSIC_DEBUG_LYRICS',
      defaultValue: true,
    ),
  );

  static const cacheDirName = 'coolquack_cache';

  static const downloadDirName = '酷鸭音乐';

  static const publicMusicDirName = '酷鸭音乐';

  static const coverAlbumDirName = 'CoolQuack';
  static const playCacheDirName = 'coolquack_play_cache';

  static const legacyDownloadDirName = 'ka_music_downloads';
  static const legacyPlayCacheDirName = 'ka_music_play_cache';

  static const homeCacheTtl = Duration(minutes: 30);
  static const rankCacheTtl = Duration(minutes: 30);
  static const radioCacheTtl = Duration(minutes: 30);
  static const playlistDetailTtl = Duration(hours: 24);
  static const userProfileTtl = Duration(hours: 24);

  static const playCacheMaxBytes = 300 * 1024 * 1024;

  static const lyricCacheDirName = 'lyric_cache';

  static const lyricCacheMaxBytes = 32 * 1024 * 1024;

  static const lyricCacheTtl = Duration(days: 30);

  static const Map<String, int> dataCachePrefixCaps = <String, int>{
    'cache_playlist_collection_': 30,
    'cache_playlist_': 30,
    'cache_album_': 30,
    'cache_artist_': 30,
    'cache_local_lyric_v1_': 200,
  };

  static const int dataCacheMaxEntryChars = 2 * 1024 * 1024;

  static const int dataCacheEvictionsPerWrite = 3;

  static const int dataCacheMaxChars = 4 * 1024 * 1024;

  static const Duration cacheSavedAtRefreshAfter = Duration(minutes: 10);

  static const imageMemoryCacheMaxCount = 200;
  static const imageMemoryCacheMaxBytes = 64 * 1024 * 1024;

  static const desktopImageMemoryCacheMaxCount = 300;
  static const desktopImageMemoryCacheMaxBytes = 128 * 1024 * 1024;

  static const imageDiskCacheMaxBytes = 50 * 1024 * 1024;
  static const desktopImageDiskCacheMaxBytes = 200 * 1024 * 1024;

  static const imageCacheDirName = 'image';

  static const maxConcurrentDownloads = 3;

  static const githubRepoOwner = 'MiaoSL-1056';
  static const githubRepoName = 'CoolQuackMusic';

  static const githubReleasesLatestUrl =
      'https://api.github.com/repos/$githubRepoOwner/$githubRepoName/releases/latest';

  static const githubReleasesListUrl =
      'https://api.github.com/repos/$githubRepoOwner/$githubRepoName/releases?per_page=30';

  static const githubRepoUrl =
      'https://github.com/$githubRepoOwner/$githubRepoName';

  static const githubReleasesAtomUrl = '$githubRepoUrl/releases.atom';

  static const githubReleasesLatestPageUrl = '$githubRepoUrl/releases/latest';

  static const githubUpdateUserAgent = 'CoolQuack-App/$appVersion';

  static const updateAutoCheckInterval = Duration(hours: 24);
}
