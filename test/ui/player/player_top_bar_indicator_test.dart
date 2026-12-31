import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:coolquack_music/controllers/auth_controller.dart';
import 'package:coolquack_music/controllers/player_controller.dart';
import 'package:coolquack_music/controllers/theme_controller.dart';
import 'package:coolquack_music/models/music_models.dart';
import 'package:coolquack_music/ui/form_factor.dart';
import 'package:coolquack_music/ui/pages/player_page.dart';
import 'package:coolquack_music/ui/player/lyric_views.dart';
import 'package:coolquack_music/ui/player/immersive_car_player.dart';
import 'package:coolquack_music/ui/player/poster_player.dart';

class _FakePlayerController extends ChangeNotifier implements PlayerController {
  @override
  CarPlayerLayout carPlayerLayout = CarPlayerLayout.immersive;

  @override
  LyricAppearance lyricAppearance = LyricAppearance.defaults;
  @override
  bool isPersonalFmActive = false;

  @override
  bool isLoadingPersonalFm = false;

  @override
  Future<bool> startPersonalFm({List<Song>? initialSongs}) async => false;

  @override
  bool keepScreenOnEnabled = true;

  @override
  Future<void> setKeepScreenOnEnabled(bool enabled) async {
    keepScreenOnEnabled = enabled;
    notifyListeners();
  }

  @override
  Song? currentSong = const Song(
    id: '1',
    title: '测试歌曲',
    artist: '测试歌手',
    hash: 'hash-1',
    source: SongSource.kugou,
  );

  @override
  List<Song> queue = const [
    Song(
      id: '1',
      title: '测试歌曲',
      artist: '测试歌手',
      hash: 'hash-1',
      source: SongSource.kugou,
    ),
  ];

  @override
  Duration duration = const Duration(minutes: 3);

  @override
  final ValueNotifier<Duration> positionListenable = ValueNotifier<Duration>(
    Duration.zero,
  );

  @override
  Duration position = Duration.zero;

  @override
  Duration get smoothPosition => position;

  @override
  bool isPlaying = false;

  @override
  bool lyricPageSkipButtonsEnabled = false;

  @override
  LyricMotionStyle get lyricMotionStyle => LyricMotionStyle.standard;

  @override
  bool isPreparing = false;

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
  bool isAudioEffectsSupported = false;

  @override
  bool isDesktopLyricsSupported = false;

  @override
  bool desktopLyricsEnabled = false;

  @override
  List<LyricLine> lyrics = const [];

  @override
  int get activeLyricIndex => 0;

  @override
  Future<void> ensureLyricsLoaded() async {}

  @override
  Future<void> seekToAndPlay(Duration position) async {}

  @override
  SongClimax? climax;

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
  @override
  bool isLiked(Song song) => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ThemeController();
    debugDesktopFormFactorOverride = false;
  });

  tearDown(() {
    debugDesktopFormFactorOverride = null;
  });

  group('PlayerPage 页面顺序与滑动', () {
    testWidgets('默认加载封面页（Index 0），向左滑切换至歌词页（Index 1）且顶栏指示器同步更新', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final player = _FakePlayerController();
      final auth = _FakeAuthController();

      await tester.pumpWidget(
        MaterialApp(
          home: PlayerPage(player: player, auth: auth),
        ),
      );

      await tester.pump(const Duration(milliseconds: 100));

      double dotWidth(int i) =>
          (tester
              .widget<AnimatedContainer>(
                find.byKey(ValueKey('player_page_indicator_$i')),
              )
              .constraints
              ?.maxWidth ??
          0);
      expect(dotWidth(0), 18);
      expect(dotWidth(1), 6);

      expect(find.byType(PosterPlayerPage), findsOneWidget);

      expect(find.byType(ImmersiveCarPlayerContent), findsNothing);

      await tester.drag(find.byType(PageView), const Offset(-300, 0));

      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 50));

      expect(dotWidth(0), 6);
      expect(dotWidth(1), 18);

      expect(find.byType(LyricPlayerPage), findsOneWidget);
    });

    testWidgets('在封面页点击歌词预览行切换至歌词页（Index 1）', (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final player = _FakePlayerController();
      player.lyrics = const [LyricLine(time: Duration.zero, text: '故事的小黄花')];
      final auth = _FakeAuthController();

      await tester.pumpWidget(
        MaterialApp(
          home: PlayerPage(player: player, auth: auth),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      final lyricPreviewFinder = find.byType(PosterLyricPreview);
      expect(lyricPreviewFinder, findsOneWidget);
      await tester.tap(lyricPreviewFinder);
      await tester.pump();
      for (var i = 0; i < 15; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }

      final firstDot = tester.widget<AnimatedContainer>(
        find.byKey(const ValueKey('player_page_indicator_0')),
      );
      final secondDot = tester.widget<AnimatedContainer>(
        find.byKey(const ValueKey('player_page_indicator_1')),
      );
      expect(firstDot.constraints?.maxWidth ?? 0, 6);
      expect(secondDot.constraints?.maxWidth ?? 0, 18);
      expect(find.byType(LyricPlayerPage), findsOneWidget);
    });
  });
}
