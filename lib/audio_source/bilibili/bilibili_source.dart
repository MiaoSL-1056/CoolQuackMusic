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
  String get displayName => '〇一 bilibili源';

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
  static String proxyUrl(
    String raw, {
    String type = 'audio',
    String base = primaryBase,
  }) {
    final keyPart = accessKey.isEmpty
        ? ''
        : '&key=${Uri.encodeComponent(accessKey)}';
    return '$base/api/bili/proxy?url=${Uri.encodeComponent(raw)}'
        '&type=$type$keyPart';
  }

  /// 播放头：代理模式下只需要鉴权头。
  Map<String, String> get mediaHeaders => {
    if (accessKey.isNotEmpty) 'X-Access-Key': accessKey,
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

  /// 搜索排序：totalrank（综合）/ click（最多播放）/ pubdate（最新）
  /// / dm（最多弹幕）/ stow（最多收藏）。空串 = 综合。
  String searchOrder = '';

  /// 时长筛选：'' 全部 / 1 十分钟以下 / 2 十到三十分钟 / 3 三十到六十分钟
  /// / 4 六十分钟以上。
  String searchDuration = '';

  @override
  Future<List<SongResult>> search(String keyword, {int page = 1}) async {
    final extra = '${searchOrder.isEmpty ? '' : '&order=$searchOrder'}'
        '${searchDuration.isEmpty ? '' : '&duration=$searchDuration'}';
    final json = await _getJson(
      '/api/bili/search?keyword=${Uri.encodeQueryComponent(keyword)}'
      '&page=$page$extra',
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

  /// 取音频流。
  ///
  /// 走 `/api/bili/stream`（返回 `url` + `audios[]`，与参考站点一致），
  /// 拿到直链后包成 `/api/bili/proxy?url=&type=audio&key=` 再交给播放器。
  @override
  Future<MediaUrl> resolveMediaUrl(
    SongResult song, {
    String? quality,
    int? cid,
  }) async {
    final json = await _getJson(
      '/api/bili/stream?bvid=${Uri.encodeQueryComponent(song.id)}'
      '${cid == null ? '' : '&cid=$cid'}',
    );
    // 选码率最高的音轨。
    final audios = json['audios'];
    String? rawUrl;
    var kind = 'audio';
    if (audios is List && audios.isNotEmpty) {
      final sorted = audios.whereType<Map>().toList()
        ..sort(
          (a, b) => (int.tryParse('${b['bandwidth'] ?? 0}') ?? 0)
              .compareTo(int.tryParse('${a['bandwidth'] ?? 0}') ?? 0),
        );
      final best = sorted.first;
      rawUrl = best['url']?.toString();
      // flac 需要单独 type，其它按普通音频代理。
      if (best['kind']?.toString() == 'flac') kind = 'flac';
    }
    rawUrl ??= json['url']?.toString();
    if (rawUrl == null || rawUrl.isEmpty) {
      throw SourceException(sourceId, '该视频没有可用的音频流');
    }
    return MediaUrl(
      url: proxyUrl(rawUrl, type: kind),
      userAgent: _ua,
      headers: mediaHeaders,
    );
  }

  /// B站视频评论（best-effort，用于播放页评论页）。
  Future<List<Map<String, dynamic>>> comments(
    SongResult song, {
    int page = 1,
  }) async {
    final info = await videoInfo(song);
    final aid = info['aid'];
    if (aid == null) return const [];
    final json = await _getBiliJson(
      'https://api.bilibili.com/x/v2/reply?type=1&oid=$aid'
      '&pn=$page&ps=30&sort=2',
    );
    final data = json['data'];
    final replies = data is Map ? data['replies'] : null;
    if (replies is! List) return const [];
    return replies
        .whereType<Map>()
        .map((e) => e.cast<String, dynamic>())
        .toList();
  }

  /// 带 UA/Referer 且支持 deflate/gzip 的 B站 JSON 请求。
  Future<Map<String, dynamic>> _getBiliJson(String url) async {
    final req = await _client.getUrl(Uri.parse(url));
    req.headers
      ..set('User-Agent', _ua)
      ..set('Referer', 'https://www.bilibili.com')
      ..set('Accept-Encoding', 'gzip, deflate');
    final resp = await req.close().timeout(const Duration(seconds: 12));
    final bytes = await resp.fold<List<int>>(
      <int>[],
      (a, b) => a..addAll(b),
    );
    final enc = resp.headers.value('content-encoding') ?? '';
    List<int> raw = bytes;
    if (enc.contains('deflate')) {
      raw = ZLibDecoder(raw: true).convert(bytes);
    } else if (enc.contains('gzip')) {
      raw = gzip.decode(bytes);
    }
    final decoded = jsonDecode(utf8.decode(raw, allowMalformed: true));
    return decoded is Map ? decoded.cast<String, dynamic>() : const {};
  }

  /// 视频信息（含分 P / 选集）：走服务端代理取 B站 view 接口。
  Future<Map<String, dynamic>> videoInfo(SongResult song) async {
    final target =
        'https://api.bilibili.com/x/web-interface/view?bvid=${song.id}';
    final json = await _getJson(
      '/api/bili/proxy?url=${Uri.encodeComponent(target)}'
      '${accessKey.isEmpty ? '' : '&key=$accessKey'}',
    );
    final data = json['data'];
    return data is Map ? data.cast<String, dynamic>() : const {};
  }

  /// 弹幕列表（时间秒 + 文本）。
  Future<List<({double time, String text})>> danmaku(
    SongResult song, {
    int? cid,
  }) async {
    var videoCid = cid;
    if (videoCid == null) {
      final info = await videoInfo(song);
      videoCid = info['cid'] as int?;
    }
    if (videoCid == null) return const [];
    final req = await _client.getUrl(
      Uri.parse('https://api.bilibili.com/x/v1/dm/list.so?oid=$videoCid'),
    );
    req.headers
      ..set('User-Agent', _ua)
      ..set('Referer', 'https://www.bilibili.com')
      ..set('Accept-Encoding', 'gzip, deflate');
    final resp = await req.close().timeout(const Duration(seconds: 10));
    final bytes = await resp.fold<List<int>>(
      <int>[],
      (a, b) => a..addAll(b),
    );
    final enc = resp.headers.value('content-encoding') ?? '';
    List<int> raw = bytes;
    if (enc.contains('deflate')) {
      raw = ZLibDecoder(raw: true).convert(bytes);
    } else if (enc.contains('gzip')) {
      raw = gzip.decode(bytes);
    }
    final xml = utf8.decode(raw, allowMalformed: true);
    final result = <({double time, String text})>[];
    for (final m in RegExp(r'<d p="([^"]+)">([^<]*)</d>').allMatches(xml)) {
      final parts = m.group(1)!.split(',');
      final t = double.tryParse(parts.first) ?? 0;
      result.add((time: t, text: m.group(2)!));
    }
    return result;
  }

  /// 可用画质列表（来自 /api/bili/play 的 qualities）。
  Future<List<Map<String, dynamic>>> qualities(SongResult song) async {
    final json = await _getJson(
      '/api/bili/play?bvid=${Uri.encodeQueryComponent(song.id)}',
    );
    final data = json['data'];
    final list = data is Map ? data['qualities'] : null;
    if (list is! List) return const [];
    return list.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
  }

  /// 取视频合流地址（音视频一体，供视频播放页使用）。
  ///
  /// 优先 `combined`（mp4 合流），没有则退回 `dash.bestVideo`（无音轨）。
  Future<MediaUrl> resolveVideoUrl(SongResult song, {int? qn, int? cid}) async {
    final json = await _getJson(
      '/api/bili/play?bvid=${Uri.encodeQueryComponent(song.id)}'
      '&qn=${qn ?? 120}${cid == null ? '' : '&cid=$cid'}',
    );
    final data = json['data'];
    if (data is! Map) {
      throw SourceException(sourceId, '未返回播放信息');
    }
    final combined = data['combined'];
    final combinedUrl = combined is Map ? combined['url']?.toString() : null;
    if (combinedUrl != null && combinedUrl.isNotEmpty) {
      return MediaUrl(
        url: proxyUrl(combinedUrl, type: 'video'),
        userAgent: _ua,
        headers: mediaHeaders,
      );
    }
    final dash = data['dash'];
    final bestVideo = dash is Map ? dash['bestVideo'] : null;
    final videoUrl = bestVideo is Map ? bestVideo['url']?.toString() : null;
    if (videoUrl != null && videoUrl.isNotEmpty) {
      return MediaUrl(
        url: proxyUrl(videoUrl, type: 'video'),
        userAgent: _ua,
        headers: mediaHeaders,
      );
    }
    throw SourceException(sourceId, '该视频没有可用的视频流');
  }

  /// 可选音频轨道（用于下载时选音质）。
  Future<List<Map<String, dynamic>>> audioOptions(SongResult song) async {
    final json = await _getJson(
      '/api/bili/stream?bvid=${Uri.encodeQueryComponent(song.id)}',
    );
    final audios = json['audios'];
    if (audios is! List) return const [];
    final list = audios
        .whereType<Map>()
        .map((e) => e.cast<String, dynamic>())
        .toList()
      ..sort(
        (a, b) => (int.tryParse('${b['bandwidth'] ?? 0}') ?? 0).compareTo(
          int.tryParse('${a['bandwidth'] ?? 0}') ?? 0,
        ),
      );
    return list;
  }

  /// 下载选中的音频轨道到 [targetPath]。
  Future<void> downloadAudio(
    SongResult song,
    Map<String, dynamic> option,
    String targetPath, {
    void Function(int received, int total)? onProgress,
  }) async {
    final raw = (option['url'] ?? '').toString();
    if (raw.isEmpty) throw SourceException(sourceId, '该音轨没有下载地址');
    final kind = (option['kind'] ?? 'aac').toString();
    final url = proxyUrl(raw, type: kind == 'flac' ? 'flac' : 'audio');
    final req = await _client.getUrl(Uri.parse(url));
    mediaHeaders.forEach(req.headers.set);
    final resp = await req.close().timeout(const Duration(seconds: 15));
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw SourceException(sourceId, '下载失败（HTTP ${resp.statusCode}）');
    }
    final file = File(targetPath);
    final sink = file.openWrite();
    var received = 0;
    final total = resp.contentLength > 0 ? resp.contentLength : 0;
    try {
      await for (final chunk in resp) {
        sink.add(chunk);
        received += chunk.length;
        onProgress?.call(received, total);
      }
    } finally {
      await sink.close();
    }
  }

  @override
  Future<String?> lyric(SongResult song) async => null;

  @override
  Future<void> dispose() async {
    _client.close(force: true);
    _health = SourceHealth.unknown;
  }
}
