import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';

import '../config/app_config.dart';

class NetworkMonitor {
  NetworkMonitor._();

  static final NetworkMonitor instance = NetworkMonitor._();

  final Connectivity _connectivity = Connectivity();
  StreamSubscription<List<ConnectivityResult>>? _sub;

  final _restored = StreamController<void>.broadcast();
  Stream<void> get onConnectivityRestored => _restored.stream;

  bool _hasNetwork = false;
  bool get hasNetwork => _hasNetwork;

  List<ConnectivityResult> _results = const [];
  List<ConnectivityResult> get results => List.unmodifiable(_results);

  bool get isCellular {
    if (_results.isEmpty) return false;
    if (_results.contains(ConnectivityResult.wifi) ||
        _results.contains(ConnectivityResult.ethernet)) {
      return false;
    }
    return _results.contains(ConnectivityResult.mobile);
  }

  bool get isUnmetered =>
      _results.contains(ConnectivityResult.wifi) ||
      _results.contains(ConnectivityResult.ethernet);

  bool get isListening => _sub != null;

  Future<void> start() async {
    if (_sub != null) return;
    _sub = _connectivity.onConnectivityChanged.listen(
      _onChanged,

      onError: (Object error) {
        debugPrint('NetworkMonitor: 连接状态流错误（已降级忽略）: $error');
      },
    );
    try {
      final results = await _connectivity.checkConnectivity();
      _results = results;
      _hasNetwork = results.any((r) => r != ConnectivityResult.none);
    } catch (_) {
      _results = const [];
      _hasNetwork = false;
    }
  }

  Future<void> stop() async {
    await _sub?.cancel();
    _sub = null;
  }

  void _onChanged(List<ConnectivityResult> results) {
    _results = results;
    final hasNetwork = results.any((r) => r != ConnectivityResult.none);
    final wasOffline = !_hasNetwork;
    _hasNetwork = hasNetwork;
    if (hasNetwork && wasOffline && !_restored.isClosed) {
      _restored.add(null);
    }
  }

  static final Uri _probeTarget = Uri.parse('https://www.kugou.com/');

  Future<bool> probeInternet({
    Duration timeout = const Duration(seconds: 3),
  }) async {
    if (kIsWeb) return true;
    final override = probeOverride;
    if (override != null) {
      try {
        return await override(timeout);
      } catch (error) {
        debugPrint('[KGGM][net] 探测注入实现抛错，按不可达处理: $error');
        return false;
      }
    }
    final client = HttpClient()
      ..connectionTimeout = timeout
      ..userAgent = AppConfig.kugouUserAgent;
    try {
      final request = await client.headUrl(_probeTarget).timeout(timeout);
      final response = await request.close().timeout(timeout);

      return response.statusCode >= 200;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  @visibleForTesting
  Future<bool> Function(Duration timeout)? probeOverride;

  @visibleForTesting
  void debugSimulateRestored() {
    if (!_restored.isClosed) _restored.add(null);
  }

  @visibleForTesting
  void debugSetResults(List<ConnectivityResult> results) {
    _results = List.unmodifiable(results);
    _hasNetwork = results.any((r) => r != ConnectivityResult.none);
  }

  void dispose() {
    _restored.close();
  }
}
