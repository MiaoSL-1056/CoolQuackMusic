import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/music_models.dart';

class PlaybackHistoryService {
  static const _key = 'playback_history';
  static const _maxRecords = 500;

  Future<void> _mutationLock = Future.value();

  Future<void> record(Song song) {
    if (song.hash.isEmpty) return Future.value();
    final result = _mutationLock.then((_) => _recordNow(song));
    _mutationLock = result.catchError((Object _) {});
    return result;
  }

  Future<void> _recordNow(Song song) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    List<dynamic> list = [];
    if (raw != null) {
      try {
        list = jsonDecode(raw) as List;
      } catch (_) {}
    }

    list.removeWhere((item) {
      if (item is! Map) return false;
      return item['hash'] == song.hash;
    });

    list.insert(0, song.toCache());

    if (list.length > _maxRecords) {
      list = list.sublist(0, _maxRecords);
    }
    await prefs.setString(_key, jsonEncode(list));
  }

  Future<List<Song>> getHistory({int limit = 100}) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return const [];
    try {
      final list = jsonDecode(raw) as List;
      return list
          .whereType<Map<String, dynamic>>()
          .map(Song.fromCache)
          .where((s) => s.hash.isNotEmpty)
          .take(limit)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<int> count() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return 0;
    try {
      return (jsonDecode(raw) as List).length;
    } catch (_) {
      return 0;
    }
  }

  Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key);
  }
}
