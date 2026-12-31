import 'dart:async';
import 'dart:convert';

import '../bridge/js_engine.dart';
import '../models.dart';
import 'audio_source_adapter.dart';

class LxAdapter implements AudioSourceAdapter, SourceErrorReporter {
  LxAdapter({required this.script, required this.sourceId, this.name});

  final String script;
  @override
  final String sourceId;
  final String? name;

  JsEngine? _engine;
  SourceHealth _health = SourceHealth.unknown;
  SourceCapabilities _caps = const SourceCapabilities();
  String _displayName = '自定义源';
  String? _lastError;

  @override
  String? get lastError => _lastError;

  Map<String, dynamic>? _inited;
  Completer<Map<String, dynamic>>? _initedWaiter;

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
      final meta = RegExp(r'@name\s+(.+)').firstMatch(script);
      _displayName = meta?.group(1)?.trim() ?? (name ?? '自定义源');

      _injectLx(engine);
      final ran = engine.evaluate(script);
      if (ran == null) {
        _lastError = '脚本执行失败（语法或运行时错误）';
        _health = SourceHealth.failed;
        return;
      }

      final payload = await _awaitInited(engine);
      if (payload == null) {
        // 部分脚本不发送 inited 事件，仅注册 request 回调：按可用处理。
        _caps = const SourceCapabilities(
          search: true,
          mediaUrl: true,
          lyric: true,
          recommend: false,
        );
        _health = SourceHealth.ready;
        return;
      }
      _parseInited(payload);
      _health = SourceHealth.ready;
    } catch (e) {
      _lastError = '$e';
      _health = SourceHealth.failed;
    }
  }

  Future<Map<String, dynamic>?> _awaitInited(JsEngine engine) async {
    final cached = _inited;
    if (cached != null) return cached;
    final waiter = Completer<Map<String, dynamic>>();
    _initedWaiter = waiter;
    try {
      return await waiter.future.timeout(const Duration(seconds: 8));
    } on TimeoutException {
      return _inited;
    } finally {
      _initedWaiter = null;
    }
  }

  void _injectLx(JsEngine engine) {
    engine.evaluate('''
      globalThis.__pendingCallbacks = {};
      globalThis.__reqSeq = 0;

      globalThis.lx = {
        version: '2.0.0',
        env: 'mobile',
        currentScriptInfo: {},
        EVENT_NAMES: {
          inited: 'inited',
          request: 'request',
          response: 'response',
          updateAlert: 'updateAlert'
        },
        _handlers: {},
        on(name, handler) {
          this._handlers[name] = handler;
        },
        send(name, data) {
          sendMessage('__dart_emit', JSON.stringify({ event: name, data: data }));
        },
        request(url, options, callback) {
          const id = ++globalThis.__reqSeq;
          globalThis.__pendingCallbacks[id] = callback;
          sendMessage('__dart_request', JSON.stringify({ id: id, url: url, options: options || {} }));
          return function cancel() {
            delete globalThis.__pendingCallbacks[id];
          };
        },
        utils: {
          buffer: {
            from: function () { return []; },
            bufToString: function (b) { return String(b); }
          },
          crypto: {
            md5: function (s) { return ''; },
            randomBytes: function (n) { return String(n); }
          }
        }
      };

      // 宿主调用脚本注册的 request 回调，返回 Promise 结果（JSON 字符串）。
      globalThis.__lx_call = function (action, infoJson, sourceKey) {
        const h = globalThis.lx._handlers['request'];
        if (typeof h !== 'function') {
          return Promise.reject(new Error('no request handler'));
        }
        return Promise.resolve(
          h({ source: sourceKey, action: action, info: JSON.parse(infoJson) })
        ).then(function (r) {
          return JSON.stringify(r === undefined ? null : r);
        }).catch(function (e) {
          return JSON.stringify({ __error: String(e && e.message || e) });
        });
      };

      // 宿主回填 HTTP 响应给脚本的 callback。
      globalThis.__lx_resolve = function (id, errMsg, respJson) {
        const cb = globalThis.__pendingCallbacks[id];
        if (typeof cb !== 'function') return;
        delete globalThis.__pendingCallbacks[id];
        if (errMsg) {
          cb(errMsg, null);
        } else {
          cb(null, JSON.parse(respJson));
        }
      };
    ''');

    engine.setupBridge('__dart_emit', (args) {
      _onJsEvent(args);
    });
    engine.setupBridge('__dart_request', (args) {
      _onJsRequest(args);
    });

    engine.setupBridge('__dart_md5', (args) {});
    engine.setupBridge('__dart_random', (args) {});
  }

  void _onJsEvent(dynamic args) {
    Map<String, dynamic>? payload;
    if (args is String) {
      final d = jsonDecode(args);
      if (d is Map<String, dynamic>) payload = d;
    } else if (args is Map) {
      payload = args.cast<String, dynamic>();
    }
    if (payload == null) return;
    final event = payload['event']?.toString();
    final data = payload['data'];
    final map = data is Map ? data.cast<String, dynamic>() : null;
    if (event == 'inited' && map != null) {
      _inited = map;
      final waiter = _initedWaiter;
      if (waiter != null && !waiter.isCompleted) waiter.complete(map);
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
    if (req == null) return;
    final id = req['id'];
    final url = req['url']?.toString();
    if (url == null) return;
    final options = (req['options'] as Map?)?.cast<String, dynamic>() ?? {};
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
        engine.evaluate(
          '__lx_resolve(${jsonEncode(id)}, null, ${jsonEncode(jsonEncode(resp))})',
        );
      } catch (e) {
        engine.evaluate(
          '__lx_resolve(${jsonEncode(id)}, ${jsonEncode(e.toString())}, null)',
        );
      }
    }());
  }

  void _parseInited(Map<String, dynamic>? data) {
    final sources = data?['sources'];
    if (sources is! Map) return;
    var search = false;
    var mediaUrl = false;
    var lyric = false;
    for (final v in sources.values) {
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

    if (!mediaUrl && _inited != null) {
      _caps = _caps.copyWith(mediaUrl: true);
    }
  }

  Future<Map<String, dynamic>> _call(
    String action,
    Map<String, dynamic> info,
  ) async {
    final engine = _engine;
    if (engine == null) throw SourceException(sourceId, '引擎未启动');
    final expr =
        '__lx_call(${jsonEncode(action)}, ${jsonEncode(jsonEncode(info))}, '
        '${jsonEncode(sourceId)})';
    final raw = await engine.evalAsync(expr);
    Object? decoded;
    try {
      decoded = raw is String ? jsonDecode(raw) : raw;
    } catch (_) {
      throw SourceException(sourceId, '脚本返回格式异常');
    }
    if (decoded is! Map) {
      throw SourceException(sourceId, '脚本返回为空');
    }
    final err = decoded['__error'];
    if (err != null) {
      throw SourceException(sourceId, '$err');
    }
    return decoded.cast<String, dynamic>();
  }

  @override
  Future<List<SongResult>> search(String keyword, {int page = 1}) async {
    if (!_caps.search) return const [];
    final data = await _call('search', {'keyword': keyword, 'page': page});
    final list = data['list'] ?? data['data'];
    if (list is! List) return const [];
    return list
        .whereType<Map>()
        .map((e) {
          return SongResult(
            id: (e['songmid'] ?? e['id'] ?? '').toString(),
            name: (e['name'] ?? '').toString(),
            artist: (e['singer'] ?? '').toString(),
            album: (e['albumName'] ?? '').toString(),
            sourceId: sourceId,
            raw: e,
          );
        })
        .where((s) => s.id.isNotEmpty)
        .toList();
  }

  @override
  Future<MediaUrl> resolveMediaUrl(SongResult song, {String? quality}) async {
    final raw = song.raw;
    final data = await _call('musicUrl', {
      'type': quality ?? '320k',
      'musicInfo': raw is Map ? raw : song.toMap(),
    });

    final url = data is String ? data : (data['url'] ?? data['data']);
    if (url is! String || url.isEmpty) {
      throw SourceException(sourceId, '未返回播放地址');
    }
    return MediaUrl(url: url);
  }

  @override
  Future<String?> lyric(SongResult song) async {
    try {
      final data = await _call('lyric', {
        'musicInfo': song.raw is Map ? song.raw : song.toMap(),
      });
      return data['lyric']?.toString();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> dispose() async {
    _engine?.dispose();
    _engine = null;
    _health = SourceHealth.unknown;
  }
}
