import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/folder_filter.dart';
import '../models/music_models.dart';
import '../src/rust/api.dart' as rust;
import '../src/rust/services/local_media.dart' show LocalSongEntry;
import '../services/local_artwork_service.dart';

class LocalMusicController extends ChangeNotifier {
  LocalMusicController({
    Future<String?> Function(String path)? rustLyricsReader,
    Future<String?> Function(Uint8List bytes)? rustLyricsBytesReader,
    Future<Uint8List?> Function(String source)? mediaHeadReader,
  }) : _rustLyricsReader = rustLyricsReader ?? _defaultRustLyricsReader,
       _rustLyricsBytesReader =
           rustLyricsBytesReader ?? _defaultRustLyricsBytesReader,
       _mediaHeadReader = mediaHeadReader ?? _defaultMediaHeadReader {
    _init();
  }

  final Future<String?> Function(String path) _rustLyricsReader;
  final Future<String?> Function(Uint8List bytes) _rustLyricsBytesReader;
  final Future<Uint8List?> Function(String source) _mediaHeadReader;

  @override
  void dispose() {
    _disposed = true;

    unawaited(_scanSubscription?.cancel());
    _scanSubscription = null;
    super.dispose();
  }

  static const _channel = MethodChannel('coolquack_music/local_music');
  static const _excludedFoldersKey = 'settings.local_music_excluded_folders';

  static const _desktopRootsKey = 'local_music.desktop_roots';

  static bool get isDesktopScanSupported =>
      !kIsWeb && (Platform.isWindows || Platform.isLinux);

  List<String> _desktopRoots = [];
  StreamSubscription<rust.ScanEvent>? _scanSubscription;
  int _scanDone = 0;
  int _scanTotal = 0;

  List<String> get desktopRoots => List.unmodifiable(_desktopRoots);

  ({int done, int total}) get scanProgress =>
      (done: _scanDone, total: _scanTotal);

  bool _hasPermission = false;
  List<Song> _songs = [];
  List<Song> _rawSongs = [];
  final Set<String> _excludedFolders = {};
  bool _isScanning = false;

  bool _rescanPending = false;

  bool _disposed = false;

  final Map<String, String> _folderDisplayNames = {};

  bool get hasPermission => _hasPermission;
  List<Song> get songs => _songs;
  bool get isScanning => _isScanning;

  String? contentUriForPath(String path) {
    for (final song in _songs) {
      if (song.id == path) return song.localContentUri;
    }
    return null;
  }

  Set<String> get excludedFolders => Set.unmodifiable(_excludedFolders);

  List<({String folder, int count})> get availableFolders {
    return [
      for (final entry in FolderFilter.folderCounts(_rawSongs))
        (
          folder: _folderDisplayNames[entry.folder] ?? entry.folder,
          count: entry.count,
        ),
    ];
  }

  bool isFolderExcluded(String folder) {
    final normalized = FolderFilter.normalizeFolderPath(folder);
    return normalized != null && _excludedFolders.contains(normalized);
  }

  Future<void> _init() async {
    await _loadExcludedFolders();
    if (isDesktopScanSupported) {
      await _loadDesktopRoots();
      if (_desktopRoots.isNotEmpty) {
        unawaited(scanLocalMusic());
      }
      return;
    }
    await _checkPermission();
  }

  Future<void> _loadExcludedFolders() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getStringList(_excludedFoldersKey) ?? const [];
      _excludedFolders
        ..clear()
        ..addAll(
          stored.map(FolderFilter.normalizeFolderPath).whereType<String>(),
        );
    } catch (e) {
      debugPrint('Error loading excluded folders: $e');
    }
  }

  Future<void> _persistExcludedFolders() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_excludedFoldersKey, _excludedFolders.toList());
    } catch (e) {
      debugPrint('Error persisting excluded folders: $e');
    }
  }

  Future<void> setFolderExcluded(String folder, bool excluded) async {
    final normalized = FolderFilter.normalizeFolderPath(folder);
    if (normalized == null) return;
    final changed = excluded
        ? _excludedFolders.add(normalized)
        : _excludedFolders.remove(normalized);
    if (!changed) return;
    _applyFolderFilter();
    notifyListeners();
    await _persistExcludedFolders();
  }

  Future<void> clearExcludedFolders() async {
    if (_excludedFolders.isEmpty) return;
    _excludedFolders.clear();
    _applyFolderFilter();
    notifyListeners();
    await _persistExcludedFolders();
  }

  void _applyFolderFilter() {
    _songs = FolderFilter.filterSongs(_rawSongs, _excludedFolders);
  }

  Future<void> _checkPermission() async {
    if (!Platform.isAndroid) return;
    try {
      final granted =
          await _channel.invokeMethod<bool>('hasPermission') ?? false;
      if (_disposed) return;
      _hasPermission = granted;
      notifyListeners();
      if (_hasPermission) {
        await scanLocalMusic();
      }
    } catch (e) {
      debugPrint('Error checking audio permission: $e');
    }
  }

  Future<bool> requestPermission() async {
    if (!Platform.isAndroid) return false;
    try {
      final granted =
          await _channel.invokeMethod<bool>('requestPermission') ?? false;
      if (_disposed) return granted;
      _hasPermission = granted;
      notifyListeners();
      if (_hasPermission) {
        await scanLocalMusic();
      }
      return granted;
    } catch (e) {
      debugPrint('Error requesting audio permission: $e');
      return false;
    }
  }

  Future<void> scanLocalMusic() async {
    if (isDesktopScanSupported) {
      await _scanDesktopMusic();
      return;
    }
    if (!Platform.isAndroid) return;
    if (!_hasPermission) return;

    if (_isScanning) {
      debugPrint('[KGGM][本地音乐] 扫描进行中，跳过本次重扫请求（自动/手动并发去重）');
      return;
    }

    _isScanning = true;
    notifyListeners();

    try {
      final List<dynamic> result = await _channel.invokeMethod('getLocalSongs');
      final List<Song> list = [];

      for (final item in result) {
        if (item is Map) {
          final filePath = item['filePath'] as String? ?? '';
          final contentUri = item['contentUri'] as String? ?? '';
          final rawTitle = item['title'] as String? ?? '未知歌曲';
          final artist = item['artist'] as String? ?? '未知艺人';
          final durationMs = item['duration'] as int?;
          final cleanedTitle = cleanSongTitle(rawTitle, artist: artist);

          if (filePath.isNotEmpty) {
            list.add(
              Song(
                id: filePath,
                title: cleanedTitle,
                rawTitle: rawTitle,
                artist: artist,
                hash: filePath,

                coverUrl: LocalArtworkService.artworkUrlFor(
                  contentUri.isNotEmpty ? contentUri : filePath,
                ),
                duration: durationMs != null
                    ? Duration(milliseconds: durationMs)
                    : null,
                source: SongSource.local,
                localContentUri: contentUri.isEmpty ? null : contentUri,
              ),
            );
            _recordFolderDisplayName(filePath);
          }
        }
      }

      _rawSongs = list;
      _applyFolderFilter();
    } catch (e) {
      debugPrint('Error scanning local music: $e');
    }

    if (_disposed) return;
    _isScanning = false;
    notifyListeners();
  }

  void _recordFolderDisplayName(String filePath) {
    final normalizedPath = filePath.trim().replaceAll('\\', '/');
    final index = normalizedPath.lastIndexOf('/');
    if (index <= 0) return;
    final rawParent = normalizedPath.substring(0, index);
    final normalized = FolderFilter.normalizeFolderPath(rawParent);
    if (normalized != null) {
      _folderDisplayNames.putIfAbsent(normalized, () => rawParent);
    }
  }

  Future<String?> getEmbeddedLyrics(
    String filePath, {
    String? contentUri,
  }) async {
    try {
      return await _rustLyricsReader(filePath);
    } catch (e) {
      debugPrint('按路径读内嵌歌词失败，准备走头部字节兜底: $filePath ($e)');
    }
    if (contentUri == null || contentUri.isEmpty) return null;
    try {
      final head = await _mediaHeadReader(contentUri);
      if (head == null || head.isEmpty) return null;
      return await _rustLyricsBytesReader(head);
    } catch (e) {
      debugPrint('头部字节兜底读内嵌歌词失败: $contentUri ($e)');
      return null;
    }
  }

  Future<void> _loadDesktopRoots() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _desktopRoots = (prefs.getStringList(_desktopRootsKey) ?? const [])
          .toList();
    } catch (e) {
      debugPrint('Error loading desktop roots: $e');
    }
  }

  Future<void> _persistDesktopRoots() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_desktopRootsKey, _desktopRoots);
    } catch (e) {
      debugPrint('Error persisting desktop roots: $e');
    }
  }

  Future<void> addDesktopRoot(String path) async {
    final normalized = path.trim();
    if (normalized.isEmpty || _desktopRoots.contains(normalized)) return;
    _desktopRoots.add(normalized);
    notifyListeners();
    await _persistDesktopRoots();
    await _scanAfterRootChange();
  }

  Future<void> removeDesktopRoot(String path) async {
    if (!_desktopRoots.remove(path)) return;
    notifyListeners();
    await _persistDesktopRoots();
    if (_desktopRoots.isEmpty) {
      _rawSongs = [];
      _applyFolderFilter();
      notifyListeners();
      return;
    }
    await _scanAfterRootChange();
  }

  Future<void> _scanAfterRootChange() async {
    if (_isScanning) {
      _rescanPending = true;
      return;
    }
    await scanLocalMusic();
  }

  Future<void> _scanDesktopMusic() async {
    if (!isDesktopScanSupported) return;
    if (_desktopRoots.isEmpty) return;
    if (_isScanning) return;
    if (_disposed) return;

    _isScanning = true;
    _scanDone = 0;
    _scanTotal = 0;
    notifyListeners();

    try {
      final stream = rust.scanLocalMedia(roots: _desktopRoots.toList());
      _scanSubscription?.cancel();
      final completer = Completer<void>();
      _scanSubscription = stream.listen(
        (event) {
          if (_disposed) return;
          final failure = event.failure;
          if (failure != null) {
            debugPrint('LocalMusicController: 桌面扫描失败: $failure');
            return;
          }
          final entries = event.entries;
          if (entries != null) {
            _rawSongs = [
              for (final entry in entries) _songFromDesktopEntry(entry),
            ];
            for (final song in _rawSongs) {
              _recordFolderDisplayName(song.id);
            }
            _applyFolderFilter();
            return;
          }
          _scanDone = event.done;
          _scanTotal = event.total;
          notifyListeners();
        },
        onError: (Object error) {
          debugPrint('LocalMusicController: 桌面扫描异常: $error');
        },
        onDone: () {
          if (!completer.isCompleted) completer.complete();
        },
        cancelOnError: false,
      );
      await completer.future.timeout(
        const Duration(minutes: 10),
        onTimeout: () {
          unawaited(rust.cancelLocalScan());
        },
      );
    } catch (e) {
      debugPrint('Error scanning desktop local music: $e');
    }

    await _scanSubscription?.cancel();
    _scanSubscription = null;
    _isScanning = false;
    if (_disposed) return;
    notifyListeners();

    if (_rescanPending) {
      _rescanPending = false;
      await _scanDesktopMusic();
    }
  }

  Song _songFromDesktopEntry(LocalSongEntry entry) {
    final fileName = _fileNameOf(entry.path);
    final rawTitle = entry.title.isNotEmpty ? entry.title : fileName;
    final artist = entry.artist.isNotEmpty ? entry.artist : '未知艺人';
    final cleanedTitle = cleanSongTitle(rawTitle, artist: artist);
    return Song(
      id: entry.path,
      title: cleanedTitle,
      rawTitle: rawTitle,
      artist: artist,
      albumName: entry.album.isNotEmpty ? entry.album : null,
      hash: entry.path,

      coverUrl: LocalArtworkService.artworkUrlFor(entry.path),
      duration: entry.durationMs > 0
          ? Duration(milliseconds: entry.durationMs.toInt())
          : null,
      source: SongSource.local,
    );
  }

  static String _fileNameOf(String path) {
    final normalized = path.replaceAll('\\', '/');
    final name = normalized.substring(normalized.lastIndexOf('/') + 1);
    final dot = name.lastIndexOf('.');
    return dot > 0 ? name.substring(0, dot) : name;
  }

  static Future<String?> _defaultRustLyricsReader(String path) =>
      rust.readLocalLyrics(path: path);

  static Future<String?> _defaultRustLyricsBytesReader(Uint8List bytes) =>
      rust.readLocalLyricsFromBytes(data: bytes);

  static Future<Uint8List?> _defaultMediaHeadReader(String source) =>
      _channel.invokeMethod<Uint8List>('readMediaHead', {'source': source});
}
