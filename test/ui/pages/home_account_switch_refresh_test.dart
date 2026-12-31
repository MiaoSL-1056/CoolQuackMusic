import 'dart:async';

import 'package:flutter/material.dart';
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
import 'package:coolquack_music/ui/pages/home_page.dart';

Song _song(String tag) =>
    Song(id: 'id_$tag', title: tag, artist: '歌手_$tag', hash: 'hash_$tag');

class _TaggedApi implements MusicApi {
  String tag = 'A';

  int dailyCalls = 0;
  int personalFmCalls = 0;

  Completer<void>? dailyGate;

  @override
  Future<DailyRecommend> dailyRecommend() async {
    dailyCalls++;
    final gate = dailyGate;
    if (gate != null) await gate.future;
    return DailyRecommend(title: '每日推荐', songs: [_song('$tag-daily')]);
  }

  @override
  Future<List<PlaylistSummary>> recommendedPlaylists({
    int categoryId = 0,
    int page = 1,
  }) async => const [];

  @override
  Future<List<Song>> topSongs({int type = 21608, int page = 1}) async =>
      const [];

  @override
  Future<List<RecommendedSongCard>> recommendedSongCards() async => [
    RecommendedSongCard(
      cardId: 1,
      title: '$tag-daily',
      songs: [_song('$tag-daily')],
    ),
  ];

  @override
  Future<List<Song>> personalFm({
    String? hash,
    String? songId,
    int? playtime,
    bool isOverplay = false,
  }) async {
    personalFmCalls++;
    return [_song('$tag-fm')];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RecordingCache implements CacheService {
  final List<String> readKeys = <String>[];
  final List<String> writeKeys = <String>[];
  final List<String> removedKeys = <String>[];

  @override
  Future<CacheResult<T>?> read<T>(
    String key, {
    required T Function(Map<String, dynamic> json) decode,
    Duration ttl = const Duration(hours: 24),
  }) async {
    readKeys.add(key);
    return null;
  }

  @override
  Future<void> write(String key, Map<String, dynamic> payload) async {
    writeKeys.add(key);
  }

  @override
  Future<void> remove(String key) async {
    removedKeys.add(key);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SwitchableAuth extends ChangeNotifier implements AuthController {
  _SwitchableAuth(this._uid);

  String? _uid;

  @override
  String? get currentUserId => _uid;

  @override
  bool get isLoggedIn => _uid != null;

  @override
  int identityRevision = 0;

  @override
  bool isRestoring = false;

  @override
  bool isLiked(Song song) => false;

  @override
  Future<void> toggleLike(Song song) async {}

  @override
  int get likedCount => 0;

  @override
  UserProfile? get profile => null;

  @override
  UserVipInfo? get vipInfo => null;

  void switchTo(String? uid) {
    _uid = uid;
    identityRevision++;
    notifyListeners();
  }

  void rollbackTo(String? uid) {
    _uid = uid;
    identityRevision++;
    notifyListeners();
  }

  void notifySameAccount() => notifyListeners();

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
  List<Song> queue = const [];

  @override
  final ValueNotifier<Duration> positionListenable = ValueNotifier(
    Duration.zero,
  );
  @override
  Duration get duration => Duration.zero;
  @override
  Duration get position => Duration.zero;
  @override
  String? errorMessage;
  @override
  bool get isPreparing => false;
  @override
  bool autoPlayOnStartupEnabled = false;
  @override
  bool hasRestoredPlaybackState = false;

  @override
  Future<void> togglePlay() async {
    isPlaying = !isPlaying;
    notifyListeners();
  }

  @override
  void resetPersonalFmForAccountSwitch() {
    isPersonalFmActive = false;
    isLoadingPersonalFm = false;
    notifyListeners();
  }

  @override
  Future<void> playSong(
    Song song, {
    List<Song>? queue,
    bool isRetry = false,
    Duration? initialPosition,
    bool preserveClimax = false,
    bool preservePersonalFmSession = false,
    bool userInitiated = true,
    int? expectedIntent,
  }) async {
    currentSong = song;
    if (queue != null) this.queue = queue;
    isPlaying = true;
    notifyListeners();
  }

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

void main() {
  ThemeController();

  Future<void> pumpHome(
    WidgetTester tester, {
    required MusicApi api,
    required AuthController auth,
    required CacheService cache,
    PlayerController? player,
  }) async {
    debugDesktopFormFactorOverride = false;
    addTearDown(() => debugDesktopFormFactorOverride = null);
    tester.view.physicalSize = const Size(400, 1100);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HomePage(
            api: api,
            auth: auth,
            player: player ?? _FakePlayerController(),
            cache: cache,
            theme: ThemeController(),
            downloads: _FakeDownloadController(),
            localMusic: _FakeLocalMusicController(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('切号后首页与「猜你喜欢」预览都按新账号重取，旧缓存先被清掉', (tester) async {
    final api = _TaggedApi();
    final auth = _SwitchableAuth('1001');
    final cache = _RecordingCache();
    addTearDown(auth.dispose);

    await pumpHome(tester, api: api, auth: auth, cache: cache);

    expect(api.dailyCalls, 1);
    expect(api.personalFmCalls, 1);
    expect(find.text('A-fm'), findsOneWidget, reason: '卡片应展示 A 的预览歌');
    expect(cache.writeKeys, contains(CacheService.homeCacheKey));

    api.tag = 'B';
    auth.switchTo('1002');
    await tester.pumpAndSettle();

    expect(
      api.dailyCalls,
      2,
      reason:
          '切号后首页必须重新拉取（loadIfNeverLoaded 在已有 _future 时是 no-op，'
          '正是「切号后首页不刷新」的根因）',
    );
    expect(api.personalFmCalls, 2, reason: '「猜你喜欢」预览属于上一个账号，必须为新账号重取');
    expect(find.text('B-fm'), findsOneWidget);
    expect(find.text('A-fm'), findsNothing, reason: '旧账号的预览歌不得留在新账号的卡片上');
    expect(
      cache.removedKeys,
      contains(CacheService.homeCacheKey),
      reason:
          '首页缓存是单槽：换人必须先删，否则冷启动会把上一个账号的'
          '个性化推荐读出来上屏',
    );
  });

  testWidgets('同一账号的普通通知（点赞/资料刷新）不触发首页重拉', (tester) async {
    final api = _TaggedApi();
    final auth = _SwitchableAuth('1001');
    final cache = _RecordingCache();
    addTearDown(auth.dispose);

    await pumpHome(tester, api: api, auth: auth, cache: cache);
    expect(api.dailyCalls, 1);
    expect(api.personalFmCalls, 1);

    auth.notifySameAccount();
    auth.notifySameAccount();
    await tester.pumpAndSettle();

    expect(api.dailyCalls, 1, reason: '身份没变就不能重拉首页');
    expect(api.personalFmCalls, 1, reason: '预览批次也不能被重复预取');
  });

  testWidgets('内存缓存属于别的账号时：新实例首帧也不许画出它的数据', (tester) async {
    final api = _TaggedApi();
    final cache = _RecordingCache();

    final authA = _SwitchableAuth('1001');
    addTearDown(authA.dispose);
    await pumpHome(tester, api: api, auth: authA, cache: cache);
    expect(find.text('A-daily'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    api.tag = 'B';

    api.dailyGate = Completer<void>();
    final authB = _SwitchableAuth('1002');
    addTearDown(authB.dispose);
    debugDesktopFormFactorOverride = false;
    addTearDown(() => debugDesktopFormFactorOverride = null);
    tester.view.physicalSize = const Size(400, 1100);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HomePage(
            key: const ValueKey('home-b'),
            api: api,
            auth: authB,
            player: _FakePlayerController(),
            cache: cache,
            theme: ThemeController(),
            downloads: _FakeDownloadController(),
            localMusic: _FakeLocalMusicController(),
          ),
        ),
      ),
    );

    await tester.pump();
    expect(
      find.text('A-daily'),
      findsNothing,
      reason: 'build 里不能绕过归属校验直接读静态 _cachedData',
    );

    api.dailyGate!.complete();
    api.dailyGate = null;
    await tester.pumpAndSettle();
    expect(find.text('B-daily'), findsOneWidget);
    expect(find.text('A-daily'), findsNothing);
  });

  testWidgets('私人 FM 在播时切号：会话退出，新账号预览照常预取', (tester) async {
    final api = _TaggedApi();
    final auth = _SwitchableAuth('1001');
    final cache = _RecordingCache();
    addTearDown(auth.dispose);
    final player = _FakePlayerController()..isPersonalFmActive = true;

    await pumpHome(tester, api: api, auth: auth, cache: cache, player: player);

    expect(api.personalFmCalls, 0);

    auth.switchTo('1002');
    await tester.pumpAndSettle();

    expect(
      player.isPersonalFmActive,
      isFalse,
      reason: '切号必须退出上一个账号的 FM 会话（否则会用新账号续拉旧队列）',
    );
    expect(api.personalFmCalls, 1, reason: '会话退出后，新账号的「猜你喜欢」预览要能正常预取');
  });

  testWidgets('切号失败回滚（userId 不变、修订号+1）也会重新同步首页', (tester) async {
    final api = _TaggedApi();
    final auth = _SwitchableAuth('1001');
    final cache = _RecordingCache();
    addTearDown(auth.dispose);

    await pumpHome(tester, api: api, auth: auth, cache: cache);
    expect(api.dailyCalls, 1);
    expect(api.personalFmCalls, 1);

    auth.rollbackTo('1001');
    await tester.pumpAndSettle();

    expect(api.dailyCalls, 2, reason: '回滚后必须重新同步回原账号');
    expect(api.personalFmCalls, 2);
  });

  testWidgets('登出（身份变空）清掉上一个账号的猜你喜欢预览', (tester) async {
    final api = _TaggedApi();
    final auth = _SwitchableAuth('1001');
    final cache = _RecordingCache();
    addTearDown(auth.dispose);

    await pumpHome(tester, api: api, auth: auth, cache: cache);
    expect(find.text('A-fm'), findsOneWidget);

    auth.switchTo(null);
    await tester.pumpAndSettle();

    expect(find.text('A-fm'), findsNothing, reason: '登出后不得把上一个账号的口味留在首页卡片上');
  });
}
