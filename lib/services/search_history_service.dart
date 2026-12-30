import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class SearchHistoryService {
  static const _key = 'search_history';
  static const _maxRecords = 10;

  Future<List<String>> getHistory() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return [];
    try {
      final list = jsonDecode(raw);
      if (list is List) {
        final items = list.whereType<String>().toList();
        if (items.length > _maxRecords) {
          return items.sublist(0, _maxRecords);
        }
        return items;
      }
    } catch (_) {}
    return [];
  }

  Future<void> add(String keyword) async {
    final trimmed = keyword.trim();
    if (trimmed.isEmpty) return;
    final history = await getHistory();
    history.remove(trimmed);
    history.insert(0, trimmed);
    if (history.length > _maxRecords) {
      history.removeRange(_maxRecords, history.length);
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(history));
  }

  Future<void> remove(String keyword) async {
    final history = await getHistory();
    history.remove(keyword);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(history));
  }

  Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key);
  }
}
