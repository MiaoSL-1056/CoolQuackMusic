import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../ui/widgets/toast.dart';

class VoiceSearchService {
  VoiceSearchService._();

  static final VoiceSearchService instance = VoiceSearchService._();

  static const MethodChannel _channel = MethodChannel(
    'coolquack_music/voice_search',
  );

  static const Duration _dedupeWindow = Duration(milliseconds: 1200);

  void Function(String query)? _onQuery;

  String? _lastQuery;
  DateTime? _lastHandledAt;

  @visibleForTesting
  DateTime Function() clock = DateTime.now;

  void init({required void Function(String query) onQuery}) {
    _onQuery = onQuery;
    _channel.setMethodCallHandler(_handlePlatformCall);
    unawaited(takePending());
  }

  Future<void> takePending() async {
    final String? query;
    try {
      query = await _channel.invokeMethod<String?>('takePending');
    } catch (error) {
      debugPrint('[coolquack][voice] takePending 失败（忽略）: $error');
      return;
    }
    if (query == null || query.trim().isEmpty) {
      return;
    }
    _dispatch(query.trim());
  }

  void dispose() {
    _onQuery = null;
    _lastQuery = null;
    _lastHandledAt = null;
    _channel.setMethodCallHandler(null);
  }

  Future<void> notifyUser(String message) async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        await _channel.invokeMethod<void>('showToast', {'message': message});
        return;
      } catch (error) {
        debugPrint('[coolquack][voice] 原生 Toast 失败，回落应用内: $error');
      }
    }
    Toast.info(message);
  }

  Future<dynamic> _handlePlatformCall(MethodCall call) async {
    if (call.method != 'onVoiceSearch') {
      return null;
    }
    final args = call.arguments;
    final query = args is Map ? args['query'] : null;
    if (query is! String || query.trim().isEmpty) {
      return null;
    }
    _dispatch(query.trim());

    unawaited(takePending());
    return null;
  }

  void _dispatch(String query) {
    final callback = _onQuery;
    if (callback == null) {
      return;
    }
    final now = clock();
    final lastAt = _lastHandledAt;
    if (_lastQuery == query &&
        lastAt != null &&
        now.difference(lastAt) < _dedupeWindow) {
      debugPrint('[coolquack][voice] 丢弃窗口内重复 query: $query');
      return;
    }
    _lastQuery = query;
    _lastHandledAt = now;
    debugPrint('[coolquack][voice] 收到语音点歌: $query');
    callback(query);
  }
}
