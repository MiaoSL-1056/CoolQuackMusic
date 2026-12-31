import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_config.dart';
import '../models/music_models.dart';
import 'android_storage_access.dart';
import 'audio_file_format.dart';
import 'download_metadata_writer.dart';
import 'flac_tag_writer.dart';
import 'id3_tag_writer.dart';
import 'image_disk_cache.dart';

enum DownloadTaskKind { download, playCache }

enum DownloadNameTemplate {
  artistTitle('artist-title', '歌手-歌名', '-', '周杰伦-晴天.mp3'),
  titleArtist('title-artist', '歌名-歌手', '-', '晴天-周杰伦.mp3'),
  artistTitleSpaced('artist-title-spaced', '歌手 - 歌名', ' - ', '周杰伦 - 晴天.mp3'),
  titleArtistSpaced('title-artist-spaced', '歌名 - 歌手', ' - ', '晴天 - 周杰伦.mp3');

  const DownloadNameTemplate(
    this.storedValue,
    this.label,
    this.separator,
    this.example,
  );

  final String storedValue;

  final String label;

  final String separator;

  final String example;
}

const Set<String> _legacyDownloadDirNameCandidates = {
  AppConfig.downloadDirName,
  AppConfig.legacyDownloadDirName,
  'KGGM',
};

class _PendingTask {
  _PendingTask({
    required this.kind,
    required this.song,
    required this.quality,
    required this.url,
    required this.completer,
    this.onProgress,
  });

  final DownloadTaskKind kind;
  final Song song;
  final AudioQuality quality;
  final String url;
  final Completer<String> completer;
  final void Function(int received, int total)? onProgress;
}

class DownloadService {
  DownloadService();

  static const String downloadDirOverrideKey = 'download_dir_override';

  static const String downloadNameTemplateKey =
      'settings.download_name_template';

  static DownloadNameTemplate nameTemplateFromStored(String? stored) =>
      DownloadNameTemplate.values.firstWhere(
        (t) => t.storedValue == stored,
        orElse: () => DownloadNameTemplate.artistTitle,
      );

  static String storedNameTemplateValue(DownloadNameTemplate template) =>
      template.storedValue;

  static Future<DownloadNameTemplate> loadNameTemplate() async {
    final prefs = await SharedPreferences.getInstance();
    return nameTemplateFromStored(prefs.getString(downloadNameTemplateKey));
  }

  Future<String> fileNameForTask(
    Song song,
    AudioQuality quality,
    DownloadTaskKind kind,
  ) {
    if (kind != DownloadTaskKind.download) {
      return Future.value(fileNameFor(song, quality));
    }
    return loadNameTemplate().then(
      (template) => fileNameFor(song, quality, template: template),
    );
  }

  static const String downloadDirOverrideHistoryKey =
      'download_dir_override_history';
  static const int _maxOverrideHistory = 10;

  static Future<String?> customDownloadDirOverride() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(downloadDirOverrideKey);
    if (raw == null || raw.trim().isEmpty) return null;
    return raw.trim();
  }

  static Future<void> setCustomDownloadDir(String? dir) async {
    final prefs = await SharedPreferences.getInstance();
    final previous = await customDownloadDirOverride();
    final next = (dir == null || dir.trim().isEmpty) ? null : dir.trim();
    if (previous != null && previous != next) {
      final history = List<String>.of(
        prefs.getStringList(downloadDirOverrideHistoryKey) ?? const [],
      )..remove(previous);
      history.insert(0, previous);
      while (history.length > _maxOverrideHistory) {
        history.removeLast();
      }
      await prefs.setStringList(downloadDirOverrideHistoryKey, history);
    }
    if (next == null) {
      await prefs.remove(downloadDirOverrideKey);
    } else {
      await prefs.setString(downloadDirOverrideKey, next);
    }
  }

  static Future<List<String>> customDownloadDirHistory() async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(downloadDirOverrideHistoryKey);
    if (list == null) return const [];
    return list.where((e) => e.trim().isNotEmpty).toList();
  }

  static Future<Directory> ensureWritableDir(String path) async {
    final dir = Directory(path);
    try {
      if (!dir.existsSync()) {
        await dir.create(recursive: true);
      }
      final probe = File(
        '${dir.path}${Platform.pathSeparator}.coolquack_write_test',
      );
      await probe.writeAsString('ok');
      await probe.delete();
      return dir;
    } catch (error) {
      throw StateError('该文件夹不可写，换一个位置试试（$error）');
    }
  }

  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(minutes: 10),
    ),
  );
  final Map<String, CancelToken> _cancelTokens = {};

  final Map<String, String> _partPaths = {};
  final int _maxConcurrent = AppConfig.maxConcurrentDownloads;
  int _running = 0;
  final List<_PendingTask> _queue = [];

  final Map<String, _PendingTask> _tasksByKey = {};

  static String _registryKey(DownloadTaskKind kind, String cacheKey) =>
      '${kind.name}:$cacheKey';

  _PendingTask _taskFor({
    required DownloadTaskKind kind,
    required Song song,
    required AudioQuality quality,
    required String url,
    void Function(int received, int total)? onProgress,
  }) {
    final existing =
        _tasksByKey[_registryKey(kind, cacheKeyFor(song, quality))];
    if (existing != null) {
      return existing;
    }
    final task = _PendingTask(
      kind: kind,
      song: song,
      quality: quality,
      url: url,
      completer: Completer<String>(),
      onProgress: onProgress,
    );
    _tasksByKey[_registryKey(kind, cacheKeyFor(song, quality))] = task;
    _enqueue(task);
    return task;
  }

  Future<Directory> downloadDir() async {
    if (Platform.isAndroid) {
      final custom = await customDownloadDirOverride();
      if (custom != null) {
        final resolved = await _resolveAndroidCustomDir(custom);
        if (resolved != null) return resolved;
      }

      try {
        if (await AndroidStorageAccess.hasSharedStorageAccess()) {
          return await _ensureDir(
            Directory('/storage/emulated/0/${AppConfig.publicMusicDirName}'),
          );
        }
      } catch (_) {}

      try {
        final external = await getExternalStorageDirectory();
        if (external != null) {
          return await _ensureDir(
            Directory('${external.path}/${AppConfig.downloadDirName}'),
          );
        }
      } catch (_) {}
      final base = await getApplicationDocumentsDirectory();
      return await _ensureDir(
        Directory('${base.path}/${AppConfig.downloadDirName}'),
      );
    }
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      final custom = await customDownloadDirOverride();
      if (custom != null) {
        return await _ensureDir(Directory(custom));
      }
      final downloadsDir = await getDownloadsDirectory();
      if (downloadsDir != null) {
        final dir = Directory(
          '${downloadsDir.path}/${AppConfig.downloadDirName}',
        );
        return await _ensureDir(dir);
      }
      final base = await getApplicationDocumentsDirectory();
      return await _ensureDir(
        Directory('${base.path}/${AppConfig.downloadDirName}'),
      );
    }
    final base = await getApplicationDocumentsDirectory();
    return await _ensureDir(
      Directory('${base.path}/${AppConfig.downloadDirName}'),
    );
  }

  Future<Directory?> _resolveAndroidCustomDir(String path) async {
    final appDirs = await _androidAppDirs();
    final withinAppDirs = isPathWithinDirectories(path, appDirs);
    if (!withinAppDirs &&
        !await AndroidStorageAccess.hasSharedStorageAccess()) {
      try {
        final dir = await ensureWritableDir(path);
        debugPrint(
          '[DownloadService] 「所有文件访问」标志为未授权，但目录实际可写，'
          '继续使用自定义目录: $path',
        );
        return dir;
      } catch (error) {
        debugPrint(
          '[DownloadService] 自定义下载目录不可用（$error），'
          '本次回退默认目录: $path',
        );
        return null;
      }
    }
    try {
      return await _ensureDir(Directory(path));
    } on FileSystemException catch (error) {
      debugPrint(
        '[DownloadService] 自定义下载目录不可用（$error），'
        '本次回退默认目录: $path',
      );
      return null;
    }
  }

  Future<Directory> _ensureDir(Directory dir) async {
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<List<String>> _androidAppDirs() async {
    final appDirs = <String>[];
    try {
      final external = await getExternalStorageDirectory();
      if (external != null) appDirs.add(external.path);
    } catch (_) {}
    try {
      appDirs.add((await getApplicationDocumentsDirectory()).path);
    } catch (_) {}
    return appDirs;
  }

  Future<bool> isSharedStoragePath(String path) async {
    if (!Platform.isAndroid) return false;
    if (path.trim().isEmpty) return false;
    return !isPathWithinDirectories(path, await _androidAppDirs());
  }

  Future<int> cleanStaleTagTempFilesIn(
    Directory dir, {
    Duration minAge = const Duration(hours: 1),
  }) async {
    if (!dir.existsSync()) return 0;
    final now = DateTime.now();
    var removed = 0;
    try {
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        final path = entity.path;
        if (!path.endsWith(Id3TagWriter.tempSuffix) &&
            !path.endsWith(FlacTagWriter.tempSuffix)) {
          continue;
        }
        try {
          final modified = (await entity.stat()).modified;
          if (now.difference(modified) < minAge) continue;
          await entity.delete();
          removed++;
        } catch (_) {}
      }
    } catch (error) {
      debugPrint('[DownloadService] 清理标签临时文件失败（已忽略）: $error');
    }
    if (removed > 0) {
      debugPrint('[DownloadService] 清理标签临时文件 $removed 个: ${dir.path}');
    }
    return removed;
  }

  Future<List<Directory>> legacyDownloadDirs() async {
    final dirs = <Directory>[];
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      Directory? docs;
      Directory? downloads;
      try {
        docs = await getApplicationDocumentsDirectory();
      } catch (_) {}
      try {
        downloads = await getDownloadsDirectory();
      } catch (_) {}
      for (final base in [docs, downloads]) {
        if (base == null) continue;
        for (final name in _legacyDownloadDirNameCandidates) {
          dirs.add(Directory('${base.path}/$name'));
        }
      }

      try {
        for (final historyPath in await customDownloadDirHistory()) {
          dirs.add(Directory(historyPath));
        }
      } catch (_) {}
    } else if (Platform.isAndroid) {
      final bases = <Directory?>[];
      try {
        bases.add(await getExternalStorageDirectory());
      } catch (_) {}
      try {
        bases.add(await getApplicationDocumentsDirectory());
      } catch (_) {}
      for (final base in bases) {
        if (base == null) continue;
        for (final name in _legacyDownloadDirNameCandidates) {
          dirs.add(Directory('${base.path}/$name'));
        }
      }
      dirs.add(
        Directory('/storage/emulated/0/${AppConfig.publicMusicDirName}'),
      );
    }

    Directory? current;
    try {
      current = await downloadDir();
    } catch (_) {}
    final resolved = current;
    if (resolved != null) {
      dirs.removeWhere((d) => d.path == resolved.path);
    }
    return dirs;
  }

  Future<bool> customDownloadDirUnavailable() async {
    final custom = await customDownloadDirOverride();
    if (custom == null) return false;
    try {
      final current = await downloadDir();
      return current.path != custom;
    } catch (_) {
      return true;
    }
  }

  Future<Directory> playCacheDir() async {
    final base = await getTemporaryDirectory();
    final dir = Directory('${base.path}/${AppConfig.playCacheDirName}');
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  static const int _kMaxNameComponentLength = 120;

  String fileNameFor(
    Song song,
    AudioQuality quality, {
    DownloadNameTemplate template = DownloadNameTemplate.artistTitle,
  }) {
    final ext = quality == AudioQuality.lossless ? 'flac' : 'mp3';
    final safeArtist = _sanitizeFileName(song.artist);
    final safeTitle = _sanitizeFileName(song.title);
    final name = (safeArtist.isNotEmpty && safeTitle.isNotEmpty)
        ? switch (template) {
            DownloadNameTemplate.artistTitle ||
            DownloadNameTemplate.artistTitleSpaced =>
              '$safeArtist${template.separator}$safeTitle',
            DownloadNameTemplate.titleArtist ||
            DownloadNameTemplate.titleArtistSpaced =>
              '$safeTitle${template.separator}$safeArtist',
          }
        : song.hash.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '');
    return '$name.$ext';
  }

  @visibleForTesting
  String sanitizeFileName(String name) => _sanitizeFileName(name);

  String _sanitizeFileName(String name) {
    var cleaned = name
        .replaceAll(RegExp(r'[\x00-\x1f]'), '')
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
        .replaceAll(RegExp(r'_+'), '_')
        .replaceFirst(RegExp(r'^_+'), '')
        .replaceFirst(RegExp(r'_+$'), '')
        .trim();
    if (cleaned.length > _kMaxNameComponentLength) {
      cleaned = cleaned
          .substring(0, _kMaxNameComponentLength)
          .replaceFirst(RegExp(r'[_\s]+$'), '');
    }
    return cleaned;
  }

  String cacheKeyFor(Song song, AudioQuality quality) {
    final safeHash = song.hash.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '');
    return '${safeHash}_${quality.apiValue}';
  }

  Future<String> download({
    required Song song,
    required AudioQuality quality,
    required String url,
    required void Function(int received, int total) onProgress,
  }) {
    final task = _taskFor(
      kind: DownloadTaskKind.download,
      song: song,
      quality: quality,
      url: url,
      onProgress: onProgress,
    );
    return task.completer.future;
  }

  Future<String> cacheForPlayback({
    required Song song,
    required AudioQuality quality,
    required String url,
  }) {
    final task = _taskFor(
      kind: DownloadTaskKind.playCache,
      song: song,
      quality: quality,
      url: url,
    );
    return task.completer.future;
  }

  void _enqueue(_PendingTask task) {
    if (task.kind == DownloadTaskKind.download) {
      final firstPlayCache = _queue.indexWhere(
        (t) => t.kind == DownloadTaskKind.playCache,
      );
      if (firstPlayCache >= 0) {
        _queue.insert(firstPlayCache, task);
      } else {
        _queue.add(task);
      }
    } else {
      _queue.add(task);
    }
    _processQueue();
  }

  Future<void> _processQueue() async {
    if (_running >= _maxConcurrent) return;
    if (_queue.isEmpty) return;

    final task = _queue.removeAt(0);
    _running++;

    try {
      final path = await _executeTask(task);
      task.completer.complete(path);
    } catch (error) {
      task.completer.completeError(error);
    } finally {
      _tasksByKey.remove(
        _registryKey(task.kind, cacheKeyFor(task.song, task.quality)),
      );
      _running--;
      _processQueue();
    }
  }

  Future<String> _executeTask(_PendingTask task) async {
    final key = cacheKeyFor(task.song, task.quality);
    final fileName = await fileNameForTask(task.song, task.quality, task.kind);
    final dir = task.kind == DownloadTaskKind.download
        ? await downloadDir()
        : await playCacheDir();
    final targetPath = '${dir.path}/$fileName';

    final partPath = '$targetPath.$key.part';

    final legacyPart = File('$targetPath.part');
    if (legacyPart.path != partPath && legacyPart.existsSync()) {
      try {
        await legacyPart.delete();
      } catch (_) {}
    }
    final cancelToken = CancelToken();

    final registryKey = _registryKey(task.kind, key);
    _cancelTokens[registryKey] = cancelToken;
    _partPaths[registryKey] = partPath;

    try {
      try {
        await downloadWithResume(
          dio: _dio,
          url: task.url,
          partPath: partPath,
          onProgress: task.onProgress,
          cancelToken: cancelToken,
        );
      } on DioException catch (error) {
        if (error.response?.statusCode == 416) {
          try {
            await File(partPath).delete();
          } on Exception {}
          await downloadWithResume(
            dio: _dio,
            url: task.url,
            partPath: partPath,
            onProgress: task.onProgress,
            cancelToken: cancelToken,
          );
        } else {
          rethrow;
        }
      }

      final finalPath = resolveNonCollidingPath(targetPath, partPath);
      if (finalPath != targetPath && File(targetPath).existsSync()) {
        debugPrint(
          '[DownloadService] 目标文件已存在且音频长度不同，避免覆盖: '
          '$targetPath -> ${File(finalPath).uri.pathSegments.last}',
        );
      }
      await File(partPath).rename(finalPath);

      var outputPath = finalPath;
      if (task.kind == DownloadTaskKind.download) {
        outputPath = await _correctExtension(finalPath);
      }

      return outputPath;
    } finally {
      _cancelTokens.remove(registryKey);
      _partPaths.remove(registryKey);
    }
  }

  Future<String> correctExtension(String path) => _correctExtension(path);

  Future<String> _correctExtension(String path) async {
    try {
      final format = await inspectAudioFile(path);
      final extension = switch (format.format) {
        AudioFileFormat.mp3 => '.mp3',
        AudioFileFormat.flac => '.flac',
        AudioFileFormat.unsupported => null,
      };
      if (extension == null || path.toLowerCase().endsWith(extension)) {
        return path;
      }
      final dot = path.lastIndexOf('.');

      if (dot <= path.lastIndexOf(RegExp(r'[/\\]'))) return path;
      final corrected = '${path.substring(0, dot)}$extension';

      final target = File(corrected).existsSync()
          ? resolveNonCollidingPath(corrected, path)
          : corrected;
      await File(path).rename(target);
      debugPrint(
        '[DownloadService] 扩展名按真实编码纠正: '
        '${File(path).uri.pathSegments.last} -> ${File(target).uri.pathSegments.last}',
      );
      return target;
    } catch (error) {
      debugPrint('[DownloadService] 扩展名纠正失败（保留原路径）: $error');
      return path;
    }
  }

  Future<DownloadMetadataResult> writeDownloadMetadata({
    required String filePath,
    required Song song,
    String? lyricsText,
    bool saveLyricsFile = false,
    bool saveCoverFile = false,
  }) async {
    Uint8List? coverBytes;
    final coverUrl = song.coverUrl;
    if (coverUrl != null && coverUrl.isNotEmpty) {
      coverBytes = await _cachedCoverBytes(coverUrl);
    }
    return DownloadMetadataWriter.write(
      filePath: filePath,
      song: song,
      lyricsText: lyricsText,
      saveLyricsFile: saveLyricsFile,
      saveCoverFile: saveCoverFile,
      coverBytes: coverBytes,
    );
  }

  Future<void> scanForMediaLibrary(String filePath) =>
      AndroidStorageAccess.scanFile(filePath);

  Future<Uint8List?> _cachedCoverBytes(String url) async {
    try {
      final file = await ImageDiskCache.instance.lookup(url);
      if (file == null) return null;
      final bytes = await file.readAsBytes();
      return bytes.isEmpty ? null : bytes;
    } catch (_) {
      return null;
    }
  }

  String resolveNonCollidingPath(String targetPath, String partPath) {
    final partFile = File(partPath);
    if (!partFile.existsSync()) return targetPath;
    final target = File(targetPath);
    if (!target.existsSync() ||
        _audioContentLength(target) == _audioContentLength(partFile)) {
      return targetPath;
    }
    final dot = targetPath.lastIndexOf('.');
    final stem = dot > 0 ? targetPath.substring(0, dot) : targetPath;
    final ext = dot > 0 ? targetPath.substring(dot) : '';
    var index = 2;
    while (File('$stem ($index)$ext').existsSync()) {
      index++;
    }
    return '$stem ($index)$ext';
  }

  static int _audioContentLength(File file) {
    final total = file.lengthSync();
    final id3 = Id3TagWriter.existingTagLengthSync(file);
    return total - id3 - _flacMetadataLength(file, id3);
  }

  static int _flacMetadataLength(File file, int start) {
    RandomAccessFile? reader;
    try {
      reader = file.openSync();
      final length = reader.lengthSync();
      if (start + 4 > length) return 0;
      reader.setPositionSync(start);
      if (!const [
        0x66,
        0x4c,
        0x61,
        0x43,
      ].every((byte) => reader!.readByteSync() == byte)) {
        return 0;
      }
      var consumed = 4;
      var last = false;
      var guard = 0;
      while (!last && guard++ < 1024) {
        if (start + consumed + 4 > length) return 0;
        final header = <int>[
          reader.readByteSync(),
          reader.readByteSync(),
          reader.readByteSync(),
          reader.readByteSync(),
        ];
        last = header[0] & 0x80 != 0;
        final blockLength = (header[1] << 16) | (header[2] << 8) | header[3];
        consumed += 4 + blockLength;
      }
      return consumed <= length ? consumed : 0;
    } catch (_) {
      return 0;
    } finally {
      try {
        reader?.closeSync();
      } catch (_) {}
    }
  }

  @visibleForTesting
  static int resolveResumeOffset({
    required int existingPartLength,
    required int statusCode,
  }) {
    if (existingPartLength <= 0) return 0;
    return statusCode == HttpStatus.partialContent ? existingPartLength : 0;
  }

  @visibleForTesting
  static Future<void> downloadWithResume({
    required Dio dio,
    required String url,
    required String partPath,
    void Function(int received, int total)? onProgress,
    CancelToken? cancelToken,
  }) async {
    final partFile = File(partPath);
    final existingLength = partFile.existsSync() ? await partFile.length() : 0;

    final response = await dio.get<ResponseBody>(
      url,
      options: Options(
        responseType: ResponseType.stream,

        headers: <String, dynamic>{
          HttpHeaders.userAgentHeader: AppConfig.kugouUserAgent,
          if (existingLength > 0)
            HttpHeaders.rangeHeader: 'bytes=$existingLength-',
        },
      ),
      cancelToken: cancelToken,
    );
    final body = response.data;
    if (body == null) {
      throw StateError('下载响应为空');
    }
    final startOffset = resolveResumeOffset(
      existingPartLength: existingLength,
      statusCode: response.statusCode ?? 0,
    );

    final sink = partFile.openSync(
      mode: startOffset > 0 ? FileMode.append : FileMode.write,
    );
    var received = 0;

    final contentTotal = body.contentLength;

    final expectedTotal = contentTotal >= 0 ? startOffset + contentTotal : null;
    try {
      await for (final chunk in body.stream) {
        sink.writeFromSync(chunk);
        received += chunk.length;
        onProgress?.call(
          startOffset + received,
          contentTotal >= 0 ? startOffset + contentTotal : 0,
        );
      }
      await sink.flush();
    } finally {
      await sink.close();
    }
    if (received == 0 && startOffset == 0) {
      throw StateError('下载内容为空');
    }

    if (expectedTotal != null && startOffset + received != expectedTotal) {
      throw StateError(
        '下载不完整：已收 ${startOffset + received}，期望 $expectedTotal，'
        '保留半成品供续传',
      );
    }
  }

  Set<String> inFlightKeysFor(DownloadTaskKind kind) => _tasksByKey.keys
      .where((k) => k.startsWith('${kind.name}:'))
      .map((k) => k.substring(kind.name.length + 1))
      .toSet();

  Future<void> cancel(
    String cacheKey, {
    DownloadTaskKind kind = DownloadTaskKind.download,
  }) async {
    final token = _cancelTokens[_registryKey(kind, cacheKey)];
    if (token != null && !token.isCancelled) {
      token.cancel();
    }
  }

  Future<void> deleteFile(String path) async {
    final file = File(path);
    if (file.existsSync()) {
      await file.delete();
    }
    try {
      final sidecar = File(DownloadMetadataWriter.lyricsFilePath(path));
      if (await sidecar.exists()) await sidecar.delete();
    } catch (error) {
      debugPrint('[DownloadService] 删除 LRC 边文件失败（已忽略）: $error');
    }
  }

  Future<int> fileSize(String path) async {
    final file = File(path);
    if (file.existsSync()) {
      return await file.length();
    }
    return 0;
  }

  Future<int> getDownloadDirSize() async {
    final dir = await downloadDir();
    return _dirSizeOffMainIsolate(dir);
  }

  Future<int> getPlayCacheDirSize() async {
    final dir = await playCacheDir();
    return _dirSizeOffMainIsolate(dir);
  }

  static Future<int> _dirSizeOffMainIsolate(Directory dir) async {
    if (!dir.existsSync()) return 0;
    final path = dir.path;
    return Isolate.run(() {
      var total = 0;
      final List<FileSystemEntity> entries;
      try {
        entries = Directory(path).listSync(recursive: true, followLinks: false);
      } catch (_) {
        return total;
      }
      for (final entity in entries) {
        if (entity is! File) continue;
        try {
          total += entity.lengthSync();
        } catch (_) {}
      }
      return total;
    });
  }

  Future<void> clearPlayCacheDir({Set<String> excludePaths = const {}}) async {
    final dir = await playCacheDir();
    if (!dir.existsSync()) return;
    final inFlightParts = Set.of(_partPaths.values);
    await for (final entity in dir.list()) {
      if (entity is! File) continue;
      final path = entity.path;
      if (excludePaths.contains(path)) continue;
      if (path.endsWith('.part')) {
        if (inFlightParts.contains(path)) continue;
        try {
          final stat = await entity.stat();
          if (DateTime.now().difference(stat.modified) <
              const Duration(hours: 24)) {
            continue;
          }
        } catch (_) {
          continue;
        }
      }
      try {
        await entity.delete();
      } catch (_) {}
    }
  }

  Future<void> prunePlayCache(
    List<({String cacheKey, String filePath, DateTime cachedAt})> entries, {
    int? maxBytes,
    Set<String> excludePaths = const {},
  }) async {
    int totalSize = 0;
    final fileSizes = <String, int>{};
    for (final entry in entries) {
      final size = await fileSize(entry.filePath);
      fileSizes[entry.filePath] = size;
      totalSize += size;
    }

    final limit = maxBytes ?? AppConfig.playCacheMaxBytes;
    if (limit < 0) return;
    if (totalSize <= limit) return;

    final sorted = List.of(entries)
      ..sort((a, b) => a.cachedAt.compareTo(b.cachedAt));

    for (final entry in sorted) {
      if (totalSize <= limit) break;
      if (excludePaths.contains(entry.filePath)) continue;
      final size = fileSizes[entry.filePath] ?? 0;
      await deleteFile(entry.filePath);
      totalSize -= size;
    }
  }

  void dispose() {
    _dio.close();
  }
}
