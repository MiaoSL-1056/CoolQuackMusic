import 'dart:async';

import 'package:flutter/widgets.dart';

class PlayerFrameDriver with WidgetsBindingObserver {
  PlayerFrameDriver._() {
    WidgetsBinding.instance.addObserver(this);
  }

  static final PlayerFrameDriver instance = PlayerFrameDriver._();

  static const Duration step = Duration(milliseconds: 16);

  Timer? _timer;
  final List<VoidCallback> _listeners = <VoidCallback>[];

  bool _suspended = false;

  bool get hasListeners => _listeners.isNotEmpty;

  bool get isRunning => _timer != null;

  void addListener(VoidCallback listener) {
    if (_listeners.contains(listener)) return;
    _listeners.add(listener);
    _syncTimer();
  }

  void removeListener(VoidCallback listener) {
    if (!_listeners.remove(listener)) return;
    _syncTimer();
  }

  void _syncTimer() {
    if (_listeners.isNotEmpty && !_suspended) {
      _timer ??= Timer.periodic(step, _onTick);
    } else {
      _timer?.cancel();
      _timer = null;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final bool suspended =
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached;
    if (suspended == _suspended) return;
    _suspended = suspended;
    _syncTimer();
  }

  void _onTick(Timer timer) {
    final List<VoidCallback> snapshot = List<VoidCallback>.of(_listeners);
    for (final VoidCallback cb in snapshot) {
      if (_listeners.contains(cb)) cb();
    }
  }
}
