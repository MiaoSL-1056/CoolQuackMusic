import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:coolquack_music/ui/keyboard_shortcuts.dart';

enum GlobalShortcutAction {
  playPause,
  previousTrack,
  nextTrack,
  volumeUp,
  volumeDown,
}

extension GlobalShortcutActionLabel on GlobalShortcutAction {
  String get label => switch (this) {
    GlobalShortcutAction.playPause => '播放 / 暂停',
    GlobalShortcutAction.previousTrack => '上一首',
    GlobalShortcutAction.nextTrack => '下一首',
    GlobalShortcutAction.volumeUp => '音量 +5%',
    GlobalShortcutAction.volumeDown => '音量 −5%',
  };
}

List<KeyBinding> defaultGlobalBindingsFor(GlobalShortcutAction action) {
  return switch (action) {
    GlobalShortcutAction.playPause => const [
      KeyBinding(LogicalKeyboardKey.keyP, control: true, alt: true),
    ],
    GlobalShortcutAction.previousTrack => const [
      KeyBinding(LogicalKeyboardKey.arrowLeft, control: true, alt: true),
    ],
    GlobalShortcutAction.nextTrack => const [
      KeyBinding(LogicalKeyboardKey.arrowRight, control: true, alt: true),
    ],
    GlobalShortcutAction.volumeUp => const [
      KeyBinding(LogicalKeyboardKey.arrowUp, control: true, alt: true),
    ],
    GlobalShortcutAction.volumeDown => const [
      KeyBinding(LogicalKeyboardKey.arrowDown, control: true, alt: true),
    ],
  };
}

String? globalReservedBindingReason(KeyBinding binding) {
  if (binding.control || binding.alt) return null;
  if (binding.shift && !binding.meta) return '仅 Shift 修饰是输入大写字母，会拦截全系统打字';
  if (binding.meta) return 'Win/Meta 组合大多被系统占用，注册了也收不到';
  return '全局快捷键必须带 Ctrl 或 Alt，否则会拦截全系统打字';
}

class GlobalShortcutController extends ChangeNotifier {
  GlobalShortcutController._();

  static final GlobalShortcutController instance = GlobalShortcutController._();

  static const String bindingsPrefsKey = 'settings.global_shortcut_bindings.v1';

  static const String enabledPrefsKey = 'settings.global_shortcuts_enabled';

  Map<GlobalShortcutAction, List<KeyBinding>> _bindings = _defaults();
  bool _enabled = true;
  bool _loaded = false;
  int _revision = 0;
  Future<void>? _loading;

  bool get loaded => _loaded;

  bool get enabled => _enabled;

  Map<GlobalShortcutAction, List<KeyBinding>> get bindings =>
      Map.unmodifiable(_bindings);

  List<KeyBinding> bindingsOf(GlobalShortcutAction action) =>
      _bindings[action] ?? const [];

  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    if (_loaded) return;
    _loaded = true;
    final revisionAtStart = _revision;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(bindingsPrefsKey);
      final decoded = raw == null
          ? null
          : decodeBindingsJson(
              raw,
              actions: GlobalShortcutAction.values,
              defaults: defaultGlobalBindingsFor,
            );

      if (_revision == revisionAtStart) {
        _bindings = decoded ?? _defaults();
        _enabled = prefs.getBool(enabledPrefsKey) ?? true;
      }
    } catch (error) {
      debugPrint('[KGGM][global-shortcuts] 读取全局快捷键配置失败（回退默认）: $error');
      _bindings = _defaults();
      _enabled = true;
    }
    notifyListeners();
  }

  Future<void> setEnabled(bool value) async {
    if (_enabled == value) return;
    _enabled = value;
    _revision++;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(enabledPrefsKey, value);
    } catch (error) {
      debugPrint('[KGGM][global-shortcuts] 保存总开关失败（忽略）: $error');
    }
  }

  Future<bool> setBinding(
    GlobalShortcutAction action,
    KeyBinding binding,
  ) async {
    if (globalReservedBindingReason(binding) != null) return false;
    _assign(action, [binding]);
    notifyListeners();
    await _persist();
    return true;
  }

  Future<void> resetAction(GlobalShortcutAction action) async {
    _assign(action, defaultGlobalBindingsFor(action));
    notifyListeners();
    await _persist();
  }

  Future<void> resetAll() async {
    _revision++;
    _bindings = _defaults();
    notifyListeners();
    await _persist();
  }

  GlobalShortcutAction? conflictOf(
    KeyBinding binding, {
    GlobalShortcutAction? ignore,
  }) {
    for (final action in GlobalShortcutAction.values) {
      if (action == ignore) continue;
      if (bindingsOf(action).contains(binding)) return action;
    }
    return null;
  }

  void _assign(GlobalShortcutAction action, List<KeyBinding> bindings) {
    _revision++;
    _bindings = assignBindings(_bindings, action, bindings);
  }

  @visibleForTesting
  void debugReset() {
    _bindings = _defaults();
    _enabled = true;
    _loaded = false;
    _revision = 0;
    _loading = null;
  }

  @visibleForTesting
  void debugSetBindings(
    Map<GlobalShortcutAction, List<KeyBinding>> value, {
    bool enabled = true,
  }) {
    _bindings = {
      for (final action in GlobalShortcutAction.values)
        action: List<KeyBinding>.of(
          value[action] ?? defaultGlobalBindingsFor(action),
        ),
    };
    _enabled = enabled;
    _loaded = true;
  }

  static Map<GlobalShortcutAction, List<KeyBinding>> _defaults() => {
    for (final action in GlobalShortcutAction.values)
      action: defaultGlobalBindingsFor(action),
  };

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        bindingsPrefsKey,
        jsonEncode({
          for (final entry in _bindings.entries)
            entry.key.name: [
              for (final binding in entry.value) binding.encode(),
            ],
        }),
      );
    } catch (error) {
      debugPrint('[KGGM][global-shortcuts] 保存全局快捷键配置失败（忽略）: $error');
    }
  }
}
