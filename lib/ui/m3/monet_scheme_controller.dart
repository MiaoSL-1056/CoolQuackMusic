import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'monet_color.dart';

enum MonetSource { systemWallpaper, albumArt, userImage, brand }

class MonetSchemeController extends ChangeNotifier {
  MonetSchemeController({SharedPreferences? prefs}) : _prefs = prefs;

  static MonetSchemeController? _instance;
  static MonetSchemeController get instance =>
      _instance ??= MonetSchemeController();

  static const _kEnabled = 'm3.monet.enabled';
  static const _kSource = 'm3.monet.source';
  static const _kSeed = 'm3.monet.seed';
  static const _kUserImagePath = 'm3.monet.image_path';

  SharedPreferences? _prefs;

  bool _enabled = true;
  MonetSource _source = MonetSource.systemWallpaper;

  Color? _manualSeed;
  Color? _seed;
  String? _userImagePath;

  final Map<int, ColorScheme> _lightCache = <int, ColorScheme>{};
  final Map<int, ColorScheme> _darkCache = <int, ColorScheme>{};

  Color? get seed => _seed;

  bool get enabled => _enabled;
  MonetSource get source => _source;
  String? get userImagePath => _userImagePath;

  Color get effectiveSeed {
    final manual = _manualSeed;
    if (manual != null) return manual;
    return _enabled
        ? (_seed ?? MonetColor.fallbackSeed)
        : MonetColor.fallbackSeed;
  }

  void setManualSeed(Color? seed) {
    if (seed?.value == _manualSeed?.value) return;
    _manualSeed = seed;
    notifyListeners();
  }

  ColorScheme get light => scheme(Brightness.light);

  ColorScheme get dark => scheme(Brightness.dark);

  ColorScheme scheme(Brightness brightness) {
    final key = effectiveSeed.value;
    final cache = brightness == Brightness.dark ? _darkCache : _lightCache;
    return cache.putIfAbsent(
      key,
      () => MonetColor.schemeFromSeed(effectiveSeed, brightness: brightness),
    );
  }

  Future<void> load() async {
    try {
      final prefs = _prefs ??= await SharedPreferences.getInstance();
      _enabled = prefs.getBool(_kEnabled) ?? true;
      final srcIndex = prefs.getInt(_kSource) ?? 0;
      _source =
          MonetSource.values[srcIndex.clamp(0, MonetSource.values.length - 1)];
      final seedValue = prefs.getInt(_kSeed);
      _seed = seedValue == null ? null : Color(seedValue);
      _userImagePath = prefs.getString(_kUserImagePath);
    } catch (_) {}
    notifyListeners();
  }

  Future<void> setUserImage(ui.Image image) async {
    final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (bytes == null) return;
    final seed = MonetColor.seedFromPixels(
      bytes.buffer.asUint8List(),
      image.width,
      image.height,
    );
    if (seed == null) return;
    await _applySeed(seed, MonetSource.userImage);
  }

  Future<void> applySystemWallpaper(List<int>? accentColors) async {
    final seed = MonetColor.fromSystemAccent(accentColors);
    if (seed == null) {
      return;
    }
    await _applySeed(seed, MonetSource.systemWallpaper);
  }

  Future<void> applyAlbumArt(ui.Image image) async {
    final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (bytes == null) return;
    final seed = MonetColor.seedFromPixels(
      bytes.buffer.asUint8List(),
      image.width,
      image.height,
    );
    if (seed == null || seed.value == _seed?.value) return;
    await _applySeed(seed, MonetSource.albumArt);
  }

  Future<void> _applySeed(Color seed, MonetSource source) async {
    if (seed.value == _seed?.value && source == _source) return;
    _seed = seed;
    _source = source;
    notifyListeners();
    try {
      final prefs = _prefs ??= await SharedPreferences.getInstance();
      await prefs.setInt(_kSeed, seed.value);
      await prefs.setInt(_kSource, source.index);
    } catch (_) {}
  }

  Future<void> setEnabled(bool value) async {
    if (_enabled == value) return;
    _enabled = value;
    notifyListeners();
    try {
      final prefs = _prefs ??= await SharedPreferences.getInstance();
      await prefs.setBool(_kEnabled, value);
    } catch (_) {}
  }

  Future<void> reset() async {
    _seed = null;
    _source = MonetSource.brand;
    _userImagePath = null;
    notifyListeners();
    try {
      final prefs = _prefs ??= await SharedPreferences.getInstance();
      await prefs.remove(_kSeed);
      await prefs.remove(_kUserImagePath);
      await prefs.setInt(_kSource, MonetSource.brand.index);
    } catch (_) {}
  }
}
