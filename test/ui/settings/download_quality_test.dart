import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:coolquack_music/controllers/download_controller.dart';
import 'package:coolquack_music/controllers/player_controller.dart';
import 'package:coolquack_music/models/music_models.dart';
import 'package:coolquack_music/ui/settings/download_quality_settings.dart';
import 'package:coolquack_music/ui/settings/storage_settings_section.dart';

class _FakeDownloads extends ChangeNotifier implements DownloadController {
  _FakeDownloads({AudioQuality? initialOverride}) : _override = initialOverride;

  AudioQuality? _override;

  final List<AudioQuality?> writes = [];

  bool saveCover = false;

  @override
  bool get saveCoverFile => saveCover;

  @override
  Future<void> setSaveCoverFile(bool enabled) async {
    saveCover = enabled;
    notifyListeners();
  }

  @override
  AudioQuality? get downloadQualityOverride => _override;

  @override
  Future<void> setDownloadQuality(AudioQuality? quality) async {
    writes.add(quality);
    _override = quality;
    notifyListeners();
  }

  bool _saveLyricsFile = false;

  @override
  bool get saveLyricsFile => _saveLyricsFile;

  @override
  Future<void> setSaveLyricsFile(bool enabled) async {
    _saveLyricsFile = enabled;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakePlayer extends ChangeNotifier implements PlayerController {
  _FakePlayer(this._audioQuality);

  AudioQuality _audioQuality;

  @override
  AudioQuality get audioQuality => _audioQuality;

  @override
  Future<void> setAudioQuality(
    AudioQuality quality, {
    bool reloadCurrent = false,
  }) async {
    _audioQuality = quality;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();

    SharedPreferences.setMockInitialValues({});
  });

  Widget wrap(Widget child) {
    return MaterialApp(
      home: Scaffold(body: SizedBox(width: 420, child: child)),
    );
  }

  Widget buildTile(_FakeDownloads downloads, _FakePlayer player) {
    return wrap(DownloadQualitySettings(downloads: downloads, player: player));
  }

  testWidgets('默认跟随播放音质，副标题带当前档位', (tester) async {
    final downloads = _FakeDownloads();
    await tester.pumpWidget(
      buildTile(downloads, _FakePlayer(AudioQuality.high)),
    );

    expect(find.text('下载音质'), findsOneWidget);

    expect(find.text('跟随播放音质（当前 320K）'), findsOneWidget);

    expect(downloads.writes, isEmpty);
  });

  testWidgets('播放音质改变后「跟随」副标题即时刷新', (tester) async {
    final downloads = _FakeDownloads();
    final player = _FakePlayer(AudioQuality.high);
    await tester.pumpWidget(buildTile(downloads, player));

    await player.setAudioQuality(AudioQuality.lossless);
    await tester.pump();

    expect(find.text('跟随播放音质（当前 FLAC）'), findsOneWidget);
    expect(find.text('跟随播放音质（当前 320K）'), findsNothing);
  });

  testWidgets('点击下载音质弹出四档选项', (tester) async {
    await tester.pumpWidget(
      buildTile(_FakeDownloads(), _FakePlayer(AudioQuality.high)),
    );

    await tester.tap(find.text('下载音质'));
    await tester.pumpAndSettle();

    expect(find.text('跟随播放音质'), findsOneWidget);
    expect(find.text('标准音质  128K'), findsOneWidget);
    expect(find.text('高品音质  320K'), findsOneWidget);
    expect(find.text('无损音质  FLAC'), findsOneWidget);

    expect(find.textContaining('播放音质变了下载也跟着变'), findsOneWidget);
    expect(find.textContaining('该曲无无损源时自动降级'), findsOneWidget);
  });

  testWidgets('选择无损后副标题变为 FLAC，并写入 controller', (tester) async {
    final downloads = _FakeDownloads();
    await tester.pumpWidget(
      buildTile(downloads, _FakePlayer(AudioQuality.high)),
    );

    await tester.tap(find.text('下载音质'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('无损音质  FLAC'));
    await tester.pumpAndSettle();

    expect(downloads.writes, [AudioQuality.lossless]);
    expect(find.text('无损音质（FLAC）'), findsOneWidget);
    expect(find.text('跟随播放音质（当前 320K）'), findsNothing);
  });

  testWidgets('已选固定档位时点「跟随播放音质」写回 null，而不是被当成取消', (tester) async {
    final downloads = _FakeDownloads(initialOverride: AudioQuality.lossless);
    await tester.pumpWidget(
      buildTile(downloads, _FakePlayer(AudioQuality.high)),
    );
    expect(find.text('无损音质（FLAC）'), findsOneWidget);

    await tester.tap(find.text('下载音质'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('跟随播放音质'));
    await tester.pumpAndSettle();

    expect(downloads.writes, [null]);
    expect(find.text('跟随播放音质（当前 320K）'), findsOneWidget);
  });

  testWidgets('注入 downloads 后「存储与下载」分节内出现下载音质行', (tester) async {
    await tester.pumpWidget(
      wrap(
        StorageSettingsSection(
          downloads: _FakeDownloads(initialOverride: AudioQuality.standard),
          player: _FakePlayer(AudioQuality.high),
          onOpenManager: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('下载位置'), findsOneWidget);
    expect(find.text('下载音质'), findsOneWidget);
    expect(find.text('标准音质（128K）'), findsOneWidget);
  });

  testWidgets('downloads 为 null 时不渲染下载音质行', (tester) async {
    await tester.pumpWidget(
      wrap(
        StorageSettingsSection(
          downloads: null,
          player: _FakePlayer(AudioQuality.high),
          onOpenManager: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('下载位置'), findsOneWidget);
    expect(find.text('下载音质'), findsNothing);
  });
}
