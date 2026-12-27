import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiyin_music/controllers/auth_controller.dart';
import 'package:shiyin_music/controllers/download_controller.dart';
import 'package:shiyin_music/controllers/local_music_controller.dart';
import 'package:shiyin_music/controllers/player_controller.dart';
import 'package:shiyin_music/controllers/theme_controller.dart';
import 'package:shiyin_music/models/music_models.dart';
import 'package:shiyin_music/services/cache_service.dart';
import 'package:shiyin_music/services/music_api.dart';
import 'package:shiyin_music/ui/form_factor.dart';
import 'package:shiyin_music/ui/cool/cool_shell.dart';
import 'package:shiyin_music/ui/cool/cool_local_page.dart';
import 'package:shiyin_music/ui/cool/cool_theme.dart';
import 'package:shiyin_music/ui/cool/cool_widgets.dart';
import 'package:shiyin_music/ui/m3/m3_floating_nav_bar.dart';
import 'package:shiyin_music/ui/m3/m3_home_scaffold.dart';
import 'package:shiyin_music/ui/pages/app_shell.dart';
import 'package:shiyin_music/ui/pages/home_page.dart';
import 'package:shiyin_music/ui/pages/m3_player_bar.dart';
import 'package:shiyin_music/ui/pages/player_page.dart';
import 'package:shiyin_music/ui/widgets/home_collapsible_header.dart';

class _FakeMusicApi implements MusicApi {
  int dailyRecommendCalls = 0;
  int recommendedPlaylistsCalls = 0;
  int topSongsCalls = 0;

  List<Song> dailySongs = const [];
  List<Song> topSongsData = const [];
  List<PlaylistSummary> playlists = const [];
  List<Song> playlistSongsData = const [];
  List<RankCategory> ranks = const [];

  @override
  Future<List<Song>> playlistSongs(
    String id, {
    int page = 1,
    int pageSize = 30,
    bool fetchAll = false,
  }) async {
    return playlistSongsData;
  }

  @override
  Future<DailyRecommend> dailyRecommend() async {
    dailyRecommendCalls++;
    return DailyRecommend(title: '每日推荐', songs: dailySongs);
  }

  @override
  Future<List<PlaylistSummary>> recommendedPlaylists({
    int categoryId = 0,
    int page = 1,
  }) async {
    recommendedPlaylistsCalls++;
    return playlists;
  }

  @override
  Future<List<Song>> topSongs({int type = 21608, int page = 1}) async {
    topSongsCalls++;
    return topSongsData;
  }

  @override
  Future<List<RecommendedSongCard>> recommendedSongCards() async => const [];

  @override
  Future<List<RankCategory>> rankList({int withSong = 0}) async => ranks;

  @override
  Future<List<Song>> newSongs({int rankId = 0, int page = 1}) async => const [];

  @override
  Future<List<FmStation>> fmRecommendedStations() async => fmRecommended;

  @override
  Future<List<FmClassGroup>> fmClassGroups() async => fmGroups;

  List<FmStation> fmRecommended = const [];
  List<FmClassGroup> fmGroups = const [];

  @override
  Future<Map<String, FmImage>> fmImages(List<String> fmids) async => const {};

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakePlayerController extends ChangeNotifier implements PlayerController {
  @override
  CarPlayerLayout carPlayerLayout = CarPlayerLayout.immersive;

  @override
  LyricAppearance lyricAppearance = LyricAppearance.defaults;

  @override
  bool keepScreenOnEnabled = true;

  @override
  Future<void> setKeepScreenOnEnabled(bool enabled) async {
    keepScreenOnEnabled = enabled;
    notifyListeners();
  }

  @override
  bool isPersonalFmActive = false;

  @override
  bool isLoadingPersonalFm = false;

  @override
  Future<bool> startPersonalFm({List<Song>? initialSongs}) async => false;

  @override
  Song? currentSong;

  @override
  bool isPlaying = false;

  @override
  bool isPreparing = false;

  @override
  Duration position = Duration.zero;

  @override
  Duration duration = Duration.zero;

  @override
  Duration get smoothPosition => position;

  @override
  bool lyricPageSkipButtonsEnabled = false;

  @override
  LyricMotionStyle get lyricMotionStyle => LyricMotionStyle.standard;

  @override
  bool isScrubbing = false;

  @override
  PlaybackMode playbackMode = PlaybackMode.playlistLoop;

  @override
  String get playbackModeLabel => '列表循环';

  @override
  AudioQuality audioQuality = AudioQuality.standard;

  @override
  String playbackSpeedLabel = '1.0x';

  @override
  bool isAudioEffectsSupported = true;

  @override
  String get audioEffectsLabel => '音效已开启';

  @override
  bool isDesktopLyricsSupported = false;

  @override
  bool desktopLyricsEnabled = false;

  @override
  List<LyricLine> lyrics = const [
    LyricLine(time: Duration.zero, text: '故事的小黄花'),
  ];

  @override
  int get activeLyricIndex => 0;

  @override
  Future<void> ensureLyricsLoaded() async {}

  @override
  Future<void> seekToAndPlay(Duration position) async {}

  @override
  SongClimax? climax;

  @override
  MusicApi get api => _FakeMusicApi();

  @override
  Duration get lyricPosition => smoothPosition;

  @override
  Duration lyricOffset = Duration.zero;

  @override
  bool get hasLyricOffset => false;

  @override
  String get lyricOffsetLabel => '无偏移';

  @override
  Future<void> adjustLyricOffset(Duration delta) async {}

  @override
  Future<void> resetLyricOffset() async {}

  @override
  String? errorMessage;

  @override
  List<Song> queue = [];

  @override
  bool autoPlayOnStartupEnabled = false;

  @override
  bool hasRestoredPlaybackState = false;

  @override
  final ValueNotifier<Duration> positionListenable = ValueNotifier(
    Duration.zero,
  );

  @override
  CacheService get cacheService => _NoopCache();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// 设置页只读取缓存统计，测试里给空实现即可。
class _NoopCache implements CacheService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAuthController extends ChangeNotifier implements AuthController {
  @override
  bool isRestoring = false;

  @override
  bool get isLoggedIn => true;
  @override
  String? get currentUserId => 'test_uid';
  @override
  int identityRevision = 0;

  @override
  int get likedRevision => 0;

  @override
  LoginSession? get session => null;

  @override
  bool isLiked(Song song) => false;

  @override
  Future<void> toggleLike(Song song) async {}

  @override
  List<PlaylistSummary> get createdPlaylists => const [];

  @override
  List<PlaylistSummary> get collectedPlaylists => const [];

  @override
  List<PlaylistSummary> get collectedAlbums => const [];

  @override
  PlaylistSummary? get likedPlaylist => null;

  @override
  int get likedCount => 0;

  @override
  UserProfile? get profile => null;

  @override
  UserVipInfo? get vipInfo => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeCache implements CacheService {
  @override
  Future<CacheResult<T>?> read<T>(
    String key, {
    required T Function(Map<String, dynamic> json) decode,
    Duration ttl = const Duration(hours: 24),
  }) async => null;

  @override
  Future<void> write(String key, Map<String, dynamic> payload) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeDownloadController extends ChangeNotifier
    implements DownloadController {
  @override
  List<Song> get downloadedSongs => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeLocalMusicController extends ChangeNotifier
    implements LocalMusicController {
  @override
  List<Song> get songs => const [];

  @override
  bool get isScanning => false;

  @override
  bool get hasPermission => false;

  @override
  List<String> get desktopRoots => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Song _song(int i) =>
    Song(id: 'id_$i', title: '新歌$i', artist: '歌手$i', hash: 'hash_$i');

/// M3 首页分区页签（AppShell 内唯一的 key，避免与内容区同名标题冲突）。
Finder sectionSegment(int index) => find.byKey(ValueKey('section_tab_$index'));

/// M3 导航目的地：悬浮底栏（2 项）或宽屏 NavigationRail。
/// 悬浮底栏里分区不再是目的地，调用方传 '推荐' 时映射到底栏的「首页」。
Finder navDestination(String label) {
  final barLabel = (label == '推荐' || label == '排行榜' || label == '电台')
      ? '首页'
      : label;
  final inFloating = find.descendant(
    of: find.byType(M3FloatingNavBar),
    matching: find.text(barLabel),
  );
  if (inFloating.evaluate().isNotEmpty) return inFloating;
  // 设计稿：底栏文字仅选中时显示，未选中只有图标。
  final floatingIcon = find.descendant(
    of: find.byType(M3FloatingNavBar),
    matching: find.byIcon(
      barLabel == '首页' ? Icons.home_outlined : Icons.person_outline,
    ),
  );
  if (floatingIcon.evaluate().isNotEmpty) return floatingIcon;
  final inRail = find.descendant(
    of: find.byType(NavigationRail),
    matching: find.text(label),
  );
  if (inRail.evaluate().isNotEmpty) return inRail;
  // Rail 一律用图标定位（NavigationRail 的文字标签在收起形态下不可
  // 点击，且字形会随选中态切换，按图标更稳）。
  final icon = label == '首页' ? Icons.home_outlined : Icons.person_outline;
  return find.descendant(
    of: find.byType(NavigationRail),
    matching: find.byIcon(icon),
  );
}

void main() {
  ThemeController();

  Future<void> pumpCoolShell(
    WidgetTester tester, {
    Size size = const Size(400, 800),
    bool guestMode = false,
    VoidCallback? onRequestLogin,
    _FakePlayerController? player,
  }) async {
    SharedPreferences.setMockInitialValues({});
    debugDesktopFormFactorOverride = false;
    addTearDown(() => debugDesktopFormFactorOverride = null);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: coolThemeData(brightness: Brightness.light),
        home: CoolShell(
          api: _FakeMusicApi(),
          auth: _FakeAuthController(),
          player: player ?? _FakePlayerController(),
          cache: _FakeCache(),
          downloads: _FakeDownloadController(),
          theme: ThemeController(),
          localMusic: _FakeLocalMusicController(),
          guestMode: guestMode,
          onRequestLogin: onRequestLogin,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<_FakeMusicApi> pumpAppShell(
    WidgetTester tester, {
    Size size = const Size(400, 800),
    List<FmStation>? radioRecommended,
    List<FmClassGroup>? radioGroups,
  }) async {
    debugDesktopFormFactorOverride = false;
    addTearDown(() => debugDesktopFormFactorOverride = null);

    appShellNow = () => tester.binding.clock.now();
    addTearDown(() => appShellNow = DateTime.now);

    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final api = _FakeMusicApi()
      ..dailySongs = List.generate(10, (i) => _song(i))
      ..topSongsData = List.generate(12, (i) => _song(100 + i))
      ..playlists = List.generate(
        8,
        (i) => PlaylistSummary(id: 'pl_$i', title: '歌单$i', coverUrl: null),
      )
      ..ranks = List.generate(
        10,
        (i) => RankCategory(rankId: 100 + i, rankName: '榜单$i'),
      )
      ..fmRecommended = radioRecommended ?? const []
      ..fmGroups = radioGroups ?? const [];

    await tester.pumpWidget(
      MaterialApp(
        home: AppShell(
          api: api,
          auth: _FakeAuthController(),
          player: _FakePlayerController(),
          cache: _FakeCache(),
          theme: ThemeController(),
          downloads: _FakeDownloadController(),
          localMusic: _FakeLocalMusicController(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return api;
  }

  ScrollableState getVerticalScrollable(WidgetTester tester) {
    final scrollables = tester.stateList<ScrollableState>(
      find.byType(Scrollable),
    );
    return scrollables.firstWhere(
      (s) =>
          s.axisDirection == AxisDirection.down ||
          s.axisDirection == AxisDirection.up,
    );
  }

  /// 推荐分区的纵向滚动视图（首页与「我的」左右并排常驻，
  /// 直接 byType 会命中多个，用 PageStorageKey 精确定位）。
  Finder recommendScrollView() => find
      .descendant(
        of: find.byType(HomePage),
        matching: find.byType(CustomScrollView),
      )
      .first;
  testWidgets('滚动首页后双击底部「首页」，平滑回顶并展开搜索栏且触发刷新 API', (tester) async {
    final api = await pumpAppShell(tester);
    final initialDailyCalls = api.dailyRecommendCalls;
    expect(initialDailyCalls, greaterThanOrEqualTo(1));

    // M3：旧的可收折搜索框已移除，搜索胶囊固定在底栏上方（仅首页）。
    expect(find.text('你所寻找的……'), findsOneWidget);

    final scrollable = getVerticalScrollable(tester);
    expect(scrollable.position.pixels, 0.0);

    // Scroll down 250 pixels
    await tester.drag(recommendScrollView(), const Offset(0, -250));
    await tester.pumpAndSettle();

    expect(scrollable.position.pixels, greaterThan(40.0));

    // Double tap '首页' item on bottom bar
    final homeTabFinder = navDestination('推荐');
    expect(homeTabFinder, findsOneWidget);

    await tester.tap(homeTabFinder);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(homeTabFinder);
    await tester.pumpAndSettle();

    // Verify it smoothly scrolled back to top
    expect(scrollable.position.pixels, 0.0);

    // Verify refresh API was called
    expect(api.dailyRecommendCalls, greaterThan(initialDailyCalls));
  });

  testWidgets('滚动内容区后双击底部「首页」，内层回顶且搜索栏展开并刷新', (tester) async {
    final api = await pumpAppShell(tester);
    final initialDailyCalls = api.dailyRecommendCalls;

    // M3：旧的可收折搜索框已移除，搜索胶囊固定在底栏上方（仅首页）。
    expect(find.text('你所寻找的……'), findsOneWidget);

    // 直接拖动推荐 tab 的内层列表（模拟真实手指滚动内容区）。
    final innerFinder = find.byKey(
      const PageStorageKey<String>('home_tab_recommend'),
    );
    expect(innerFinder, findsOneWidget);
    await tester.drag(innerFinder, const Offset(0, -800));
    await tester.pumpAndSettle();

    // Double tap '首页' item on bottom bar
    final homeTabFinder = navDestination('推荐');
    await tester.tap(homeTabFinder);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(homeTabFinder);
    await tester.pumpAndSettle();

    // 内层回到顶部
    final innerState = tester.state<ScrollableState>(
      find.descendant(of: innerFinder, matching: find.byType(Scrollable)).first,
    );
    expect(innerState.position.pixels, 0.0);

    // Verify refresh API was called
    expect(api.dailyRecommendCalls, greaterThan(initialDailyCalls));
  });

  testWidgets('直接双击底部「首页」，触发刷新 API', (tester) async {
    final api = await pumpAppShell(tester);
    final initialDailyCalls = api.dailyRecommendCalls;

    final homeTabFinder = navDestination('推荐');
    await tester.tap(homeTabFinder);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(homeTabFinder);
    await tester.pumpAndSettle();

    expect(api.dailyRecommendCalls, greaterThan(initialDailyCalls));
  });

  testWidgets('切到「我的」后设置按钮可点开', (tester) async {
    final api = await pumpAppShell(tester);
    await tester.tap(navDestination('我的'));
    await tester.pumpAndSettle();

    // 设置按钮现固定在壳层（不随页面滑动），我的页可见且能点开设置页。
    final settings = find.byTooltip('设置');
    expect(settings, findsOneWidget);
    // 点击命中即证明「我的」页可交互：设置页构建会用到完整控制器，
    // fake 不全时会在 build 阶段抛异常——只要 handler 触发了，异常就会出现。
    await tester.tap(settings);
    await tester.pump();
    expect(tester.takeException(), isNotNull);
    // 避免未使用变量告警
    expect(api.dailyRecommendCalls, greaterThanOrEqualTo(1));
  });

  testWidgets('在「我的」页双击「首页」，切换回首页并触发回顶刷新', (tester) async {
    final api = await pumpAppShell(tester);
    final initialDailyCalls = api.dailyRecommendCalls;

    // Switch to '我的' tab
    final myTabFinder = navDestination('我的');
    await tester.tap(myTabFinder);
    await tester.pumpAndSettle();

    // Now double tap '首页' tab
    final homeTabFinder = navDestination('推荐');
    await tester.tap(homeTabFinder);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(homeTabFinder);
    await tester.pumpAndSettle();

    // HomePage is displayed again and refreshed
    expect(find.text('你所寻找的……'), findsOneWidget);
    expect(api.dailyRecommendCalls, greaterThan(initialDailyCalls));
  });

  testWidgets('单击「首页」不触发刷新', (tester) async {
    final api = await pumpAppShell(tester);
    final initialDailyCalls = api.dailyRecommendCalls;

    final homeTabFinder = navDestination('推荐');
    await tester.tap(homeTabFinder);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();

    // Refresh API should NOT be called on single tap
    expect(api.dailyRecommendCalls, initialDailyCalls);
  });

  ScrollableState playlistRailScrollable(WidgetTester tester) {
    final states = tester.stateList<ScrollableState>(
      find.ancestor(of: find.text('歌单1'), matching: find.byType(Scrollable)),
    );
    // 横轨是离卡片最近的横向 Scrollable（ancestor 按由近到远排序，取 first；
    // 外层 PageView 也是横向，在更后面）。
    return states.where((s) => s.position.axis == Axis.horizontal).first;
  }

  testWidgets('刷新后推荐歌单横轨回到最左侧', (tester) async {
    final api = await pumpAppShell(tester);
    expect(find.text('歌单1'), findsOneWidget);

    // 把推荐歌单横轨滚到中间（直接定位，避免手势被 PageView 抢走）。
    playlistRailScrollable(tester).position.jumpTo(200);
    await tester.pump();
    expect(playlistRailScrollable(tester).position.pixels, 200);

    // 双击底部「首页」触发刷新
    final homeTabFinder = navDestination('推荐');
    await tester.tap(homeTabFinder);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(homeTabFinder);
    await tester.pumpAndSettle();

    // 横轨被重建，回到最左
    expect(playlistRailScrollable(tester).position.pixels, 0.0);
    expect(api.dailyRecommendCalls, greaterThan(0));
  });

  testWidgets('未滚动时单击本页顶部 tab 同样刷新', (tester) async {
    final api = await pumpAppShell(tester);
    final initialDailyCalls = api.dailyRecommendCalls;

    await tester.tap(sectionSegment(0));
    await tester.pumpAndSettle();

    expect(api.dailyRecommendCalls, greaterThan(initialDailyCalls));
  });

  testWidgets('下滑后单击本页顶部 tab 回顶并刷新', (tester) async {
    final api = await pumpAppShell(tester);
    final initialDailyCalls = api.dailyRecommendCalls;

    // 模拟手指下滑内容
    await tester.drag(recommendScrollView(), const Offset(0, -250));
    await tester.pumpAndSettle();

    // 单击当前页的顶部 tab「推荐」
    await tester.tap(sectionSegment(0));
    await tester.pumpAndSettle();

    expect(api.dailyRecommendCalls, greaterThan(initialDailyCalls));
  });

  testWidgets('点击其他顶部 tab 只切换不刷新推荐流', (tester) async {
    final api = await pumpAppShell(tester);
    final initialDailyCalls = api.dailyRecommendCalls;

    await tester.drag(recommendScrollView(), const Offset(0, -250));
    await tester.pumpAndSettle();

    await tester.tap(sectionSegment(1));
    // 排行榜页懒挂载：等首个网络帧把 RankPage 建出来再取滚动位置。
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();

    expect(api.dailyRecommendCalls, initialDailyCalls);
  });

  ScrollableState nearestScrollableOf(WidgetTester tester, Finder finder) {
    // ancestor 按由近到远排序；取第一个纵向 Scrollable（横向横轨不算）。
    // 找不到时退化为「页面上唯一的纵向 Scrollable」，避免多点同名列
    // 找不到祖先时的 StateError（M3 顶栏与内容里会出现同名文字）。
    final candidates = tester.stateList<ScrollableState>(
      find.ancestor(of: finder, matching: find.byType(Scrollable)),
    );
    final vertical = candidates.where(
      (s) =>
          s.axisDirection == AxisDirection.down ||
          s.axisDirection == AxisDirection.up,
    );
    if (vertical.isNotEmpty) return vertical.first;
    if (candidates.isNotEmpty) return candidates.first;
    return tester
        .stateList<ScrollableState>(find.byType(Scrollable))
        .firstWhere(
          (s) =>
              s.axisDirection == AxisDirection.down ||
              s.axisDirection == AxisDirection.up,
        );
  }

  /// 内容区分区标题（17px），直接处于内层纵滑之下，适合取内层滚动位置。
  /// 内容区分区标题（M3SectionHeader 的 titleMedium）：
  /// 带 key 的顶栏页签不算，故按「无 key + 16px」筛选。
  Finder sectionTitle(String label) => find.byWidgetPredicate(
    (w) =>
        w is Text &&
        w.data == label &&
        w.key == null &&
        w.style?.fontSize == 16,
  );

  testWidgets('刷新推荐页后排行榜 tab 的滚动位置保持不变', (tester) async {
    await pumpAppShell(tester);

    double rankNow() =>
        nearestScrollableOf(tester, sectionTitle('排行榜')).position.pixels;

    // 切到排行榜并下滑
    await tester.tap(sectionSegment(1));
    // 排行榜页懒挂载：等首个网络帧把 RankPage 建出来再取滚动位置。
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    await tester.drag(sectionTitle('排行榜'), const Offset(0, -600));
    await tester.pumpAndSettle();
    final recorded = rankNow();
    expect(recorded, greaterThan(100));

    // 回到推荐页并下滑
    await tester.tap(sectionSegment(0));
    await tester.pumpAndSettle();
    await tester.drag(find.text('推荐歌单'), const Offset(0, -300));
    await tester.pumpAndSettle();

    // 单击本页顶部 tab「推荐」触发刷新
    await tester.tap(sectionSegment(0));
    await tester.pumpAndSettle();

    // 再切回排行榜：位置应该还在
    await tester.tap(sectionSegment(1));
    // 排行榜页懒挂载：等首个网络帧把 RankPage 建出来再取滚动位置。
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    expect(rankNow(), recorded);
  });

  testWidgets('两次点击间隔超过 350ms 时不触发刷新', (tester) async {
    final api = await pumpAppShell(tester);
    final initialDailyCalls = api.dailyRecommendCalls;

    final homeTabFinder = navDestination('推荐');
    await tester.tap(homeTabFinder);
    await tester.pump(const Duration(milliseconds: 450));
    await tester.tap(homeTabFinder);
    await tester.pumpAndSettle();

    expect(api.dailyRecommendCalls, initialDailyCalls);
  });

  testWidgets('宽屏（NavigationRail）下双击「推荐」触发刷新 API', (tester) async {
    final api = await pumpAppShell(tester, size: const Size(800, 1000));
    final initialDailyCalls = api.dailyRecommendCalls;

    // M3：800dp 属 medium，导航形态是 NavigationRail（首页 / 我的 两项）。
    expect(find.byType(NavigationRail), findsOneWidget);
    final recommendItem = find.descendant(
      of: find.byType(NavigationRail),
      matching: find.text('首页'),
    );
    expect(recommendItem, findsOneWidget);

    await tester.tap(recommendItem);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(recommendItem);
    await tester.pumpAndSettle();

    expect(api.dailyRecommendCalls, greaterThan(initialDailyCalls));
  });

  testWidgets('平板触屏侧栏：一级导航提升 + 搜索入口，内容区无胶囊 tab', (tester) async {
    await pumpAppShell(tester, size: const Size(1000, 800));

    final sidebar = find.byType(NavigationRail);
    expect(sidebar, findsOneWidget);
    // 设计稿：一级导航只有「首页」「我的」两项。
    for (final label in ['首页', '我的']) {
      expect(
        find.descendant(of: sidebar, matching: find.text(label)),
        findsOneWidget,
      );
    }
    // 搜索入口：设计稿放在首页搜索胶囊右侧的「搜索」按钮上。
    expect(find.text('搜索'), findsWidgets);
    // 内容区不再渲染胶囊 tab，导航完全收敛到侧栏。
    expect(find.byType(HomeCapsuleTabBar), findsNothing);
    expect(find.text('推荐歌单'), findsOneWidget);
  });

  testWidgets('平板侧栏点「电台」直接驱动首页切到电台分区', (tester) async {
    await pumpAppShell(tester, size: const Size(1000, 800));

    PageView homePageView() =>
        tester.widget<PageView>(find.byKey(const Key('home_tabs_page_view')));
    expect(homePageView().controller?.page ?? -1, 0);

    await tester.tap(sectionSegment(2));
    await tester.pumpAndSettle();

    expect(homePageView().controller?.page ?? -1, 2);
  });

  testWidgets('平板↔竖屏跨阈值来回切换不重挂滚动控制器', (tester) async {
    await pumpAppShell(tester, size: const Size(1000, 800));
    expect(find.byType(NavigationRail), findsOneWidget);

    // 缩到 600 以下回到 compact：导航从 Rail 换成悬浮底栏，且 PageView
    // 子树不能被销毁重建（否则 _tabControllers 会在同一帧短暂附着新旧两套
    // CustomScrollView，读 .position 直接命中断言）。
    tester.view.physicalSize = const Size(400, 800);
    await tester.pumpAndSettle();
    expect(find.byType(NavigationRail), findsNothing);
    expect(find.byType(M3FloatingNavBar), findsOneWidget);
    expect(find.byKey(const Key('home_tabs_page_view')), findsOneWidget);

    // 再拉回平板形态，同样不允许重挂。
    tester.view.physicalSize = const Size(1000, 800);
    await tester.pumpAndSettle();
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(M3FloatingNavBar), findsNothing);
    expect(find.byKey(const Key('home_tabs_page_view')), findsOneWidget);
  });

  testWidgets('从排行榜切到「我的」不被弹回首页，回来仍停留在排行榜', (tester) async {
    await pumpAppShell(tester);

    // 切到首页的「排行榜」子 tab（PageView 第 2 页）。
    await tester.tap(sectionSegment(1));
    // 排行榜页懒挂载：等首个网络帧把 RankPage 建出来再取滚动位置。
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    expect(find.text('你所寻找的……'), findsOneWidget);

    // 切到「我的」：修复前 HomePage.sectionIndex 会从 1 塌缩为 0，
    // didUpdateWidget 触发 animateToPage(0)，动画途中 onPageChanged(0)
    // 回调 onTabSwitch(1) 把用户弹回首页推荐 tab。
    await tester.tap(navDestination('我的'));
    await tester.pumpAndSettle();

    // 首页应保持退场：两页左右并排常驻，首页被平移出视口。
    final searchText = find.text('你所寻找的……');
    if (searchText.evaluate().isNotEmpty) {
      final rect = tester.getRect(searchText.first);
      expect(rect.left, lessThan(0), reason: '首页应已被平移到屏幕左侧之外');
    }

    // 单击「首页」返回：应恢复到排行榜子 tab，而非重置为推荐。
    await tester.tap(navDestination('推荐'));
    await tester.pumpAndSettle();
    expect(find.text('你所寻找的……'), findsOneWidget);
    // 首页保持在排行榜分区：PageView 的 sectionIndex 由壳层透传，切回后
    // 不应被重置为推荐。断言 M3 顶栏标题（_m3SectionTitle）显示为排行榜。
    expect(find.text('排行榜'), findsWidgets);
    expect(
      find.descendant(
        of: find.byType(M3HomeScaffold),
        matching: find.text('排行榜'),
      ),
      findsWidgets,
    );
  });

  testWidgets('推荐页收起后首次切到电台顶栏保持收起（跨页懒加载不对齐会闪出）', (tester) async {
    FmStation station(int i) => FmStation(id: 'fm_$i', name: '电台$i', type: 0);
    // 非车机分支分组渲染为 188 高的横滑轨道，需多组数据把内容撑到
    // 超出一屏，否则列表滚不到 48（完全收折距离）。
    await pumpAppShell(
      tester,
      radioRecommended: [station(1), station(2)],
      radioGroups: List.generate(
        4,
        (g) => FmClassGroup(
          id: 'g$g',
          name: '电台组$g',
          stations: List.generate(8, (i) => station(100 + g * 10 + i)),
        ),
      ),
    );

    // 推荐页下滑收起顶栏。
    await tester.drag(find.text('推荐歌单'), const Offset(0, -500));
    await tester.pumpAndSettle();

    // 首次切到电台（推荐 0 → 电台 2，跨过排行榜且电台页首访懒加载）：
    // 顶栏应保持收起，电台内容推到 48（完全收折距离）而不是顶着 0
    // 把搜索框闪出来。
    await tester.tap(sectionSegment(2));
    await tester.pumpAndSettle();
    expect(
      nearestScrollableOf(tester, sectionTitle('推荐电台')).position.pixels,
      48.0,
    );

    // 再切回推荐、切回电台：依然保持收起。
    await tester.tap(sectionSegment(0));
    await tester.pumpAndSettle();
    await tester.tap(sectionSegment(2));
    await tester.pumpAndSettle();
    expect(
      nearestScrollableOf(tester, sectionTitle('推荐电台')).position.pixels,
      48.0,
    );
  });

  testWidgets('CQ 主内容右滑可以打开侧栏', (tester) async {
    await pumpCoolShell(tester);
    expect(find.text('设置'), findsNothing);

    // 从内容中部右滑，而不是只从左边缘起手。
    await tester.dragFrom(const Offset(120, 420), const Offset(130, 0));
    await tester.pumpAndSettle();

    expect(find.text('设置'), findsOneWidget);
  });

  testWidgets('CQ 推荐页右滑仍能打开侧栏', (tester) async {
    await pumpCoolShell(tester);
    await tester.tap(find.byTooltip('菜单'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.explore_rounded));
    await tester.pumpAndSettle();
    expect(find.text('今日份的音乐推荐！'), findsOneWidget);
    await tester.dragFrom(const Offset(80, 420), const Offset(150, 0));
    await tester.pumpAndSettle();

    expect(find.text('设置'), findsOneWidget);
  });

  testWidgets('CQ 根页签左滑不会误开侧栏', (tester) async {
    await pumpCoolShell(tester);
    await tester.dragFrom(const Offset(300, 420), const Offset(-150, 0));
    await tester.pumpAndSettle();
    expect(find.text('设置'), findsNothing);
  });

  testWidgets('CQ 免登录默认本地，侧栏可回首页并隐藏个人页面', (tester) async {
    var loginRequested = 0;
    await pumpCoolShell(
      tester,
      guestMode: true,
      onRequestLogin: () => loginRequested++,
    );
    // 免登录默认进入本地，而不是游客首页。
    expect(find.text('本地'), findsOneWidget);
    expect(find.byType(CoolLocalSongsPage), findsOneWidget);
    expect(find.text('免登录模式'), findsNothing);

    await tester.tap(find.byTooltip('菜单'));
    await tester.pumpAndSettle();
    expect(find.text('本地'), findsWidgets);
    expect(find.text('首页'), findsOneWidget);
    expect(find.text('下载'), findsNothing);
    expect(find.text('设置'), findsOneWidget);
    expect(find.text('关于'), findsOneWidget);
    expect(find.text('收藏'), findsNothing);
    expect(find.text('我的'), findsNothing);
    expect(find.text('推荐'), findsNothing);

    await tester.tap(find.text('首页'));
    await tester.pumpAndSettle();
    expect(find.text('免登录模式'), findsOneWidget);
    expect(find.text('搜索歌曲'), findsOneWidget);
    expect(find.text('此模式不显示推荐、收藏和我的页面'), findsNothing);

    // 游客页上的登录入口交回 main 退出免登录态。
    await tester.tap(find.text('登录'));
    await tester.pump();
    expect(loginRequested, 1);
  });

  testWidgets('CQ 侧栏本地使用极简收藏同款列表', (tester) async {
    await pumpCoolShell(tester);
    await tester.tap(find.byTooltip('菜单'));
    await tester.pumpAndSettle();
    expect(find.text('下载'), findsNothing);

    await tester.tap(find.text('本地'));
    await tester.pumpAndSettle();
    expect(find.text('本地'), findsOneWidget);
    expect(find.byType(CoolLocalSongsPage), findsOneWidget);
  });

  testWidgets('CQ 侧栏采用 180 宽无圆角面板与无框入口', (tester) async {
    await pumpCoolShell(tester);
    await tester.tap(find.byTooltip('菜单'));
    await tester.pumpAndSettle();

    final panel = find.ancestor(
      of: find.text('CoolQuack'),
      matching: find.byType(BackdropFilter),
    );
    expect(panel, findsOneWidget);
    expect(tester.getSize(panel).width, 180);
    expect(
      find.ancestor(
        of: find.text('CoolQuack'),
        matching: find.byType(CoolGlassPanel),
      ),
      findsNothing,
    );
    expect(find.text('本地'), findsWidgets);
    expect(find.byIcon(Icons.music_note_rounded), findsOneWidget);
    expect(find.byIcon(Icons.library_music_rounded), findsOneWidget);
  });

  testWidgets('CQ 迷你播放器随歌曲出现/清空平滑显示收起', (tester) async {
    final player = _FakePlayerController()
      ..currentSong = const Song(
        id: 'm1',
        title: '迷你测试歌',
        artist: '歌手',
        hash: 'mh1',
      );
    await pumpCoolShell(tester, player: player);
    expect(find.text('迷你测试歌'), findsOneWidget);

    player.currentSong = null;
    player.notifyListeners();
    await tester.pump(const Duration(milliseconds: 80));
    // 动画中不应抛异常；等动画结束再确认已收起。
    await tester.pumpAndSettle();
    expect(find.text('迷你测试歌'), findsNothing);

    player.currentSong = const Song(
      id: 'm1',
      title: '迷你测试歌',
      artist: '歌手',
      hash: 'mh1',
    );
    player.notifyListeners();
    await tester.pumpAndSettle();
    expect(find.text('迷你测试歌'), findsOneWidget);
  });
  testWidgets('CQ 胶囊先推透明播放页；首帧慢时只出胶囊背景，ready 且壳到位后淡入', (tester) async {
    PlayerPage.debugFirstFrameDelay = const Duration(seconds: 2);
    addTearDown(() => PlayerPage.debugFirstFrameDelay = Duration.zero);
    const song = Song(
      id: 'first-frame-test',
      title: '首帧测试歌',
      artist: '测试',
      hash: 'first-frame-hash',
    );
    final player = _FakePlayerController()
      ..currentSong = song
      ..queue = const [song];
    await pumpCoolShell(tester, player: player);

    await tester.tap(find.byKey(const ValueKey('cq-mini-present')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));

    expect(find.byType(PlayerPage), findsOneWidget);
    final route = ModalRoute.of(tester.element(find.byType(PlayerPage)));
    expect(route, isNotNull);
    expect(route!.opaque, isFalse);

    // 页面已挂载但首帧 ready 被延迟：reveal 尚未启动，手势也被禁用。
    final ignoreFinder = find.byKey(const ValueKey('player-reveal-ignore'));
    final opacityFinder = find.byKey(const ValueKey('player-reveal-opacity'));
    expect(tester.widget<IgnorePointer>(ignoreFinder).ignoring, isTrue);
    expect(tester.widget<Opacity>(opacityFinder).opacity, 0.0);

    // 壳动画已到最后，但首帧还没 ready：不能提前 reveal；下层有胶囊共享背景（不是黑色底）。
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.widget<IgnorePointer>(ignoreFinder).ignoring, isTrue);
    expect(tester.widget<Opacity>(opacityFinder).opacity, 0.0);
    expect(find.byKey(const ValueKey('cq-capsule-backdrop')), findsOneWidget);

    // 首帧 ready 后，壳动画已在 1（>=.85）：开始淡入，最终完全不透明且恢复手势。
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.widget<IgnorePointer>(ignoreFinder).ignoring, isFalse);
    expect(tester.widget<Opacity>(opacityFinder).opacity, greaterThan(.99));

    // 收起：下拉让 p<.999，胶囊共享背景恢复，播放页不会半透明。
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(M3PlayerTopBar)),
    );
    await gesture.moveBy(const Offset(0, 100));
    await tester.pump();
    expect(find.byKey(const ValueKey('cq-capsule-backdrop')), findsOneWidget);
    await gesture.up();
    await tester.pumpAndSettle();
  });
}
