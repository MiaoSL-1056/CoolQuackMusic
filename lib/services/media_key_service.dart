import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

typedef MediaKeyCallback = Future<void> Function();

class MediaKeyService {
  MediaKeyService({
    @visibleForTesting MethodChannel? channel,
    @visibleForTesting bool? isAndroid,
  }) : _channel = channel ?? const MethodChannel(channelName),
       _isAndroid = isAndroid ?? defaultIsAndroid();

  static const String channelName = 'coolquack_music/media_key';

  static const String methodTogglePlay = 'togglePlay';
  static const String methodPlay = 'play';
  static const String methodPause = 'pause';
  static const String methodNext = 'next';
  static const String methodPrevious = 'previous';
  static const String methodStop = 'stop';

  static bool defaultIsAndroid() => !kIsWeb && Platform.isAndroid;

  final MethodChannel _channel;
  final bool _isAndroid;
  final Map<String, MediaKeyCallback> _handlers = <String, MediaKeyCallback>{};
  bool _isAttached = false;

  bool get isAttached => _isAttached;

  bool get isSupported => _isAndroid;

  void attach({
    required MediaKeyCallback onTogglePlay,
    required MediaKeyCallback onPlay,
    required MediaKeyCallback onPause,
    required MediaKeyCallback onNext,
    required MediaKeyCallback onPrevious,
    required MediaKeyCallback onStop,
  }) {
    if (!_isAndroid) {
      return;
    }
    _handlers
      ..clear()
      ..addAll(<String, MediaKeyCallback>{
        methodTogglePlay: onTogglePlay,
        methodPlay: onPlay,
        methodPause: onPause,
        methodNext: onNext,
        methodPrevious: onPrevious,
        methodStop: onStop,
      });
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
    _channel.setMethodCallHandler(null);
  }

  Future<dynamic> _handleMethodCall(MethodCall call) async {
    if (!_isAttached) {
      return null;
    }
    final handler = _handlers[call.method];
    if (handler == null) {
      debugPrint('[MediaKey] 未知方法 ${call.method}（忽略）');
      return null;
    }
    try {
      await handler();
    } catch (error) {
      debugPrint('[MediaKey] 执行 ${call.method} 失败（忽略）: $error');
    }
    return null;
  }
}
