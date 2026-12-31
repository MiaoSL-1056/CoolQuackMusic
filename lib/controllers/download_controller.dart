import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../audio_source/manager/source_manager.dart';

import '../models/music_models.dart';
import '../services/android_storage_access.dart';
import '../services/audio_file_format.dart';
import '../services/desktop_system_integration.dart';
import '../services/download_metadata_writer.dart';
import '../services/download_service.dart';
import '../services/lyric_cache_service.dart';
import '../services/music_api.dart';
import '../ui/widgets/toast.dart';

enum DownloadStatus { notDownloaded, downloading, downloaded, failed }

class BatchDownloadResult {
  const BatchDownloadResult({
    required this.enqueued,
    required this.skipped,
    required this.failed,
  });

  final int enqueued;

  final int skipped;

  final int failed;

  int get total => enqueued + skipped + failed;
}

class DownloadRepairResult {
  const DownloadRepairResult({
    required this.total,
    required this.repaired,
    required this.renamed,
    required this.skipped,
    required this.failed,
  });

  static const empty = DownloadRepairResult(
    total: 0,
    repaired: 0,
    renamed: 0,
    skipped: 0,
    failed: 0,
  );

  final int total;

  final int repaired;

  final int renamed;

  final int skipped;

  final int failed;
}

class DownloadEntry {
  const DownloadEntry({
    required this.song,
    required this.quality,
    required this.status,
    this.progress = 0,
    this.filePath,
    this.error,
    this.downloadedAt,
  });

  final Song song;
  final AudioQuality quality;
  final DownloadStatus status;
  final double progress;
  final String? filePath;
  final String? error;
  final DateTime? downloadedAt;

  DownloadEntry copyWith({
    DownloadStatus? status,
    double? progress,
    String? filePath,
    String? error,
    DateTime? downloadedAt,
  }) {
    return DownloadEntry(
      song: song,
      quality: quality,
      status: status ?? this.status,
      progress: progress ?? this.progress,
      filePath: filePath ?? this.filePath,
      error: error,
      downloadedAt: downloadedAt ?? this.downloadedAt,
    );
  }
}

class PlayCacheEntry {
  const PlayCacheEntry({
    required this.cacheKey,
    required this.song,
    required this.quality,
    required this.filePath,
    required this.size,
    required this.cachedAt,
  });

  final String cacheKey;
  final Song song;
  final AudioQuality quality;
  final String filePath;
  final int size;
  final DateTime cachedAt;
}

class DownloadController extends ChangeNotifier {
  static bool _storagePrompted = false;

  DownloadController(this._service, this._api);

  final DownloadService _service;
  final MusicApi _api;

  static const _downloadsIndexKey = 'coolquack_downloads_index';
  static const _playCacheIndexKey = 'coolquack_play_cache_index';
  static const _playCacheLimitKey = 'settings.play_cache_limit';

  static const _saveLyricsFileKey = 'settings.download_save_lyrics_file';
  static const _saveCoverFileKey = 'settings.download_save_cover_file';

  static const downloadQualityKey = 'settings.download_quality';

  static String _normalizeHash(String hash) => hash.trim().toLowerCase();

  String _downloadKey(Song song) => _normalizeHash(song.hash);

  final Map<String, DownloadEntry> _downloads = {};
  final Map<String, PlayCacheEntry> _playCache = {};

  final Map<String, Set<String>> _playCacheByHash = {};
  bool _initialized = false;

  final Set<String> _inFlightCacheKeys = {};

  DesktopDownloadNotifier? desktopNotifier;

  int _generation = 0;

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  String? Function()? playingPathProvider;

  int _playCacheLimit = 300 * 1024 * 1024;
  int get playCacheLimit => _playCacheLimit;

  bool _saveLyricsFile = false;
  bool get saveLyricsFile => _saveLyricsFile;

  bool _saveCoverFile = false;
  bool get saveCoverFile => _saveCoverFile;

  Future<void> setSaveCoverFile(bool enabled) async {
    if (_saveCoverFile == enabled) return;
    _saveCoverFile = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_saveCoverFileKey, enabled);
    notifyListeners();
  }

  Future<void> setSaveLyricsFile(bool enabled) async {
    if (_saveLyricsFile == enabled) return;
    _saveLyricsFile = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_saveLyricsFileKey, enabled);
    notifyListeners();
  }

  static const int _metadataConcurrency = 3;
  int _metadataRunning = 0;
  final List<Completer<void>> _metadataWaiters = [];

  Future<void> _acquireMetadataSlot() async {
    if (_metadataRunning < _metadataConcurrency) {
      _metadataRunning++;
      return;
    }
    final ready = Completer<void>();
    _metadataWaiters.add(ready);
    await ready.future;
  }

  void _releaseMetadataSlot() {
    if (_metadataWaiters.isNotEmpty) {
      _metadataWaiters.removeAt(0).complete();
    } else {
      _metadataRunning--;
    }
  }

  AudioQuality? _downloadQualityOverride;
  AudioQuality? get downloadQualityOverride => _downloadQualityOverride;

  AudioQuality resolveDownloadQuality(AudioQuality playbackQuality) =>
      _downloadQualityOverride ?? playbackQuality;

  Future<void> setDownloadQuality(AudioQuality? quality) async {
    if (_downloadQualityOverride == quality) return;
    _downloadQualityOverride = quality;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    if (quality == null) {
      await prefs.remove(downloadQualityKey);
    } else {
      await prefs.setString(downloadQualityKey, quality.apiValue);
    }
    debugPrint('[设置] 下载音质已更新: ${quality?.apiValue ?? 'follow'}');
  }

  static AudioQuality? _parseDownloadQuality(String? raw) {
    if (raw == null || raw.isEmpty || raw == 'follow') return null;
    for (final quality in AudioQuality.values) {
      if (quality.apiValue == raw) return quality;
    }
    return null;
  }

  Future<void> setPlayCacheLimit(int limitInBytes) async {
    _playCacheLimit = limitInBytes;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_playCacheLimitKey, limitInBytes);
    notifyListeners();
    await _prunePlayCache(excludePaths: const {});
  }

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    final prefs = await SharedPreferences.getInstance();
    _playCacheLimit = prefs.getInt(_playCacheLimitKey) ?? (300 * 1024 * 1024);
    _downloadQualityOverride = _parseDownloadQuality(
      prefs.getString(downloadQualityKey),
    );
    _saveLyricsFile = prefs.getBool(_saveLyricsFileKey) ?? false;
    _saveCoverFile = prefs.getBool(_saveCoverFileKey) ?? false;
    await _loadDownloads();

    await reconcileDownloads();
    await _loadPlayCache();

    await _prunePlayCache(excludePaths: const {});
  }

  Future<void> _loadDownloads() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_downloadsIndexKey);
    if (raw == null || raw.isEmpty) return;
    late final List decoded;
    try {
      decoded = jsonDecode(raw) as List;
    } catch (_) {
      return;
    }

    var dropped = 0;
    for (final item in decoded) {
      if (item is! Map<String, dynamic>) {
        dropped++;
        continue;
      }
      try {
        final songMap = item['song'];
        if (songMap is! Map) throw const FormatException('bad song');
        final song = Song.fromCache(songMap.cast<String, dynamic>());
        final quality = AudioQuality.fromApiValue(item['quality'] as String?);
        final filePath = item['filePath'] as String?;
        if (filePath == null) throw const FormatException('no path');
        final key = _downloadKey(song);

        final existing = _downloads[key];
        if (existing?.filePath != null) {
          final newPathExists = await File(filePath).exists();
          final oldPathExists = await File(existing!.filePath!).exists();
          if (!newPathExists && oldPathExists) {
            dropped++;
            continue;
          }
        }
        final downloadedAtStr = item['downloadedAt'] as String?;
        _downloads[key] = DownloadEntry(
          song: song,
          quality: quality,
          status: DownloadStatus.downloaded,
          filePath: filePath,
          downloadedAt: downloadedAtStr != null
              ? DateTime.tryParse(downloadedAtStr)
              : null,
        );
      } catch (_) {
        dropped++;
      }
    }
    if (dropped > 0) {
      debugPrint('[KGGM][download] 索引裁剪 $dropped 条坏数据并回写');
      await _persistDownloads();
    }
  }

  Future<void> _loadPlayCache() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_playCacheIndexKey);
    if (raw == null || raw.isEmpty) return;
    late final List decoded;
    try {
      decoded = jsonDecode(raw) as List;
    } catch (_) {
      return;
    }
    var dropped = 0;
    for (final item in decoded) {
      if (item is! Map<String, dynamic>) {
        dropped++;
        continue;
      }
      try {
        final cacheKey = item['cacheKey'] as String? ?? '';
        final filePath = item['filePath'] as String?;
        if (filePath == null) throw const FormatException('no path');

        final size = await _service.fileSize(filePath);
        if (size == 0) {
          dropped++;
          continue;
        }
        final songMap = item['song'];
        if (songMap is! Map) throw const FormatException('bad song');
        final song = Song.fromCache(songMap.cast<String, dynamic>());
        final quality = AudioQuality.fromApiValue(item['quality'] as String?);
        final cachedAtStr = item['cachedAt'] as String?;
        final entry = PlayCacheEntry(
          cacheKey: cacheKey,
          song: song,
          quality: quality,
          filePath: filePath,
          size: size,
          cachedAt: cachedAtStr != null
              ? DateTime.tryParse(cachedAtStr) ?? DateTime.now()
              : DateTime.now(),
        );
        _playCache[cacheKey] = entry;
        _indexPlayCacheEntry(entry);
      } catch (_) {
        dropped++;
      }
    }
    if (dropped > 0) {
      debugPrint('[KGGM][download] 播放缓存裁剪 $dropped 条坏数据并回写');
      await _persistPlayCache();
    }
  }

  void _indexPlayCacheEntry(PlayCacheEntry entry) {
    final set = _playCacheByHash.putIfAbsent(
      _normalizeHash(entry.song.hash),
      () => <String>{},
    );
    set.add(entry.cacheKey);
  }

  void _unindexPlayCacheEntry(PlayCacheEntry entry) {
    final hashKey = _normalizeHash(entry.song.hash);
    final set = _playCacheByHash[hashKey];
    if (set == null) return;
    set.remove(entry.cacheKey);
    if (set.isEmpty) _playCacheByHash.remove(hashKey);
  }

  Future<void> _persistDownloads() async {
    final prefs = await SharedPreferences.getInstance();
    final list = _downloads.values
        .where((e) => e.status == DownloadStatus.downloaded)
        .map(
          (e) => {
            'song': e.song.toCache(),
            'quality': e.quality.apiValue,
            'filePath': e.filePath,
            'downloadedAt': e.downloadedAt?.toIso8601String(),
          },
        )
        .toList();
    await prefs.setString(_downloadsIndexKey, jsonEncode(list));
  }

  Future<void> _persistPlayCache() async {
    final prefs = await SharedPreferences.getInstance();
    final list = _playCache.values
        .map(
          (e) => {
            'cacheKey': e.cacheKey,
            'song': e.song.toCache(),
            'quality': e.quality.apiValue,
            'filePath': e.filePath,
            'size': e.size,
            'cachedAt': e.cachedAt.toIso8601String(),
          },
        )
        .toList();
    await prefs.setString(_playCacheIndexKey, jsonEncode(list));
  }

  String? localPathFor(Song song, AudioQuality quality) {
    final key = _service.cacheKeyFor(song, quality);

    final download = _downloads[_downloadKey(song)];
    if (download?.status == DownloadStatus.downloaded &&
        download?.filePath != null &&
        download!.quality == quality) {
      if (File(download.filePath!).existsSync()) {
        return download.filePath;
      }
    }

    final cache = _playCache[key];
    if (cache != null && File(cache.filePath).existsSync()) {
      return cache.filePath;
    }

    final cacheKeys = _playCacheByHash[_normalizeHash(song.hash)];
    if (cacheKeys != null) {
      for (final cacheKey in cacheKeys) {
        final entry = _playCache[cacheKey];
        if (entry != null &&
            entry.quality == quality &&
            File(entry.filePath).existsSync()) {
          return entry.filePath;
        }
      }
    }
    return null;
  }

  String? localPathForAnyQuality(Song song, {AudioQuality? preferredQuality}) {
    if (preferredQuality != null) {
      final exact = localPathFor(song, preferredQuality);
      if (exact != null) return exact;
    }

    final download = _downloads[_downloadKey(song)];
    if (download?.status == DownloadStatus.downloaded &&
        download?.filePath != null &&
        File(download!.filePath!).existsSync()) {
      return download.filePath;
    }

    final keys = _playCacheByHash[_normalizeHash(song.hash)];
    if (keys != null) {
      for (final key in keys) {
        final entry = _playCache[key];
        if (entry != null && File(entry.filePath).existsSync()) {
          return entry.filePath;
        }
      }
    }
    return null;
  }

  bool isDownloaded(Song song) =>
      _downloads[_downloadKey(song)]?.status == DownloadStatus.downloaded;

  DownloadEntry? entryFor(Song song) => _downloads[_downloadKey(song)];

  List<Song> get downloadedSongs => _downloads.values
      .where((e) => e.status == DownloadStatus.downloaded)
      .map((e) => e.song)
      .toList();

  List<DownloadEntry> get downloadEntries => _downloads.values.toList();

  List<PlayCacheEntry> get playCacheEntries => _playCache.values.toList();

  Future<int> getDownloadDirSize() => _service.getDownloadDirSize();

  Future<int> getPlayCacheDirSize() => _service.getPlayCacheDirSize();

  Future<String> getDownloadDirPath() async {
    final dir = await _service.downloadDir();
    return dir.path;
  }

  Future<String?> getCustomDownloadDir() =>
      DownloadService.customDownloadDirOverride();

  Future<void> download(
    Song song,
    AudioQuality playbackQuality, {
    bool respectQualityOverride = true,
  }) async {
    final quality = respectQualityOverride
        ? resolveDownloadQuality(playbackQuality)
        : playbackQuality;
    final downloadKey = _downloadKey(song);
    final key = _service.cacheKeyFor(song, quality);
    final existing = _downloads[downloadKey];
    if (existing?.status == DownloadStatus.downloading) return;
    if (existing?.status == DownloadStatus.downloaded) return;

    if (Platform.isAndroid && !_storagePrompted) {
      _storagePrompted = true;
      try {
        final custom = await DownloadService.customDownloadDirOverride();
        if (custom == null &&
            !await AndroidStorageAccess.hasSharedStorageAccess()) {
          await AndroidStorageAccess.requestAccess();
        }
      } catch (_) {}
    }

    if (_service.inFlightKeysFor(DownloadTaskKind.download).contains(key)) {
      return;
    }

    _downloads[downloadKey] = DownloadEntry(
      song: song,
      quality: quality,
      status: DownloadStatus.downloading,
      progress: 0,
    );
    notifyListeners();

    try {
      final source = await _resolveDownloadUrl(song, quality);
      await _transfer(song, source.quality, source.url);
    } catch (error) {
      if (_downloads[downloadKey]?.status != DownloadStatus.downloading) {
        return;
      }
      _downloads[downloadKey] = DownloadEntry(
        song: song,
        quality: quality,
        status: DownloadStatus.failed,
        error: error.toString(),
      );
      notifyListeners();
    }
  }

  Future<BatchDownloadResult> enqueueBatch(
    List<Song> songs,
    AudioQuality playbackQuality,
  ) async {
    final quality = resolveDownloadQuality(playbackQuality);

    final seen = <String>{};
    songs = songs.where((song) => seen.add(_downloadKey(song))).toList();
    const urlConcurrency = 4;
    var enqueued = 0;
    var skipped = 0;
    var failed = 0;
    var cursor = 0;

    final gen = _generation;

    BatchDownloadTracker? tracker;
    if (desktopNotifier != null) {
      tracker = BatchDownloadTracker(onComplete: _onBatchDownloadCompleted)
        ..begin();
    }

    Future<void> worker() async {
      while (cursor < songs.length && gen == _generation && !_disposed) {
        final song = songs[cursor++];
        final downloadKey = _downloadKey(song);
        final existing = _downloads[downloadKey];
        if (existing?.status == DownloadStatus.downloading ||
            existing?.status == DownloadStatus.downloaded) {
          skipped++;
          continue;
        }

        _downloads[downloadKey] = DownloadEntry(
          song: song,
          quality: quality,
          status: DownloadStatus.downloading,
          progress: 0,
        );
        notifyListeners();

        tracker?.trackStarted();
        try {
          final source = await _resolveDownloadUrl(song, quality);

          if (_disposed ||
              gen != _generation ||
              _downloads[downloadKey]?.status != DownloadStatus.downloading) {
            tracker?.trackFinished(succeeded: false);
            continue;
          }
          enqueued++;
          unawaited(
            _transfer(
              song,
              source.quality,
              source.url,
              partOfBatch: true,
              batchTracker: tracker,
            ),
          );
        } catch (error) {
          if (_disposed ||
              gen != _generation ||
              _downloads[downloadKey]?.status != DownloadStatus.downloading) {
            tracker?.trackFinished(succeeded: false);
            continue;
          }
          _downloads[downloadKey] = DownloadEntry(
            song: song,
            quality: quality,
            status: DownloadStatus.failed,
            error: error.toString(),
          );
          notifyListeners();
          failed++;
          tracker?.trackFinished(succeeded: false);
        }
      }
    }

    final workerCount = songs.length < urlConcurrency
        ? songs.length
        : urlConcurrency;
    await Future.wait([for (var i = 0; i < workerCount; i++) worker()]);
    return BatchDownloadResult(
      enqueued: enqueued,
      skipped: skipped,
      failed: failed,
    );
  }

  Future<({AudioQuality quality, String url})> _resolveDownloadUrl(
    Song song,
    AudioQuality requested,
  ) async {
    if (song.source == SongSource.removed) {
      throw const NoPlayableSourceException('这首歌的来源已下线，无法下载');
    }

    final external = SourceManager.instance.externalSongForSong(song);
    if (external != null) {
      try {
        final resolved = await SourceManager.instance.resolvePlayback(external);
        if (resolved.media.url.isNotEmpty) {
          return (quality: requested, url: resolved.media.url);
        }
      } catch (error) {
        throw Exception('该音源无法提供下载地址：$error');
      }
    }
    Object? lastError;
    for (final quality in _downloadQualityFallbackChain(requested)) {
      try {
        final playUrl = await _api.songUrl(song, quality: quality);
        if (playUrl.url.isNotEmpty) {
          if (quality != requested) {
            debugPrint(
              '[KGGM][download] 音质降级 ${requested.badge} → '
              '${quality.badge}: ${song.hash}',
            );
          }
          return (quality: quality, url: playUrl.url);
        }
        lastError = Exception('这首歌暂时没有可播放地址');
      } on VipRequiredException catch (error) {
        lastError = error;
      }
    }
    throw lastError ?? Exception('这首歌暂时没有可播放地址');
  }

  static List<AudioQuality> _downloadQualityFallbackChain(
    AudioQuality quality,
  ) => switch (quality) {
    AudioQuality.lossless => const [
      AudioQuality.lossless,
      AudioQuality.high,
      AudioQuality.standard,
    ],
    AudioQuality.high => const [AudioQuality.high, AudioQuality.standard],
    AudioQuality.standard => const [AudioQuality.standard],
  };

  Future<void> _transfer(
    Song song,
    AudioQuality quality,
    String url, {
    bool partOfBatch = false,
    BatchDownloadTracker? batchTracker,
  }) async {
    final downloadKey = _downloadKey(song);

    final gen = _generation;
    var succeeded = false;
    try {
      if (_downloads[downloadKey]?.status != DownloadStatus.downloading) {
        return;
      }
      final path = await _service.download(
        song: song,
        quality: quality,
        url: url,
        onProgress: (received, total) {
          if (_disposed) return;
          final progress = total > 0 ? received / total : 0.0;
          final entry = _downloads[downloadKey];
          if (entry?.status == DownloadStatus.downloading) {
            _downloads[downloadKey] = entry!.copyWith(progress: progress);
            notifyListeners();
          }
        },
      );
      if (gen != _generation || _disposed) {
        debugPrint('[KGGM][download] 代际过期，丢弃传输结果: ${song.title}');
        return;
      }

      final enrichedPath = await _enrichDownload(path, song);
      if (gen != _generation || _disposed) {
        debugPrint('[KGGM][download] 元数据期间代际过期，丢弃结果: ${song.title}');
        return;
      }
      _downloads[downloadKey] = DownloadEntry(
        song: song,
        quality: quality,
        status: DownloadStatus.downloaded,
        progress: 1,
        filePath: enrichedPath,
        downloadedAt: DateTime.now(),
      );
      notifyListeners();
      await _persistDownloads();
      succeeded = true;
    } catch (error) {
      if (gen != _generation || _disposed) {
        return;
      }
      if (error is DioException && error.type == DioExceptionType.cancel) {
        _downloads.remove(downloadKey);
        notifyListeners();
        return;
      }
      _downloads[downloadKey] = DownloadEntry(
        song: song,
        quality: quality,
        status: DownloadStatus.failed,
        error: error.toString(),
      );
      notifyListeners();
    } finally {
      _notifyDesktopDownloadCompleted(
        song,
        partOfBatch: partOfBatch,
        succeeded: succeeded,
        batchTracker: batchTracker,
      );
    }
  }

  Future<String> _enrichDownload(String path, Song song) async {
    await _acquireMetadataSlot();
    try {
      String? lyricsText;
      try {
        final lines = await _api
            .lyrics(song)
            .timeout(const Duration(seconds: 8));
        final text = downloadLyricsText(lines);
        if (text.isNotEmpty) lyricsText = text;
      } catch (error) {
        debugPrint('[KGGM][download] 拉取歌词失败（已忽略）: ${song.title} $error');
      }
      if (_disposed) return path;
      try {
        await _service.writeDownloadMetadata(
          filePath: path,
          song: song,
          lyricsText: lyricsText,
          saveLyricsFile: _saveLyricsFile,
        );
      } catch (error) {
        debugPrint('[KGGM][download] 写入元数据失败（已忽略）: ${song.title} $error');
      }

      await _scanMediaLibrary(path);
      return path;
    } finally {
      _releaseMetadataSlot();
    }
  }

  Future<void> _scanMediaLibrary(String path) async {
    try {
      await _service
          .scanForMediaLibrary(path)
          .timeout(const Duration(seconds: 5));
    } catch (error) {
      debugPrint('[KGGM][download] 媒体库扫描失败（已忽略）: $error');
    }
  }

  void _notifyDesktopDownloadCompleted(
    Song song, {
    required bool partOfBatch,
    required bool succeeded,
    BatchDownloadTracker? batchTracker,
  }) {
    if (partOfBatch) {
      batchTracker?.trackFinished(succeeded: succeeded);
      return;
    }

    if (!succeeded) return;
    desktopNotifier?.notifyDownloadCompleted(
      title: kDownloadNotificationTitle,
      body: singleDownloadNotificationBody(
        songTitle: song.title,
        artist: song.artist,
      ),
    );
  }

  void _onBatchDownloadCompleted(int succeeded, int failed) {
    desktopNotifier?.notifyDownloadCompleted(
      title: kDownloadNotificationTitle,
      body: batchDownloadNotificationBody(succeeded: succeeded, failed: failed),
    );
  }

  void removeFailed(Song song) {
    final key = _downloadKey(song);
    final entry = _downloads[key];
    if (entry?.status != DownloadStatus.failed) return;
    _downloads.remove(key);
    notifyListeners();
  }

  Future<void> cancelDownload(Song song) async {
    final downloadKey = _downloadKey(song);
    final entry = _downloads[downloadKey];
    if (entry?.status != DownloadStatus.downloading) return;
    final key = _service.cacheKeyFor(song, entry!.quality);
    await _service.cancel(key);
    _downloads.remove(downloadKey);
    notifyListeners();
  }

  bool _isPlayingFile(String path) => playingPathProvider?.call() == path;

  Future<void> deleteDownload(Song song) async {
    final key = _downloadKey(song);
    final entry = _downloads[key];
    if (entry?.filePath != null) {
      if (_isPlayingFile(entry!.filePath!)) {
        Toast.show('正在播放，已跳过文件删除');
        return;
      }
      await _service.deleteFile(entry.filePath!);
    }
    _downloads.remove(key);
    notifyListeners();
    await _persistDownloads();
  }

  Future<void> clearAllDownloads() async {
    _generation++;
    final snapshot = List.of(_downloads.values);
    for (final entry in snapshot) {
      if (entry.status == DownloadStatus.downloading) {
        try {
          await _service.cancel(
            _service.cacheKeyFor(entry.song, entry.quality),
          );
        } catch (_) {}
      }
    }
    for (final entry in snapshot) {
      if (entry.filePath != null) {
        await _service.deleteFile(entry.filePath!);
      }
    }
    _downloads.clear();
    notifyListeners();
    await _persistDownloads();
  }

  Future<int> reconcileDownloads() async {
    if (_disposed) return 0;
    Directory? currentDir;
    List<Directory> legacyDirs = const [];
    try {
      currentDir = await _service.downloadDir();
    } catch (_) {}
    try {
      legacyDirs = await _service.legacyDownloadDirs();
    } catch (_) {}

    var customDirUnavailable = false;
    if (currentDir != null) {
      try {
        customDirUnavailable = await _service.customDownloadDirUnavailable();
      } catch (_) {}
    }
    final canPrune = currentDir != null && !customDirUnavailable;

    var changed = false;
    var removed = 0;

    final snapshot = List.of(_downloads.values);
    final rewrites = <String, String>{};
    final drops = <String>{};
    for (final entry in snapshot) {
      if (entry.status != DownloadStatus.downloaded) continue;
      final downloadKey = _downloadKey(entry.song);
      final path = entry.filePath;
      if (path == null || path.isEmpty) continue;
      final file = File(path);
      final name = _basenameOf(path);

      if (await file.exists()) {
        if (currentDir != null &&
            legacyDirs.any((d) => d.path == file.parent.path) &&
            !_isPlayingFile(path)) {
          final moved = await _moveIntoDownloadDir(file, currentDir);
          if (moved != null) {
            rewrites[downloadKey] = moved;
            changed = true;
          }
        }
        continue;
      }

      if (currentDir != null && name != null) {
        final candidate = File('${currentDir.path}/$name');
        if (await candidate.exists()) {
          rewrites[downloadKey] = candidate.path;
          changed = true;
          continue;
        }
      }
      String? legacyHit;
      if (name != null) {
        for (final dir in legacyDirs) {
          final candidate = File('${dir.path}/$name');
          if (await candidate.exists()) {
            legacyHit = candidate.path;
            break;
          }
        }
      }
      if (legacyHit != null) {
        var resolved = legacyHit;
        if (currentDir != null && !_isPlayingFile(legacyHit)) {
          final moved = await _moveIntoDownloadDir(File(legacyHit), currentDir);
          if (moved != null) resolved = moved;
        }
        rewrites[downloadKey] = resolved;
        changed = true;
        continue;
      }

      if (!canPrune) continue;
      if (!await file.parent.exists()) continue;
      drops.add(downloadKey);
      removed++;
      changed = true;
    }

    if (!changed) return 0;
    for (final entry in snapshot) {
      final downloadKey = _downloadKey(entry.song);

      if (!identical(_downloads[downloadKey], entry)) continue;
      if (drops.contains(downloadKey)) {
        _downloads.remove(downloadKey);
      } else if (rewrites.containsKey(downloadKey)) {
        _downloads[downloadKey] = entry.copyWith(
          filePath: rewrites[downloadKey],
        );
      }
    }
    debugPrint(
      '[KGGM][download] 对账完成：搬移/采用 ${rewrites.length} 条，'
      '移除 $removed 条',
    );
    notifyListeners();
    await _persistDownloads();
    return removed;
  }

  Future<String?> _moveIntoDownloadDir(File source, Directory dir) async {
    try {
      final name = _basenameOf(source.path);
      if (name == null) return null;
      final target = '${dir.path}/$name';
      final finalPath = _service.resolveNonCollidingPath(target, source.path);
      if (finalPath == target && File(target).existsSync()) {
        return target;
      }
      await source.rename(finalPath);
      return finalPath;
    } on FileSystemException catch (_) {
      final name = _basenameOf(source.path);
      if (name == null) return null;
      final target = '${dir.path}/$name';
      final retryPath = _service.resolveNonCollidingPath(target, source.path);

      try {
        await source.copy(retryPath);
      } catch (error) {
        debugPrint('[KGGM][download] 历史目录文件跨盘复制失败（保留原路径）: $error');
        try {
          final partial = File(retryPath);
          if (partial.existsSync()) await partial.delete();
        } catch (_) {}
        return null;
      }
      try {
        await source.delete();
      } catch (error) {
        debugPrint('[KGGM][download] 跨盘搬移删源失败（源残留）: $error');
      }
      return retryPath;
    } catch (error) {
      debugPrint('[KGGM][download] 历史目录文件搬移失败（保留原路径）: $error');
      return null;
    }
  }

  String? _basenameOf(String path) {
    final normalized = path.replaceAll('\\', '/');
    final index = normalized.lastIndexOf('/');
    final name = index >= 0 ? normalized.substring(index + 1) : normalized;
    return name.isEmpty ? null : name;
  }

  bool _repairing = false;

  bool get isRepairing => _repairing;

  Future<DownloadRepairResult> repairDownloadedFiles({
    void Function(int processed, int total)? onProgress,
  }) async {
    if (_repairing || _disposed) return DownloadRepairResult.empty;
    _repairing = true;
    try {
      final snapshot = _downloads.values
          .where((e) => e.status == DownloadStatus.downloaded)
          .toList();
      final total = snapshot.length;
      var repaired = 0;
      var renamed = 0;
      var skipped = 0;
      var failed = 0;
      onProgress?.call(0, total);
      for (var index = 0; index < snapshot.length; index++) {
        if (_disposed) break;
        final outcome = await _repairOneDownload(snapshot[index]);
        if (outcome.repaired) {
          repaired++;
          if (outcome.renamed) renamed++;
        } else if (outcome.failed) {
          failed++;
        } else {
          skipped++;
        }
        onProgress?.call(index + 1, total);
      }

      await _sweepStaleTagTempFiles(snapshot);
      debugPrint(
        '[KGGM][download] 修复完成：共 $total 首，修复 $repaired'
        '（改名 $renamed），跳过 $skipped，失败 $failed',
      );
      return DownloadRepairResult(
        total: total,
        repaired: repaired,
        renamed: renamed,
        skipped: skipped,
        failed: failed,
      );
    } finally {
      _repairing = false;
    }
  }

  Future<({bool repaired, bool renamed, bool failed})> _repairOneDownload(
    DownloadEntry entry,
  ) async {
    final path = entry.filePath;
    if (path == null || path.isEmpty) {
      return (repaired: false, renamed: false, failed: false);
    }

    if (!identical(_downloads[_downloadKey(entry.song)], entry)) {
      debugPrint('[KGGM][download] 修复跳过（条目已变化）: ${entry.song.title}');
      return (repaired: false, renamed: false, failed: false);
    }

    if (_isPlayingFile(path)) {
      debugPrint('[KGGM][download] 修复跳过（正在播放）: ${entry.song.title}');
      return (repaired: false, renamed: false, failed: false);
    }
    if (!await File(path).exists()) {
      return (repaired: false, renamed: false, failed: false);
    }
    await _acquireMetadataSlot();
    try {
      final format = await inspectAudioFile(path);
      if (format.format == AudioFileFormat.unsupported) {
        debugPrint('[KGGM][download] 修复跳过（编码不支持）: $path');
        return (repaired: false, renamed: false, failed: false);
      }
      var finalPath = path;
      var renamed = false;

      final corrected = await _service.correctExtension(path);
      if (corrected != path) {
        finalPath = corrected;
        renamed = true;

        await _relocateLyricsSidecar(path, corrected);
        await _updateRepairedPath(entry, corrected);
        debugPrint(
          '[KGGM][download] 修复：扩展名已纠正 '
          '${_basenameOf(path)} -> ${_basenameOf(corrected)}',
        );
      }

      final metadata = await _service.writeDownloadMetadata(
        filePath: finalPath,
        song: entry.song,
        lyricsText: await _cachedLyricsText(entry.song),
        saveLyricsFile: _saveLyricsFile,
      );
      if (!metadata.tagsWritten) {
        debugPrint('[KGGM][download] 修复未生效（标签没写进去）: $finalPath');
        return (repaired: false, renamed: false, failed: true);
      }

      if (await _service.isSharedStoragePath(finalPath)) {
        if (renamed) await _scanMediaLibrary(path);
        await _scanMediaLibrary(finalPath);
      }
      return (repaired: true, renamed: renamed, failed: false);
    } catch (error) {
      debugPrint('[KGGM][download] 修复失败（保留原文件）: ${entry.song.title} $error');
      return (repaired: false, renamed: false, failed: true);
    } finally {
      _releaseMetadataSlot();
    }
  }

  Future<void> _updateRepairedPath(DownloadEntry entry, String newPath) async {
    final key = _downloadKey(entry.song);
    if (!identical(_downloads[key], entry)) return;
    _downloads[key] = entry.copyWith(filePath: newPath);

    if (!_disposed) notifyListeners();
    await _persistDownloads();
  }

  Future<void> _relocateLyricsSidecar(String from, String to) async {
    try {
      final source = File(DownloadMetadataWriter.lyricsFilePath(from));
      if (!await source.exists()) return;
      final target = DownloadMetadataWriter.lyricsFilePath(to);
      if (target == source.path) return;

      if (await File(target).exists()) return;
      await source.rename(target);
    } catch (error) {
      debugPrint('[KGGM][download] 迁移 LRC 边文件失败（已忽略）: $error');
    }
  }

  Future<String?> _cachedLyricsText(Song song) async {
    try {
      final lines = await LyricCacheService.instance.read(song.hash);
      if (lines == null || lines.isEmpty) return null;
      final text = downloadLyricsText(lines);
      return text.isEmpty ? null : text;
    } catch (_) {
      return null;
    }
  }

  Future<void> _sweepStaleTagTempFiles(List<DownloadEntry> entries) async {
    final dirs = <String, Directory>{};
    for (final entry in entries) {
      final path = entry.filePath;
      if (path == null || path.isEmpty) continue;
      final parent = File(path).parent;
      dirs[parent.path] = parent;
    }
    for (final dir in dirs.values) {
      try {
        await _service.cleanStaleTagTempFilesIn(dir);
      } catch (error) {
        debugPrint('[KGGM][download] 清理标签临时文件失败（已忽略）: $error');
      }
    }
  }

  String? _activePlayCacheKey;

  Future<void> cancelActivePlayCache() async {
    final activeKey = _activePlayCacheKey;
    if (activeKey == null) return;
    _activePlayCacheKey = null;
    final isManualDownload = _downloads.values.any(
      (entry) =>
          entry.status == DownloadStatus.downloading &&
          _service.cacheKeyFor(entry.song, entry.quality) == activeKey,
    );
    if (!isManualDownload) {
      _inFlightCacheKeys.remove(activeKey);
      await _service.cancel(activeKey, kind: DownloadTaskKind.playCache);
    }
  }

  Future<void> cacheForPlayback(
    Song song,
    AudioQuality quality,
    String url,
  ) async {
    if (_playCacheLimit <= 0) return;
    final key = _service.cacheKeyFor(song, quality);

    if (_playCache[key] != null) return;
    final downloadStatus = _downloads[_downloadKey(song)]?.status;
    if (downloadStatus == DownloadStatus.downloading ||
        downloadStatus == DownloadStatus.downloaded) {
      return;
    }
    if (_inFlightCacheKeys.contains(key)) return;
    if (_activePlayCacheKey != null && _activePlayCacheKey != key) {
      await cancelActivePlayCache();
    }
    _activePlayCacheKey = key;
    _inFlightCacheKeys.add(key);

    try {
      final path = await _service.cacheForPlayback(
        song: song,
        quality: quality,
        url: url,
      );
      final size = await _service.fileSize(path);

      if (size <= 0) return;
      final entry = PlayCacheEntry(
        cacheKey: key,
        song: song,
        quality: quality,
        filePath: path,
        size: size,
        cachedAt: DateTime.now(),
      );
      _playCache[key] = entry;
      _indexPlayCacheEntry(entry);
      notifyListeners();
      await _persistPlayCache();

      await _prunePlayCache(excludePaths: {path});
    } catch (_) {
    } finally {
      _inFlightCacheKeys.remove(key);
      if (_activePlayCacheKey == key) {
        _activePlayCacheKey = null;
      }
    }
  }

  Future<void> clearPlayCache({Set<String> excludePaths = const {}}) async {
    final effective = <String>{...excludePaths};
    final playing = playingPathProvider?.call();
    if (playing != null) effective.add(playing);
    final inFlight = _service.inFlightKeysFor(DownloadTaskKind.playCache);
    await _service.clearPlayCacheDir(excludePaths: effective);
    _playCache.removeWhere(
      (key, e) => !effective.contains(e.filePath) && !inFlight.contains(key),
    );
    _playCacheByHash.clear();
    for (final e in _playCache.values) {
      _indexPlayCacheEntry(e);
    }
    notifyListeners();
    await _persistPlayCache();
  }

  Future<void> deletePlayCache(Song song, AudioQuality quality) async {
    final key = _service.cacheKeyFor(song, quality);
    final entry = _playCache[key];
    if (entry == null) return;
    if (_isPlayingFile(entry.filePath)) {
      Toast.show('正在播放，已跳过文件删除');
      return;
    }
    await _service.deleteFile(entry.filePath);
    _playCache.remove(key);
    _unindexPlayCacheEntry(entry);
    notifyListeners();
    await _persistPlayCache();
  }

  Future<void> _prunePlayCache({Set<String> excludePaths = const {}}) async {
    final playing = playingPathProvider?.call();
    final effective = playing == null
        ? excludePaths
        : {...excludePaths, playing};
    final entries =
        _playCache.values
            .map(
              (e) => (
                cacheKey: e.cacheKey,
                filePath: e.filePath,
                cachedAt: e.cachedAt,
              ),
            )
            .toList()
          ..sort((a, b) => a.cachedAt.compareTo(b.cachedAt));

    await _service.prunePlayCache(
      entries,
      maxBytes: _playCacheLimit,
      excludePaths: effective,
    );

    final toRemove = <String>[];
    for (final entry in _playCache.values) {
      final size = await _service.fileSize(entry.filePath);
      if (size == 0 && !effective.contains(entry.filePath)) {
        toRemove.add(entry.cacheKey);
      }
    }
    if (toRemove.isNotEmpty) {
      for (final key in toRemove) {
        final removed = _playCache.remove(key);
        if (removed != null) _unindexPlayCacheEntry(removed);
      }
      notifyListeners();
      await _persistPlayCache();
    }
  }
}
