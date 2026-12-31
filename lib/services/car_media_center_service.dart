import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';


typedef CarMediaCenterControlCallback = Future<void> Function();

class CarMediaControlGate {
  CarMediaControlGate({
    this.window = const Duration(milliseconds: 300),
    DateTime Function()? now,
  }) : _now = now ?? (() => DateTime.now());

  final Duration window;

  final DateTime Function() _now;
  final Map<String, DateTime> _lastRunAt = <String, DateTime>{};

  bool shouldRun(String action) {
    final timestamp = _now();
    final last = _lastRunAt[action];
    if (last != null && timestamp.difference(last) < window) {
      return false;
    }
    _lastRunAt[action] = timestamp;
    return true;
  }

  @visibleForTesting
  void reset() => _lastRunAt.clear();
}

class CarMediaCenterService {
  CarMediaCenterService({
    @visibleForTesting MethodChannel? channel,
    @visibleForTesting bool? isAndroid,
  }) : _channel = channel ?? const MethodChannel(channelName),
       _isAndroid = isAndroid ?? defaultIsAndroid();

  static const String channelName = 'coolquack_music/car_media_center';

  static const String actionPlay = 'play';
  static const String actionPause = 'pause';
  static const String actionNext = 'next';
  static const String actionPrevious = 'previous';

  final MethodChannel _channel;
  final bool _isAndroid;
  final Map<String, CarMediaCenterControlCallback> _handlers =
      <String, CarMediaCenterControlCallback>{};
  void Function(String line)? _onLog;
  bool _isAttached = false;

  static bool defaultIsAndroid() => !kIsWeb && Platform.isAndroid;

  bool get isAttached => _isAttached;
  bool get isSupported => _isAndroid;

  void attach({
    required CarMediaCenterControlCallback onPlay,
    required CarMediaCenterControlCallback onPause,
    required CarMediaCenterControlCallback onNext,
    required CarMediaCenterControlCallback onPrevious,
    void Function(String line)? onLog,
  }) {
    if (!_isAndroid) {
      return;
    }
    _handlers
      ..clear()
      ..addAll(<String, CarMediaCenterControlCallback>{
        actionPlay: onPlay,
        actionPause: onPause,
        actionNext: onNext,
        actionPrevious: onPrevious,
      });
    _onLog = onLog;
    if (_isAttached) {
      return;
    }
    _isAttached = true;
    _channel.setMethodCallHandler(_handleMethodCall);
  }

  void detach() {
    if (!_isAttached) {
      return;
    }
    _isAttached = false;
    _handlers.clear();
    _onLog = null;
    _channel.setMethodCallHandler(null);
  }

  Future<void> pushState({
    required String title,
    required String artist,
    String? album,
    String? artwork,
    required int durationMs,
    required int positionMs,
    required bool playing,
    double speed = 1.0,
    String? lyric,
    String? lyricLine,
  }) async {
    if (!_isAndroid) {
      return;
    }
    try {
      await _channel.invokeMethod<void>('pushState', <String, Object?>{
        'title': title,
        'artist': artist,
        'album': album ?? '',
        'artwork': artwork ?? '',
        'durationMs': durationMs,
        'positionMs': positionMs,
        'playing': playing,
        'speed': speed,

        'lyric': ?lyric,
        'lyricLine': ?lyricLine,
      });
    } on MissingPluginException {
    } catch (e) {
      debugPrint('[CarMediaCenter] pushState 失败（忽略）: $e');
    }
  }

  Future<void> notifyPlayStarted() => _invokeVoid('notifyPlayStarted');

  Future<void> notifyPaused() => _invokeVoid('notifyPaused');

  Future<Map<String, Object?>?> getDiagnostics() async {
    if (!_isAndroid) {
      return null;
    }
    try {
      final result = await _channel.invokeMethod<Map<Object?, Object?>>(
        'getDiagnostics',
      );
      return result?.cast<String, Object?>();
    } on MissingPluginException {
      return null;
    } catch (e) {
      debugPrint('[CarMediaCenter] getDiagnostics 失败（忽略）: $e');
      return null;
    }
  }

  Future<void> _invokeVoid(String method) async {
    if (!_isAndroid) {
      return;
    }
    try {
      await _channel.invokeMethod<void>(method);
    } on MissingPluginException {
    } catch (e) {
      debugPrint('[CarMediaCenter] $method 失败（忽略）: $e');
    }
  }

  Future<dynamic> _handleMethodCall(MethodCall call) async {
    if (!_isAttached) {
      return null;
    }
    switch (call.method) {
      case 'onControl':
        final args = call.arguments;
        final action = args is Map ? args['action'] as String? : null;
        if (action == null) {
          return null;
        }
        final handler = _handlers[action];
        if (handler == null) {
          debugPrint('[CarMediaCenter] 未知控制动作 $action（忽略）');
          return null;
        }
        try {
          await handler();
        } catch (error) {
          debugPrint('[CarMediaCenter] 执行 $action 失败（忽略）: $error');
        }
        return null;
      case 'onLog':
        final line = call.arguments as String?;
        if (line != null && line.isNotEmpty) {
          _onLog?.call(line);
        }
        return null;
      default:
        return null;
    }
  }
}
