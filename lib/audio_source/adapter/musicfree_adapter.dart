import 'dart:async';
import 'dart:convert';

import '../bridge/js_engine.dart';
import '../models.dart';
import 'audio_source_adapter.dart';

/// MusicFree 插件适配器。
///
/// 加载脚本后检查 `module.exports` 是否带 `search` / `getMediaSource`：
/// 有则直接调用，Promise 结果经桥接层回传 Dart。
class MusicFreeAdapter implements AudioSourceAdapter {
  MusicFreeAdapter({required this.script, required this.sourceId, this.name});

  final String script;
  @override
  final String sourceId;
  final String? name;

  JsEngine? _engine;
  SourceHealth _health = SourceHealth.unknown;
  SourceCapabilities _caps = const SourceCapabilities();
  String _displayName = 'MusicFree 源';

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
      _displayName = meta?.group(1)?.trim() ?? (name ?? 'MusicFree 源');

      // CommonJS 垫片：这些脚本默认 module 存在。
      engine.evaluate('''
        globalThis.module = { exports: {} };
        globalThis.exports = globalThis.module.exports;
        globalThis.__request = function(url) {
          sendMessage('__dart_request', JSON.stringify({url: url}));
        };
      ''');
      engine.setupBridge('__dart_request', (args) {
        final url = args is String
            ? (jsonDecode(args) as Map)['url']?.toString()
            : null;
        if (url == null) return;
        final eng = _engine;
        unawaited(() async {
          try {
            await eng?.httpRequest(url: url);
          } catch (_) {}
        }());
      });
      final ran = engine.evaluate(script);
      if (ran == null) {
        _health = SourceHealth.failed;
        return;
      }
      // 探测方法
      final hasSearch = engine.evaluate(
        'typeof (globalThis.module.exports||{}).search === "function"',
      );
      final hasMedia = engine.evaluate(
        'typeof (globalThis.module.exports||{}).getMediaSource === "function"',
      );
      final hasLyric = engine.evaluate(
        'typeof (globalThis.module.exports||{}).getLyric === "function"',
      );
      bool truthy(Object? r) => r?.toString() == 'true';
      _caps = SourceCapabilities(
        search: truthy(hasSearch),
        mediaUrl: truthy(hasMedia),
        lyric: truthy(hasLyric),
        recommend: false,
      );
      _health = _caps.search || _caps.mediaUrl
          ? SourceHealth.ready
          : SourceHealth.failed;
    } catch (_) {
      _health = SourceHealth.failed;
    }
  }

  Future<dynamic> _callAsync(String expr) async {
    final engine = _engine;
    if (engine == null) throw SourceException(sourceId, '引擎未启动');
    try {
      return await engine.evalAsync(expr);
    } on TimeoutException {
      throw SourceException(sourceId, '脚本超时', timeout: true);
    } catch (e) {
      throw SourceException(sourceId, '脚本异常：$e');
    }
  }

  @override
  Future<List<SongResult>> search(String keyword, {int page = 1}) async {
    final expr =
        'Promise.resolve((globalThis.module.exports.search('
        '${jsonEncode(keyword)}, $page))).then(r => JSON.stringify(r))';
    final raw = await _callAsync(expr);
    Object? decoded;
    try {
      decoded = raw is String ? jsonDecode(raw) : raw;
    } catch (_) {
      return const [];
    }
    final data = decoded is Map ? decoded['data'] : null;
    if (data is! List) return const [];
    return data.whereType<Map>().map((e) {
      return SongResult(
        id: (e['id'] ?? e['mediaId'] ?? '').toString(),
        name: (e['title'] ?? e['name'] ?? '').toString(),
        artist: (e['artist'] ?? '').toString(),
        album: (e['album'] ?? '').toString(),
        sourceId: sourceId,
        coverUrl: (e['artwork'] ?? e['coverUrl'])?.toString(),
        duration: null,
        raw: e,
      );
    }).where((s) => s.id.isNotEmpty).toList();
  }

  @override
  Future<MediaUrl> resolveMediaUrl(SongResult song, {String? quality}) async {
    final raw = song.raw;
    final expr =
        'Promise.resolve((globalThis.module.exports.getMediaSource('
        '${jsonEncode(raw is Map ? raw : song.toMap())}, '
        '${jsonEncode(quality ?? 'standard')}))).then(r => JSON.stringify(r))';
    final res = await _callAsync(expr);
    Object? decoded;
    try {
      decoded = res is String ? jsonDecode(res) : res;
    } catch (_) {
      throw SourceException(sourceId, '返回格式异常');
    }
    final url = (decoded is Map ? decoded['url'] : null)?.toString();
    if (url == null || url.isEmpty) {
      throw SourceException(sourceId, '未返回播放地址');
    }
    final headers = <String, String>{};
    final h = decoded is Map ? decoded['headers'] : null;
    if (h is Map) {
      h.forEach((k, v) => headers['$k'] = '$v');
    }
    return MediaUrl(
      url: url,
      headers: headers,
      userAgent: (decoded is Map ? decoded['userAgent'] : null)?.toString(),
    );
  }

  @override
  Future<String?> lyric(SongResult song) async {
    if (!_caps.lyric) return null;
    final raw = song.raw;
    final expr =
        'Promise.resolve((globalThis.module.exports.getLyric('
        '${jsonEncode(raw is Map ? raw : song.toMap())}))).then(r => JSON.stringify(r))';
    final res = await _callAsync(expr);
    try {
      final decoded = res is String ? jsonDecode(res) : res;
      return (decoded is Map ? decoded['rawLrc'] ?? decoded['lyric'] : null)
          ?.toString();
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
