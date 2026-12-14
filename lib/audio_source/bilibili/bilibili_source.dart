import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

import '../adapter/audio_source_adapter.dart';
import '../models.dart';

/// B 站内置音源。
///
/// 走自建解析服务 `blm.wisp.uno`（备用 `78.154.103.35:14887`），
/// 服务端已处理 WBI 签名与 DASH 提取，客户端只做三件事：
/// 1. `GET /api/bili/search?keyword=` 搜索；
/// 2. `GET /api/bili/play?bvid=` 取 `dash.bestAudio`；
/// 3. 主地址失败时自动切备用地址重试一次。
///
/// 鉴权：请求头 `X-Access-Key`（密钥由用户在音源管理页填写）。
class BilibiliSource implements AudioSourceAdapter {
  BilibiliSource({HttpClient? client}) : _client = client ?? HttpClient();

  final HttpClient _client;

  /// 主地址。
  static const primaryBase = 'https://blm.wisp.uno';

  /// 备用地址（主地址不可达时使用）。
  static const fallbackBase = 'http://78.154.103.35:14887';

  /// 运行时可改的访问密钥（由 UI 注入并持久化）。
  ///
  /// 默认内置作者提供的公共密钥，用户可在音源管理页替换。
  static String accessKey = 'wisp-7a3f6b51c1a63793a4df6a61';

  static const _keyPrefsKey = 'bilibili_access_key';

  /// 读取持久化密钥（无则用默认值）。
  static Future<void> loadAccessKey() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getString(_keyPrefsKey);
      if (stored != null) accessKey = stored;
    } catch (_) {}
  }

  /// 保存密钥。
  static Future<void> saveAccessKey(String value) async {
    accessKey = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_keyPrefsKey, value);
    } catch (_) {}
  }

  static const _ua =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/122.0 Safari/537.36';

  SourceHealth _health = SourceHealth.unknown;

  @override
  String get sourceId => SourceId.bilibili;

  @override
  String get displayName => 'B站';

  @override
  SourceHealth get health => _health;

  @override
  SourceCapabilities get capabilities => const SourceCapabilities(
    search: true,
    mediaUrl: true,
    lyric: false,
    recommend: false,
  );

  /// 把 CDN 直链包成服务端代理 URL。
  ///
  /// B站 CDN 对缺 `Origin` 的请求返回 403，且直链会 302 到其它域名
  /// （headers 不跟随重定向）。走 `/api/bili/proxy` 后客户端只需带
  /// `X-Access-Key`，稳定得多（实测 206 video/mp4）。
  static String proxyUrl(String raw, {String base = primaryBase}) =>
      '$base/api/bili/proxy?url=${Uri.encodeComponent(raw)}';

  /// 播放头：代理模式下只需要鉴权头。
  Map<String, String> get mediaHeaders => {
    'X-Access-Key': accessKey,
    'User-Agent': _ua,
  };

  Map<String, String> get _headers => {
    'User-Agent': _ua,
    'Accept': 'application/json',
    if (accessKey.isNotEmpty) 'X-Access-Key': accessKey,
  };

  /// 依次尝试主地址与备用地址；全部失败才抛错。
  Future<Map<String, dynamic>> _getJson(String path) async {
    Object? lastError;
    for (final base in const [primaryBase, fallbackBase]) {
      try {
        final req = await _client
            .getUrl(Uri.parse('$base$path'))
            .timeout(const Duration(seconds: 6));
        _headers.forEach(req.headers.set);
        final resp = await req.close().timeout(const Duration(seconds: 8));
        final body = await resp.transform(utf8.decoder).join();
        final decoded = jsonDecode(body);
        if (decoded is! Map<String, dynamic>) {
          lastError = '返回格式异常';
          continue;
        }
        if (decoded['ok'] == false) {
          final msg = decoded['msg']?.toString() ?? '请求被拒绝';
          lastError = msg;
          // 密钥错误时不必再试备用地址。
          if (msg.contains('密钥')) break;
          continue;
        }
        return decoded;
      } on TimeoutException {
        lastError = '请求超时';
      } catch (e) {
        lastError = '$e';
      }
    }
    throw SourceException(sourceId, lastError?.toString() ?? '请求失败');
  }

  @override
  Future<void> initialize() async {
    _health = SourceHealth.initializing;
    try {
      final health = await _getJson('/api/health');
      final data = health['data'];
      final ready = data is Map && data['service'] != null;
      _health = ready ? SourceHealth.ready : SourceHealth.failed;
    } catch (_) {
      _health = SourceHealth.failed;
    }
  }

  /// 时长解析：服务端可能给 "419:2"（分:秒）或纯秒数。
  Duration? _parseDuration(Object? raw) {
    if (raw == null) return null;
    final text = raw.toString();
    if (text.contains(':')) {
      final parts = text.split(':');
      if (parts.length == 2) {
        final m = int.tryParse(parts[0]);
        final s = int.tryParse(parts[1]);
        if (m != null && s != null) return Duration(minutes: m, seconds: s);
      }
      return null;
    }
    final seconds = int.tryParse(text);
    return seconds == null ? null : Duration(seconds: seconds);
  }

  @override
  Future<List<SongResult>> search(String keyword, {int page = 1}) async {
    final json = await _getJson(
      '/api/bili/search?keyword=${Uri.encodeQueryComponent(keyword)}'
      '&page=$page',
    );
    final data = json['data'];
    if (data is! List) return const [];
    return data.whereType<Map>().map((e) {
      final title = (e['title'] ?? '').toString().replaceAll(
        RegExp(r'<[^>]+>'),
        '',
      );
      return SongResult(
        id: (e['bvid'] ?? '').toString(),
        name: title,
        artist: (e['author'] ?? '').toString(),
        album: '',
        sourceId: sourceId,
        coverUrl: (e['cover'] ?? '').toString().replaceFirst('http://', 'https://'),
        duration: _parseDuration(e['duration']),
        isVideo: true,
        upName: (e['author'] ?? '').toString(),
        playCount: int.tryParse('${e['play'] ?? 0}'),
        raw: e,
      );
    }).where((s) => s.id.isNotEmpty).toList();
  }

  @override
  Future<MediaUrl> resolveMediaUrl(SongResult song, {String? quality}) async {
    final json = await _getJson(
      '/api/bili/play?bvid=${Uri.encodeQueryComponent(song.id)}',
    );
    final data = json['data'];
    if (data is! Map) {
      throw SourceException(sourceId, '未返回播放信息');
    }
    // 优先 combined：标准 mp4 容器，ExoPlayer 兼容性最好；
    // DASH 的 .m4s 分片在部分设备上会直接 Source error。
    final combined = data['combined'];
    final combinedUrl = combined is Map ? combined['url']?.toString() : null;
    if (combinedUrl != null && combinedUrl.isNotEmpty) {
      return MediaUrl(
        url: proxyUrl(combinedUrl),
        userAgent: _ua,
        headers: mediaHeaders,
      );
    }
    final dash = data['dash'];
    final bestAudio = dash is Map ? dash['bestAudio'] : null;
    final url = bestAudio is Map ? bestAudio['url']?.toString() : null;
    if (url != null && url.isNotEmpty) {
      return MediaUrl(
        url: proxyUrl(url),
        userAgent: _ua,
        headers: mediaHeaders,
      );
    }
    // 退化：dash.audio 数组按 bandwidth 降序。
    final audios = dash is Map ? dash['audio'] : null;
    if (audios is List && audios.isNotEmpty) {
      final sorted = audios.whereType<Map>().toList()
        ..sort(
          (a, b) => (int.tryParse('${b['bandwidth'] ?? 0}') ?? 0)
              .compareTo(int.tryParse('${a['bandwidth'] ?? 0}') ?? 0),
        );
      final first = sorted.first['url']?.toString();
      if (first != null && first.isNotEmpty) {
        return MediaUrl(
          url: proxyUrl(first),
          userAgent: _ua,
          headers: mediaHeaders,
        );
      }
    }
    throw SourceException(sourceId, '该视频没有可用的音频流');
  }

  /// 取视频合流地址（音视频一体，供视频播放页使用）。
  ///
  /// 优先 `combined`（mp4 合流），没有则退回 `dash.bestVideo`（无音轨）。
  Future<MediaUrl> resolveVideoUrl(SongResult song) async {
    final json = await _getJson(
      '/api/bili/play?bvid=${Uri.encodeQueryComponent(song.id)}',
    );
    final data = json['data'];
    if (data is! Map) {
      throw SourceException(sourceId, '未返回播放信息');
    }
    final combined = data['combined'];
    final combinedUrl = combined is Map ? combined['url']?.toString() : null;
    if (combinedUrl != null && combinedUrl.isNotEmpty) {
      return MediaUrl(
        url: proxyUrl(combinedUrl),
        userAgent: _ua,
        headers: mediaHeaders,
      );
    }
    final dash = data['dash'];
    final bestVideo = dash is Map ? dash['bestVideo'] : null;
    final videoUrl = bestVideo is Map ? bestVideo['url']?.toString() : null;
    if (videoUrl != null && videoUrl.isNotEmpty) {
      return MediaUrl(
        url: proxyUrl(videoUrl),
        userAgent: _ua,
        headers: mediaHeaders,
      );
    }
    throw SourceException(sourceId, '该视频没有可用的视频流');
  }

  @override
  Future<String?> lyric(SongResult song) async => null;

  @override
  Future<void> dispose() async {
    _client.close(force: true);
    _health = SourceHealth.unknown;
  }
}
