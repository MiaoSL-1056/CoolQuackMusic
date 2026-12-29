import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shiyin_music/controllers/auth_controller.dart';
import 'package:shiyin_music/controllers/player_controller.dart';
import 'package:shiyin_music/controllers/theme_controller.dart';
import 'package:shiyin_music/models/music_models.dart';
import 'package:shiyin_music/ui/form_factor.dart';
import 'package:shiyin_music/ui/pages/player_page.dart';
import 'package:shiyin_music/ui/player/lyric_views.dart';
import 'package:shiyin_music/ui/player/immersive_car_player.dart';
import 'package:shiyin_music/ui/player/poster_player.dart';

class _FakePlayerController extends ChangeNotifier
    implements PlayerController {
  /// 车机播放页版式（issue #42）：本文件用例不验证版式，用默认沉浸即可。
  @override
  CarPlayerLayout carPlayerLayout = CarPlayerLayout.immersive;
  /// 歌词样式设置（issue #42）：本文件用例不验证样式，用默认值即可。
  @override
  LyricAppearance lyricAppearance = LyricAppearance.defaults;
  @override
  bool isPersonalFmActive = false;

  @override
  bool isLoadingPersonalFm = false;

  @override
  Future<bool> startPersonalFm({List<Song>? initialSongs}) async => false;

  /// PlayerPage 的 KEEP_SCREEN_ON 门控会读写这两个成员。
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
  final ValueNotifier<Duration> positionListenable =
      ValueNotifier<Duration>(Duration.zero);

  @override
  Duration position = Duration.zero;

  @override
  Duration get smoothPosition => position;

  @override
  bool isPlaying = false;

  // 歌词页切歌键开关（issue #3）：默认关 = QQ 原版底栏。
  @override
  bool lyricPageSkipButtonsEnabled = false;

  /// 歌词动效样式（issue #26）：播放页只读，测试默认标准样式。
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

  // 歌词进度偏移（PlayerController 接口）：测试默认零偏移。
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
    testWidgets('默认加载封面页（Index 0），向左滑切换至歌词页（Index 1）且顶栏指示器同步更新', (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final player = _FakePlayerController();
      final auth = _FakeAuthController();

      await tester.pumpWidget(
        MaterialApp(
          home: PlayerPage(
            player: player,
            auth: auth,
          ),
        ),
      );
      // ArtworkBackground 有一个无限循环的动画，单步 pump 推进
      await tester.pump(const Duration(milliseconds: 100));

      // 底部页签指示器：一长一短两个点（当前页宽 18，另一页宽 6）。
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

      // 验证默认处于封面页 (PosterPlayerPage)，且位于可见区域
      expect(find.byType(PosterPlayerPage), findsOneWidget);
      // 车机沉浸版式（issue #42）只在车机横屏出现：竖屏即便把
      // carPlayerLayout 设成沉浸，也仍走原来的海报/歌词翻页。
      expect(find.byType(ImmersiveCarPlayerContent), findsNothing);


      // 向左滑动（手指从右滑向左 Offset(-300, 0)，进入右侧 Page 1 歌词页）
      await tester.drag(find.byType(PageView), const Offset(-300, 0));
      // 推进动画（PageView 滚动动画 250ms）
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 50));

      // 验证指示器更新为 currentPage = 1（左短右长：代表歌词页）
      expect(dotWidth(0), 6);
      expect(dotWidth(1), 18);

      // 验证当前显示为歌词页 (LyricPlayerPage)
      expect(find.byType(LyricPlayerPage), findsOneWidget);
    });

    testWidgets('在封面页点击歌词预览行切换至歌词页（Index 1）', (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final player = _FakePlayerController();
      player.lyrics = const [
        LyricLine(time: Duration.zero, text: '故事的小黄花'),
      ];
      final auth = _FakeAuthController();

      await tester.pumpWidget(
        MaterialApp(
          home: PlayerPage(
            player: player,
            auth: auth,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      // 查找歌词预览组件并点击
      final lyricPreviewFinder = find.byType(PosterLyricPreview);
      expect(lyricPreviewFinder, findsOneWidget);
      await tester.tap(lyricPreviewFinder);
      await tester.pump();
      for (var i = 0; i < 15; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }

      // 指示器应更新为 1（第一个点变短、第二个点变长）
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

