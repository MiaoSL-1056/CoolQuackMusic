import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:coolquack_music/controllers/player_controller.dart';
import 'package:coolquack_music/models/music_models.dart';
import 'package:coolquack_music/ui/player/lyric_line_motion.dart';
import 'package:coolquack_music/ui/player/mobile_lyric_list.dart';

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
  Future<bool> startPersonalFm({List<Song>? initialSongs}) async => false;

  _FakePlayerController({
    Duration initialPosition = Duration.zero,
    bool initialIsPlaying = false,
  }) : _position = initialPosition,
       _isPlaying = initialIsPlaying;

  Duration _position;
  final bool _isPlaying;
  Duration? lastSeekPosition;
  int seekCalls = 0;

  @override
  Duration get smoothPosition => _position;

  @override
  Duration get position => _position;

  @override
  bool get isPlaying => _isPlaying;

  @override
  bool get isScrubbing => false;

  @override
  bool get isPreparing => false;

  @override
  List<LyricLine> lyrics = [];

  @override
  int activeLyricIndex = 0;

  final ValueNotifier<Duration> _posNotifier = ValueNotifier(Duration.zero);

  @override
  ValueNotifier<Duration> get positionListenable => _posNotifier;

  void updatePosition(Duration newPos, int newActiveIndex) {
    _position = newPos;
    activeLyricIndex = newActiveIndex;
    _posNotifier.value = newPos;
    notifyListeners();
  }

  @override
  Future<void> seekToAndPlay(Duration targetPosition) async {
    seekCalls++;
    lastSeekPosition = targetPosition;
    _position = targetPosition;
    _posNotifier.value = targetPosition;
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

double _lineCenterDy(WidgetTester tester, Key listKey, String text) {
  final listBox = tester.renderObject<RenderBox>(find.byKey(listKey));
  final lineBox = tester.renderObject<RenderBox>(find.text(text));
  return lineBox
      .localToGlobal(lineBox.size.center(Offset.zero), ancestor: listBox)
      .dy;
}

List<LyricLine> _generateLyrics(int count) => List.generate(
  count,
  (i) => LyricLine(
    time: Duration(seconds: i * 5),
    text: 'Lyric line number $i',
  ),
);

const _listKey = ValueKey('mobile_lyric_list');

Widget _wrap(MobileLyricList child) => MaterialApp(
  home: Scaffold(body: SizedBox(width: 360, height: 640, child: child)),
);

void main() {
  final testLyrics = [
    const LyricLine(
      time: Duration(seconds: 0),
      text: 'First line of lyric',
      translation: '第一句歌词',
    ),
    const LyricLine(
      time: Duration(seconds: 5),
      text: 'Second line of lyric',
      translation: '第二句歌词',
      romanization: 'di er ju ge ci',
    ),
    const LyricLine(
      time: Duration(seconds: 10),
      text: 'Third line of lyric',
      translation: '第三句歌词',
    ),
  ];

  testWidgets(
    'MobileLyricList renders lines and translations based on switches',
    (tester) async {
      final player = _FakePlayerController();
      player.lyrics = testLyrics;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 360,
              height: 640,
              child: MobileLyricList(
                player: player,
                songHash: 'hash1',
                lyrics: testLyrics,
                activeIndex: 0,
                showTranslation: true,
                showRomanization: false,
                lyricScale: 1.0,
                isPageVisible: true,
              ),
            ),
          ),
        ),
      );

      expect(find.text('First line of lyric'), findsOneWidget);
      expect(find.text('第一句歌词'), findsOneWidget);
      expect(find.text('di er ju ge ci'), findsNothing);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 360,
              height: 640,
              child: MobileLyricList(
                player: player,
                songHash: 'hash1',
                lyrics: testLyrics,
                activeIndex: 0,
                showTranslation: false,
                showRomanization: true,
                lyricScale: 1.0,
                isPageVisible: true,
              ),
            ),
          ),
        ),
      );

      expect(find.text('di er ju ge ci'), findsOneWidget);
      expect(find.text('第一句歌词'), findsNothing);
    },
  );

  testWidgets('Tapping a lyric line triggers seekToAndPlay', (tester) async {
    final player = _FakePlayerController();
    player.lyrics = testLyrics;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 360,
            height: 640,
            child: MobileLyricList(
              player: player,
              songHash: 'hash1',
              lyrics: testLyrics,
              activeIndex: 0,
              showTranslation: false,
              showRomanization: false,
              lyricScale: 1.0,
              isPageVisible: true,
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Second line of lyric'));
    await tester.pump();

    expect(player.seekCalls, 1);
    expect(player.lastSeekPosition, const Duration(seconds: 5));
  });

  testWidgets('Drag scrolling does not crash or show legacy seek pointer', (
    tester,
  ) async {
    final player = _FakePlayerController();
    player.lyrics = testLyrics;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 360,
            height: 640,
            child: MobileLyricList(
              player: player,
              songHash: 'hash1',
              lyrics: testLyrics,
              activeIndex: 0,
              showTranslation: false,
              showRomanization: false,
              lyricScale: 1.0,
              isPageVisible: true,
            ),
          ),
        ),
      ),
    );

    await tester.drag(find.text('First line of lyric'), const Offset(0, -60));
    await tester.pump();

    expect(
      find.byKey(const ValueKey('mobile_lyric_seek_pointer_button')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('First line of lyric'));
    await tester.pump();
    expect(player.seekCalls, 1);
  });

  testWidgets(
    'Dragging list preserves active lyric size/style and keeps focused line standard size with heightened color',
    (tester) async {
      final longLyrics = List.generate(
        15,
        (i) => LyricLine(
          time: Duration(seconds: i * 5),
          text: 'Line number $i of lyric song',
        ),
      );
      final player = _FakePlayerController();
      player.lyrics = longLyrics;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 360,
              height: 640,
              child: MobileLyricList(
                player: player,
                songHash: 'hash1',
                lyrics: longLyrics,
                activeIndex: 0,
                showTranslation: false,
                showRomanization: false,
                lyricScale: 1.0,
                isPageVisible: true,
              ),
            ),
          ),
        ),
      );

      await tester.drag(
        find.text('Line number 0 of lyric song'),
        const Offset(0, -180),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      final styleWidgets = tester
          .widgetList<AnimatedDefaultTextStyle>(
            find.byType(AnimatedDefaultTextStyle),
          )
          .toList();

      final activeStyles = styleWidgets.where((w) => w.style.fontSize == 26.0);
      expect(activeStyles, isNotEmpty);
      expect(activeStyles.first.style.fontWeight, FontWeight.w900);

      final focusedStyles = styleWidgets.where(
        (w) => w.style.fontSize == 20.0 && (w.style.color?.a ?? 0) > 0.8,
      );
      expect(focusedStyles, isNotEmpty);

      final normalStyles = styleWidgets.where(
        (w) => w.style.fontSize == 20.0 && (w.style.color?.a ?? 0) < 0.5,
      );
      expect(normalStyles, isNotEmpty);
    },
  );

  group('active line positioning', () {
    testWidgets('mid-song entry centers active line on the 38% focus line', (
      tester,
    ) async {
      final lyrics = _generateLyrics(40);
      final player = _FakePlayerController();
      player.lyrics = lyrics;
      player.activeLyricIndex = 25;

      await tester.pumpWidget(
        _wrap(
          MobileLyricList(
            key: _listKey,
            player: player,
            songHash: 'hash1',
            lyrics: lyrics,
            activeIndex: 25,
            showTranslation: false,
            showRomanization: false,
            lyricScale: 1.0,
            isPageVisible: true,
          ),
        ),
      );
      await tester.pump();

      expect(
        _lineCenterDy(tester, _listKey, 'Lyric line number 25'),
        closeTo(640 * 0.38, 30),
      );
    });

    testWidgets('isPageVisible false -> true transition centers active line', (
      tester,
    ) async {
      final lyrics = _generateLyrics(40);
      final player = _FakePlayerController();
      player.lyrics = lyrics;
      player.activeLyricIndex = 25;

      MobileLyricList build(bool visible) => MobileLyricList(
        key: _listKey,
        player: player,
        songHash: 'hash1',
        lyrics: lyrics,
        activeIndex: 25,
        showTranslation: false,
        showRomanization: false,
        lyricScale: 1.0,
        isPageVisible: visible,
      );

      await tester.pumpWidget(_wrap(build(false)));
      await tester.pump();
      await tester.pumpWidget(_wrap(build(true)));
      await tester.pump();

      expect(
        _lineCenterDy(tester, _listKey, 'Lyric line number 25'),
        closeTo(640 * 0.38, 30),
      );
    });

    testWidgets(
      'deep index in a long list still centers despite row-height estimate drift',
      (tester) async {
        final lyrics = _generateLyrics(150);
        final player = _FakePlayerController();
        player.lyrics = lyrics;
        player.activeLyricIndex = 110;

        await tester.pumpWidget(
          _wrap(
            MobileLyricList(
              key: _listKey,
              player: player,
              songHash: 'hash1',
              lyrics: lyrics,
              activeIndex: 110,
              showTranslation: true,
              showRomanization: false,
              lyricScale: 1.0,
              isPageVisible: true,
            ),
          ),
        );
        await tester.pump();

        expect(
          _lineCenterDy(tester, _listKey, 'Lyric line number 110'),
          closeTo(640 * 0.38, 30),
        );
      },
    );

    testWidgets('auto-resume after user scrolls far away and stays idle 3.5s', (
      tester,
    ) async {
      final lyrics = _generateLyrics(150);
      final player = _FakePlayerController();
      player.lyrics = lyrics;
      player.activeLyricIndex = 0;

      await tester.pumpWidget(
        _wrap(
          MobileLyricList(
            key: _listKey,
            player: player,
            songHash: 'hash1',
            lyrics: lyrics,
            activeIndex: 0,
            showTranslation: false,
            showRomanization: false,
            lyricScale: 1.0,
            isPageVisible: true,
          ),
        ),
      );
      await tester.pump();

      await tester.fling(
        find.text('Lyric line number 0'),
        const Offset(0, -3000),
        4000,
      );
      await tester.pumpAndSettle();

      player.updatePosition(const Duration(seconds: 5), 1);
      await tester.pump();

      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      await tester.pump();

      expect(
        _lineCenterDy(tester, _listKey, 'Lyric line number 1'),
        closeTo(640 * 0.38, 30),
      );
    });
  });

  testWidgets('景深样式：当前行对齐 43% 焦点线', (tester) async {
    final lyrics = _generateLyrics(20);
    final player = _FakePlayerController();
    player.lyrics = lyrics;
    player.activeLyricIndex = 5;

    await tester.pumpWidget(
      _wrap(
        MobileLyricList(
          key: _listKey,
          player: player,
          songHash: 'hash1',
          lyrics: lyrics,
          activeIndex: 5,
          showTranslation: false,
          showRomanization: false,
          lyricScale: 1.0,
          isPageVisible: true,
          motionStyle: LyricMotionStyle.depth,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      _lineCenterDy(tester, _listKey, 'Lyric line number 5'),
      closeTo(640 * 0.43, 30),
      reason: '景深样式沿用参考实现的 0.43 焦点线，而不是默认 0.38',
    );
  });

  testWidgets('切换歌词动效样式后当前行重新对齐新焦点线', (tester) async {
    final lyrics = _generateLyrics(20);
    final player = _FakePlayerController();
    player.lyrics = lyrics;
    player.activeLyricIndex = 5;

    MobileLyricList build(LyricMotionStyle style) => MobileLyricList(
      key: _listKey,
      player: player,
      songHash: 'hash1',
      lyrics: lyrics,
      activeIndex: 5,
      showTranslation: false,
      showRomanization: false,
      lyricScale: 1.0,
      isPageVisible: true,
      motionStyle: style,
    );

    await tester.pumpWidget(_wrap(build(LyricMotionStyle.standard)));
    await tester.pumpAndSettle();
    final viewportHeight = tester.getSize(find.byKey(_listKey)).height;
    expect(
      _lineCenterDy(tester, _listKey, 'Lyric line number 5'),
      closeTo(viewportHeight * 0.38, 8),
    );

    await tester.pumpWidget(_wrap(build(LyricMotionStyle.depth)));
    await tester.pumpAndSettle();

    expect(
      _lineCenterDy(tester, _listKey, 'Lyric line number 5'),
      closeTo(viewportHeight * 0.43, 8),
    );
  });

  testWidgets('歌词动效样式：景深给非当前行加图层，标准/灵动零额外图层', (tester) async {
    final player = _FakePlayerController();
    player.lyrics = testLyrics;

    MobileLyricList build(LyricMotionStyle style) => MobileLyricList(
      player: player,
      songHash: 'hash1',
      lyrics: testLyrics,
      activeIndex: 1,
      showTranslation: true,
      showRomanization: false,
      lyricScale: 1.0,
      isPageVisible: true,
      motionStyle: style,
    );

    Finder insideMotion(Type type) => find.descendant(
      of: find.byType(LyricLineMotion),
      matching: find.byType(type),
    );

    await tester.pumpWidget(_wrap(build(LyricMotionStyle.depth)));
    await tester.pumpAndSettle();

    expect(insideMotion(ImageFiltered), findsWidgets);
    expect(insideMotion(Transform), findsNothing);

    await tester.pumpWidget(_wrap(build(LyricMotionStyle.standard)));
    await tester.pumpAndSettle();

    expect(insideMotion(ImageFiltered), findsNothing);
    expect(insideMotion(Transform), findsNothing);

    await tester.pumpWidget(_wrap(build(LyricMotionStyle.lively)));
    await tester.pumpAndSettle();

    expect(insideMotion(ImageFiltered), findsNothing);
    expect(insideMotion(Transform), findsNothing);
  });

  group('歌词样式设置（issue #42）', () {
    MobileLyricList build(LyricAppearance appearance) => MobileLyricList(
      player: _FakePlayerController(initialPosition: Duration.zero),
      songHash: 'hash1',
      lyrics: testLyrics,
      activeIndex: 0,
      showTranslation: true,
      showRomanization: false,
      lyricScale: 1.0,
      isPageVisible: true,
      appearance: appearance,
    );

    TextStyle mainStyleOf(WidgetTester tester, String text) => tester
        .widget<AnimatedDefaultTextStyle>(
          find
              .ancestor(
                of: find.text(text),
                matching: find.byType(AnimatedDefaultTextStyle),
              )
              .first,
        )
        .style;

    TextStyle inlineStyleOf(WidgetTester tester, String text) =>
        tester.widget<Text>(find.text(text)).style!;

    testWidgets('默认外观：左对齐、当前行 900、其余行 700', (tester) async {
      await tester.pumpWidget(_wrap(build(LyricAppearance.defaults)));
      await tester.pumpAndSettle();

      expect(
        tester.widget<Text>(find.text('First line of lyric')).textAlign,
        TextAlign.left,
      );
      expect(
        mainStyleOf(tester, 'First line of lyric').fontWeight,
        FontWeight.w900,
      );
      expect(inlineStyleOf(tester, '第二句歌词').fontWeight, FontWeight.w700);
    });

    testWidgets('居中 + 更细 + 宽松：对齐与字重随设置变化', (tester) async {
      await tester.pumpWidget(
        _wrap(
          build(
            const LyricAppearance(
              fontWeight: LyricFontWeight.lightest,
              alignment: LyricTextAlignment.center,
              lineSpacing: LyricLineSpacing.loose,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        tester.widget<Text>(find.text('First line of lyric')).textAlign,
        TextAlign.center,
      );
      expect(
        mainStyleOf(tester, 'First line of lyric').fontWeight,
        FontWeight.w700,
      );
      expect(inlineStyleOf(tester, '第二句歌词').fontWeight, FontWeight.w500);
    });
  });
}
