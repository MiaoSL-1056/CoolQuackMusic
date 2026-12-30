import 'dart:convert';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AppShortcutAction {
  playPause,

  previousTrack,

  nextTrack,

  seekBackward,

  seekForward,

  volumeUp,

  volumeDown,
}

extension AppShortcutActionLabel on AppShortcutAction {
  String get label => switch (this) {
    AppShortcutAction.playPause => '播放 / 暂停',
    AppShortcutAction.previousTrack => '上一首',
    AppShortcutAction.nextTrack => '下一首',
    AppShortcutAction.seekBackward => '快退 5 秒',
    AppShortcutAction.seekForward => '快进 5 秒',
    AppShortcutAction.volumeUp => '音量 +5%',
    AppShortcutAction.volumeDown => '音量 −5%',
  };

  String get hint => switch (this) {
    AppShortcutAction.playPause => '焦点不在按钮/输入框时生效；焦点在列表上时改为翻页',
    AppShortcutAction.previousTrack => '切到上一首',
    AppShortcutAction.nextTrack => '切到下一首',
    AppShortcutAction.seekBackward => '当前位置回退 5 秒',
    AppShortcutAction.seekForward => '当前位置前进 5 秒',
    AppShortcutAction.volumeUp => '音量上调一档',
    AppShortcutAction.volumeDown => '音量下调一档',
  };
}

Map<E, List<KeyBinding>>? decodeBindingsJson<E extends Enum>(
  String raw, {
  required Iterable<E> actions,
  required List<KeyBinding> Function(E action) defaults,
}) {
  try {
    final json = jsonDecode(raw);
    if (json is! Map) return null;
    final result = <E, List<KeyBinding>>{};
    final claimed = <KeyBinding>{};
    for (final action in actions) {
      final encoded = json[action.name];
      if (encoded is! List) {
        result[action] = defaults(action);
        continue;
      }
      final parsed = <KeyBinding>[];
      for (final item in encoded) {
        if (item is! String) continue;
        final binding = KeyBinding.tryDecode(item);
        if (binding != null && claimed.add(binding)) parsed.add(binding);
      }
      result[action] = parsed;
    }
    return result;
  } catch (_) {
    return null;
  }
}

Map<E, List<KeyBinding>> assignBindings<E extends Enum>(
  Map<E, List<KeyBinding>> current,
  E action,
  List<KeyBinding> bindings,
) {
  return {
    for (final entry in current.entries)
      entry.key: entry.key == action
          ? List<KeyBinding>.of(bindings)
          : entry.value
                .where((item) => !bindings.contains(item))
                .toList(growable: false),
  };
}

const Duration desktopSeekStep = Duration(seconds: 5);

@immutable
class KeyBinding {
  const KeyBinding(
    this.key, {
    this.control = false,
    this.shift = false,
    this.alt = false,
    this.meta = false,
  });

  final LogicalKeyboardKey key;
  final bool control;
  final bool shift;
  final bool alt;
  final bool meta;

  SingleActivator toActivator({bool includeRepeats = true}) => SingleActivator(
    key,
    control: control,
    shift: shift,
    alt: alt,
    meta: meta,
    includeRepeats: includeRepeats,
  );

  String encode() =>
      '${control ? 1 : 0}${shift ? 1 : 0}${alt ? 1 : 0}${meta ? 1 : 0}:${key.keyId}';

  static KeyBinding? tryDecode(String raw) {
    final separator = raw.lastIndexOf(':');
    if (separator <= 0) return null;
    final flags = raw.substring(0, separator);
    final keyId = int.tryParse(raw.substring(separator + 1));
    if (keyId == null || !RegExp(r'^[01]{4}$').hasMatch(flags)) return null;
    bool bit(int index) => flags[index] == '1';
    return KeyBinding(
      LogicalKeyboardKey(keyId),
      control: bit(0),
      shift: bit(1),
      alt: bit(2),
      meta: bit(3),
    );
  }

  String get label => [
    if (control) 'Ctrl',
    if (shift) 'Shift',
    if (alt) 'Alt',

    if (meta) defaultTargetPlatform == TargetPlatform.macOS ? 'Cmd' : 'Win',
    describeShortcutKey(key),
  ].join(' + ');

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is KeyBinding &&
          other.key.keyId == key.keyId &&
          other.control == control &&
          other.shift == shift &&
          other.alt == alt &&
          other.meta == meta;

  @override
  int get hashCode => Object.hash(key.keyId, control, shift, alt, meta);

  @override
  String toString() => 'KeyBinding($label)';
}

String describeShortcutKey(LogicalKeyboardKey key) {
  if (key == LogicalKeyboardKey.space) return '空格';
  if (key == LogicalKeyboardKey.escape) return 'Esc';
  if (key == LogicalKeyboardKey.enter ||
      key == LogicalKeyboardKey.numpadEnter) {
    return '回车';
  }
  if (key == LogicalKeyboardKey.tab) return 'Tab';
  if (key == LogicalKeyboardKey.backspace) return '退格';
  if (key == LogicalKeyboardKey.delete) return 'Delete';
  if (key == LogicalKeyboardKey.arrowLeft) return '←';
  if (key == LogicalKeyboardKey.arrowRight) return '→';
  if (key == LogicalKeyboardKey.arrowUp) return '↑';
  if (key == LogicalKeyboardKey.arrowDown) return '↓';
  if (key == LogicalKeyboardKey.pageUp) return 'Page Up';
  if (key == LogicalKeyboardKey.pageDown) return 'Page Down';
  if (key == LogicalKeyboardKey.home) return 'Home';
  if (key == LogicalKeyboardKey.end) return 'End';
  final label = key.keyLabel;
  if (label.isNotEmpty) return label.toUpperCase();
  return key.debugName ?? '按键 ${key.keyId}';
}

String? reservedBindingReason(KeyBinding binding) {
  final key = binding.key;
  final hasModifier =
      binding.control || binding.shift || binding.alt || binding.meta;
  if (!hasModifier) {
    if (key == LogicalKeyboardKey.escape) return 'Esc 用于关闭弹层与取消搜索';
    if (key == LogicalKeyboardKey.tab) return 'Tab 用于切换键盘焦点';
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      return '回车用于打开播放页（固定快捷键）';
    }
  } else if (binding.shift &&
      !binding.control &&
      !binding.alt &&
      !binding.meta) {
    if (key == LogicalKeyboardKey.tab) return 'Shift + Tab 用于反向切换键盘焦点';
  }
  if (binding.control && !binding.shift && !binding.alt && !binding.meta) {
    if (key == LogicalKeyboardKey.keyF) return 'Ctrl + F 用于打开搜索（固定快捷键）';
    const sidebarDigits = [
      LogicalKeyboardKey.digit1,
      LogicalKeyboardKey.digit2,
      LogicalKeyboardKey.digit3,
      LogicalKeyboardKey.digit4,
      LogicalKeyboardKey.digit5,
      LogicalKeyboardKey.digit6,
    ];
    if (sidebarDigits.contains(key)) {
      return 'Ctrl + 1~6 用于切换侧栏分区（固定快捷键）';
    }
  }
  return null;
}

bool isModifierKey(LogicalKeyboardKey key) {
  return key == LogicalKeyboardKey.control ||
      key == LogicalKeyboardKey.controlLeft ||
      key == LogicalKeyboardKey.controlRight ||
      key == LogicalKeyboardKey.shift ||
      key == LogicalKeyboardKey.shiftLeft ||
      key == LogicalKeyboardKey.shiftRight ||
      key == LogicalKeyboardKey.alt ||
      key == LogicalKeyboardKey.altLeft ||
      key == LogicalKeyboardKey.altRight ||
      key == LogicalKeyboardKey.meta ||
      key == LogicalKeyboardKey.metaLeft ||
      key == LogicalKeyboardKey.metaRight ||
      key == LogicalKeyboardKey.capsLock ||
      key == LogicalKeyboardKey.fn;
}

List<KeyBinding> defaultBindingsFor(AppShortcutAction action) {
  return switch (action) {
    AppShortcutAction.playPause => const [KeyBinding(LogicalKeyboardKey.space)],
    AppShortcutAction.previousTrack => const [
      KeyBinding(LogicalKeyboardKey.arrowLeft, control: true),
    ],
    AppShortcutAction.nextTrack => const [
      KeyBinding(LogicalKeyboardKey.arrowRight, control: true),
    ],
    AppShortcutAction.seekBackward => const [
      KeyBinding(LogicalKeyboardKey.arrowLeft),
    ],
    AppShortcutAction.seekForward => const [
      KeyBinding(LogicalKeyboardKey.arrowRight),
    ],
    AppShortcutAction.volumeUp => const [
      KeyBinding(LogicalKeyboardKey.arrowUp),
    ],
    AppShortcutAction.volumeDown => const [
      KeyBinding(LogicalKeyboardKey.arrowDown),
    ],
  };
}

List<SingleActivator> appShortcutActivators(
  AppShortcutAction action, {
  required bool desktop,
}) {
  if (desktop) {
    return [
      for (final binding in defaultBindingsFor(action))
        binding.toActivator(
          includeRepeats: action != AppShortcutAction.playPause,
        ),
    ];
  }
  return switch (action) {
    AppShortcutAction.playPause => const [
      SingleActivator(LogicalKeyboardKey.space),
    ],
    AppShortcutAction.previousTrack => const [
      SingleActivator(LogicalKeyboardKey.arrowLeft),
    ],
    AppShortcutAction.nextTrack => const [
      SingleActivator(LogicalKeyboardKey.arrowRight),
    ],
    AppShortcutAction.seekBackward => const [],
    AppShortcutAction.seekForward => const [],
    AppShortcutAction.volumeUp => const [
      SingleActivator(LogicalKeyboardKey.arrowUp),
    ],
    AppShortcutAction.volumeDown => const [
      SingleActivator(LogicalKeyboardKey.arrowDown),
    ],
  };
}

class ShortcutController extends ChangeNotifier {
  ShortcutController._();

  static final ShortcutController instance = ShortcutController._();

  static const String prefsKey = 'settings.shortcut_bindings.v1';

  Map<AppShortcutAction, List<KeyBinding>> _bindings = _defaults();
  bool _loaded = false;
  Future<void>? _loading;

  int _revision = 0;

  bool get loaded => _loaded;

  Map<AppShortcutAction, List<KeyBinding>> get bindings =>
      Map.unmodifiable(_bindings);

  List<KeyBinding> bindingsOf(AppShortcutAction action) =>
      _bindings[action] ?? const [];

  List<SingleActivator> activatorsOf(AppShortcutAction action) => [
    for (final binding in bindingsOf(action))
      binding.toActivator(
        includeRepeats: action != AppShortcutAction.playPause,
      ),
  ];

  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    if (_loaded) return;
    _loaded = true;
    final revisionAtStart = _revision;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(prefsKey);
      final decoded = raw == null
          ? null
          : decodeBindingsJson(
              raw,
              actions: AppShortcutAction.values,
              defaults: defaultBindingsFor,
            );

      if (_revision == revisionAtStart) {
        _bindings = decoded ?? _defaults();
      }
    } catch (error) {
      debugPrint('[KGGM][shortcuts] 读取快捷键配置失败（回退默认）: $error');
      _bindings = _defaults();
    }
    notifyListeners();
  }

  Future<bool> setBinding(AppShortcutAction action, KeyBinding binding) async {
    if (reservedBindingReason(binding) != null) return false;
    _assign(action, [binding]);
    notifyListeners();
    await _persist();
    return true;
  }

  Future<void> resetAction(AppShortcutAction action) async {
    _assign(action, defaultBindingsFor(action));
    notifyListeners();
    await _persist();
  }

  Future<void> resetAll() async {
    _revision++;
    _bindings = _defaults();
    notifyListeners();
    await _persist();
  }

  void _assign(AppShortcutAction action, List<KeyBinding> bindings) {
    _revision++;
    _bindings = assignBindings(_bindings, action, bindings);
  }

  AppShortcutAction? conflictOf(
    KeyBinding binding, {
    AppShortcutAction? ignore,
  }) {
    for (final action in AppShortcutAction.values) {
      if (action == ignore) continue;
      if (bindingsOf(action).contains(binding)) return action;
    }
    return null;
  }

  @visibleForTesting
  void debugReset() {
    _bindings = _defaults();
    _loaded = false;
    _revision = 0;
    _loading = null;
  }

  @visibleForTesting
  void debugSetBindings(Map<AppShortcutAction, List<KeyBinding>> value) {
    _bindings = {
      for (final action in AppShortcutAction.values)
        action: List<KeyBinding>.of(
          value[action] ?? defaultBindingsFor(action),
        ),
    };
    _loaded = true;
  }

  static Map<AppShortcutAction, List<KeyBinding>> _defaults() => {
    for (final action in AppShortcutAction.values)
      action: defaultBindingsFor(action),
  };

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        prefsKey,
        jsonEncode({
          for (final entry in _bindings.entries)
            entry.key.name: [
              for (final binding in entry.value) binding.encode(),
            ],
        }),
      );
    } catch (error) {
      debugPrint('[KGGM][shortcuts] 保存快捷键配置失败（忽略）: $error');
    }
  }
}

Duration? computeSeekTarget({
  required Duration position,
  required Duration duration,
  required bool forward,
  Duration step = desktopSeekStep,
}) {
  if (duration <= Duration.zero) return null;
  final delta = forward ? step.inMilliseconds : -step.inMilliseconds;
  final target = (position.inMilliseconds + delta).clamp(
    0,
    duration.inMilliseconds,
  );
  return Duration(milliseconds: target);
}
