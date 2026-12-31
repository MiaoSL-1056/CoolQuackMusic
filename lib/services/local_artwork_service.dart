import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../src/rust/api.dart' as rust;
import 'local_audio_formats.dart';

enum _ArtworkRead { bytes, none, failed }

typedef _ArtworkOutcome = ({_ArtworkRead kind, Uint8List? bytes});

class LocalArtworkService {
  LocalArtworkService._();

  static const String scheme = 'localart';

  static const String systemArtDirName = 'localart';

  static const int _systemArtFileCap = 64;

  static const int _systemArtByteCap = 32 * 1024 * 1024;

  @visibleForTesting
  static int? debugSystemArtByteCapOverride;

  @visibleForTesting
  static Future<Directory> Function()? debugSystemArtRootOverride;

  static const MethodChannel _channel = MethodChannel(
    'coolquack_music/local_music',
  );

  static final LinkedHashMap<String, Uint8List> _cache = LinkedHashMap();
  static int _cachedBytes = 0;

  static const int _cacheBudgetBytes = 12 * 1024 * 1024;

  static const int _maxEntryBytes = 3 * 1024 * 1024;

  static final Map<String, Future<Uint8List?>> _inFlight = {};

  static final LinkedHashSet<String> _noArtwork = LinkedHashSet();
  static const int _noArtworkCap = 4096;

  static String artworkUrlFor(String source) =>
      '$scheme://${Uri.encodeComponent(source)}';

  static bool isArtworkUrl(String? url) =>
      url != null && url.startsWith('$scheme://');

  static String? targetOf(String url) {
    final prefix = '$scheme://';
    if (!url.startsWith(prefix)) return null;
    try {
      final target = Uri.decodeComponent(url.substring(prefix.length));
      return target.isEmpty ? null : target;
    } catch (_) {
      return null;
    }
  }

  static Future<Uint8List?> load(String source) {
    final cached = _cache.remove(source);
    if (cached != null) {
      _cache[source] = cached;
      return Future<Uint8List?>.value(cached);
    }
    if (_noArtwork.contains(source)) {
      return Future<Uint8List?>.value(null);
    }
    final running = _inFlight[source];
    if (running != null) return running;
    final future = _read(source);
    _inFlight[source] = future;
    return future.whenComplete(() => _inFlight.remove(source));
  }

  static Future<Uint8List?> _read(String source) async {
    final outcome = await _readPlatform(source);
    switch (outcome.kind) {
      case _ArtworkRead.bytes:
        _remember(source, outcome.bytes!);
        return outcome.bytes;
      case _ArtworkRead.none:
        _rememberMissing(source);
        return null;
      case _ArtworkRead.failed:
        return null;
    }
  }

  static Future<_ArtworkOutcome> _readPlatform(String source) async {
    final engine = currentLocalAudioEngine;

    final isContentUri = source.startsWith('content://');
    try {
      if (engine == LocalAudioEngine.mpv && !isContentUri) {
        final bytes = await rust.readLocalCover(path: source);
        return bytes == null || bytes.isEmpty
            ? (kind: _ArtworkRead.none, bytes: null)
            : (kind: _ArtworkRead.bytes, bytes: bytes);
      }
      if (engine == LocalAudioEngine.exoPlayer) {
        final bytes = await _channel.invokeMethod<Uint8List>(
          'getEmbeddedCover',
          {'source': source},
        );
        return bytes == null || bytes.isEmpty
            ? (kind: _ArtworkRead.none, bytes: null)
            : (kind: _ArtworkRead.bytes, bytes: bytes);
      }
    } catch (error) {
      debugPrint('[KGGM][artwork] 读取本地封面失败(不缓存): $source ($error)');
      return (kind: _ArtworkRead.failed, bytes: null);
    }

    return (kind: _ArtworkRead.none, bytes: null);
  }

  static Future<Uri?> systemArtUriFor(String source) async {
    final bytes = await load(source);
    if (bytes == null || bytes.isEmpty) return null;
    final Directory base;
    try {
      base = await (debugSystemArtRootOverride ?? getTemporaryDirectory)();
    } catch (error) {
      debugPrint('[KGGM][artwork] 取缓存目录失败: $error');
      return null;
    }

    final target = File(
      '${base.path}/$systemArtDirName/'
      '${sha1.convert(utf8.encode(source))}'
      '.${imageExtensionForBytes(bytes) ?? 'img'}',
    );
    try {
      if (await target.exists()) {
        try {
          await target.setLastModified(DateTime.now());
        } catch (_) {}
        return Uri.file(target.path);
      }
      await target.parent.create(recursive: true);

      final temp = File('${target.path}.tmp');
      await temp.writeAsBytes(bytes, flush: true);
      await temp.rename(target.path);
    } catch (error) {
      debugPrint('[KGGM][artwork] 系统封面落盘失败: $source ($error)');
      return null;
    }

    await _trimSystemArtFiles(target.parent, keep: target);
    return Uri.file(target.path);
  }

  @visibleForTesting
  static String? imageExtensionForBytes(List<int> bytes) {
    bool startsWith(List<int> magic, [int offset = 0]) {
      if (bytes.length < offset + magic.length) return false;
      for (var i = 0; i < magic.length; i++) {
        if (bytes[offset + i] != magic[i]) return false;
      }
      return true;
    }

    const jpeg = [0xFF, 0xD8, 0xFF];
    const png = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
    const riff = [0x52, 0x49, 0x46, 0x46];
    const webp = [0x57, 0x45, 0x42, 0x50];
    if (startsWith(jpeg)) return 'jpg';
    if (startsWith(png)) return 'png';
    if (startsWith(riff) && startsWith(webp, 8)) return 'webp';
    if (startsWith(const [0x47, 0x49, 0x46, 0x38])) return 'gif';
    if (startsWith(const [0x42, 0x4D])) return 'bmp';
    return null;
  }

  static Future<void> _trimSystemArtFiles(
    Directory dir, {
    required File keep,
  }) async {
    try {
      final byteCap = debugSystemArtByteCapOverride ?? _systemArtByteCap;
      final keptPath = keep.path;
      var fileCount = 0;
      var totalBytes = 0;
      final candidates = <({File file, DateTime modified, int size})>[];
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        fileCount++;
        try {
          final stat = await entity.stat();
          totalBytes += stat.size;

          if (entity.path == keptPath) continue;
          candidates.add((
            file: entity,
            modified: stat.modified,
            size: stat.size,
          ));
        } catch (_) {}
      }
      if (fileCount <= _systemArtFileCap && totalBytes <= byteCap) return;
      candidates.sort((a, b) => a.modified.compareTo(b.modified));
      for (final entry in candidates) {
        if (fileCount <= _systemArtFileCap && totalBytes <= byteCap) break;
        try {
          await entry.file.delete();
          fileCount--;
          totalBytes -= entry.size;
        } catch (_) {}
      }
    } catch (error) {
      debugPrint('[KGGM][artwork] 清理落盘封面失败(忽略): $error');
    }
  }

  static void _remember(String filePath, Uint8List bytes) {
    _noArtwork.remove(filePath);
    if (bytes.length > _maxEntryBytes) return;
    final previous = _cache.remove(filePath);
    if (previous != null) _cachedBytes -= previous.length;
    _cache[filePath] = bytes;
    _cachedBytes += bytes.length;
    while (_cachedBytes > _cacheBudgetBytes && _cache.isNotEmpty) {
      final oldestKey = _cache.keys.first;
      final removed = _cache.remove(oldestKey)!;
      _cachedBytes -= removed.length;
    }
  }

  static void _rememberMissing(String filePath) {
    _cache.remove(filePath);
    _noArtwork.add(filePath);
    while (_noArtwork.length > _noArtworkCap) {
      _noArtwork.remove(_noArtwork.first);
    }
  }

  static void debugReset() {
    _cache.clear();
    _cachedBytes = 0;
    _inFlight.clear();
    _noArtwork.clear();
  }

  static ({int entries, int bytes}) get debugCacheStats =>
      (entries: _cache.length, bytes: _cachedBytes);

  static int get debugMissingEntries => _noArtwork.length;
}
