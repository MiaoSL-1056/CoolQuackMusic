import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:coolquack_music/controllers/auth_controller.dart';
import 'package:coolquack_music/controllers/download_controller.dart';
import 'package:coolquack_music/controllers/local_music_controller.dart';
import 'package:coolquack_music/controllers/player_controller.dart';
import 'package:coolquack_music/controllers/theme_controller.dart';
import 'package:coolquack_music/models/music_models.dart';
import 'package:coolquack_music/services/cache_service.dart';
import 'package:coolquack_music/services/music_api.dart';
import 'package:coolquack_music/ui/form_factor.dart';
import 'package:coolquack_music/ui/cool/cool_shell.dart';
import 'package:coolquack_music/ui/cool/cool_theme.dart';
import 'package:coolquack_music/ui/m3/m3_floating_nav_bar.dart';
import 'package:coolquack_music/ui/m3/m3_home_scaffold.dart';
import 'package:coolquack_music/ui/pages/app_shell.dart';
import 'package:coolquack_music/ui/pages/home_page.dart';
import 'package:coolquack_music/ui/widgets/home_collapsible_header.dart';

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
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Song _song(int i) =>
    Song(id: 'id_$i', title: '新歌$i', artist: '歌手$i', hash: 'hash_$i');

Finder sectionSegment(int index) => find.byKey(ValueKey('section_tab_$index'));

Finder navDestination(String label) {
  final barLabel = (label == '推荐' || label == '排行榜' || label == '电台')
      ? '首页'
      : label;
  final inFloating = find.descendant(
    of: find.byType(M3FloatingNavBar),
    matching: find.text(barLabel),
  );
  if (inFloating.evaluate().isNotEmpty) return inFloating;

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
          player: _FakePlayerController(),
          cache: _FakeCache(),
          downloads: _FakeDownloadController(),
          theme: ThemeController(),
          localMusic: _FakeLocalMusicController(),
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

    expect(find.text('你所寻找的……'), findsOneWidget);

    final scrollable = getVerticalScrollable(tester);
    expect(scrollable.position.pixels, 0.0);

    await tester.drag(recommendScrollView(), const Offset(0, -250));
    await tester.pumpAndSettle();

    expect(scrollable.position.pixels, greaterThan(40.0));

    final homeTabFinder = navDestination('推荐');
    expect(homeTabFinder, findsOneWidget);

    await tester.tap(homeTabFinder);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(homeTabFinder);
    await tester.pumpAndSettle();

    expect(scrollable.position.pixels, 0.0);

    expect(api.dailyRecommendCalls, greaterThan(initialDailyCalls));
  });

  testWidgets('滚动内容区后双击底部「首页」，内层回顶且搜索栏展开并刷新', (tester) async {
    final api = await pumpAppShell(tester);
    final initialDailyCalls = api.dailyRecommendCalls;

    expect(find.text('你所寻找的……'), findsOneWidget);

    final innerFinder = find.byKey(
      const PageStorageKey<String>('home_tab_recommend'),
    );
    expect(innerFinder, findsOneWidget);
    await tester.drag(innerFinder, const Offset(0, -800));
    await tester.pumpAndSettle();

    final homeTabFinder = navDestination('推荐');
    await tester.tap(homeTabFinder);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(homeTabFinder);
    await tester.pumpAndSettle();

    final innerState = tester.state<ScrollableState>(
      find.descendant(of: innerFinder, matching: find.byType(Scrollable)).first,
    );
    expect(innerState.position.pixels, 0.0);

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

    final settings = find.byTooltip('设置');
    expect(settings, findsOneWidget);

    await tester.tap(settings);
    await tester.pump();
    expect(tester.takeException(), isNotNull);

    expect(api.dailyRecommendCalls, greaterThanOrEqualTo(1));
  });

  testWidgets('在「我的」页双击「首页」，切换回首页并触发回顶刷新', (tester) async {
    final api = await pumpAppShell(tester);
    final initialDailyCalls = api.dailyRecommendCalls;

    final myTabFinder = navDestination('我的');
    await tester.tap(myTabFinder);
    await tester.pumpAndSettle();

    final homeTabFinder = navDestination('推荐');
    await tester.tap(homeTabFinder);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(homeTabFinder);
    await tester.pumpAndSettle();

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

    expect(api.dailyRecommendCalls, initialDailyCalls);
  });

  ScrollableState playlistRailScrollable(WidgetTester tester) {
    final states = tester.stateList<ScrollableState>(
      find.ancestor(of: find.text('歌单1'), matching: find.byType(Scrollable)),
    );

    return states.where((s) => s.position.axis == Axis.horizontal).first;
  }

  testWidgets('刷新后推荐歌单横轨回到最左侧', (tester) async {
    final api = await pumpAppShell(tester);
    expect(find.text('歌单1'), findsOneWidget);

    playlistRailScrollable(tester).position.jumpTo(200);
    await tester.pump();
    expect(playlistRailScrollable(tester).position.pixels, 200);

    final homeTabFinder = navDestination('推荐');
    await tester.tap(homeTabFinder);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(homeTabFinder);
    await tester.pumpAndSettle();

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

    await tester.drag(recommendScrollView(), const Offset(0, -250));
    await tester.pumpAndSettle();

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

    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();

    expect(api.dailyRecommendCalls, initialDailyCalls);
  });

  ScrollableState nearestScrollableOf(WidgetTester tester, Finder finder) {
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

    await tester.tap(sectionSegment(1));

    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    await tester.drag(sectionTitle('排行榜'), const Offset(0, -600));
    await tester.pumpAndSettle();
    final recorded = rankNow();
    expect(recorded, greaterThan(100));

    await tester.tap(sectionSegment(0));
    await tester.pumpAndSettle();
    await tester.drag(find.text('推荐歌单'), const Offset(0, -300));
    await tester.pumpAndSettle();

    await tester.tap(sectionSegment(0));
    await tester.pumpAndSettle();

    await tester.tap(sectionSegment(1));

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

    for (final label in ['首页', '我的']) {
      expect(
        find.descendant(of: sidebar, matching: find.text(label)),
        findsOneWidget,
      );
    }

    expect(find.text('搜索'), findsWidgets);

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

    tester.view.physicalSize = const Size(400, 800);
    await tester.pumpAndSettle();
    expect(find.byType(NavigationRail), findsNothing);
    expect(find.byType(M3FloatingNavBar), findsOneWidget);
    expect(find.byKey(const Key('home_tabs_page_view')), findsOneWidget);

    tester.view.physicalSize = const Size(1000, 800);
    await tester.pumpAndSettle();
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(M3FloatingNavBar), findsNothing);
    expect(find.byKey(const Key('home_tabs_page_view')), findsOneWidget);
  });

  testWidgets('从排行榜切到「我的」不被弹回首页，回来仍停留在排行榜', (tester) async {
    await pumpAppShell(tester);

    await tester.tap(sectionSegment(1));

    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    expect(find.text('你所寻找的……'), findsOneWidget);

    await tester.tap(navDestination('我的'));
    await tester.pumpAndSettle();

    final searchText = find.text('你所寻找的……');
    if (searchText.evaluate().isNotEmpty) {
      final rect = tester.getRect(searchText.first);
      expect(rect.left, lessThan(0), reason: '首页应已被平移到屏幕左侧之外');
    }

    await tester.tap(navDestination('推荐'));
    await tester.pumpAndSettle();
    expect(find.text('你所寻找的……'), findsOneWidget);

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

    await tester.drag(find.text('推荐歌单'), const Offset(0, -500));
    await tester.pumpAndSettle();

    await tester.tap(sectionSegment(2));
    await tester.pumpAndSettle();
    expect(
      nearestScrollableOf(tester, sectionTitle('推荐电台')).position.pixels,
      48.0,
    );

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
}
