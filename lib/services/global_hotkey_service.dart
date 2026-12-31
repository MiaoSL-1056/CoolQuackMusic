import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:hotkey_manager/hotkey_manager.dart';
import 'package:coolquack_music/ui/global_shortcuts.dart';
import 'package:coolquack_music/ui/keyboard_shortcuts.dart';

abstract class GlobalHotkeyRegistrar {
  Future<void> register({
    required String identifier,
    required KeyBinding binding,
    required VoidCallback onKeyDown,
  });

  Future<void> unregisterAll();
}

class HotkeyManagerRegistrar implements GlobalHotkeyRegistrar {
  const HotkeyManagerRegistrar();

  @override
  Future<void> register({
    required String identifier,
    required KeyBinding binding,
    required VoidCallback onKeyDown,
  }) {
    return hotKeyManager.register(
      hotKeyOf(binding, identifier: identifier),

      keyDownHandler: (_) => onKeyDown(),
    );
  }

  @override
  Future<void> unregisterAll() => hotKeyManager.unregisterAll();
}

HotKey hotKeyOf(KeyBinding binding, {required String identifier}) {
  return HotKey(
    identifier: identifier,
    key: binding.key,
    modifiers: [
      if (binding.control) HotKeyModifier.control,
      if (binding.shift) HotKeyModifier.shift,
      if (binding.alt) HotKeyModifier.alt,
      if (binding.meta) HotKeyModifier.meta,
    ],
    scope: HotKeyScope.system,
  );
}

class GlobalHotkeyService extends ChangeNotifier {
  GlobalHotkeyService({
    required GlobalShortcutController controller,
    required GlobalHotkeyRegistrar registrar,
    required void Function(GlobalShortcutAction action) onAction,
  }) : _controller = controller,
       _registrar = registrar,
       _onAction = onAction;

  final GlobalShortcutController _controller;
  final GlobalHotkeyRegistrar _registrar;
  final void Function(GlobalShortcutAction action) _onAction;

  static GlobalHotkeyService? instance;

  static String identifierOf(GlobalShortcutAction action, [int index = 0]) =>
      index == 0
      ? 'coolquack_global_${action.name}'
      : 'coolquack_global_${action.name}_$index';

  final Map<GlobalShortcutAction, Object> _errors = {};
  bool _started = false;
  bool _syncing = false;
  bool _dirty = false;

  Object? errorOf(GlobalShortcutAction action) => _errors[action];

  bool get hasErrors => _errors.isNotEmpty;

  Future<void> start() async {
    if (_started) return;
    _started = true;
    _controller.addListener(_onControllerChanged);
    await sync();
  }

  Future<void> stop() async {
    if (!_started) return;
    _started = false;
    _controller.removeListener(_onControllerChanged);
    _errors.clear();
    await _registrar.unregisterAll();
    notifyListeners();
  }

  void _onControllerChanged() {
    unawaited(sync());
  }

  Future<void> sync() async {
    if (_syncing) {
      _dirty = true;
      return;
    }
    _syncing = true;
    try {
      await _doSync();

      while (_dirty) {
        _dirty = false;
        await _doSync();
      }
    } finally {
      _syncing = false;
    }
    notifyListeners();
  }

  Future<void> _doSync() async {
    _errors.clear();
    await _registrar.unregisterAll();
    if (!_controller.enabled) return;
    for (final action in GlobalShortcutAction.values) {
      final bindings = _controller.bindingsOf(action);
      for (var index = 0; index < bindings.length; index++) {
        final binding = bindings[index];
        try {
          await _registrar.register(
            identifier: identifierOf(action, index),
            binding: binding,
            onKeyDown: () => _onAction(action),
          );
        } catch (error) {
          debugPrint('[KGGM][global-shortcuts] 注册失败 ${binding.label}: $error');
          _errors[action] = error;
        }
      }
    }
  }
}
