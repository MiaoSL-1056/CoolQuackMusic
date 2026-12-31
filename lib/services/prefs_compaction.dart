import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../config/app_config.dart';

class PrefsCompaction {
  PrefsCompaction._();

  static const String prefsFileName = 'shared_preferences.json';

  static const int compactThresholdBytes = 4 * 1024 * 1024;

  static const String migratedLyricPrefix = 'cache_lyric_';

  static const String _flutterPrefix = 'flutter.';

  static Future<PrefsCompactionResult?> runIfNeeded({
    Directory? overrideDir,
    int? thresholdBytes,
  }) async {
    final threshold = thresholdBytes ?? compactThresholdBytes;
    try {
      final dir = overrideDir ?? await getApplicationSupportDirectory();
      final file = File('${dir.path}${Platform.pathSeparator}$prefsFileName');
      if (!await file.exists()) return null;
      final originalBytes = await file.length();
      if (originalBytes < threshold) {
        final probe = await file.readAsString();
        if (!probe.contains(migratedLyricPrefix)) return null;
        final decoded = jsonDecode(probe);
        if (decoded is! Map<String, dynamic>) return null;
        return await _apply(file, decoded, originalBytes);
      }

      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map<String, dynamic>) return null;
      return await _apply(file, decoded, originalBytes);
    } catch (error, stack) {
      debugPrint('[KGGM][prefs] 启动瘦身失败（已跳过）: $error\n$stack');
      return null;
    }
  }

  static Future<PrefsCompactionResult?> _apply(
    File file,
    Map<String, dynamic> decoded,
    int originalBytes,
  ) async {
    final result = plan(decoded);
    if (!result.changed) return null;

    final compactedText = jsonEncode(result.map);
    final tmp = File('${file.path}.compact.tmp');
    await tmp.writeAsString(compactedText, flush: true);
    await tmp.rename(file.path);

    debugPrint(
      '[KGGM][prefs] 启动瘦身完成: '
      '${(originalBytes / (1024 * 1024)).toStringAsFixed(1)}MB → '
      '${(compactedText.length / (1024 * 1024)).toStringAsFixed(1)}MB'
      '（删除歌词缓存 ${result.droppedLyricKeys} 条，'
      '淘汰条数超限 ${result.evictedCacheKeys} 条，'
      '淘汰总量超限 ${result.evictedForBudget} 条）',
    );
    return result;
  }

  @visibleForTesting
  static PrefsCompactionResult plan(Map<String, dynamic> raw) {
    final result = Map<String, dynamic>.of(raw);
    var droppedLyricKeys = 0;

    for (final key in raw.keys) {
      if (_normalized(key).startsWith(migratedLyricPrefix)) {
        result.remove(key);
        droppedLyricKeys++;
      }
    }

    final prefixes = AppConfig.dataCachePrefixCaps.keys.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    final groups = <String, List<MapEntry<String, dynamic>>>{};
    for (final entry in result.entries) {
      final normalized = _normalized(entry.key);
      for (final prefix in prefixes) {
        if (normalized.startsWith(prefix)) {
          groups
              .putIfAbsent(prefix, () => <MapEntry<String, dynamic>>[])
              .add(entry);
          break;
        }
      }
    }

    var evictedCacheKeys = 0;
    for (final group in groups.entries) {
      final cap = AppConfig.dataCachePrefixCaps[group.key] ?? 0;
      if (cap <= 0 || group.value.length <= cap) continue;
      final sorted = List<MapEntry<String, dynamic>>.of(group.value)
        ..sort((a, b) => _savedAtOf(a.value).compareTo(_savedAtOf(b.value)));
      for (var i = 0; i < sorted.length - cap; i++) {
        result.remove(sorted[i].key);
        evictedCacheKeys++;
      }
    }

    var evictedForBudget = 0;
    var cacheChars = _cacheChars(result);
    final budget = AppConfig.dataCacheMaxChars;
    if (budget > 0 && cacheChars > budget) {
      final sorted = <MapEntry<String, dynamic>>[];
      for (final entry in result.entries) {
        if (!_isCacheKey(_normalized(entry.key))) continue;
        sorted.add(entry);
      }
      sorted.sort((a, b) => _savedAtOf(a.value).compareTo(_savedAtOf(b.value)));
      for (final entry in sorted) {
        if (cacheChars <= budget) break;
        final chars = entry.value is String
            ? (entry.value as String).length
            : 0;
        result.remove(entry.key);
        cacheChars -= chars;
        evictedForBudget++;
      }
    }

    return PrefsCompactionResult(
      map: result,
      droppedLyricKeys: droppedLyricKeys,
      evictedCacheKeys: evictedCacheKeys,
      evictedForBudget: evictedForBudget,
    );
  }

  static int _cacheChars(Map<String, dynamic> map) {
    var total = 0;
    for (final entry in map.entries) {
      if (!_isCacheKey(_normalized(entry.key))) continue;
      final value = entry.value;
      if (value is String) total += value.length;
    }
    return total;
  }

  static bool _isCacheKey(String normalized) =>
      normalized.startsWith('cache_') ||
      normalized.startsWith('coolquack_cached_playlists');

  static String _normalized(String key) => key.startsWith(_flutterPrefix)
      ? key.substring(_flutterPrefix.length)
      : key;

  static int _savedAtOf(Object? value) {
    if (value is Map) return _asInt(value['savedAt']);
    if (value is! String) return 0;
    try {
      final decoded = jsonDecode(value);
      if (decoded is Map) return _asInt(decoded['savedAt']);
    } catch (_) {}
    return 0;
  }

  static int _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value) ?? 0;
    return 0;
  }
}

class PrefsCompactionResult {
  const PrefsCompactionResult({
    required this.map,
    required this.droppedLyricKeys,
    required this.evictedCacheKeys,
    this.evictedForBudget = 0,
  });

  final Map<String, dynamic> map;

  final int droppedLyricKeys;

  final int evictedCacheKeys;

  final int evictedForBudget;

  bool get changed =>
      droppedLyricKeys > 0 || evictedCacheKeys > 0 || evictedForBudget > 0;
}
