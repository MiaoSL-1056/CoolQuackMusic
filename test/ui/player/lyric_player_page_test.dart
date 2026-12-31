import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:coolquack_music/controllers/auth_controller.dart';
import 'package:coolquack_music/controllers/player_controller.dart';
import 'package:coolquack_music/models/music_models.dart';
import 'package:coolquack_music/ui/form_factor.dart';
import 'package:coolquack_music/ui/player/lyric_bottom_bar.dart';
import 'package:coolquack_music/ui/player/lyric_views.dart';
import 'package:coolquack_music/ui/player/mobile_lyric_list.dart';
import 'package:coolquack_music/ui/player/player_comment_button.dart';
import 'package:coolquack_music/ui/player/apple_lyrics_adapter.dart';

class _FakePlayerController extends ChangeNotifier implements PlayerController {
  @override
  Song? currentSong;

  @override
  LyricAppearance lyricAppearance = LyricAppearance.defaults;
  @override
  bool isPersonalFmActive = false;

  @override
  bool isLoadingPersonalFm = false;

  @override
  LyricMotionStyle lyricMotionStyle = LyricMotionStyle.standard;

  @override
  Future<bool> startPersonalFm({List<Song>? initialSongs}) async => false;

  _FakePlayerController({bool initialIsPlaying = true})
    : _isPlaying = initialIsPlaying;

  bool _isPlaying;

  @override
  bool get isPlaying => _isPlaying;

  @override
  bool get isScrubbing => false;

  @override
  bool get isPreparing => false;

  @override
  Duration get smoothPosition => Duration.zero;

  @override
  Duration get position => Duration.zero;

  @override
  List<LyricLine> lyrics = [];

  @override
  int activeLyricIndex = 0;

  final ValueNotifier<Duration> _posNotifier = ValueNotifier(Duration.zero);

  @override
  ValueNotifier<Duration> get positionListenable => _posNotifier;

  @override
  Future<void> ensureLyricsLoaded() async {}

  @override
  bool lyricPageSkipButtonsEnabled = false;

  @override
  Future<void> togglePlay() async {
    _isPlaying = !_isPlaying;
    notifyListeners();
  }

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
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAuthController extends ChangeNotifier implements AuthController {
  final Set<String> _likedHashes = {};

  @override
  bool isLiked(Song song) => _likedHashes.contains(song.hash);

  @override
  Future<void> toggleLike(Song song) async {
    if (_likedHashes.contains(song.hash)) {
      _likedHashes.remove(song.hash);
    } else {
      _likedHashes.add(song.hash);
    }
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    debugDesktopFormFactorOverride = false;
  });

  tearDown(() {
    debugDesktopFormFactorOverride = null;
  });

  final testLyrics = [
    const LyricLine(
      time: Duration(seconds: 0),
      text: 'Hello world',
      translation: '你好世界',
    ),
    const LyricLine(
      time: Duration(seconds: 4),
      text: 'Sing a song',
      translation: '唱一首歌',
      romanization: 'chang yi shou ge',
    ),
  ];

  const testSong = Song(
    id: 's_test',
    hash: 'h_test',
    title: 'Test Song',
    artist: 'Test Artist',
    source: SongSource.kugou,
  );

  testWidgets('LyricPlayerPage renders empty state when lyrics are empty', (
    tester,
  ) async {
    final player = _FakePlayerController();
    player.lyrics = [];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LyricPlayerPage(
            player: player,
            song: testSong,
            isPageVisible: true,
          ),
        ),
      ),
    );

    expect(find.text('暂无歌词'), findsOneWidget);

    expect(find.text('Test Song'), findsOneWidget);
    expect(find.text('Test Artist'), findsOneWidget);
    expect(find.byType(LyricBottomBar), findsNothing);
  });

  testWidgets(
    'LyricPlayerPage renders MobileLyricList and LyricBottomBar when lyrics exist',
    (tester) async {
      final player = _FakePlayerController();
      player.lyrics = testLyrics;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 380,
              height: 700,
              child: LyricPlayerPage(
                player: player,
                song: testSong,
                isPageVisible: true,
              ),
            ),
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Test Song'), findsOneWidget);
      expect(find.text('Test Artist'), findsOneWidget);
      expect(find.byType(MobileLyricList), findsOneWidget);
      expect(find.byType(LyricBottomBar), findsOneWidget);
      expect(find.byType(PlayerCommentButton), findsOneWidget);

      expect(find.text('Hello world'), findsOneWidget);
      expect(find.text('你好世界'), findsOneWidget);

      expect(find.text('词'), findsOneWidget);
      expect(find.text('译'), findsOneWidget);
      expect(find.text('音'), findsOneWidget);

      await tester.tap(find.text('译'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('你好世界'), findsNothing);
    },
  );

  testWidgets('LyricPlayerPage 灵动样式改用 Apple 歌词组件，标准样式仍用 MobileLyricList', (
    tester,
  ) async {
    final player = _FakePlayerController();
    player.lyrics = testLyrics;
    player.lyricMotionStyle = LyricMotionStyle.lively;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 380,
            height: 700,
            child: LyricPlayerPage(
              player: player,
              song: testSong,
              isPageVisible: true,
            ),
          ),
        ),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byType(CoolQuackAppleLyrics), findsOneWidget);
    expect(find.byType(MobileLyricList), findsNothing);
    expect(find.byType(LyricBottomBar), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets(
    'LyricPlayerPage header supports onArtistTap and renders favorite button when auth provided',
    (tester) async {
      final player = _FakePlayerController();
      player.lyrics = testLyrics;
      final auth = _FakeAuthController();

      Song? tappedSong;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 380,
              height: 700,
              child: LyricPlayerPage(
                player: player,
                song: testSong,
                isPageVisible: true,
                auth: auth,
                onArtistTap: (song) => tappedSong = song,
              ),
            ),
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      await tester.tap(find.text('Test Artist'));
      await tester.pump();
      expect(tappedSong, equals(testSong));

      expect(find.byIcon(Icons.favorite_border_rounded), findsOneWidget);
      await tester.tap(find.byIcon(Icons.favorite_border_rounded));
      await tester.pump();
      expect(find.byIcon(Icons.favorite_rounded), findsOneWidget);
    },
  );
}
