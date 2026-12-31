import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:coolquack_music/controllers/auth_controller.dart';
import 'package:coolquack_music/controllers/player_controller.dart';
import 'package:coolquack_music/controllers/theme_controller.dart';
import 'package:coolquack_music/models/music_models.dart' hide formatDuration;
import 'package:coolquack_music/services/desktop_system_integration.dart';
import 'package:coolquack_music/services/music_api.dart';
import 'package:coolquack_music/services/status_bar_lyrics_service.dart';
import 'package:coolquack_music/services/vip_background_task.dart';
import 'package:coolquack_music/ui/form_factor.dart';
import 'package:coolquack_music/ui/background_crop.dart';
import 'package:coolquack_music/ui/pages/settings_page.dart';
import 'package:coolquack_music/ui/widgets/toast.dart';

void main() {
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() {
    debugDesktopFormFactorOverride = null;
  });

  group('桌面形态', () {
    late _RecordingAutoStartManager autoStart;

    setUp(() {
      debugDesktopFormFactorOverride = true;
      autoStart = _RecordingAutoStartManager();
      autoStartManager = autoStart;
    });

    tearDown(() {
      autoStartManager = _LaunchAtStartupNoop();
    });

    testWidgets('主页面显示桌面分组，移动专属项在播放页不出现', (tester) async {
      await _pump(tester);

      expect(find.text('播放设置'), findsOneWidget);
      expect(find.text('存储与下载'), findsOneWidget);
      expect(find.text('外观与个性化'), findsOneWidget);
      expect(find.text('桌面'), findsOneWidget);
      expect(find.text('关闭时最小化到托盘'), findsOneWidget);

      expect(find.text('登录时自动启动'), findsOneWidget);
      expect(find.text('开机自启'), findsNothing);
      expect(find.text('下载位置'), findsOneWidget);
      expect(find.text('重置窗口'), findsOneWidget);

      expect(find.text('横屏模式'), findsNothing);
      expect(find.text('车机模式'), findsNothing);
      expect(find.text('车机显示'), findsNothing);

      await _openPlaybackSettings(tester);
      expect(find.text('音质与音效'), findsOneWidget);
      expect(find.text('连接新音频设备自动播放'), findsNothing);
      expect(find.text('后台打断机制'), findsNothing);
      expect(find.text('增加听歌时长'), findsNothing);
      expect(find.text('播放页保持屏幕常亮'), findsNothing);
      expect(find.text('歌词页切歌键'), findsNothing);
      expect(find.text('响度均衡'), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(_autoStartSwitch(tester).value, isFalse);
      expect(autoStart.reads, 1);
      expect(autoStart.writes, isEmpty);
    });

    testWidgets('切换开关调用 fake register，并回读实际状态', (tester) async {
      await _pump(tester);
      final switchFinder = _autoStartSwitchFinder(tester);

      await tester.tap(switchFinder);
      await tester.pump();
      await tester.pump();

      expect(autoStart.writes, [true]);
      expect(_autoStartSwitch(tester).value, isTrue);

      await tester.tap(switchFinder);
      await tester.pump();
      await tester.pump();

      expect(autoStart.writes, [true, false]);
      expect(_autoStartSwitch(tester).value, isFalse);
    });

    testWidgets('写注册表失败时开关回滚到关闭并提示', (tester) async {
      autoStart.failOnWrite = true;
      await _pump(tester);

      await tester.tap(_autoStartSwitchFinder(tester));
      await tester.pump();
      await tester.pump();

      expect(autoStart.writes, [true]);
      expect(_autoStartSwitch(tester).value, isFalse);
      expect(find.text('设置开机自启失败'), findsOneWidget);

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    });

    testWidgets('回读结果与写入目标不一致时以 OS 为准', (tester) async {
      autoStart.silentWriteFailure = true;
      await _pump(tester);

      await tester.tap(_autoStartSwitchFinder(tester));
      await tester.pump();
      await tester.pump();

      expect(_autoStartSwitch(tester).value, isFalse);
      expect(find.text('设置开机自启失败'), findsOneWidget);

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    });
  });

  group('移动端形态', () {
    testWidgets('移动专属三组在播放页原样显示，主页面无「桌面」分组', (tester) async {
      debugDesktopFormFactorOverride = false;
      await _pump(tester);

      expect(find.text('桌面'), findsNothing);
      expect(find.text('登录时自动启动'), findsNothing);
      expect(find.text('关闭时最小化到托盘'), findsNothing);
      expect(find.text('重置窗口'), findsNothing);

      expect(find.text('下载位置'), findsOneWidget);

      expect(find.text('车机显示'), findsNothing);

      await _openPlaybackSettings(tester);
      expect(find.text('连接新音频设备自动播放'), findsOneWidget);
      expect(find.text('后台打断机制'), findsOneWidget);
      expect(find.text('增加听歌时长'), findsOneWidget);
      expect(find.text('歌词页切歌键'), findsOneWidget);
    });

    testWidgets('歌词页切歌键瓦片：默认关，点击后写回 controller 并即时刷新', (tester) async {
      debugDesktopFormFactorOverride = false;
      final player = _FakePlayer();
      await _pump(tester, player: player);
      await _openPlaybackSettings(tester);

      expect(find.text('歌词页切歌键'), findsOneWidget);
      final switchFinder = _switchFinderForText(tester, '歌词页切歌键');
      expect(tester.widget<Switch>(switchFinder).value, isFalse);

      await tester.tap(find.text('歌词页切歌键'));
      await tester.pump();

      expect(player.lyricPageSkipWrites, [true]);
      expect(player.lyricPageSkipButtonsEnabled, isTrue);
      expect(tester.widget<Switch>(switchFinder).value, isTrue);
    });

    testWidgets('车机模式下车机、PC 专属场景隐藏歌词页切歌键', (tester) async {
      debugDesktopFormFactorOverride = false;
      await _pump(tester, theme: _FakeTheme(carModeEnabled: true));

      await _openPlaybackSettings(tester);
      expect(find.text('歌词页切歌键'), findsNothing);

      expect(find.text('播放页保持屏幕常亮'), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();
      await _openAppearanceSettings(tester);
      expect(find.text('车机显示'), findsOneWidget);
      expect(find.text('恢复默认车机显示'), findsOneWidget);
    });

    testWidgets('车机设备（即使手动关闭车机模式）同样隐藏歌词页切歌键', (tester) async {
      debugDesktopFormFactorOverride = false;
      await _pump(tester, theme: _FakeTheme(isAutomotiveDevice: true));

      await _openPlaybackSettings(tester);
      expect(find.text('歌词页切歌键'), findsNothing);
      expect(find.text('播放页保持屏幕常亮'), findsOneWidget);
    });

    testWidgets('切换车机模式后歌词页切歌键与车机显示即时显隐', (tester) async {
      debugDesktopFormFactorOverride = false;
      final theme = _FakeTheme();
      await _pump(tester, theme: theme);

      await _openPlaybackSettings(tester);
      expect(find.text('歌词页切歌键'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      theme.carModeEnabled = true;
      theme.notifyListeners();
      await tester.pump();

      await _openAppearanceSettings(tester);
      expect(find.text('车机显示'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await _openPlaybackSettings(tester);
      expect(find.text('歌词页切歌键'), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();

      theme.carModeEnabled = false;
      theme.notifyListeners();
      await tester.pump();

      await _openPlaybackSettings(tester);
      expect(find.text('歌词页切歌键'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await _openAppearanceSettings(tester);
      expect(find.text('车机显示'), findsNothing);
    });

    testWidgets('手机视口也显示横屏/车机开关（残留值可改）', (tester) async {
      debugDesktopFormFactorOverride = false;

      await _pump(tester, size: const Size(400, 20000));

      await _openAppearanceSettings(tester);
      expect(find.text('横屏模式'), findsOneWidget);
      expect(find.text('车机模式'), findsOneWidget);
    });

    testWidgets('移动端形态下即使运行在 Windows 上也不显示 Windows 限制提示', (tester) async {
      debugDesktopFormFactorOverride = false;
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        await _pump(tester);

        await _openPlaybackSettings(tester);
        expect(find.text('响度均衡'), findsOneWidget);
        expect(find.text('基于 EBU R128 LUFS 标准化，降低各首歌曲音量差异'), findsOneWidget);
        expect(find.textContaining('Windows 仅支持压低偏响歌曲'), findsNothing);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('Windows 宿主 + FORCE_MOBILE 预览移动端布局时，常亮开关依然展示', (tester) async {
      debugDesktopFormFactorOverride = false;
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        await _pump(tester);

        await _openPlaybackSettings(tester);
        expect(find.text('播放页保持屏幕常亮'), findsOneWidget);

        expect(find.text('后台打断机制'), findsOneWidget);
        expect(find.text('增加听歌时长'), findsOneWidget);
        expect(find.text('歌词页切歌键'), findsOneWidget);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  });

  group('桌面形态响度提示', () {
    testWidgets('桌面形态在 Windows 平台上不显示平台限制提示（mpv 后端已支持放大）', (tester) async {
      debugDesktopFormFactorOverride = true;
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        await _pump(tester);

        await _openPlaybackSettings(tester);
        expect(find.text('响度均衡'), findsOneWidget);
        expect(find.text('基于 EBU R128 LUFS 标准化，降低各首歌曲音量差异'), findsOneWidget);
        expect(find.textContaining('仅支持压低'), findsNothing);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  });
}

Switch _autoStartSwitch(WidgetTester tester) =>
    tester.widget<Switch>(_autoStartSwitchFinder(tester));

Finder _autoStartSwitchFinder(WidgetTester tester) =>
    _switchFinderForText(tester, '登录时自动启动');

Finder _switchFinderForText(WidgetTester tester, String text) {
  final row = find.ancestor(of: find.text(text), matching: find.byType(Row));
  final switches = find.descendant(
    of: row.first,
    matching: find.byType(Switch),
  );
  expect(switches, findsOneWidget, reason: '未找到「$text」所在瓦片的开关');
  return switches;
}

Future<void> _openPlaybackSettings(WidgetTester tester) async {
  await tester.tap(find.text('播放设置'));
  await tester.pumpAndSettle();
}

Future<void> _openAppearanceSettings(WidgetTester tester) async {
  await tester.tap(find.text('主题与显示'));
  await tester.pumpAndSettle();
}

Future<void> _pump(
  WidgetTester tester, {
  _FakePlayer? player,
  _FakeTheme? theme,
  Size size = const Size(1080, 20000),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final vipClaim = _FakeVipClaim();
  await tester.pumpWidget(
    MaterialApp(
      navigatorKey: Toast.navigatorKey,
      theme: ThemeData(pageTransitionsTheme: _noPageTransitions),
      home: Scaffold(
        body: SettingsPage(
          api: _FakeApi(),
          auth: _FakeAuth(vipClaim),
          player: player ?? _FakePlayer(),
          theme: theme ?? _FakeTheme(),
        ),
      ),
    ),
  );

  await tester.pump();
  await tester.pump();
}

const _noPageTransitions = PageTransitionsTheme(
  builders: {
    TargetPlatform.android: _NoTransitionsBuilder(),
    TargetPlatform.iOS: _NoTransitionsBuilder(),
    TargetPlatform.windows: _NoTransitionsBuilder(),
    TargetPlatform.linux: _NoTransitionsBuilder(),
    TargetPlatform.macOS: _NoTransitionsBuilder(),
  },
);

class _NoTransitionsBuilder extends PageTransitionsBuilder {
  const _NoTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return child;
  }
}

class _RecordingAutoStartManager implements AutoStartManager {
  bool _enabled = false;
  bool failOnWrite = false;
  bool silentWriteFailure = false;
  int reads = 0;
  final List<bool> writes = [];

  @override
  Future<bool> isEnabled() async {
    reads++;
    return _enabled;
  }

  @override
  Future<void> setEnabled(bool enabled) async {
    writes.add(enabled);
    if (failOnWrite) {
      throw Exception('注册表写入被拒绝');
    }
    if (!silentWriteFailure) {
      _enabled = enabled;
    }
  }
}

class _LaunchAtStartupNoop implements AutoStartManager {
  @override
  Future<bool> isEnabled() async => false;

  @override
  Future<void> setEnabled(bool enabled) async {}
}

class _FakeVipClaim extends ChangeNotifier implements VipBackgroundTask {
  @override
  String statusText() => '未开启';

  @override
  bool get autoEnabled => false;

  @override
  bool get isClaiming => false;

  @override
  String get lastMessage => '';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAuth extends ChangeNotifier implements AuthController {
  _FakeAuth(this.vipClaim);

  @override
  final VipBackgroundTask vipClaim;

  @override
  bool get isLoading => false;

  @override
  List<SavedAccount> get savedAccounts => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakePlayer extends ChangeNotifier implements PlayerController {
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
  bool lyricPageSkipButtonsEnabled = false;

  @override
  LyricMotionStyle get lyricMotionStyle => LyricMotionStyle.standard;

  final List<bool> lyricPageSkipWrites = [];

  @override
  Future<void> setLyricPageSkipButtonsEnabled(bool enabled) async {
    lyricPageSkipWrites.add(enabled);
    lyricPageSkipButtonsEnabled = enabled;
    notifyListeners();
  }

  @override
  bool searchPlayReplaceQueue = false;

  @override
  Future<void> setSearchPlayReplaceQueue(bool enabled) async {
    searchPlayReplaceQueue = enabled;
    notifyListeners();
  }

  @override
  String voiceSearchMode = 'all';

  @override
  Future<void> setVoiceSearchMode(String mode) async {
    voiceSearchMode = mode == 'first' ? 'first' : 'all';
    notifyListeners();
  }

  @override
  bool get showUnavailableSongs => false;

  @override
  bool keepScreenOnEnabled = true;

  @override
  Future<void> setKeepScreenOnEnabled(bool enabled) async {
    keepScreenOnEnabled = enabled;
    notifyListeners();
  }

  @override
  AudioQuality get audioQuality => AudioQuality.standard;

  @override
  bool get smartQualityEnabled => true;

  @override
  bool get autoPlayOnStartupEnabled => false;

  @override
  bool get autoPlayOnDeviceConnected => false;

  @override
  bool get loudnessEnabled => false;

  @override
  bool get isAudioEffectsSupported => false;

  @override
  bool get audioInterruptionEnabled => false;

  @override
  bool get autoResumeAfterInterruption => false;
  @override
  bool get autoPauseOnDeviceDisconnect => true;

  @override
  bool get addListeningTimeEnabled => false;

  @override
  bool get allowCellularPrecache => false;

  @override
  bool get isDesktopLyricsSupported => true;

  @override
  bool get desktopLyricsEnabled => false;

  @override
  StatusBarLyricsSettings statusBarLyricsSettings =
      const StatusBarLyricsSettings();

  @override
  bool get isBluetoothLyricsSupported => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeTheme extends ChangeNotifier implements ThemeController {
  @override
  bool get isCoolQuack => false;

  @override
  UiStyle get uiStyle => UiStyle.material;

  @override
  Future<void> setUiStyle(UiStyle style) async {}

  @override
  bool get googlePalette => false;

  @override
  Future<void> setGooglePalette(bool enabled) async {}

  @override
  bool get useSystemFont => false;

  @override
  String get appFont => 'sourceHan';

  @override
  bool get glassEnabled => true;

  @override
  BackgroundCrop get backgroundCrop => BackgroundCrop.center;

  @override
  bool get hasExplicitCarModeChoice => false;

  @override
  bool get automotiveDetectionPending => false;

  @override
  bool showHotSearch = false;

  @override
  Future<void> setShowHotSearch(bool show) async {
    showHotSearch = show;
    notifyListeners();
  }

  _FakeTheme({this.carModeEnabled = false, this.isAutomotiveDevice = false});

  @override
  ThemeMode get themeMode => ThemeMode.system;

  @override
  String get themeModeLabel => '跟随系统';

  @override
  bool carModeEnabled;

  @override
  bool isAutomotiveDevice;

  @override
  double get fontScale => 1.0;

  @override
  HomeIdentifyIconStyle homeIdentifyIconStyle = HomeIdentifyIconStyle.waveform;

  @override
  StartupPage startupPage = StartupPage.recommended;

  @override
  bool get libraryCloudInQuickGrid => false;

  @override
  Future<void> setLibraryCloudInQuickGrid(bool enabled) async {}

  @override
  Color get seedColor => const Color(0xFF5B6CF9);

  @override
  bool get backgroundEnabled => false;

  @override
  String? get backgroundImagePath => null;

  @override
  double get backgroundOpacity => 0.15;

  @override
  bool get hasCustomSeedColor => false;

  @override
  bool get landscapeEnabled => false;

  @override
  Future<void> setSeedColor(Color color) async {}

  @override
  Future<void> setBackgroundEnabled(bool enabled) async {}

  @override
  Future<void> setBackgroundOpacity(double opacity) async {}

  @override
  Future<bool> pickAndSetBackgroundImage() async => false;

  @override
  Future<bool> clearBackgroundImage() async => true;

  @override
  Future<void> setLandscapeEnabled(bool enabled, bool isTablet) async {}

  @override
  Future<bool> setCarModeEnabled(bool enabled) async => true;

  @override
  Future<void> setFontScale(double scale) async {}

  @override
  double get carDisplayScale => 1.0;

  @override
  double get carMarginTop => 0;

  @override
  double get carMarginBottom => 0;

  @override
  bool get hasCustomCarDisplay => false;

  @override
  Future<void> setCarDisplayScale(double scale) async {}

  @override
  Future<void> setCarMarginTop(double margin) async {}

  @override
  Future<void> setCarMarginBottom(double margin) async {}

  @override
  Future<void> resetCarDisplay() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeApi implements MusicApi {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
