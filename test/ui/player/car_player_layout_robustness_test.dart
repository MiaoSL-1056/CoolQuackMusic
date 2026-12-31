import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:coolquack_music/controllers/auth_controller.dart';
import 'package:coolquack_music/controllers/download_controller.dart';
import 'package:coolquack_music/controllers/player_controller.dart';
import 'package:coolquack_music/controllers/theme_controller.dart';
import 'package:coolquack_music/models/music_models.dart';
import 'package:coolquack_music/ui/form_factor.dart';
import 'package:coolquack_music/ui/player/immersive_car_player.dart';
import 'package:coolquack_music/ui/player/landscape_player.dart';
import 'package:coolquack_music/ui/player/player_controls.dart';

const _song = Song(
  id: '1',
  title: '一首名字特别长的歌用来把走马灯撑满整行',
  artist: '歌手名字也不短',
  hash: 'hash-1',
);

const _lyrics = [
  LyricLine(
    time: Duration.zero,
    text: '第一行歌词',
    translation: '翻译第一行',
    romanization: 'di yi hang',
  ),
  LyricLine(time: Duration(seconds: 4), text: '第二行歌词'),
];

class _FakePlayerController extends ChangeNotifier implements PlayerController {
  @override
  bool isPersonalFmActive = false;

  @override
  bool isLoadingPersonalFm = false;

  @override
  Future<bool> startPersonalFm({List<Song>? initialSongs}) async => false;

  @override
  LyricMotionStyle lyricMotionStyle = LyricMotionStyle.standard;

  @override
  LyricAppearance lyricAppearance = LyricAppearance.defaults;

  @override
  CarPlayerLayout carPlayerLayout = CarPlayerLayout.immersive;

  @override
  Song? currentSong = _song;

  @override
  bool isPlaying = false;

  @override
  bool isPreparing = false;

  @override
  double volume = 0.8;

  @override
  PlaybackMode playbackMode = PlaybackMode.playlistLoop;

  @override
  String get playbackModeLabel => '列表循环';

  @override
  Duration duration = const Duration(minutes: 3);

  @override
  Duration position = Duration.zero;

  @override
  Duration get smoothPosition => Duration.zero;

  @override
  bool isScrubbing = false;

  @override
  SongClimax? climax;

  @override
  AudioQuality audioQuality = AudioQuality.standard;

  @override
  List<LyricLine> lyrics = _lyrics;

  @override
  int activeLyricIndex = -1;

  @override
  bool isDesktopLyricsSupported = false;

  @override
  bool desktopLyricsEnabled = false;

  @override
  bool desktopLyricsLocked = false;

  @override
  DownloadController? downloadController;

  @override
  final ValueNotifier<Duration> positionListenable = ValueNotifier<Duration>(
    Duration.zero,
  );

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
  String get playbackSpeedLabel => '1x';

  @override
  bool get isAudioEffectsSupported => false;

  @override
  bool get isSleepTimerActive => false;

  @override
  bool get isSleepFinishCurrentSong => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAuthController extends ChangeNotifier implements AuthController {
  @override
  bool isLiked(Song song) => false;

  @override
  Future<void> toggleLike(Song song) async {}

  @override
  List<PlaylistSummary> get createdPlaylists => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _FakePlayerController player;
  late _FakeAuthController auth;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    ThemeController();

    await ThemeController.instance.setCarModeEnabled(true);
    player = _FakePlayerController();
    auth = _FakeAuthController();
    debugDesktopFormFactorOverride = false;
  });

  tearDown(() => debugDesktopFormFactorOverride = null);

  Future<void> pumpAt(
    WidgetTester tester, {
    required Size size,
    required double textScale,
    required bool immersive,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MediaQuery(
        data: MediaQueryData(
          size: size,
          textScaler: TextScaler.linear(textScale),
        ),
        child: MaterialApp(
          home: Scaffold(
            body: immersive
                ? ImmersiveCarPlayerContent(
                    player: player,
                    auth: auth,
                    song: _song,
                    onClose: () {},
                    onQueue: () {},
                  )
                : LandscapePlayerContent(
                    player: player,
                    auth: auth,
                    song: _song,
                    onClose: () {},
                    onQueue: () {},
                  ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  const sizes = <String, Size>{
    '800x480': Size(800, 480),
    '1024x600': Size(1024, 600),
    '1280x720': Size(1280, 720),
    '1920x720': Size(1920, 720),
    '矮窗口 1280x340': Size(1280, 340),
    '小窗口 640x360': Size(640, 360),
  };

  for (final immersive in const <bool>[false, true]) {
    final label = immersive ? '沉浸' : '分栏';
    for (final entry in sizes.entries) {
      for (final scale in const <double>[1.0, 1.3, 1.6, 2.0]) {
        testWidgets('$label  ${entry.key}  字体缩放 $scale 不溢出、不抛异常', (
          tester,
        ) async {
          await pumpAt(
            tester,
            size: entry.value,
            textScale: scale,
            immersive: immersive,
          );

          expect(
            tester.takeException(),
            isNull,
            reason: '$label ${entry.key} @ $scale 出现布局异常（多为 RenderFlex 溢出）',
          );

          expect(find.byTooltip('返回'), findsOneWidget);
          expect(find.byTooltip('更多'), findsOneWidget);
        });
      }
    }
  }

  testWidgets('极窄 480x320：控制行按可用宽度缩放、不溢出', (tester) async {
    await pumpAt(
      tester,
      size: const Size(480, 320),
      textScale: 1.0,
      immersive: false,
    );

    expect(tester.takeException(), isNull);
    expect(find.byType(Controls), findsOneWidget);
  });
}
