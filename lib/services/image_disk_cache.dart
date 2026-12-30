import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;
import 'package:path_provider/path_provider.dart';

import '../config/app_config.dart';

class ImageDiskCache {
  ImageDiskCache._();

  static final ImageDiskCache instance = ImageDiskCache._();

  static const _trimRatio = 0.9;

  static const _pruneEveryWrites = 64;

  static const _touchInterval = Duration(hours: 1);

  static const tempSuffix = '.part';

  int _maxBytes = 0;
  int _writesSincePrune = 0;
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
    _writesSincePrune = 0;
  }

  static String fileNameFor(String url) =>
      sha1.convert(utf8.encode(url)).toString();

  Future<File?> fileFor(String url) async {
    final dir = await _ensureDir();
    if (dir == null) return null;
    return File('${dir.path}/${fileNameFor(url)}');
  }

  Future<Directory?> _ensureDir() async {
    final existing = _dir;
    if (existing != null) return existing;
    if (!enabled) return null;
    try {
      final base = await getTemporaryDirectory();
      final dir = Directory(
        '${base.path}/${AppConfig.cacheDirName}/${AppConfig.imageCacheDirName}',
      );
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      _dir = dir;
      return dir;
    } catch (error) {
      debugPrint('ImageDiskCache: 目录不可用，已关闭磁盘缓存（不影响图片显示）: $error');
      _disabled = true;
      return null;
    }
  }

  Future<File?> lookup(String url) async {
    if (!enabled) return null;
    try {
      final file = await fileFor(url);
      if (file == null) return null;
      final stat = await file.stat();
      if (stat.type != FileSystemEntityType.file || stat.size <= 0) {
        if (stat.type != FileSystemEntityType.notFound) {
          unawaited(remove(url));
        }
        return null;
      }
      final now = DateTime.now();
      if (now.difference(stat.modified) > _touchInterval) {
        unawaited(file.setLastModified(now).catchError((Object _) => file));
      }
      return file;
    } catch (_) {
      return null;
    }
  }

  Future<void> store(String url, Uint8List bytes) async {
    if (bytes.isEmpty || !enabled) return;

    if (bytes.length > _maxBytes) return;
    try {
      final file = await fileFor(url);
      if (file == null) return;
      final temp = File('${file.path}$tempSuffix');
      await temp.writeAsBytes(bytes, flush: false);
      await temp.rename(file.path);
      _writesSincePrune++;
      if (_writesSincePrune >= _pruneEveryWrites) {
        _writesSincePrune = 0;
        unawaited(prune());
      }
    } catch (_) {}
  }

  Future<void> remove(String url) async {
    try {
      final file = await fileFor(url);
      if (file != null && await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
  }

  Future<int> totalSize() async {
    try {
      final dir = await _ensureDir();
      if (dir == null) return 0;
      var total = 0;
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        try {
          total += (await entity.stat()).size;
        } catch (_) {}
      }
      return total;
    } catch (_) {
      return 0;
    }
  }

  Future<void> prune() {
    final running = _pruneFuture;
    if (running != null) return running;
    final future = _prune();
    _pruneFuture = future;
    return future.whenComplete(() {
      _pruneFuture = null;
    });
  }

  Future<void> _prune() async {
    if (!enabled) return;
    try {
      final dir = await _ensureDir();
      if (dir == null) return;
      final entries = <({File file, int size, DateTime usedAt})>[];
      var total = 0;
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;

        if (entity.path.endsWith(tempSuffix)) {
          try {
            await entity.delete();
          } catch (_) {}
          continue;
        }
        try {
          final stat = await entity.stat();
          if (stat.size <= 0) {
            await entity.delete();
            continue;
          }
          entries.add((file: entity, size: stat.size, usedAt: stat.modified));
          total += stat.size;
        } catch (_) {}
      }
      if (total <= _maxBytes) return;
      final target = (_maxBytes * _trimRatio).round();
      entries.sort((a, b) => a.usedAt.compareTo(b.usedAt));
      for (final entry in entries) {
        if (total <= target) break;
        try {
          await entry.file.delete();
          total -= entry.size;
        } catch (_) {}
      }
    } catch (error) {
      debugPrint('ImageDiskCache: 裁剪失败（已忽略）: $error');
    }
  }

  Future<void> clear() async {
    try {
      final dir = await _ensureDir();
      if (dir == null) return;
      await for (final entity in dir.list(followLinks: false)) {
        try {
          await entity.delete();
        } catch (_) {}
      }
    } catch (error) {
      debugPrint('ImageDiskCache: 清理失败: $error');
    }
  }
}
