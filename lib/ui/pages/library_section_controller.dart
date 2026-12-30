import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../services/prefs_write.dart';

const String kLibrarySectionExpandedPrefKey = 'ui.library_section_expanded';

class LibrarySectionController extends ChangeNotifier {
  bool _createdExpanded = true;
  bool _collectedExpanded = true;
  bool _albumsExpanded = false;
  bool _cloudExpanded = true;

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  bool get createdExpanded => _createdExpanded;
  bool get collectedExpanded => _collectedExpanded;
  bool get albumsExpanded => _albumsExpanded;
  bool get cloudExpanded => _cloudExpanded;

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_disposed) return;
      final raw = prefs.getString(kLibrarySectionExpandedPrefKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return;

      var changed = false;
      bool readField(String key, bool current) {
        final value = decoded[key];
        if (value is! bool || value == current) return current;
        changed = true;
        return value;
      }

      _createdExpanded = readField('created', _createdExpanded);
      _collectedExpanded = readField('collected', _collectedExpanded);
      _albumsExpanded = readField('albums', _albumsExpanded);
      _cloudExpanded = readField('cloud', _cloudExpanded);
      if (changed) notifyListeners();
    } catch (_) {}
  }

  Future<void> setCreatedExpanded(bool value) =>
      _set(value, (v) => _createdExpanded = v, _createdExpanded);

  Future<void> setCollectedExpanded(bool value) =>
      _set(value, (v) => _collectedExpanded = v, _collectedExpanded);

  Future<void> setAlbumsExpanded(bool value) =>
      _set(value, (v) => _albumsExpanded = v, _albumsExpanded);

  Future<void> setCloudExpanded(bool value) =>
      _set(value, (v) => _cloudExpanded = v, _cloudExpanded);

  Future<void> _set(bool value, void Function(bool) apply, bool current) async {
    if (value == current) return;
    apply(value);
    if (!_disposed) notifyListeners();
    await _persist();
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringIfChanged(
        kLibrarySectionExpandedPrefKey,
        jsonEncode(<String, bool>{
          'created': _createdExpanded,
          'collected': _collectedExpanded,
          'albums': _albumsExpanded,
          'cloud': _cloudExpanded,
        }),
      );
    } catch (_) {}
  }
}
