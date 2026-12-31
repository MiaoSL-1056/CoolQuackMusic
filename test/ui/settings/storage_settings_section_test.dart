import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:coolquack_music/controllers/download_controller.dart';
import 'package:coolquack_music/controllers/player_controller.dart';
import 'package:coolquack_music/models/music_models.dart';
import 'package:coolquack_music/ui/form_factor.dart';
import 'package:coolquack_music/ui/settings/download_path_input_dialog.dart';
import 'package:coolquack_music/ui/settings/storage_settings_section.dart';

class _FakeDownloads extends ChangeNotifier implements DownloadController {
  bool saveLyrics = false;
  int setCalls = 0;

  @override
  bool get saveLyricsFile => saveLyrics;

  @override
  Future<void> setSaveLyricsFile(bool enabled) async {
    setCalls++;
    saveLyrics = enabled;
    notifyListeners();
  }

  bool saveCover = false;

  @override
  bool get saveCoverFile => saveCover;

  @override
  Future<void> setSaveCoverFile(bool enabled) async {
    saveCover = enabled;
    notifyListeners();
  }

  @override
  AudioQuality? get downloadQualityOverride => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakePlayer extends ChangeNotifier implements PlayerController {
  @override
  AudioQuality get audioQuality => AudioQuality.standard;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    debugDesktopFormFactorOverride = true;
    addTearDown(() => debugDesktopFormFactorOverride = null);
  });

  Future<_FakeDownloads> pumpSection(WidgetTester tester) async {
    final downloads = _FakeDownloads();
    tester.view.physicalSize = const Size(1400, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              StorageSettingsSection(
                downloads: downloads,
                player: _FakePlayer(),
                onOpenManager: () {},
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    return downloads;
  }

  testWidgets('「存储与下载」分节直接暴露「同时保存 LRC 歌词」开关', (tester) async {
    final downloads = await pumpSection(tester);

    expect(find.text('同时保存 LRC 歌词'), findsOneWidget);
    expect(find.text('缓存管理'), findsOneWidget);

    await tester.tap(find.text('同时保存 LRC 歌词'));
    await tester.pump();
    expect(downloads.setCalls, 1);
    expect(downloads.saveLyrics, isTrue);

    final tile = tester.widget<Switch>(find.byType(Switch).first);
    expect(tile.value, isTrue);

    await tester.tap(find.byType(Switch).first);
    await tester.pump();
    expect(downloads.setCalls, 2);
    expect(downloads.saveLyrics, isFalse);
  });

  testWidgets('点「下载位置」弹出可输入路径、也可浏览的弹窗', (tester) async {
    await pumpSection(tester);

    await tester.tap(find.text('下载位置'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(DownloadPathInputDialog), findsOneWidget);
    expect(find.text('浏览'), findsOneWidget);

    await tester.tap(find.text('取消'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(DownloadPathInputDialog), findsNothing);
  });

  testWidgets('桌面最小窗口（360 宽）下不溢出', (tester) async {
    final downloads = _FakeDownloads();
    tester.view.physicalSize = const Size(360, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              StorageSettingsSection(
                downloads: downloads,
                player: _FakePlayer(),
                onOpenManager: () {},
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('同时保存 LRC 歌词'), findsOneWidget);
  });
}
