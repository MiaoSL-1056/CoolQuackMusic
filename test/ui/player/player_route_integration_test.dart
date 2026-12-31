import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:coolquack_music/controllers/auth_controller.dart';
import 'package:coolquack_music/controllers/player_controller.dart';
import 'package:coolquack_music/controllers/theme_controller.dart';
import 'package:coolquack_music/models/music_models.dart';
import 'package:coolquack_music/services/music_api.dart';
import 'package:coolquack_music/ui/form_factor.dart';
import 'package:coolquack_music/ui/pages/app_shell.dart';
import 'package:coolquack_music/ui/pages/m3_player_bar.dart';
import 'package:coolquack_music/ui/pages/player_page.dart';
import 'package:coolquack_music/ui/theme/squircle.dart';
import 'package:coolquack_music/ui/player/player_route.dart';
import 'package:coolquack_music/ui/widgets/car_left_player_panel.dart';
import 'package:coolquack_music/ui/widgets/mini_player.dart';
import 'package:coolquack_music/ui/widgets/now_playing_disc.dart';

class _FakeApi implements MusicApi {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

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
    id: 'test-song-1',
    title: '晴天',
    artist: '周杰伦',
    hash: 'hash-test-1',
    source: SongSource.kugou,
    coverUrl: 'https://example.com/cover.jpg',
  );

  @override
  List<Song> queue = const [
    Song(
      id: 'test-song-1',
      title: '晴天',
      artist: '周杰伦',
      hash: 'hash-test-1',
      source: SongSource.kugou,
      coverUrl: 'https://example.com/cover.jpg',
    ),
  ];

  @override
  Duration duration = const Duration(minutes: 4, seconds: 29);

  @override
  final ValueNotifier<Duration> positionListenable = ValueNotifier<Duration>(
    Duration.zero,
  );

  @override
  Duration position = const Duration(seconds: 30);

  @override
  Duration get smoothPosition => position;

  @override
  bool isPlaying = false;

  @override
  bool lyricPageSkipButtonsEnabled = false;

  @override
  LyricMotionStyle get lyricMotionStyle => LyricMotionStyle.standard;

  int previousCalls = 0;
  int nextCalls = 0;

  @override
  Future<void> previous() async => previousCalls++;

  @override
  Future<void> next() async => nextCalls++;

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
  double volume = 0.8;

  final List<Duration> seeks = [];

  @override
  Future<void> seek(Duration position) async => seeks.add(position);

  @override
  Future<void> setVolume(double value) async => volume = value;

  @override
  MusicApi get api => _FakeApi();

  @override
  String? errorMessage;

  @override
  Future<void> togglePlay() async {
    isPlaying = !isPlaying;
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
  @override
  bool isLiked(Song song) => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TestNavigatorObserver extends NavigatorObserver {
  final List<Route<dynamic>> pushedRoutes = [];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    pushedRoutes.add(route);
  }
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

  Widget buildTestApp({
    required PlayerController player,
    required AuthController auth,
    required NavigatorObserver observer,
    Size size = const Size(390, 844),
  }) {
    return MaterialApp(
      navigatorObservers: [observer],
      home: MediaQuery(
        data: MediaQueryData(size: size),
        child: Scaffold(
          body: Stack(
            children: [
              const Center(child: Text('Underlying HomePage Content')),
              Align(
                alignment: Alignment.bottomCenter,
                child: MiniPlayer(player: player, auth: auth),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> pumpUntilSettled(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
  }

  group('PlayerRoute 集成测试', () {
    testWidgets('移动端点击 MiniPlayer 使用 PlayerPageRoute 打开 PlayerPage，底层页面保持挂载', (
      tester,
    ) async {
      final player = _FakePlayerController();
      final auth = _FakeAuthController();
      final observer = _TestNavigatorObserver();

      await tester.pumpWidget(
        buildTestApp(player: player, auth: auth, observer: observer),
      );
      await tester.pump();

      expect(find.text('Underlying HomePage Content'), findsOneWidget);
      expect(find.byType(MiniPlayer), findsOneWidget);
      expect(find.byType(PlayerPage), findsNothing);

      await tester.tap(find.byType(NowPlayingDisc));
      await tester.pump();

      expect(observer.pushedRoutes.last, isA<PlayerPageRoute<void>>());
      expect((observer.pushedRoutes.last as ModalRoute).opaque, isFalse);

      await pumpUntilSettled(tester);

      expect(find.byType(PlayerPage), findsOneWidget);

      expect(find.text('Underlying HomePage Content'), findsOneWidget);
      final bgElement = tester.element(
        find.text('Underlying HomePage Content'),
      );
      expect(bgElement.renderObject?.attached, isTrue);
    });

    testWidgets('从 MiniPlayer 打开 PlayerPage 后下拉，露出底层页面并能平滑 Pop 返回', (
      tester,
    ) async {
      final player = _FakePlayerController();
      final auth = _FakeAuthController();
      final observer = _TestNavigatorObserver();

      await tester.pumpWidget(
        buildTestApp(player: player, auth: auth, observer: observer),
      );
      await tester.pump();

      await tester.tap(find.byType(NowPlayingDisc));
      await pumpUntilSettled(tester);

      expect(find.byType(PlayerPage), findsOneWidget);
      expect(find.text('Underlying HomePage Content'), findsOneWidget);

      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(M3PlayerTopBar)),
      );
      await gesture.moveBy(const Offset(0, 100));
      await tester.pump();

      final transformFinder = find.byKey(
        const Key('player_body_dismiss_transform'),
      );
      final Transform transform = tester.widget(transformFinder);
      expect(transform.transform.getTranslation().y, closeTo(100.0, 1.0));

      final clipFinder = find.byKey(const Key('player_body_dismiss_clip'));
      final CqClipRRect clip = tester.widget(clipFinder);
      final borderRadius = clip.borderRadius as BorderRadius;
      expect(borderRadius.topLeft, equals(const Radius.circular(28.0)));
      expect(borderRadius.topRight, equals(const Radius.circular(28.0)));

      expect(find.text('Underlying HomePage Content'), findsOneWidget);

      await gesture.up();
      await tester.pump();

      await tester.pump(const Duration(milliseconds: 100));
      final slideFinder = find.ancestor(
        of: find.byType(PlayerPage),
        matching: find.byType(SlideTransition),
      );
      expect(slideFinder, findsOneWidget);
      final slide = tester.widget<SlideTransition>(slideFinder);
      expect(slide.position.value.dy, greaterThan(0.0));

      await pumpUntilSettled(tester);

      expect(find.byType(PlayerPage), findsNothing);

      expect(find.text('Underlying HomePage Content'), findsOneWidget);
    });

    testWidgets('桌面端点击 MiniPlayer 使用 MaterialPageRoute 打开 PlayerPage', (
      tester,
    ) async {
      debugDesktopFormFactorOverride = true;
      final player = _FakePlayerController();
      final auth = _FakeAuthController();
      final observer = _TestNavigatorObserver();

      await tester.pumpWidget(
        buildTestApp(player: player, auth: auth, observer: observer),
      );
      await tester.pump();

      await tester.tap(find.byType(NowPlayingDisc));
      await tester.pump();

      expect(observer.pushedRoutes.last, isA<MaterialPageRoute<void>>());
      expect(observer.pushedRoutes.last, isNot(isA<PlayerPageRoute<void>>()));

      await pumpUntilSettled(tester);
      expect(find.byType(PlayerPage), findsOneWidget);
    });

    testWidgets('移动端在车机左侧面板点击封面使用 PlayerPageRoute 打开 PlayerPage', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final player = _FakePlayerController();
      final auth = _FakeAuthController();
      final observer = _TestNavigatorObserver();

      await tester.pumpWidget(
        MaterialApp(
          navigatorObservers: [observer],
          home: Scaffold(
            body: Row(
              children: [
                CarLeftPlayerPanel(player: player, auth: auth),
                const Expanded(child: Text('Main Car Content')),
              ],
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.byType(CarLeftPlayerPanel), findsOneWidget);
      expect(find.text('Main Car Content'), findsOneWidget);

      await tester.tap(find.text('晴天'));
      await tester.pump();

      expect(observer.pushedRoutes.last, isA<PlayerPageRoute<void>>());
      expect((observer.pushedRoutes.last as ModalRoute).opaque, isFalse);

      await pumpUntilSettled(tester);
      expect(find.byType(PlayerPage), findsOneWidget);

      expect(find.text('Main Car Content'), findsOneWidget);
    });

    testWidgets('移动端点击底部导航栏 CenterDisc 使用 PlayerPageRoute 打开 PlayerPage', (
      tester,
    ) async {
      final player = _FakePlayerController();
      final auth = _FakeAuthController();
      final observer = _TestNavigatorObserver();

      await tester.pumpWidget(
        MaterialApp(
          navigatorObservers: [observer],
          home: Scaffold(
            body: Center(
              child: CenterDisc(player: player, auth: auth),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.byType(CenterDisc), findsOneWidget);

      await tester.tap(find.byType(CenterDisc));
      await tester.pump();

      expect(observer.pushedRoutes.last, isA<PlayerPageRoute<void>>());
      expect((observer.pushedRoutes.last as ModalRoute).opaque, isFalse);

      await pumpUntilSettled(tester);
      expect(find.byType(PlayerPage), findsOneWidget);
    });

    testWidgets('桌面端点击底部导航栏 CenterDisc 使用 MaterialPageRoute 打开 PlayerPage', (
      tester,
    ) async {
      debugDesktopFormFactorOverride = true;
      final player = _FakePlayerController();
      final auth = _FakeAuthController();
      final observer = _TestNavigatorObserver();

      await tester.pumpWidget(
        MaterialApp(
          navigatorObservers: [observer],
          home: Scaffold(
            body: Center(
              child: CenterDisc(player: player, auth: auth),
            ),
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.byType(CenterDisc));
      await tester.pump();

      expect(observer.pushedRoutes.last, isA<MaterialPageRoute<void>>());
      expect(observer.pushedRoutes.last, isNot(isA<PlayerPageRoute<void>>()));

      await pumpUntilSettled(tester);
      expect(find.byType(PlayerPage), findsOneWidget);
    });

    testWidgets('歌词页切歌键随 PlayerController 开关即时显隐，且点击触发切歌', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final player = _FakePlayerController();
      final auth = _FakeAuthController();
      final observer = _TestNavigatorObserver();

      await tester.pumpWidget(
        buildTestApp(player: player, auth: auth, observer: observer),
      );
      await tester.pump();

      await tester.tap(find.byType(NowPlayingDisc));
      await pumpUntilSettled(tester);
      expect(find.byType(PlayerPage), findsOneWidget);

      await tester.drag(find.byType(PageView), const Offset(-390, 0));
      await pumpUntilSettled(tester);

      const prevKey = ValueKey('lyric_previous_button');
      const nextKey = ValueKey('lyric_next_button');
      expect(find.byKey(prevKey), findsNothing);

      player.lyricPageSkipButtonsEnabled = true;
      player.notifyListeners();
      await tester.pump();
      expect(find.byKey(prevKey), findsOneWidget);
      expect(find.byKey(nextKey), findsOneWidget);

      await tester.tap(find.byKey(prevKey));
      await tester.tap(find.byKey(nextKey));
      expect(player.previousCalls, 1);
      expect(player.nextCalls, 1);

      player.lyricPageSkipButtonsEnabled = false;
      player.notifyListeners();
      await tester.pump();
      expect(find.byKey(prevKey), findsNothing);
      expect(find.byKey(nextKey), findsNothing);
    });
  });

  group('全屏播放页快捷键（作用域在 Navigator 之上）', () {
    testWidgets('空格 / ←→ / Ctrl+←→ / ↑↓ 在播放页内全部生效，Esc 仍然只退出播放页', (
      tester,
    ) async {
      debugDesktopFormFactorOverride = true;
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final player = _FakePlayerController();
      final auth = _FakeAuthController();

      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => AppShortcutScope(
            player: player,
            child: child ?? const SizedBox.shrink(),
          ),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () =>
                      PlayerPageRoute.open(context, player: player, auth: auth),
                  child: const Text('打开播放页'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('打开播放页'));
      await tester.pumpAndSettle();
      expect(find.byType(PlayerPage), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(player.isPlaying, isTrue, reason: '空格应切换播放状态');

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(player.seeks, [const Duration(seconds: 35)]);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      expect(player.seeks.last, const Duration(seconds: 25));

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(player.nextCalls, 1);
      expect(player.seeks.length, 2, reason: 'Ctrl+→ 不该同时触发 seek');

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(player.volume, closeTo(0.85, 1e-6));

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(PlayerPage), findsNothing);
    });
  });
}
