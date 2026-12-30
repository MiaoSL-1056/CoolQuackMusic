import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../config/app_config.dart';
import '../models/song.dart';

class LyricCacheService {
  LyricCacheService._();

  static final LyricCacheService instance = LyricCacheService._();

  int _maxBytes = 0;
  bool _disabled = false;
  Directory? _dir;
  Future<void>? _pruneFuture;

  bool get enabled => !_disabled && _maxBytes > 0;

  int get maxBytes => _maxBytes;

  void configure(int maxBytes) {
    _maxBytes = maxBytes;
    if (maxBytes <= 0) _disabled = true;
  }

  @visibleForTesting
  void debugOverrideDirectory(Directory? dir) {
    _dir = dir;
  }

  @visibleForTesting
  void debugReset() {
    _maxBytes = 0;
    _disabled = false;
    _dir = null;
    _pruneFuture = null;
  }

  Future<List<LyricLine>?> read(String hash) async {
    final file = await _fileFor(hash);
    if (file == null) return null;
    try {
      if (!await file.exists()) return null;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return null;
      final rawLines = decoded['lines'];
      if (rawLines is! List) return null;
      final lines = rawLines
          .whereType<Map>()
          .map((e) => LyricLine.fromCache(Map<String, dynamic>.from(e)))
          .toList();
      if (lines.isEmpty) return null;

      final modified = (await file.stat()).modified;
      if (DateTime.now().difference(modified).inDays >= 1) {
        unawaited(file.setLastModified(DateTime.now()).catchError((_) => file));
      }
      return lines;
    } catch (error) {
      debugPrint('[KGGM][lyric-cache] 读取失败（忽略）hash=$hash: $error');
      return null;
    }
  }

  Future<void> write(String hash, List<LyricLine> lines) async {
    if (lines.isEmpty) return;
    final file = await _fileFor(hash);
    if (file == null) return;
    try {
      final payload = <String, dynamic>{
        'savedAt': DateTime.now().millisecondsSinceEpoch,
        'lines': lines.map((line) => line.toCache()).toList(),
      };

      final tmp = File('${file.path}.tmp');
      try {
        await tmp.writeAsString(jsonEncode(payload), flush: true);
        await tmp.rename(file.path);
      } catch (_) {
        try {
          if (await tmp.exists()) await tmp.delete();
        } catch (_) {}
        rethrow;
      }
    } catch (error) {
      debugPrint('[KGGM][lyric-cache] 写入失败（忽略）hash=$hash: $error');
    }
  }

  Future<int> totalBytes() async {
    final dir = await _ensureDir();
    if (dir == null) return 0;
    var total = 0;
    try {
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is File) {
          try {
            total += await entity.length();
          } catch (_) {}
        }
      }
    } catch (_) {}
    return total;
  }

  Future<int> count() async {
    final dir = await _ensureDir();
    if (dir == null) return 0;
    var count = 0;
    try {
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is File && entity.path.endsWith('.json')) count++;
      }
    } catch (_) {}
    return count;
  }

  Future<void> clear() async {
    final dir = await _ensureDir();
    if (dir == null) return;
    try {
      await for (final entity in dir.list(followLinks: false)) {
        try {
          await entity.delete(recursive: true);
        } catch (_) {}
      }
    } catch (error) {
      debugPrint('[KGGM][lyric-cache] 清空失败（忽略）: $error');
    }
  }

  Future<void> prune() {
    final running = _pruneFuture;
    if (running != null) return running;
    final future = _pruneNow();
    _pruneFuture = future;
    return future.whenComplete(() => _pruneFuture = null);
  }

  Future<void> _pruneNow() async {
    final dir = await _ensureDir();
    if (dir == null) return;
    try {
      final now = DateTime.now();
      final entries = <({File file, int size, DateTime modified})>[];
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = entity.path.split(Platform.pathSeparator).last;

        if (name.startsWith('.') || name.endsWith('.tmp')) {
          try {
            await entity.delete();
          } catch (_) {}
          continue;
        }
        if (!name.endsWith('.json')) continue;
        try {
          final stat = await entity.stat();
          if (now.difference(stat.modified) > AppConfig.lyricCacheTtl) {
            await entity.delete();
            continue;
          }
          entries.add((file: entity, size: stat.size, modified: stat.modified));
        } catch (_) {}
      }
      var total = entries.fold<int>(0, (sum, entry) => sum + entry.size);
      final limit = _maxBytes;
      if (limit <= 0 || total <= limit) return;

      entries.sort((a, b) => a.modified.compareTo(b.modified));
      final target = (limit * 0.8).round();
      var removed = 0;
      for (final entry in entries) {
        if (total <= target) break;
        try {
          await entry.file.delete();
          total -= entry.size;
          removed++;
        } catch (_) {}
      }
      if (removed > 0) {
        debugPrint(
          '[KGGM][lyric-cache] 容量裁剪：删除 $removed 条，'
          '剩余 ${(total / (1024 * 1024)).toStringAsFixed(1)}MB',
        );
      }
    } catch (error) {
      debugPrint('[KGGM][lyric-cache] 裁剪失败（忽略）: $error');
    }
  }

  Future<File?> _fileFor(String hash) async {
    if (!_isSafeHash(hash)) return null;
    final dir = await _ensureDir();
    if (dir == null) return null;
    return File('${dir.path}${Platform.pathSeparator}$hash.json');
  }

  Future<Directory?> _ensureDir() async {
    if (_disabled || _maxBytes <= 0) return null;
    final cached = _dir;
    if (cached != null) return cached;
    try {
      final support = await getApplicationSupportDirectory();
      final dir = Directory(
        '${support.path}${Platform.pathSeparator}${AppConfig.lyricCacheDirName}',
      );
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      _dir = dir;
      return dir;
    } catch (error) {
      _disabled = true;
      debugPrint('[KGGM][lyric-cache] 初始化目录失败（本次会话关闭）: $error');
      return null;
    }
  }

  static bool _isSafeHash(String hash) =>
      RegExp(r'^[0-9A-Za-z_-]{1,64}$').hasMatch(hash);
}
