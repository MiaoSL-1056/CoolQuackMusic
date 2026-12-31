import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:coolquack_music/controllers/auth_controller.dart';
import 'package:coolquack_music/controllers/player_controller.dart';
import 'package:coolquack_music/models/music_models.dart';
import 'package:coolquack_music/ui/desktop/desktop_player_bar.dart';
import 'package:coolquack_music/ui/form_factor.dart';
import 'package:coolquack_music/ui/pages/player_page.dart';

import 'package:coolquack_music/ui/player/immersive_car_player.dart';
import 'package:coolquack_music/ui/player/landscape_player.dart';
import 'package:coolquack_music/ui/player/player_controls.dart';

class _FakePlayerController extends ChangeNotifier implements PlayerController {
  @override
  CarPlayerLayout carPlayerLayout = CarPlayerLayout.immersive;
  @override
  bool isPersonalFmActive = false;

  @override
  bool isLoadingPersonalFm = false;

  @override
  Future<bool> startPersonalFm({List<Song>? initialSongs}) async => false;

  @override
  LyricMotionStyle get lyricMotionStyle => LyricMotionStyle.standard;

  @override
  bool keepScreenOnEnabled = true;

  @override
  Future<void> setKeepScreenOnEnabled(bool enabled) async {
    keepScreenOnEnabled = enabled;
    notifyListeners();
  }

  @override
  Song? currentSong = const Song(
    id: '1001',
    hash: 'hash1001',
    title: '夜曲',
    artist: '周杰伦',
    duration: Duration(minutes: 3, seconds: 46),
  );

  @override
  bool isPlaying = true;

  @override
  Duration duration = const Duration(minutes: 3, seconds: 46);

  @override
  Duration position = const Duration(seconds: 15);

  @override
  Duration get smoothPosition => position;

  @override
  List<LyricLine> lyrics = List.generate(
    30,
    (i) => LyricLine(
      time: Duration(seconds: i * 5),
      text: '这是第 ${i + 1} 句歌词，为你弹奏萧邦的夜曲',
    ),
  );

  @override
  int activeLyricIndex = 3;

  @override
  bool isPreparing = false;

  @override
  bool isScrubbing = false;

  @override
  final ValueNotifier<Duration> positionListenable = ValueNotifier(
    const Duration(seconds: 15),
  );

  @override
  SongClimax? climax;

  @override
  double volume = 0.8;

  @override
  String get playbackModeLabel => '列表循环';

  final List<Duration> seekCalls = [];
  final List<Duration> seekToAndPlayCalls = [];
  int playCalls = 0;
  Future<void> Function(Duration pos)? onSeekToAndPlay;

  @override
  Future<void> seek(Duration pos) async {
    seekCalls.add(pos);
    position = pos;
    positionListenable.value = pos;
    notifyListeners();
  }

  @override
  Future<void> seekToAndPlay(Duration pos) async {
    seekToAndPlayCalls.add(pos);
    if (onSeekToAndPlay != null) {
      await onSeekToAndPlay!(pos);
      return;
    }
    await seek(pos);
    if (!isPlaying) {
      await togglePlay();
    }
  }

  int togglePlayCalls = 0;

  @override
  Future<void> togglePlay() async {
    togglePlayCalls++;
    isPlaying = !isPlaying;
    notifyListeners();
  }

  @override
  Future<void> ensureLyricsLoaded() async {}

  @override
  PlaybackMode playbackMode = PlaybackMode.playlistLoop;

  @override
  AudioQuality audioQuality = AudioQuality.standard;

  @override
  bool isDesktopLyricsSupported = false;

  @override
  bool desktopLyricsEnabled = false;

  @override
  bool desktopLyricsLocked = false;

  @override
  bool isAudioEffectsSupported = false;

  @override
  bool isSleepTimerActive = false;

  @override
  bool isSleepFinishCurrentSong = false;

  @override
  String playbackSpeedLabel = '1.0X';

  @override
  String audioEffectsLabel = '无音效';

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
  Future<void> toggleLike(Song song) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() {
    debugDesktopFormFactorOverride = null;
  });

  Future<void> pumpPlayerPage(
    WidgetTester tester, {
    required _FakePlayerController player,
    required _FakeAuthController auth,
    Size size = const Size(1280, 800),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      MaterialApp(
        home: PlayerPage(player: player, auth: auth),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  group('PC 桌面端播放页与歌词滚轮交互测试', () {
    testWidgets('桌面形态默认呈现双拼分栏大屏，左侧黑胶、右侧歌词，不展示手机翻页小圆点', (tester) async {
      debugDesktopFormFactorOverride = true;
      final player = _FakePlayerController();
      final auth = _FakeAuthController();

      await pumpPlayerPage(tester, player: player, auth: auth);

      expect(find.text('夜曲'), findsWidgets);
      expect(find.text('周杰伦'), findsWidgets);
      expect(find.text('这是第 1 句歌词，为你弹奏萧邦的夜曲'), findsOneWidget);

      expect(find.byType(PageView), findsNothing);

      expect(find.byType(ImmersiveCarPlayerContent), findsNothing);
      expect(find.byType(LandscapePlayerContent), findsOneWidget);
    });

    testWidgets('车机横屏与桌面模式下顶栏保持极简通透，不展示突兀的音质 Capsule Pill', (tester) async {
      debugDesktopFormFactorOverride = true;
      final player = _FakePlayerController();
      final auth = _FakeAuthController();

      await pumpPlayerPage(tester, player: player, auth: auth);

      expect(find.byIcon(Icons.keyboard_arrow_left_rounded), findsOneWidget);

      expect(
        find.descendant(
          of: find.byType(LandscapeHeader),
          matching: find.byIcon(Icons.more_horiz_rounded),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byType(DesktopPlayerBar),
          matching: find.byIcon(Icons.more_horiz_rounded),
        ),
        findsOneWidget,
      );

      expect(find.byType(PlayerAudioQualityPill), findsNothing);
    });

    testWidgets('鼠标滚轮在歌词区滚动触发准星时间线与定位播放指针 [▶ mm:ss]', (tester) async {
      debugDesktopFormFactorOverride = true;
      final player = _FakePlayerController();
      final auth = _FakeAuthController();

      await pumpPlayerPage(tester, player: player, auth: auth);

      final seekBtn = find.byKey(const ValueKey('lyric_seek_pointer_button'));
      expect(seekBtn, findsNothing);

      final listFinder = find.byType(ListView);
      expect(listFinder, findsOneWidget);
      final center = tester.getCenter(listFinder);
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(pointer.hover(center));
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 180)));
      await tester.pump();
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 180)));
      await tester.pump(const Duration(milliseconds: 300));

      expect(
        find.byKey(const ValueKey('lyric_seek_pointer_button')),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.play_arrow_rounded), findsWidgets);
      expect(find.text('回到当前'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('lyric_seek_pointer_button')));
      await tester.pump(const Duration(milliseconds: 300));

      expect(player.seekCalls, isNotEmpty);

      expect(
        find.byKey(const ValueKey('lyric_seek_pointer_button')),
        findsNothing,
      );
    });

    testWidgets('滚动后点击回到当前按钮立即复位并隐藏指针', (tester) async {
      debugDesktopFormFactorOverride = true;
      final player = _FakePlayerController();
      final auth = _FakeAuthController();

      await pumpPlayerPage(tester, player: player, auth: auth);

      final listFinder = find.byType(ListView);
      final center = tester.getCenter(listFinder);
      final pointer = TestPointer(2, PointerDeviceKind.mouse);

      await tester.sendEventToBinding(pointer.hover(center));
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 200)));
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('回到当前'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('lyric_seek_pointer_button')),
        findsOneWidget,
      );

      await tester.tap(find.text('回到当前'));
      await tester.pump(const Duration(milliseconds: 300));

      expect(
        find.byKey(const ValueKey('lyric_seek_pointer_button')),
        findsNothing,
      );
      expect(find.text('回到当前'), findsNothing);
    });

    testWidgets('滚动歌词浏览时，准星聚焦行保持标准字号仅提亮，正在播放行保持纯白大字', (tester) async {
      debugDesktopFormFactorOverride = true;
      final player = _FakePlayerController();
      final auth = _FakeAuthController();

      await pumpPlayerPage(tester, player: player, auth: auth);

      final listFinder = find.byType(ListView);
      final center = tester.getCenter(listFinder);
      final pointer = TestPointer(3, PointerDeviceKind.mouse);

      await tester.sendEventToBinding(pointer.hover(center));
      await tester.pump();
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 100)));
      await tester.pump();
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 50)));
      await tester.pump(const Duration(milliseconds: 300));

      final seekBtn = find.byKey(const ValueKey('lyric_seek_pointer_button'));
      expect(seekBtn, findsOneWidget);

      Finder lyricLineStyleFinder(String text) => find.ancestor(
        of: find.text(text),
        matching: find.byWidgetPredicate(
          (w) =>
              w is AnimatedDefaultTextStyle &&
              w.duration == const Duration(milliseconds: 180),
        ),
      );

      final playingLineFinder = lyricLineStyleFinder('这是第 4 句歌词，为你弹奏萧邦的夜曲');
      expect(playingLineFinder, findsOneWidget);
      final playingStyle =
          (tester.widget(playingLineFinder) as AnimatedDefaultTextStyle).style;
      expect(playingStyle.color, equals(Colors.white));
      expect(playingStyle.fontSize, equals(30.0));

      final focusedLineFinder = lyricLineStyleFinder('这是第 6 句歌词，为你弹奏萧邦的夜曲');
      expect(focusedLineFinder, findsOneWidget);
      final focusedStyle =
          (tester.widget(focusedLineFinder) as AnimatedDefaultTextStyle).style;
      expect(focusedStyle.color, equals(Colors.white.withValues(alpha: .85)));
      expect(focusedStyle.fontSize, equals(24.0));

      expect(find.text('回到当前'), findsOneWidget);
    });

    testWidgets('进入播放页时若当前播放已在后半段（如第 20 句），能正确定位到当前播放行', (tester) async {
      debugDesktopFormFactorOverride = true;
      final player = _FakePlayerController();
      final auth = _FakeAuthController();
      player.activeLyricIndex = 20;
      player.position = const Duration(seconds: 100);
      player.positionListenable.value = const Duration(seconds: 100);

      await pumpPlayerPage(tester, player: player, auth: auth);

      expect(find.text('这是第 21 句歌词，为你弹奏萧邦的夜曲'), findsOneWidget);
    });

    testWidgets('播放进度向前推进时，歌词高亮行与列表自动跟随滚动', (tester) async {
      debugDesktopFormFactorOverride = true;
      final player = _FakePlayerController();
      final auth = _FakeAuthController();
      player.activeLyricIndex = 3;
      player.position = const Duration(seconds: 15);
      player.positionListenable.value = const Duration(seconds: 15);

      await pumpPlayerPage(tester, player: player, auth: auth);

      expect(find.text('这是第 4 句歌词，为你弹奏萧邦的夜曲'), findsOneWidget);

      player.activeLyricIndex = 4;
      player.position = const Duration(seconds: 25);
      player.positionListenable.value = const Duration(seconds: 25);
      await tester.pump(const Duration(milliseconds: 300));

      Finder lyricLineStyleFinder(String text) => find.ancestor(
        of: find.text(text),
        matching: find.byWidgetPredicate(
          (w) =>
              w is AnimatedDefaultTextStyle &&
              w.duration == const Duration(milliseconds: 180),
        ),
      );

      final line5Finder = lyricLineStyleFinder('这是第 5 句歌词，为你弹奏萧邦的夜曲');
      expect(line5Finder, findsOneWidget);
      final line5Style =
          (tester.widget(line5Finder) as AnimatedDefaultTextStyle).style;
      expect(line5Style.color, equals(Colors.white));
      expect(line5Style.fontSize, equals(30.0));
    });

    testWidgets('用户在滚动浏览状态下直接退出播放页（未复位未跳转），重新进入后歌词恢复对齐当前播放并持续跟随', (
      tester,
    ) async {
      debugDesktopFormFactorOverride = true;
      final player = _FakePlayerController();
      final auth = _FakeAuthController();
      player.activeLyricIndex = 3;
      player.position = const Duration(seconds: 15);
      player.positionListenable.value = const Duration(seconds: 15);

      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () => Navigator.push(
                  ctx,
                  MaterialPageRoute(
                    builder: (_) => PlayerPage(player: player, auth: auth),
                  ),
                ),
                child: const Text('OpenPlayer'),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.text('OpenPlayer'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final listFinder = find.byType(ListView);
      final center = tester.getCenter(listFinder);
      final pointer = TestPointer(4, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(pointer.hover(center));
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 150)));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('回到当前'), findsOneWidget);

      await tester.tap(find.byTooltip('返回'));
      await tester.pumpAndSettle();

      expect(find.text('回到当前'), findsNothing);
      expect(find.text('OpenPlayer'), findsOneWidget);

      player.activeLyricIndex = 4;
      player.position = const Duration(seconds: 25);
      player.positionListenable.value = const Duration(seconds: 25);

      await tester.tap(find.text('OpenPlayer'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      Finder lyricLineStyleFinder(String text) => find.ancestor(
        of: find.text(text),
        matching: find.byWidgetPredicate(
          (w) =>
              w is AnimatedDefaultTextStyle &&
              w.duration == const Duration(milliseconds: 180),
        ),
      );

      expect(find.text('回到当前'), findsNothing);
      final line5Finder = lyricLineStyleFinder('这是第 5 句歌词，为你弹奏萧邦的夜曲');
      expect(line5Finder, findsOneWidget);
      final line5Style =
          (tester.widget(line5Finder) as AnimatedDefaultTextStyle).style;
      expect(line5Style.color, equals(Colors.white));
      expect(line5Style.fontSize, equals(30.0));

      player.activeLyricIndex = 5;
      player.position = const Duration(seconds: 30);
      player.positionListenable.value = const Duration(seconds: 30);
      await tester.pump(const Duration(milliseconds: 300));

      final line6Finder = lyricLineStyleFinder('这是第 6 句歌词，为你弹奏萧邦的夜曲');
      expect(line6Finder, findsOneWidget);
      final line6Style =
          (tester.widget(line6Finder) as AnimatedDefaultTextStyle).style;
      expect(line6Style.color, equals(Colors.white));
      expect(line6Style.fontSize, equals(30.0));
    });

    testWidgets('冷启动未播放状态下进入播放页，滚动歌词并点击定位指针起播，不会先闪回第0句再跳到目标句', (tester) async {
      debugDesktopFormFactorOverride = true;
      final player = _FakePlayerController();
      final auth = _FakeAuthController();
      player.activeLyricIndex = 0;
      player.position = Duration.zero;
      player.positionListenable.value = Duration.zero;
      player.isPlaying = false;

      Finder lyricLineStyleFinder(String text) => find.ancestor(
        of: find.text(text),
        matching: find.byWidgetPredicate(
          (w) =>
              w is AnimatedDefaultTextStyle &&
              w.duration == const Duration(milliseconds: 180),
        ),
      );

      player.onSeekToAndPlay = (pos) async {
        player.isPreparing = true;
        player.notifyListeners();
      };

      await pumpPlayerPage(tester, player: player, auth: auth);

      final listFinder = find.byType(ListView);
      final center = tester.getCenter(listFinder);
      final pointer = TestPointer(5, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(pointer.hover(center));
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 180)));
      await tester.pump();
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 180)));
      await tester.pump(const Duration(milliseconds: 300));

      final seekBtn = find.byKey(const ValueKey('lyric_seek_pointer_button'));
      expect(seekBtn, findsOneWidget);

      await tester.tap(seekBtn);

      await tester.pump(const Duration(milliseconds: 200));

      expect(player.seekToAndPlayCalls, contains(const Duration(seconds: 15)));

      final line4Finder = lyricLineStyleFinder('这是第 4 句歌词，为你弹奏萧邦的夜曲');
      expect(line4Finder, findsOneWidget);
      final line4Style =
          (tester.widget(line4Finder) as AnimatedDefaultTextStyle).style;
      expect(line4Style.color, equals(Colors.white));
      expect(line4Style.fontSize, equals(30.0));

      final line1TextFinder = find.text('这是第 1 句歌词，为你弹奏萧邦的夜曲');
      if (line1TextFinder.evaluate().isNotEmpty) {
        final line1Style =
            (tester.widget(lyricLineStyleFinder('这是第 1 句歌词，为你弹奏萧邦的夜曲'))
                    as AnimatedDefaultTextStyle)
                .style;
        expect(line1Style.color, isNot(Colors.white));
      }

      player.isPreparing = false;
      player.isPlaying = true;
      player.activeLyricIndex = 3;
      player.position = const Duration(seconds: 15);
      player.positionListenable.value = const Duration(seconds: 15);
      await tester.pump(const Duration(milliseconds: 300));

      final line4StyleAfter =
          (tester.widget(line4Finder) as AnimatedDefaultTextStyle).style;
      expect(line4StyleAfter.color, equals(Colors.white));
      expect(line4StyleAfter.fontSize, equals(30.0));
    });
  });
}
