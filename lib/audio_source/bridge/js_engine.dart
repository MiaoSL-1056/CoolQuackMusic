import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_qjs_next/flutter_qjs.dart';

class JsEngine {
  JsEngine({this.timeoutMs = 5000, this.memoryLimitBytes = 64 * 1024 * 1024});

  final int timeoutMs;
  final int memoryLimitBytes;

  JavascriptRuntime? _rt;
  final HttpClient _http = HttpClient();

  int _failCount = 0;
  bool get unhealthy => _failCount >= 2;

  JavascriptRuntime get runtime {
    final rt = _rt;
    if (rt == null) {
      throw StateError('JS 引擎未启动');
    }
    return rt;
  }

  bool get isRunning => _rt != null;

  void start() {
    if (_rt != null) return;
    _rt = getJavascriptRuntime(
      timeout: timeoutMs,
      memoryLimit: memoryLimitBytes,
      webApis: const JsWebApis(),
    );
    _failCount = 0;
  }

  void restart() {
    _rt?.dispose();
    _rt = null;
    _failCount = 0;
    start();
  }

  void dispose() {
    _rt?.dispose();
    _rt = null;
    _http.close(force: true);
  }

  bool checkSyntax(String code, {String? sourceUrl}) {
    start();
    try {
      final js = code
          .replaceAll('\u2028', '\\u2028')
          .replaceAll('\u2029', '\\u2029');
      runtime.evaluate('(function(){ $js })', sourceUrl: sourceUrl);
      return true;
    } catch (_) {
      return false;
    }
  }

  JsEvalResult? evaluate(String code, {String? sourceUrl}) {
    start();
    try {
      return runtime.evaluate(code, sourceUrl: sourceUrl);
    } catch (e) {
      _noteFailure();
      return null;
    }
  }

  Future<dynamic> evalAsync(String code, {String? sourceUrl}) async {
    start();
    try {
      final result = await runtime
          .evaluateAsync(code, sourceUrl: sourceUrl)
          .timeout(Duration(milliseconds: timeoutMs + 3000));
      return _toDart(result);
    } catch (e) {
      _noteFailure();
      rethrow;
    }
  }

  dynamic _toDart(Object? result) {
    if (result is! JsEvalResult) return result;
    try {
      final json = runtime.evaluateJson(
        'JSON.stringify('
        '${_exprOf(result)})',
      );
      if (json is String) return jsonDecode(json);
      return json;
    } catch (_) {
      return null;
    }
  }

  String _exprOf(Object result) => (result as JsEvalResult).toString();

  void _noteFailure() {
    _failCount++;
  }

  void resetFailureCount() => _failCount = 0;

  bool setupBridge(String channelName, void Function(dynamic args) fn) {
    start();
    try {
      return runtime.setupBridge(channelName, fn);
    } catch (_) {
      return false;
    }
  }

  Future<Map<String, dynamic>> httpRequest({
    required String url,
    String method = 'GET',
    Map<String, String>? headers,
    String? body,
  }) async {
    final req = await _http
        .openUrl(
          method.toUpperCase() == 'POST' ? 'POST' : 'GET',
          Uri.parse(url),
        )
        .timeout(const Duration(seconds: 8));
    headers?.forEach(req.headers.set);
    if (body != null) {
      final bytes = utf8.encode(body);
      req.headers.contentLength = bytes.length;
      req.add(bytes);
    }
    final resp = await req.close().timeout(const Duration(seconds: 8));
    final text = await resp.transform(utf8.decoder).join();
    Object? parsed;
    try {
      parsed = jsonDecode(text);
    } catch (_) {
      parsed = text;
    }
    return {
      'statusCode': resp.statusCode,
      'headers': {for (final h in resp.headers.toString().split('\n')) h: ''},
      'body': parsed,
      'raw': text,
    };
  }
}

class SourceEnginePool {
  SourceEnginePool._();

  static final SourceEnginePool instance = SourceEnginePool._();

  final JsEnginePool _pool = JsEnginePool(
    maxSize: 4,
    config: const JsEnginePoolConfig(
      timeout: 5000,
      memoryLimit: 64 * 1024 * 1024,
      resetMode: EngineResetMode.soft,
    ),
  );

  Future<T> run<T>(
    Future<T> Function(JsEngine engine) task, {
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final engine = JsEngine();
    try {
      return await task(engine).timeout(timeout);
    } on TimeoutException {
      throw TimeoutException('音源脚本执行超时');
    } finally {
      engine.dispose();
    }
  }

  void dispose() {
    _pool.dispose();
  }
}
