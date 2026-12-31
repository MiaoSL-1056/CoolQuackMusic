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
import 'package:coolquack_music/ui/widgets/home_song_row.dart';

class _FakeMusicApi implements MusicApi {
  List<Song> dailySongs = const [];
  List<Song> topSongsData = const [];
  List<PlaylistSummary> playlists = const [];

  @override
  Future<DailyRecommend> dailyRecommend() async =>
      DailyRecommend(title: '每日推荐', songs: dailySongs);

  @override
  Future<List<PlaylistSummary>> recommendedPlaylists({
    int categoryId = 0,
    int page = 1,
  }) async => playlists;

  @override
  Future<List<Song>> topSongs({int type = 21608, int page = 1}) async =>
      topSongsData;

  @override
  Future<List<RecommendedSongCard>> recommendedSongCards() async => const [];

  @override
  Future<List<RankCategory>> rankList({int withSong = 0}) async => const [];

  @override
  Future<List<Song>> newSongs({int rankId = 0, int page = 1}) async => const [];

  @override
  Future<List<FmStation>> fmRecommendedStations() async => const [];

  @override
  Future<List<FmClassGroup>> fmClassGroups() async => const [];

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
  String? get errorMessage => null;
  @override
  bool get isPreparing => false;
  @override
  bool autoPlayOnStartupEnabled = false;
  @override
  bool hasRestoredPlaybackState = false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAuthController extends ChangeNotifier implements AuthController {
  @override
  bool isRestoring = false;
  @override
  bool isLiked(Song song) => false;
  @override
  Future<void> toggleLike(Song song) async {}
  @override
  bool get isLoggedIn => true;
  @override
  String? get currentUserId => 'test_uid';
  @override
  int identityRevision = 0;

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
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeLocalMusicController extends ChangeNotifier
    implements LocalMusicController {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Song _song(int i) =>
    Song(id: 'id_$i', title: '歌曲_$i', artist: '歌手_$i', hash: 'hash_$i');

void main() {
  ThemeController();

  testWidgets('桌面宽窗：推荐 tab 首屏不全量构建歌曲行，滚动到底尾部分区懒构建且可见', (tester) async {
    debugDesktopFormFactorOverride = true;
    addTearDown(() => debugDesktopFormFactorOverride = null);

    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const songCount = 120;
    final api = _FakeMusicApi()
      ..dailySongs = List.generate(songCount, _song)
      ..topSongsData = List.generate(10, (i) => _song(1000 + i))
      ..playlists = List.generate(
        6,
        (i) => PlaylistSummary(id: 'pl_$i', title: '歌单$i', coverUrl: null),
      );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HomePage(
            api: api,
            auth: _FakeAuthController(),
            player: _FakePlayerController(),
            cache: _FakeCache(),
            theme: ThemeController(),
            downloads: _FakeDownloadController(),
            localMusic: _FakeLocalMusicController(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final recommendTabScrollable = find
        .descendant(
          of: find.byKey(const PageStorageKey<String>('home_tab_recommend')),
          matching: find.byType(Scrollable),
        )
        .first;
    int builtRows() =>
        tester.widgetList<HomeSongRow>(find.byType(HomeSongRow)).length;

    expect(builtRows(), lessThan(songCount));

    await tester.scrollUntilVisible(
      find.text('歌单5'),
      300,
      scrollable: recommendTabScrollable,
    );
    await tester.scrollUntilVisible(
      find.text('歌曲_1009'),
      300,
      scrollable: recommendTabScrollable,
    );
    await tester.pumpAndSettle();

    expect(find.text('歌曲_1009'), findsOneWidget);
  });
}
