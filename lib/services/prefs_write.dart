import 'package:flutter/foundation.dart' show listEquals;
import 'package:shared_preferences/shared_preferences.dart';

extension PrefsWriteIfChanged on SharedPreferences {
  Future<bool> setStringIfChanged(String key, String value) async {
    if (getString(key) == value) return false;
    return setString(key, value);
  }

  Future<bool> setBoolIfChanged(String key, bool value) async {
    if (getBool(key) == value) return false;
    return setBool(key, value);
  }

  Future<bool> setIntIfChanged(String key, int value) async {
    if (getInt(key) == value) return false;
    return setInt(key, value);
  }

  Future<bool> setDoubleIfChanged(String key, double value) async {
    if (getDouble(key) == value) return false;
    return setDouble(key, value);
  }

  Future<bool> setStringListIfChanged(String key, List<String> value) async {
    final current = getStringList(key);
    if (current != null && listEquals(current, value)) return false;
    return setStringList(key, value);
  }

  Future<bool> removeIfExists(String key) async {
    if (!containsKey(key)) return false;
    return remove(key);
  }
}
