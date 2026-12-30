import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show ExternalLibrary;
import 'package:path_provider/path_provider.dart';

import '../src/rust/api.dart';
import '../src/rust/frb_generated.dart';

import '../src/rust/services/identify.dart' show IdentifyCandidate;
import 'api_client.dart';
import 'api_client_interface.dart';

Future<dynamic> _decodeJsonOffThread(String body) => jsonDecode(body);

class RustApiClient implements ApiClientInterface {
  RustApiClient._(this._engine);

  static RustApiClient? _instance;
  final Engine _engine;

  @override
  String? token;
  @override
  String? t1;
  @override
  String? sessionId;

  static Future<RustApiClient> getInstance() async {
    if (_instance != null) return _instance!;
    final initWatch = Stopwatch()..start();

    await RustLib.init(
      externalLibrary: Platform.isIOS
          ? ExternalLibrary.process(iKnowHowToUseIt: true)
          : null,
    );
    debugPrint('[startup] RustLib.init +${initWatch.elapsedMilliseconds}ms');
    final dirWatch = Stopwatch()..start();
    final dir = await getApplicationSupportDirectory();
    debugPrint('[startup] Rust support 目录 +${dirWatch.elapsedMilliseconds}ms');
    final engineWatch = Stopwatch()..start();
    final engine = await createEngine(dataDir: dir.path);
    debugPrint(
      '[startup] Rust createEngine +${engineWatch.elapsedMilliseconds}ms',
    );
    _instance = RustApiClient._(engine);
    return _instance!;
  }

  @override
  Future<dynamic> get(String path, [Map<String, Object?> query = const {}]) {
    return _request('GET', path, query, null);
  }

  @override
  Future<dynamic> post(
    String path, {
    Map<String, Object?> query = const {},
    Map<String, Object?>? body,
  }) {
    return _request('POST', path, query, body);
  }

  static const Duration _requestTimeout = Duration(seconds: 20);

  static const int _offThreadDecodeThreshold = 32 * 1024;

  Future<dynamic> _decodeBody(String body) async {
    if (body.length < _offThreadDecodeThreshold) {
      return jsonDecode(body);
    }
    try {
      return await compute(_decodeJsonOffThread, body);
    } catch (_) {
      return jsonDecode(body);
    }
  }

  Future<dynamic> _request(
    String method,
    String path,
    Map<String, Object?> query,
    Map<String, Object?>? body,
  ) async {
    final queryJson = jsonEncode(
      query.map((k, v) => MapEntry(k, v?.toString() ?? '')),
    );
    final bodyJson = body != null ? jsonEncode(body) : null;

    try {
      final result = await engineRequest(
        engine: _engine,
        method: method,
        path: path,
        query: queryJson,
        body: bodyJson,
      ).timeout(_requestTimeout);
      if (result.isEmpty || result == 'null') return null;
      final decoded = await _decodeBody(result);
      return unwrapData(decoded);
    } on TimeoutException {
      throw ApiException('请求超时，请检查网络后重试', statusCode: 408);
    } catch (e) {
      throw ApiException(e.toString(), statusCode: 500);
    }
  }

  void setSession(String? userid, String? token, String? t1) {
    this.token = token;
    this.t1 = t1;
    engineSetSession(
      engine: _engine,
      userid: userid ?? '',
      token: token ?? '',
      t1: t1 ?? '',
    );
  }

  Future<List<IdentifyCandidate>> identify(Uint8List pcm) =>
      identifyMusic(engine: _engine, pcm: pcm);

  @override
  void close() {}
}
