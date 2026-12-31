import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:coolquack_music/controllers/download_controller.dart';
import 'package:coolquack_music/models/music_models.dart';
import 'package:coolquack_music/services/download_service.dart';
import 'package:coolquack_music/services/music_api.dart';

void main() {
  late Directory tmpRoot;
  late Directory currentDir;
  late Directory legacyDir;
  late Directory legacyKaDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tmpRoot = await Directory.systemTemp.createTemp('coolquack_reconcile_');
    currentDir = Directory('${tmpRoot.path}/current')
      ..createSync(recursive: true);
    legacyDir = Directory('${tmpRoot.path}/legacy_coolquack')
      ..createSync(recursive: true);
    legacyKaDir = Directory('${tmpRoot.path}/legacy_ka')
      ..createSync(recursive: true);
  });

  tearDown(() async {
    try {
      await tmpRoot.delete(recursive: true);
    } catch (_) {}
  });

  File writeFile(String path, [String content = 'audio-bytes']) {
    final file = File(path);
    file.createSync(recursive: true);
    file.writeAsStringSync(content);
    return file;
  }

  DownloadController buildController({
    bool withLegacyDirs = true,
    bool customDirUnavailable = false,
  }) {
    return DownloadController(
      _FakeDownloadService(
        currentDir: currentDir,
        legacyDirs: withLegacyDirs ? [legacyDir, legacyKaDir] : const [],
        customDirUnavailable: customDirUnavailable,
      ),
      _FakeApi(),
    );
  }

  Future<void> seedIndex(Song song, String filePath) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'coolquack_downloads_index',
      jsonEncode([
        {
          'song': song.toCache(),
          'quality': '128',
          'filePath': filePath,
          'downloadedAt': '2026-09-01T00:00:00.000',
        },
      ]),
    );
  }

  Future<String> readIndex() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('coolquack_downloads_index') ?? '';
  }

  test('外部删除：文件到处不存在 → 移除条目并持久化', () async {
    final goneDir = Directory('${tmpRoot.path}/gone')..createSync();
    File('${goneDir.path}/a.mp3').writeAsBytesSync([1, 2, 3]);
    File('${goneDir.path}/a.mp3').deleteSync();
    final controller = buildController();
    await seedIndex(_song, '${goneDir.path}/a.mp3');

    await controller.initialize();

    expect(controller.downloadEntries, isEmpty);
    expect(jsonDecode(await readIndex()), isEmpty);

    expect(await controller.reconcileDownloads(), 0);
  });

  test('目录整体不可见（外置盘/NAS 离线口径）→ 保留条目不移除', () async {
    final controller = buildController();
    await seedIndex(_song, '${tmpRoot.path}/offline_volume/a.mp3');

    await controller.initialize();

    final entry = controller.entryFor(_song);
    expect(entry?.status, DownloadStatus.downloaded);
    expect(entry?.filePath, '${tmpRoot.path}/offline_volume/a.mp3');
  });

  test('历史目录迁移：文件仍在旧目录 → 搬入当前目录并重写路径', () async {
    final legacyPath = writeFile('${legacyDir.path}/a.mp3').path;
    final controller = buildController();
    await seedIndex(_song, legacyPath);

    await controller.initialize();

    final entry = controller.entryFor(_song);
    expect(entry?.status, DownloadStatus.downloaded);
    expect(entry?.filePath, '${currentDir.path}/a.mp3');
    expect(File('${currentDir.path}/a.mp3').existsSync(), isTrue);
    expect(File(legacyPath).existsSync(), isFalse);
  });

  test('改名错位找回：索引指向 coolquack 名目录、文件留在 ka_music 目录', () async {
    final kaPath = writeFile('${legacyKaDir.path}/a.mp3').path;
    final controller = buildController();
    await seedIndex(_song, '${legacyDir.path}/a.mp3');

    await controller.initialize();

    final entry = controller.entryFor(_song);
    expect(entry?.filePath, '${currentDir.path}/a.mp3');
    expect(File(kaPath).existsSync(), isFalse);
    expect(File('${currentDir.path}/a.mp3').existsSync(), isTrue);
  });

  test('当前目录同名采用：索引路径失效但当前目录已有同名文件 → 直接采用', () async {
    writeFile('${currentDir.path}/a.mp3');
    final controller = buildController();
    await seedIndex(_song, '${tmpRoot.path}/elsewhere/a.mp3');

    await controller.initialize();

    final entry = controller.entryFor(_song);
    expect(entry?.status, DownloadStatus.downloaded);
    expect(entry?.filePath, '${currentDir.path}/a.mp3');
  });

  test('同名同大小冲突：索引指向现有文件，历史目录源文件保留', () async {
    writeFile('${currentDir.path}/a.mp3', 'same-len');
    final legacyPath = writeFile('${legacyDir.path}/a.mp3', 'same-len').path;
    final controller = buildController();
    await seedIndex(_song, legacyPath);

    await controller.initialize();

    final entry = controller.entryFor(_song);
    expect(entry?.filePath, '${currentDir.path}/a.mp3');

    expect(File(legacyPath).existsSync(), isTrue);
  });

  test('同名不同大小：换 "(2)" 名搬入，两份都在', () async {
    writeFile('${currentDir.path}/a.mp3', 'x');
    final legacyPath = writeFile(
      '${legacyDir.path}/a.mp3',
      'much-longer-content',
    ).path;
    final controller = buildController();
    await seedIndex(_song, legacyPath);

    await controller.initialize();

    final entry = controller.entryFor(_song);
    expect(entry?.filePath, '${currentDir.path}/a (2).mp3');
    expect(File('${currentDir.path}/a.mp3').existsSync(), isTrue);
    expect(File('${currentDir.path}/a (2).mp3').existsSync(), isTrue);
    expect(File(legacyPath).existsSync(), isFalse);
  });

  test('在播文件不搬移：条目与文件保持原位', () async {
    final legacyPath = writeFile('${legacyDir.path}/a.mp3').path;
    final controller = buildController()
      ..playingPathProvider = () => legacyPath;
    await seedIndex(_song, legacyPath);

    await controller.initialize();

    final entry = controller.entryFor(_song);
    expect(entry?.filePath, legacyPath);
    expect(File(legacyPath).existsSync(), isTrue);
  });

  test('下载中条目不受对账影响', () async {
    final service = _FakeDownloadService(
      currentDir: currentDir,
      legacyDirs: const [],
      hangTransfers: true,
    );
    final controller = DownloadController(service, _FakeApi());

    final downloadFuture = controller.download(_song, AudioQuality.standard);
    await _drain();

    final removed = await controller.reconcileDownloads();

    expect(removed, 0);
    expect(controller.entryFor(_song)?.status, DownloadStatus.downloading);

    service.completeHang();
    await downloadFuture;
  });

  test('移动端口径：无历史目录时仅做外部删除同步', () async {
    final controller = buildController(withLegacyDirs: false);
    await seedIndex(_song, '${legacyDir.path}/a.mp3');

    final legacyPath = writeFile('${legacyDir.path}/a.mp3').path;

    await controller.initialize();

    final entry = controller.entryFor(_song);
    expect(entry?.filePath, legacyPath);
    expect(File(legacyPath).existsSync(), isTrue);
  });

  test('同 hash 重复条目：丢失文件的后条不顶掉好条', () async {
    final goodPath = writeFile('${currentDir.path}/a.mp3').path;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'coolquack_downloads_index',
      jsonEncode([
        {'song': _song.toCache(), 'quality': '128', 'filePath': goodPath},

        {
          'song': _song.toCache(),
          'quality': '320',
          'filePath': '${tmpRoot.path}/gone/a.mp3',
        },
      ]),
    );
    final controller = buildController();

    await controller.initialize();

    expect(controller.entryFor(_song)?.filePath, goodPath);
    expect(controller.downloadedSongs, hasLength(1));
  });

  test('同 hash 重复条目：两条文件都在 → 沿用后条覆盖语义', () async {
    writeFile('${currentDir.path}/a.mp3');
    final laterPath = writeFile('${currentDir.path}/b.mp3').path;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'coolquack_downloads_index',
      jsonEncode([
        {
          'song': _song.toCache(),
          'quality': '128',
          'filePath': '${currentDir.path}/a.mp3',
        },
        {'song': _song.toCache(), 'quality': '320', 'filePath': laterPath},
      ]),
    );
    final controller = buildController();

    await controller.initialize();

    expect(controller.entryFor(_song)?.filePath, laterPath);
  });

  test('索引路径带反斜杠分隔符（Windows 混合分隔）：按文件名在当前目录找回', () async {
    writeFile('${currentDir.path}/a.mp3');
    final controller = buildController();
    await seedIndex(_song, r'Z:\nonexistent_coolquack\a.mp3');

    await controller.initialize();

    expect(controller.entryFor(_song)?.filePath, '${currentDir.path}/a.mp3');
  });

  test('自定义目录解析不到（权限被回收）→ 不按外部删除裁剪索引', () async {
    final goneDir = Directory('${tmpRoot.path}/gone_custom')..createSync();
    final controller = buildController(customDirUnavailable: true);
    await seedIndex(_song, '${goneDir.path}/a.mp3');

    await controller.initialize();

    final entry = controller.entryFor(_song);
    expect(entry?.status, DownloadStatus.downloaded);
    expect(entry?.filePath, '${goneDir.path}/a.mp3');
  });

  test('下载根不可用（卷断开/共享盘失联）：不裁剪，条目保留', () async {
    final controller = DownloadController(
      _FakeDownloadService(
        currentDir: currentDir,
        legacyDirs: const [],
        failDownloadDir: true,
      ),
      _FakeApi(),
    );
    await seedIndex(_song, '${tmpRoot.path}/gone/a.mp3');

    await controller.initialize();

    final entry = controller.entryFor(_song);
    expect(entry?.status, DownloadStatus.downloaded);
    expect(entry?.filePath, '${tmpRoot.path}/gone/a.mp3');
  });
}

const _song = Song(id: '1', title: '测试歌曲', artist: '测试歌手', hash: 'h1');

Future<void> _drain() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

class _FakeDownloadService implements DownloadService {
  _FakeDownloadService({
    required this.currentDir,
    required this.legacyDirs,
    this.hangTransfers = false,
    this.failDownloadDir = false,
    this.customDirUnavailable = false,
  });

  final Directory currentDir;
  final List<Directory> legacyDirs;
  final bool hangTransfers;

  final bool failDownloadDir;

  final bool customDirUnavailable;

  final Completer<void> _hangCompleter = Completer<void>();
  final DownloadService _real = DownloadService();

  void completeHang() => _hangCompleter.complete();

  @override
  Future<Directory> downloadDir() async {
    if (failDownloadDir) throw const FileSystemException('volume offline');
    if (!currentDir.existsSync()) currentDir.createSync(recursive: true);
    return currentDir;
  }

  @override
  Future<bool> customDownloadDirUnavailable() async => customDirUnavailable;

  @override
  Future<List<Directory>> legacyDownloadDirs() async => legacyDirs;

  @override
  String resolveNonCollidingPath(String targetPath, String partPath) =>
      _real.resolveNonCollidingPath(targetPath, partPath);

  @override
  Future<int> fileSize(String path) async {
    final file = File(path);
    return file.existsSync() ? file.lengthSync() : 0;
  }

  @override
  Future<void> prunePlayCache(
    List<({String cacheKey, String filePath, DateTime cachedAt})> entries, {
    int? maxBytes,
    Set<String> excludePaths = const {},
  }) async {}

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
    if (hangTransfers) {
      await _hangCompleter.future;
    }
    return '${currentDir.path}/${song.hash}.mp3';
  }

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
    return PlayUrl(url: 'http://fake/${song.hash}.mp3', hash: song.hash);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
