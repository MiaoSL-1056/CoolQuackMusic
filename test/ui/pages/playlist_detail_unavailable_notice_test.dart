import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:coolquack_music/controllers/auth_controller.dart';
import 'package:coolquack_music/controllers/download_controller.dart';
import 'package:coolquack_music/controllers/player_controller.dart';
import 'package:coolquack_music/controllers/theme_controller.dart';
import 'package:coolquack_music/models/music_models.dart';
import 'package:coolquack_music/services/music_api.dart';
import 'package:coolquack_music/ui/form_factor.dart';
import 'package:coolquack_music/ui/pages/playlist_detail_page.dart';

List<Song> _playableSongs(int count) => List.generate(
  count,
  (index) => Song(
    id: 'song_$index',
    title: '歌曲$index',
    artist: '歌手',
    hash: 'hash_$index',
  ),
);

class _FakeMusicApi implements MusicApi {
  _FakeMusicApi({required this.songCount, required this.unavailableCount});

  final int songCount;
  final int unavailableCount;
  late final List<Song> playable = _playableSongs(songCount - unavailableCount);

  @override
  Future<SongPage> playlistSongPage(
    String id, {
    int page = 1,
    int pageSize = 80,
    bool includeShieldedMeta = false,
    String? listId,
  }) async {
    final start = (page - 1) * pageSize;
    final songs = playable.skip(start).take(pageSize).toList();
    return SongPage(
      songs: songs,
      rawItemCount: page == 1 ? pageSize : songs.length,
    );
  }

  @override
  Future<SongPage> playlistSongsPageAll(
    String id, {
    bool includeShieldedMeta = false,
    String? listId,
  }) async {
    return SongPage(songs: playable, rawItemCount: songCount);
  }

  @override
  Future<PlaylistSummary> playlistInfo(String id) async {
    return PlaylistSummary(id: id, title: '发生喜欢的音乐', songCount: songCount);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakePlayerController extends ChangeNotifier implements PlayerController {
  @override
  bool showUnavailableSongs = false;

  @override
  bool isPersonalFmActive = false;

  @override
  bool isLoadingPersonalFm = false;

  @override
  Future<bool> startPersonalFm({List<Song>? initialSongs}) async => false;

  @override
  Song? currentSong;

  @override
  List<Song> queue = [];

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
  DownloadController? downloadController;

  @override
  final ValueNotifier<Duration> positionListenable = ValueNotifier<Duration>(
    Duration.zero,
  );

  @override
  Future<void> togglePlay() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAuthController extends ChangeNotifier implements AuthController {
  @override
  PlaylistSummary? findUserPlaylist(PlaylistSummary playlist) => null;

  @override
  bool isPlaylistInLibrary(PlaylistSummary playlist) => false;

  @override
  bool canEditPlaylist(PlaylistSummary playlist) => false;

  @override
  bool isLiked(Song song) => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  const playlist = PlaylistSummary(
    id: 'pl_liked',
    title: '发生喜欢的音乐',
    songCount: 530,
  );

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    debugDesktopFormFactorOverride = false;
    ThemeController();
  });

  tearDown(() {
    debugDesktopFormFactorOverride = null;
  });

  Future<void> pumpPage(WidgetTester tester, _FakeMusicApi api) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PlaylistDetailPage(
            api: api,
            auth: _FakeAuthController(),
            player: _FakePlayerController(),
            playlist: playlist,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  testWidgets('530 首元信息 / 514 首可播放：列表上方解释 16 首已下架', (tester) async {
    await pumpPage(tester, _FakeMusicApi(songCount: 530, unavailableCount: 16));

    expect(find.text('514 首歌曲'), findsOneWidget);
    expect(find.text('16 首歌曲已下架或暂无版权，未在列表中显示'), findsOneWidget);

    expect(find.textContaining('530 首'), findsNothing);
  });

  testWidgets('count 与可播放条数相等时不出现多余提示', (tester) async {
    await pumpPage(tester, _FakeMusicApi(songCount: 514, unavailableCount: 0));

    expect(find.text('514 首歌曲'), findsOneWidget);
    expect(find.textContaining('已下架或暂无版权'), findsNothing);
  });
}
