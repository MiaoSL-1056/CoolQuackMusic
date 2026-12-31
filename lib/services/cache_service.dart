import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_config.dart';

class CacheResult<T> {
  const CacheResult({required this.data, required this.isStale});

  final T data;

  final bool isStale;
}

class CacheService {
  CacheService();

  static const _savedAtKey = 'savedAt';
  static const _payloadKey = 'payload';

  static const String homeCacheKey = 'cache_home';

  Future<CacheResult<T>?> read<T>(
    String key, {
    required T Function(Map<String, dynamic> json) decode,
    Duration ttl = const Duration(hours: 24),
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(key);
    if (raw == null) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      final payload = decoded[_payloadKey];
      if (payload is! Map<String, dynamic>) return null;
      final savedAt = decoded[_savedAtKey];
      final isStale =
          savedAt is! num ||
          DateTime.now().millisecondsSinceEpoch - savedAt.toInt() >
              ttl.inMilliseconds;
      return CacheResult<T>(data: decode(payload), isStale: isStale);
    } catch (error) {
      debugPrint('CacheService: 读取缓存 $key 失败（按无缓存处理）: $error');
      return null;
    }
  }

  Future<void> write(String key, Map<String, dynamic> payload) async {
    final prefs = await SharedPreferences.getInstance();
    final existingRaw = prefs.getString(key);
    if (existingRaw != null && _hasSamePayload(existingRaw, payload)) {
      final now = DateTime.now().millisecondsSinceEpoch;
      final savedAt = _savedAtOf(existingRaw);
      final validatedRecently =
          now - savedAt < AppConfig.cacheSavedAtRefreshAfter.inMilliseconds;
      if (validatedRecently) return;
    }
    final wrapper = jsonEncode({
      _savedAtKey: DateTime.now().millisecondsSinceEpoch,
      _payloadKey: payload,
    });
    if (wrapper.length > AppConfig.dataCacheMaxEntryChars) {
      debugPrint(
        'CacheService: 跳过超大缓存 key=$key（${wrapper.length} 字符，'
        '上限 ${AppConfig.dataCacheMaxEntryChars}）',
      );
      return;
    }
    final ok = await prefs.setString(key, wrapper);
    if (!ok) {
      throw Exception('CacheService: 写入缓存 $key 失败（平台层 setString 返回 false）');
    }
    await _enforcePrefixCap(prefs, key);
  }

  static bool _hasSamePayload(String raw, Map<String, dynamic> payload) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return false;
      final existing = decoded[_payloadKey];
      if (existing is! Map<String, dynamic>) return false;
      return jsonEncode(existing) == jsonEncode(payload);
    } catch (_) {
      return false;
    }
  }

  Future<void> _enforcePrefixCap(SharedPreferences prefs, String key) async {
    final matchedPrefix = _capPrefixFor(key);
    if (matchedPrefix == null) return;
    final cap = AppConfig.dataCachePrefixCaps[matchedPrefix]!;
    if (cap <= 0) return;

    final candidates = <String, int>{};
    for (final other in prefs.getKeys()) {
      if (other == key) continue;
      if (_capPrefixFor(other) != matchedPrefix) continue;
      final raw = prefs.getString(other);
      candidates[other] = raw == null ? 0 : _savedAtOf(raw);
    }

    final overflow = candidates.length + 1 - cap;
    if (overflow <= 0) return;
    final sorted = candidates.entries.toList()
      ..sort((a, b) => a.value.compareTo(b.value));
    final limit = math.min(overflow, AppConfig.dataCacheEvictionsPerWrite);
    for (var i = 0; i < limit && i < sorted.length; i++) {
      await prefs.remove(sorted[i].key);
    }
  }

  static String? _capPrefixFor(String key) {
    String? matched;
    for (final prefix in AppConfig.dataCachePrefixCaps.keys) {
      if (!key.startsWith(prefix)) continue;
      if (matched == null || prefix.length > matched.length) {
        matched = prefix;
      }
    }
    return matched;
  }

  static int _savedAtOf(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        final savedAt = decoded[_savedAtKey];
        if (savedAt is num) return savedAt.toInt();
      }
    } catch (_) {}
    return 0;
  }

  Future<void> remove(String key) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(key);
  }

  Future<void> clearUserCache(String? userId) async {
    final uid = (userId ?? '').trim();
    if (uid.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('cache_user_$uid');
    await prefs.remove('cache_user_playlists_$uid');
  }

  static const _legacyPlaylistCachePrefix = 'coolquack_cached_playlists';

  Future<int> getCacheSize() async {
    final prefs = await SharedPreferences.getInstance();
    var total = 0;
    for (final key in prefs.getKeys()) {
      if (key.startsWith('cache_') ||
          key.startsWith(_legacyPlaylistCachePrefix)) {
        final value = prefs.getString(key);
        if (value != null) {
          total += value.length * 2;
        }
      }
    }
    return total;
  }

  Future<int> getCacheCount() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs
        .getKeys()
        .where(
          (key) =>
              key.startsWith('cache_') ||
              key.startsWith(_legacyPlaylistCachePrefix),
        )
        .length;
  }

  Future<void> clearAllCache() async {
    final prefs = await SharedPreferences.getInstance();
    final keys = prefs.getKeys().toList();
    for (final key in keys) {
      if (key.startsWith('cache_') ||
          key.startsWith(_legacyPlaylistCachePrefix)) {
        await prefs.remove(key);
      }
    }
  }

  Future<void> swr<T>({
    required String key,
    required Duration ttl,
    required Future<T> Function() fetch,
    required T Function(Map<String, dynamic> json) decode,
    required Map<String, dynamic> Function(T data) encode,
    required void Function(T data) onData,
    void Function(Object error)? onError,
    bool forceRefresh = false,
  }) async {
    CacheResult<T>? cached;
    if (!forceRefresh) {
      cached = await read<T>(key, decode: decode, ttl: ttl);
      if (cached != null) {
        onData(cached.data);
      }
    } else {
      cached = await read<T>(key, decode: decode, ttl: ttl);
    }

    try {
      final fresh = await fetch();

      try {
        await write(key, encode(fresh));
      } catch (writeError) {
        debugPrint('CacheService: swr 写缓存失败 key=$key: $writeError');
      }
      onData(fresh);
    } catch (error) {
      if (cached != null) {
        if (forceRefresh) {
          onData(cached.data);
        }
      } else {
        onError?.call(error);
      }
    }
  }
}
