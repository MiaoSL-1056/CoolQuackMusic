import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:coolquack_music/controllers/auth_controller.dart';
import 'package:coolquack_music/controllers/player_controller.dart';
import 'package:coolquack_music/models/music_models.dart';
import 'package:coolquack_music/ui/form_factor.dart';
import 'package:coolquack_music/ui/pages/player_page.dart';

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
  bool keepScreenOnEnabled = true;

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
  Future<void> seek(Duration pos) async {
    position = pos;
    positionListenable.value = pos;
    notifyListeners();
  }

  @override
  Future<void> seekToAndPlay(Duration pos) async => seek(pos);

  @override
  Future<void> togglePlay() async => setPlaying(!isPlaying);

  @override
  Future<void> ensureLyricsLoaded() async {}

  void setPlaying(bool value) {
    if (isPlaying == value) return;
    isPlaying = value;
    notifyListeners();
  }

  void setKeepScreenOn(bool value) {
    if (keepScreenOnEnabled == value) return;
    keepScreenOnEnabled = value;
    notifyListeners();
  }

  void notifyUnrelatedChange() => notifyListeners();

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
  const screenChannel = MethodChannel('coolquack_music/screen');
  late List<bool> screenCalls;

  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    screenCalls = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(screenChannel, (call) async {
          if (call.method == 'setKeepScreenOn') {
            screenCalls.add(call.arguments as bool);
          }
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(screenChannel, null);
    debugDesktopFormFactorOverride = null;
  });

  Future<void> pumpPlayerPage(
    WidgetTester tester,
    _FakePlayerController player,
  ) async {
    debugDesktopFormFactorOverride = true;
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      MaterialApp(
        home: PlayerPage(player: player, auth: _FakeAuthController()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> unmountPlayerPage(WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
    await tester.pump();
  }

  group('播放页保持屏幕常亮', () {
    testWidgets('播放中进入播放页：置为常亮', (tester) async {
      final player = _FakePlayerController()..isPlaying = true;

      await pumpPlayerPage(tester, player);

      expect(screenCalls, [true]);
    });

    testWidgets('暂停后交回系统休眠（历史实现的常亮永不解除）', (tester) async {
      final player = _FakePlayerController()..isPlaying = true;
      await pumpPlayerPage(tester, player);
      expect(screenCalls, [true]);

      player.setPlaying(false);
      await tester.pump();

      expect(screenCalls, [true, false]);
    });

    testWidgets('恢复播放后重新常亮', (tester) async {
      final player = _FakePlayerController()..isPlaying = true;
      await pumpPlayerPage(tester, player);

      player.setPlaying(false);
      await tester.pump();
      player.setPlaying(true);
      await tester.pump();

      expect(screenCalls, [true, false, true]);
    });

    testWidgets('暂停态进入播放页：一次都不置常亮', (tester) async {
      final player = _FakePlayerController()..isPlaying = false;

      await pumpPlayerPage(tester, player);

      expect(screenCalls, isEmpty);
    });

    testWidgets('开关关闭：播放中也不常亮', (tester) async {
      final player = _FakePlayerController()
        ..isPlaying = true
        ..keepScreenOnEnabled = false;

      await pumpPlayerPage(tester, player);

      expect(screenCalls, isEmpty);
    });

    testWidgets('播放中关掉开关：立刻解除常亮', (tester) async {
      final player = _FakePlayerController()..isPlaying = true;
      await pumpPlayerPage(tester, player);
      expect(screenCalls, [true]);

      player.setKeepScreenOn(false);
      await tester.pump();

      expect(screenCalls, [true, false]);
    });

    testWidgets('播放中打开开关：恢复常亮', (tester) async {
      final player = _FakePlayerController()
        ..isPlaying = true
        ..keepScreenOnEnabled = false;
      await pumpPlayerPage(tester, player);
      expect(screenCalls, isEmpty);

      player.setKeepScreenOn(true);
      await tester.pump();

      expect(screenCalls, [true]);
    });

    testWidgets('无关状态变化不重复打平台通道', (tester) async {
      final player = _FakePlayerController()..isPlaying = true;
      await pumpPlayerPage(tester, player);
      expect(screenCalls, [true]);

      player.notifyUnrelatedChange();
      player.notifyUnrelatedChange();
      await tester.pump();

      expect(screenCalls, [true]);
    });

    testWidgets('离开播放页必定清掉常亮 flag', (tester) async {
      final player = _FakePlayerController()..isPlaying = true;
      await pumpPlayerPage(tester, player);
      expect(screenCalls, [true]);

      await unmountPlayerPage(tester);

      expect(screenCalls, [true, false]);
    });

    testWidgets('从未常亮过时离开页面不重复清 flag', (tester) async {
      final player = _FakePlayerController()..isPlaying = false;
      await pumpPlayerPage(tester, player);

      await unmountPlayerPage(tester);

      expect(screenCalls, isEmpty);
    });

    testWidgets('离开页面后播放器再通知不会打平台通道（监听已摘除）', (tester) async {
      final player = _FakePlayerController()..isPlaying = true;
      await pumpPlayerPage(tester, player);
      await unmountPlayerPage(tester);
      expect(screenCalls, [true, false]);

      player.setPlaying(false);
      player.setPlaying(true);
      await tester.pump();

      expect(screenCalls, [true, false]);
    });
  });
}
