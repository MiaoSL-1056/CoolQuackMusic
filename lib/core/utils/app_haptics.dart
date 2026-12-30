import 'dart:async';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum HapticCategory {
  transport,

  listItem,

  navigation,

  control,

  slider,

  gesture,

  floatingPlayer,
}

enum HapticType {
  click('click', '轻点'),
  tick('tick', '刻度'),
  medium('medium', '中击'),
  heavy('heavy', '重击'),
  doubleTap('double', '双击'),
  longPress('longPress', '长按');

  const HapticType(this.nativeName, this.label);

  final String nativeName;

  final String label;

  static HapticType? fromNativeName(String? name) {
    for (final type in values) {
      if (type.nativeName == name) return type;
    }
    return null;
  }
}

class AppHaptics {
  AppHaptics._();

  static const MethodChannel _channel = MethodChannel('md3music/haptics');

  static const String _keyEnabled = 'settings_haptics_enabled';
  static const String _keyTypePrefix = 'settings_haptics_type_';

  static String _keyFor(HapticCategory category) =>
      'settings_haptics_${category.name}';

  static String _keyTypeFor(HapticCategory category) =>
      '$_keyTypePrefix${category.name}';

  static bool _enabled = true;
  static final Map<HapticCategory, bool> _categories = {
    for (final category in HapticCategory.values) category: true,
  };
  static final Map<HapticCategory, HapticType?> _types = {
    for (final category in HapticCategory.values) category: null,
  };

  static bool get enabled => _enabled;

  static bool allows(HapticCategory category) =>
      _enabled && (_categories[category] ?? true);

  static bool isCategoryEnabled(HapticCategory category) =>
      _categories[category] ?? true;

  static HapticType? typeFor(HapticCategory category) => _types[category];

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    _enabled = prefs.getBool(_keyEnabled) ?? true;
    for (final category in HapticCategory.values) {
      _categories[category] = prefs.getBool(_keyFor(category)) ?? true;
      _types[category] = HapticType.fromNativeName(
        prefs.getString(_keyTypeFor(category)),
      );
    }
    _syncSliderGate();
  }

  static Future<void> setEnabled(bool value) async {
    if (_enabled == value) return;
    _enabled = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyEnabled, value);
    _syncSliderGate();
  }

  static Future<void> setCategoryEnabled(
    HapticCategory category,
    bool value,
  ) async {
    if (_categories[category] == value) return;
    _categories[category] = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyFor(category), value);
    if (category == HapticCategory.slider) _syncSliderGate();
  }

  static Future<void> setCategoryType(
    HapticCategory category,
    HapticType? type,
  ) async {
    if (_types[category] == type) return;
    _types[category] = type;
    final prefs = await SharedPreferences.getInstance();
    if (type == null) {
      await prefs.remove(_keyTypeFor(category));
    } else {
      await prefs.setString(_keyTypeFor(category), type.nativeName);
    }
    if (category == HapticCategory.slider) _syncSliderGate();
  }

  static void _syncSliderGate() {
    // ignore: discarded_futures
    _channel
        .invokeMethod<void>('setSliderEnabled', {
          'enabled': allows(HapticCategory.slider),
          'type': _types[HapticCategory.slider]?.nativeName,
        })
        .catchError((_) {});
  }

  static bool get _platformHasHaptics {
    if (kIsWeb) return false;
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
      case TargetPlatform.iOS:
        return true;
      case TargetPlatform.fuchsia:
      case TargetPlatform.linux:
      case TargetPlatform.macOS:
      case TargetPlatform.windows:
        return false;
    }
  }

  static void _emit(
    HapticCategory category,
    String? defaultNativeType, {
    required void Function() fallback,
  }) {
    if (!_platformHasHaptics) return;
    if (!allows(category)) return;
    final type = _types[category]?.nativeName ?? defaultNativeType;
    if (type == null) {
      fallback();
      return;
    }
    _fire(type, fallback: fallback);
  }

  static void _fire(String type, {required void Function() fallback}) {
    var done = false;
    Timer? watchdog;
    void fallbackOnce() {
      if (done) return;
      done = true;
      watchdog?.cancel();
      fallback();
    }

    watchdog = Timer(const Duration(milliseconds: 300), fallbackOnce);

    // ignore: discarded_futures
    _channel
        .invokeMethod<bool>('vibrate', {'type': type})
        .then((value) {
          if (value == true) {
            done = true;
            watchdog?.cancel();
          } else {
            fallbackOnce();
          }
        })
        .catchError((_) {
          fallbackOnce();
        });
  }

  static void click(HapticCategory category) => _emit(
    category,
    HapticType.click.nativeName,
    fallback: HapticFeedback.lightImpact,
  );

  static void tick(HapticCategory category) => _emit(
    category,
    HapticType.tick.nativeName,
    fallback: HapticFeedback.selectionClick,
  );

  static void mediumHaptic(HapticCategory category) => _emit(
    category,
    HapticType.medium.nativeName,
    fallback: HapticFeedback.mediumImpact,
  );

  static void heavy(HapticCategory category) => _emit(
    category,
    HapticType.heavy.nativeName,
    fallback: HapticFeedback.heavyImpact,
  );

  static void doubleClick(HapticCategory category) => _emit(
    category,
    HapticType.doubleTap.nativeName,
    fallback: HapticFeedback.mediumImpact,
  );

  static void longPress(HapticCategory category) => _emit(
    category,
    HapticType.longPress.nativeName,
    fallback: HapticFeedback.mediumImpact,
  );

  static void lightImpact(HapticCategory category) =>
      _emit(category, null, fallback: HapticFeedback.lightImpact);

  static void mediumImpact(HapticCategory category) =>
      _emit(category, null, fallback: HapticFeedback.mediumImpact);

  static void heavyImpact(HapticCategory category) =>
      _emit(category, null, fallback: HapticFeedback.heavyImpact);

  static void selectionClick(HapticCategory category) =>
      _emit(category, null, fallback: HapticFeedback.selectionClick);
}
