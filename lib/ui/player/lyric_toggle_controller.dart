import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String kLyricShowTranslationPrefKey = 'settings.lyric_show_translation';
const String kLyricShowRomanizationPrefKey = 'settings.lyric_show_romanization';

class LyricToggleController extends ChangeNotifier {
  LyricToggleController({
    bool showTranslation = true,
    bool showRomanization = false,
  }) : _showTranslation = showTranslation,
       _showRomanization = showRomanization;

  bool _showTranslation;
  bool _showRomanization;

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  bool get showTranslation => _showTranslation;

  bool get showRomanization => _showRomanization;

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_disposed) return;
      final translation = prefs.getBool(kLyricShowTranslationPrefKey);
      final romanization = prefs.getBool(kLyricShowRomanizationPrefKey);
      var changed = false;
      if (translation != null && translation != _showTranslation) {
        _showTranslation = translation;
        changed = true;
      }
      if (romanization != null && romanization != _showRomanization) {
        _showRomanization = romanization;
        changed = true;
      }
      if (changed) notifyListeners();
    } catch (_) {}
  }

  Future<void> setShowTranslation(bool show) async {
    if (_showTranslation == show) return;
    _showTranslation = show;
    if (!_disposed) notifyListeners();
    await _persist(kLyricShowTranslationPrefKey, show);
  }

  Future<void> setShowRomanization(bool show) async {
    if (_showRomanization == show) return;
    _showRomanization = show;
    if (!_disposed) notifyListeners();
    await _persist(kLyricShowRomanizationPrefKey, show);
  }

  Future<void> _persist(String key, bool value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(key, value);
    } catch (_) {}
  }
}
