import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:coolquack_music/controllers/download_controller.dart';
import 'package:coolquack_music/models/music_models.dart';
import 'package:coolquack_music/services/download_metadata_writer.dart';
import 'package:coolquack_music/services/download_service.dart';
import 'package:coolquack_music/services/music_api.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmpDir;
  late _RecordingService service;
  late DownloadController controller;

  const song = Song(id: '1', title: '顺序歌', artist: '歌手', hash: 'order_song');

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tmpDir = await Directory.systemTemp.createTemp('coolquack_scan_order_');
    service = _RecordingService(dir: tmpDir);
    controller = DownloadController(service, _FakeApi());
    await controller.initialize();
  });

  tearDown(() async {
    try {
      await tmpDir.delete(recursive: true);
    } catch (_) {}
  });

  test('新下载：落盘 → 写标签 → 扫媒体库', () async {
    await controller.download(song, AudioQuality.standard);

    expect(service.calls, [
      'download',
      'writeDownloadMetadata',
      'scanForMediaLibrary',
    ]);
    expect(controller.entryFor(song)?.status, DownloadStatus.downloaded);

    expect(controller.entryFor(song)?.filePath, isNotNull);
  });

  test('写标签抛异常：仍然扫描，且下载仍算成功', () async {
    service.failTagWrite = true;

    await controller.download(song, AudioQuality.standard);

    expect(service.calls, [
      'download',
      'writeDownloadMetadata',
      'scanForMediaLibrary',
    ]);
    expect(controller.entryFor(song)?.status, DownloadStatus.downloaded);
  });

  test('扫描抛异常：不影响下载结果（不计为失败）', () async {
    service.failScan = true;

    await controller.download(song, AudioQuality.standard);

    final entry = controller.entryFor(song);
    expect(entry?.status, DownloadStatus.downloaded);
    expect(entry?.filePath, isNotNull);
  });

  test('传输期间销毁：不写标签、不扫描、不写索引', () async {
    service.downloadGate = Completer<void>();
    final future = controller.download(song, AudioQuality.standard);
    await _drain();
    expect(service.calls, ['download']);

    controller.dispose();
    service.downloadGate!.complete();
    await future;

    expect(service.calls, ['download'], reason: '销毁后不应再进入收尾链路');

    expect(controller.entryFor(song)?.filePath, isNull);
  });
}

Future<void> _drain() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

class _RecordingService implements DownloadService {
  _RecordingService({required this.dir});

  final Directory dir;

  final List<String> calls = [];

  bool failTagWrite = false;
  bool failScan = false;

  Completer<void>? downloadGate;

  @override
  Future<Directory> downloadDir() async {
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir;
  }

  @override
  Future<List<Directory>> legacyDownloadDirs() async => const [];

  @override
  Future<bool> customDownloadDirUnavailable() async => false;

  @override
  String resolveNonCollidingPath(String targetPath, String partPath) =>
      targetPath;

  @override
  Future<int> fileSize(String path) async {
    final file = File(path);
    return file.existsSync() ? file.lengthSync() : 0;
  }

  @override
  String cacheKeyFor(Song song, AudioQuality quality) =>
      '${song.hash}_${quality.apiValue}';

  @override
  Set<String> inFlightKeysFor(DownloadTaskKind kind) => const {};

  @override
  Future<String> download({
    required Song song,
    required AudioQuality quality,
    required String url,
    required void Function(int received, int total) onProgress,
  }) async {
    calls.add('download');
    final gate = downloadGate;
    if (gate != null) await gate.future;
    final path = '${dir.path}/${song.hash}.mp3';
    File(path).writeAsStringSync('fake-audio-bytes');
    onProgress(1, 1);
    return path;
  }

  @override
  Future<DownloadMetadataResult> writeDownloadMetadata({
    required String filePath,
    required Song song,
    String? lyricsText,
    bool saveLyricsFile = false,
    bool saveCoverFile = false,
  }) async {
    calls.add('writeDownloadMetadata');
    if (failTagWrite) throw StateError('模拟写标签失败');
    return const DownloadMetadataResult(
      tagsWritten: true,
      lyricsEmbedded: false,
      sidecarWritten: false,
    );
  }

  @override
  Future<void> scanForMediaLibrary(String filePath) async {
    calls.add('scanForMediaLibrary');
    if (failScan) throw StateError('模拟扫描失败');
  }

  @override
  Future<void> prunePlayCache(
    List<({String cacheKey, String filePath, DateTime cachedAt})> entries, {
    int? maxBytes,
    Set<String> excludePaths = const {},
  }) async {}

  @override
  Future<void> deleteFile(String path) async {
    final file = File(path);
    if (file.existsSync()) await file.delete();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeApi implements MusicApi {
  @override
  Future<PlayUrl> songUrl(
    Song song, {
    AudioQuality quality = AudioQuality.standard,
    bool hashOnly = false,
  }) async {
    return PlayUrl(
      url: 'https://example.com/${song.hash}.mp3',
      hash: song.hash,
    );
  }

  @override
  Future<List<LyricLine>> lyrics(Song song) async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
