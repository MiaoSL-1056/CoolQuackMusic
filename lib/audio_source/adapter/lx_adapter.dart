import 'dart:async';
import 'dart:convert';

import '../bridge/js_engine.dart';
import '../models.dart';
import 'audio_source_adapter.dart';

/// 洛雪（LX Music）脚本适配器。
///
/// 注入 `globalThis.lx`：
/// - `EVENT_NAMES`：inited / request / response / updateAlert
/// - `on(event, handler)`：保存 handler
/// - `send(event, data)`：拦截 inited 解析能力、response 交付结果
/// - `request(url, options, callback)`：桥接到 Dart HttpClient
class LxAdapter implements AudioSourceAdapter {
  LxAdapter({required this.script, required this.sourceId, this.name});

  final String script;
  @override
  final String sourceId;
  final String? name;

  JsEngine? _engine;
  SourceHealth _health = SourceHealth.unknown;
  SourceCapabilities _caps = const SourceCapabilities();
  String _displayName = '自定义源';

  /// 最近一次 send() 交付的数据。
  Map<String, dynamic>? _lastPayload;

  /// 当前等待中的请求（用于把 response 与 request 对上）。
  Completer<Map<String, dynamic>>? _pending;

  @override
  String get displayName => _displayName;

  @override
  SourceHealth get health => _health;

  @override
  SourceCapabilities get capabilities => _caps;

  @override
  Future<void> initialize() async {
    _health = SourceHealth.initializing;
    final engine = JsEngine();
    _engine = engine;
    try {
      // 元信息：/** @name xxx */
      final meta = RegExp(r'@name\s+(.+)').firstMatch(script);
      _displayName = meta?.group(1)?.trim() ?? (name ?? '自定义源');

      if (!engine.checkSyntax(script)) {
        _health = SourceHealth.failed;
        return;
      }
      _injectLx(engine);
      engine.evaluate(script);
      await _fireInited(engine);
      _health = SourceHealth.ready;
    } catch (_) {
      _health = SourceHealth.failed;
    }
  }

  /// 注入 globalThis.lx（宿主侧实现）。
  void _injectLx(JsEngine engine) {
    // JS 侧需要的宿主能力：网络请求、事件派发。全部由 Dart 实现。
    engine.evaluate('''
      globalThis.__host = {
        request(url, options) {
          __dart_request(JSON.stringify({url, options: options || {}}));
          return null;
        },
        emit(name, payload) { __dart_emit(name, JSON.stringify(payload)); }
      };
      globalThis.lx = {
        EVENT_NAMES: {
          inited: 'inited',
          request: 'request',
          response: 'response',
          updateAlert: 'updateAlert'
        },
        _handlers: {},
        on(name, handler) { this._handlers[name] = handler; },
        send(name, data) {
          if (name === this.EVENT_NAMES.response) {
            __dart_emit('response', JSON.stringify(data));
            return;
          }
          if (name === this.EVENT_NAMES.inited) {
            __dart_emit('inited', JSON.stringify(data));
            return;
          }
          __dart_emit(name, JSON.stringify(data));
        },
        request(url, options, callback) {
          globalThis.__pendingCallback = callback;
          __dart_request(JSON.stringify({url, options: options || {}}));
        }
      };
      globalThis.__trigger = function(name, payloadJson) {
        const h = globalThis.lx._handlers[name];
        if (typeof h !== 'function') return false;
        h(JSON.parse(payloadJson));
        return true;
      };
    ''');

    engine.setupBridge('__dart_emit', (args) {
      _onJsEvent(args);
    });
    engine.setupBridge('__dart_request', (args) {
      _onJsRequest(args);
    });
  }

  void _onJsEvent(dynamic args) {
    // setupBridge 通常传入 [name, payload] 或 JSON 字符串。
    String? name;
    Object? payload;
    if (args is List && args.length >= 2) {
      name = args[0]?.toString();
      payload = args[1];
    } else if (args is Map) {
      name = args['name']?.toString();
      payload = args['payload'];
    }
    if (name == null) return;
    Map<String, dynamic>? data;
    if (payload is String) {
      final decoded = jsonDecode(payload);
      if (decoded is Map<String, dynamic>) data = decoded;
    } else if (payload is Map) {
      data = payload.cast<String, dynamic>();
    }
    _lastPayload = data;
    if (name == 'inited') {
      _parseInited(data);
    } else if (name == 'response') {
      final pending = _pending;
      if (pending != null && !pending.isCompleted) {
        pending.complete(data ?? const {});
      }
    }
  }

  void _onJsRequest(dynamic args) {
    Map<String, dynamic>? req;
    if (args is String) {
      final d = jsonDecode(args);
      if (d is Map<String, dynamic>) req = d;
    } else if (args is Map) {
      req = args.cast<String, dynamic>();
    }
    final url = req?['url']?.toString();
    if (url == null) return;
    final options = (req?['options'] as Map?)?.cast<String, dynamic>() ?? {};
    final engine = _engine;
    if (engine == null) return;
    unawaited(() async {
      try {
        final resp = await engine.httpRequest(
          url: url,
          method: options['method']?.toString() ?? 'GET',
          headers: (options['headers'] as Map?)?.map(
            (k, v) => MapEntry('$k', '$v'),
          ),
          body: options['body']?.toString(),
        );
        // 回传给脚本的 callback(err, resp)
        final payload = jsonEncode(resp);
        engine.evaluate(
          'if (globalThis.__pendingCallback) '
          'globalThis.__pendingCallback(null, $payload);',
        );
      } catch (e) {
        engine.evaluate(
          'if (globalThis.__pendingCallback) '
          'globalThis.__pendingCallback(${jsonEncode(e.toString())}, null);',
        );
      }
    }());
  }

  Future<void> _fireInited(JsEngine engine) async {
    // 触发脚本注册的 inited 逻辑（脚本通常主动 send(inited)）。
    engine.evaluate('__trigger("inited", "{}")');
    await Future<void>.delayed(const Duration(milliseconds: 120));
    _parseInited(_lastPayload);
  }

  void _parseInited(Map<String, dynamic>? data) {
    final sources = data?['sources'];
    if (sources is Map) {
      var search = false;
      var mediaUrl = false;
      var lyric = false;
      for (final entry in sources.entries) {
        final v = entry.value;
        if (v is! Map) continue;
        final actions = v['actions'];
        if (actions is List) {
          if (actions.contains('search')) search = true;
          if (actions.contains('musicUrl')) mediaUrl = true;
          if (actions.contains('lyric')) lyric = true;
        }
      }
      _caps = SourceCapabilities(
        search: search,
        mediaUrl: mediaUrl,
        lyric: lyric,
        recommend: false,
      );
    }
  }

  Future<Map<String, dynamic>> _call(
    String action,
    Map<String, dynamic> info,
  ) async {
    final engine = _engine;
    if (engine == null) throw SourceException(sourceId, '引擎未启动');
    final completer = Completer<Map<String, dynamic>>();
    _pending = completer;
    final payload = jsonEncode({
      'source': sourceId,
      'action': action,
      'info': info,
    });
    final ok = engine.evaluate(
      '__trigger("request", ${jsonEncode(payload)})',
    );
    if (ok == null) {
      _pending = null;
      throw SourceException(sourceId, '脚本调用失败');
    }
    try {
      return await completer.future.timeout(const Duration(seconds: 8));
    } on TimeoutException {
      throw SourceException(sourceId, '脚本响应超时', timeout: true);
    } finally {
      _pending = null;
    }
  }

  @override
  Future<List<SongResult>> search(String keyword, {int page = 1}) async {
    final data = await _call('search', {'keyword': keyword, 'page': page});
    final list = data['data'];
    final items = list is List
        ? list
        : (list is Map ? list['list'] : null);
    if (items is! List) return const [];
    return items.whereType<Map>().map((e) {
      final id = (e['songmid'] ?? e['id'] ?? e['songId'] ?? '').toString();
      return SongResult(
        id: id,
        name: (e['name'] ?? e['songname'] ?? e['title'] ?? '').toString(),
        artist: (e['singer'] ?? e['artist'] ?? '').toString(),
        album: (e['albumName'] ?? e['album'] ?? '').toString(),
        sourceId: sourceId,
        duration: null,
        raw: e,
      );
    }).where((s) => s.id.isNotEmpty).toList();
  }

  @override
  Future<MediaUrl> resolveMediaUrl(SongResult song, {String? quality}) async {
    final raw = song.raw;
    final data = await _call('musicUrl', {
      'musicInfo': raw is Map ? raw : song.toMap(),
      'type': quality ?? '320k',
    });
    final url = data['url'] ?? data['data'] ?? data['location'];
    if (url is! String || url.isEmpty) {
      throw SourceException(sourceId, '未返回播放地址');
    }
    return MediaUrl(url: url);
  }

  @override
  Future<String?> lyric(SongResult song) async {
    if (!_caps.lyric) return null;
    final raw = song.raw;
    final data = await _call('lyric', {
      'musicInfo': raw is Map ? raw : song.toMap(),
    });
    return data['lyric']?.toString();
  }

  @override
  Future<void> dispose() async {
    _engine?.dispose();
    _engine = null;
    _health = SourceHealth.unknown;
  }
}
