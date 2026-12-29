import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xml/xml.dart';

import '../adapter/audio_source_adapter.dart';
import '../models.dart';

/// B 站内置音源（直连 B 站官方接口，不依赖第三方解析服务）。
///
/// 历史版本走自建解析服务 `blm.wisp.uno`（备用 `78.154.103.35:14887`），
/// 该服务已停止（Cloudflare 502 / 备用 IP 拒连），初始化必然失败并把 B 站
/// 源显示为「不可用」。现在全部改为客户端直连 `api.bilibili.com`：
///
/// 1. 搜索：WBI 签名接口 `x/web-interface/wbi/search/type`（`search_type=video`）。
///    匿名访问该接口需要 `buvid3` cookie（`x/frontend/finger/spi` 获取）与
///    WBI 密钥（`x/web-interface/nav` 的 `wbi_img` 推导），均由 [_ensureSession]
///    自动获取并缓存（6 小时刷新）。
/// 2. 播放音频：`x/player/playurl`（`fnval=16` 返回 DASH）里选码率最高的音频轨
///    直链；极少数没有 DASH 音频的视频回退 `fnval=1` 的合流 `durl`（mp4/flv）。
/// 3. 视频：`fnval=1` 返回合流 `durl`（含 backup_url 作备用线路）与可用清晰度；
///    没有合流流时再取 DASH 视频轨兜底（无声，UI 会提示）。
/// 4. 视频信息 / 弹幕 / 评论：`x/web-interface/view`、`x/v1/dm/list.so`、
///    `x/v2/reply`，均直连（匿名评论只返回 3 条热评，UI 以 limited 提示）。
/// 5. 媒体流（音频/视频）直链需带 `Referer: https://www.bilibili.com/` 与 UA，
///    统一由 [directMediaHeaders] 提供；播放器经本地代理转发该请求头。
///
/// 性能：缓存采用静态 TTL 缓存 + 在途请求合并（切页/重进/下载共享），
/// 打开播放页取画质时一并缓存合流地址，点「看视频」不再二次解析。
class BilibiliSource implements AudioSourceAdapter {
  BilibiliSource({HttpClient? client}) : _client = client ?? HttpClient() {
    // 统一由 [_readResponseText] 按 content-encoding 解压：
    // - B站弹幕接口无论 Accept-Encoding 都返回 deflate（raw deflate），
    //   而 Dart HttpClient.autoUncompress 只认 gzip，开着会漏解压；
    // - 若 autoUncompress=true 且响应是 gzip，旧代码再手动 gzip.decode
    //   又会双重解压抛错（评论/弹幕为空的根因）。
    _client.autoUncompress = false;
  }

  final HttpClient _client;

  /// 读取响应并按 `content-encoding` 解压（gzip / deflate），统一 UTF-8 解码。
  ///
  /// 调用方需保证 `_client.autoUncompress == false`，否则会双重解压。
  Future<String> _readResponseText(
    HttpClientResponse resp, {
    bool allowMalformed = false,
  }) async {
    final bytes = await resp.fold<List<int>>(<int>[], (a, b) => a..addAll(b));
    final encoding = (resp.headers.value('content-encoding') ?? '')
        .toLowerCase();
    List<int> raw = bytes;
    if (encoding.contains('gzip')) {
      raw = gzip.decode(bytes);
    } else if (encoding.contains('deflate')) {
      try {
        raw = ZLibDecoder(raw: true).convert(bytes);
      } on FormatException {
        // 少数节点返回 zlib 包装的 deflate。
        raw = ZLibDecoder().convert(bytes);
      }
    }
    return utf8.decode(raw, allowMalformed: allowMalformed);
  }

  /// 旧的第三方解析服务地址（已停服，仅保留常量供历史排查对照）。
  static const primaryBase = 'https://blm.wisp.uno';
  static const fallbackBase = 'http://78.154.103.35:14887';

  /// 历史遗留的访问密钥字段（旧版走第三方解析服务时使用）。
  ///
  /// 直连 B 站官方接口后已不再需要密钥，但音源管理页与持久化逻辑仍会读写，
  /// 保留以兼容升级用户与回退。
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

  /// 请求 B 站接口/媒体流的 `Referer`：缺它 B 站 CDN 返回 403。
  static const _referer = 'https://www.bilibili.com/';

  SourceHealth _health = SourceHealth.unknown;

  @override
  String get sourceId => SourceId.bilibili;

  @override
  String get displayName => 'bilibili';

  @override
  SourceHealth get health => _health;

  @override
  SourceCapabilities get capabilities => const SourceCapabilities(
    search: true,
    mediaUrl: true,
    lyric: false,
    recommend: false,
  );

  // ---------------------------------------------------------------------------
  // WBI 会话（签名密钥 + 匿名 cookie）：跨实例共享，6 小时刷新。
  // ---------------------------------------------------------------------------

  /// WBI 混淆表（与 B 站前端 `getMixinKey` 一致）。
  static const _wbiMixTab = <int>[
    46, 47, 18, 2, 53, 8, 23, 32, 15, 50, 10, 31, 58, 3, 45, 35, //
    27, 43, 5, 49, 33, 9, 42, 19, 29, 28, 14, 39, 12, 38, 41, 13, //
    37, 48, 7, 16, 24, 55, 40, 61, 26, 17, 0, 1, 60, 51, 30, 4, //
    22, 25, 54, 21, 56, 59, 6, 63, 57, 62, 11, 36, 20, 34, 44, 52, //
  ];

  static const _wbiTtl = Duration(hours: 6);

  static String? _wbiMixinKey;
  static DateTime? _wbiFetchedAt;
  static String? _buvid3;
  static String? _buvid4;
  static Future<void>? _sessionInflight;

  /// 从 `wbi_img` 的 URL 里取文件名（去扩展名），例如
  /// `https://i0.hdslb.com/bfs/wbi/7cd0...c.png` → `7cd0...c`。
  static String _wbiKeyFromUrl(String url) {
    if (url.isEmpty) return '';
    final last = url.split('/').last;
    final dot = last.lastIndexOf('.');
    return dot > 0 ? last.substring(0, dot) : last;
  }

  /// 确保 WBI 签名密钥与匿名 cookie 已就绪（[force] 强制刷新）。
  Future<void> _ensureSession({bool force = false}) {
    final fresh =
        !force &&
        _wbiMixinKey != null &&
        _buvid3 != null &&
        _wbiFetchedAt != null &&
        DateTime.now().difference(_wbiFetchedAt!) < _wbiTtl;
    if (fresh) return Future.value();
    final inflight = _sessionInflight;
    if (inflight != null) return inflight;
    final future = () async {
      try {
        // nav 接口未登录会返回 code=-101，但 data.wbi_img 依然带密钥。
        final nav = await _getBiliJson(
          'https://api.bilibili.com/x/web-interface/nav',
        );
        final data = nav['data'];
        if (data is Map) {
          final wbi = data['wbi_img'];
          if (wbi is Map) {
            final imgKey = _wbiKeyFromUrl(wbi['img_url']?.toString() ?? '');
            final subKey = _wbiKeyFromUrl(wbi['sub_url']?.toString() ?? '');
            final pool = '$imgKey$subKey';
            if (pool.length >= 32) {
              final buffer = StringBuffer();
              for (final i in _wbiMixTab) {
                if (i < pool.length) buffer.write(pool[i]);
              }
              final mixin = buffer.toString();
              if (mixin.length >= 32) {
                _wbiMixinKey = mixin.substring(0, 32);
                _wbiFetchedAt = DateTime.now();
              }
            }
          }
        }
        if (_buvid3 == null || _buvid3!.isEmpty) {
          try {
            final spi = await _getBiliJson(
              'https://api.bilibili.com/x/frontend/finger/spi',
            );
            final d = spi['data'];
            if (d is Map) {
              _buvid3 = d['b_3']?.toString();
              _buvid4 = d['b_4']?.toString();
            }
          } catch (_) {
            // buvid 是增强项：拿不到不阻塞，WBI 接口多数场景仍可匿名访问。
          }
        }
      } finally {
        _sessionInflight = null;
      }
    }();
    _sessionInflight = future;
    return future;
  }

  String get _cookieHeader {
    final parts = <String>[];
    if (_buvid3 != null && _buvid3!.isNotEmpty) parts.add('buvid3=$_buvid3');
    if (_buvid4 != null && _buvid4!.isNotEmpty) parts.add('buvid4=$_buvid4');
    return parts.join('; ');
  }

  /// WBI 签名：过滤特殊字符 → 按 key 升序 → URL 编码 → `query + mixinKey` 的 md5。
  Future<String> _signedQuery(Map<String, Object?> params) async {
    await _ensureSession();
    final mixin = _wbiMixinKey;
    if (mixin == null || mixin.isEmpty) {
      throw SourceException(sourceId, '无法获取 B站签名密钥');
    }
    final entries = <String, String>{};
    params.forEach((key, value) {
      if (value == null) return;
      entries[key] = value.toString().replaceAll(RegExp(r"[!'()*]"), '');
    });
    entries['wts'] = '${DateTime.now().millisecondsSinceEpoch ~/ 1000}';
    final keys = entries.keys.toList()..sort();
    final query = keys
        .map(
          (k) =>
              '${Uri.encodeComponent(k)}=${Uri.encodeComponent(entries[k]!)}',
        )
        .join('&');
    final wRid = md5.convert(utf8.encode('$query$mixin')).toString();
    return '$query&w_rid=$wRid';
  }

  /// 带 WBI 签名请求；签名/cookie 失效（非 0 code）时强制刷新会话重试一次。
  Future<Map<String, dynamic>> _getWbiJson(
    String baseUrl,
    Map<String, Object?> params,
  ) async {
    var query = await _signedQuery(params);
    var json = await _getBiliJson('$baseUrl?$query');
    if ((_asInt(json['code']) ?? 0) != 0) {
      _wbiMixinKey = null;
      _wbiFetchedAt = null;
      _buvid3 = null;
      query = await _signedQuery(params);
      json = await _getBiliJson('$baseUrl?$query');
    }
    return json;
  }

  // ---------------------------------------------------------------------------
  // 共享缓存：所有 BilibiliSource 实例共用，切页/重进/下载都受益。
  // ---------------------------------------------------------------------------

  /// 视频播放数据（合流地址 + 画质 + 元信息），key = `bvid|cid|qn`。
  static final _playCache = _TtlCache<BilibiliPlayData>(
    const Duration(minutes: 2),
  );
  static final _playInflight = <String, Future<BilibiliPlayData>>{};

  /// view 接口（分P/标题），key = bvid。
  static final _viewCache = _TtlCache<Map<String, dynamic>>(
    const Duration(minutes: 10),
  );
  static final _viewInflight = <String, Future<Map<String, dynamic>>>{};

  /// 弹幕，key = `bvid|cid`。
  static final _danmakuCache = _TtlCache<List<BiliDanmakuItem>>(
    const Duration(minutes: 30),
  );

  /// 音频流解析结果，key = `bvid|cid`（切回同一首时少等一次解析）。
  static final _streamCache = _TtlCache<MediaUrl>(const Duration(minutes: 2));

  /// playurl 原始响应，key = `bvid|cid|qn|fnval`。
  static final _playUrlCache = _TtlCache<Map<String, dynamic>>(
    const Duration(minutes: 2),
  );

  /// 选集切换后的当前 cid（按 bvid）；供播放器重试/重解析时沿用。
  static final Map<String, int> _selectedCid = {};

  /// 从 view/play 响应里顺手记下 aid / cid，评论与弹幕可直接复用，省一次 view。
  static final _aidCache = <String, int>{};
  static final _cidCache = <String, int>{};

  /// 清空共享缓存（测试或切换密钥后使用）。
  static void clearCaches() {
    _playCache.clear();
    _playInflight.clear();
    _viewCache.clear();
    _viewInflight.clear();
    _danmakuCache.clear();
    _streamCache.clear();
    _playUrlCache.clear();
    _selectedCid.clear();
    _aidCache.clear();
    _cidCache.clear();
    _wbiMixinKey = null;
    _wbiFetchedAt = null;
    _buvid3 = null;
    _buvid4 = null;
    _sessionInflight = null;
  }

  /// 记录/清除某视频的选集 cid（播放页切 P 时调用）。
  static void selectCid(String bvid, int? cid) {
    if (cid == null) {
      _selectedCid.remove(bvid);
    } else {
      _selectedCid[bvid] = cid;
    }
  }

  static int? _asInt(Object? raw) {
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    return int.tryParse('${raw ?? ''}');
  }

  /// 取字符串 URL（B 站响应字段在不同接口里叫法不一，统一出来）。
  static String _asUrl(Object? raw) {
    if (raw == null) return '';
    final text = raw.toString().trim();
    if (text.isEmpty) return '';
    if (text.startsWith('//')) return 'https:$text';
    if (text.startsWith('http://')) return text.replaceFirst('http://', 'https://');
    return text;
  }

  /// 直连 B站 CDN 需要的请求头（缺 Referer/Origin 会 403）。
  Map<String, String> get directMediaHeaders => {
    'User-Agent': _ua,
    'Referer': _referer,
    'Origin': 'https://www.bilibili.com',
    'Accept-Encoding': 'identity',
  };

  /// 带 UA/Referer/cookie 的 B站 JSON 请求（直连，按 content-encoding 解码）。
  Future<Map<String, dynamic>> _getBiliJson(
    String url, {
    Map<String, String>? headers,
  }) async {
    final req = await _client
        .getUrl(Uri.parse(url))
        .timeout(const Duration(seconds: 8));
    req.headers
      ..set('User-Agent', _ua)
      ..set('Referer', _referer)
      ..set('Accept', 'application/json')
      ..set('Accept-Encoding', 'identity');
    final cookie = _cookieHeader;
    if (cookie.isNotEmpty) req.headers.set('Cookie', cookie);
    headers?.forEach(req.headers.set);
    final resp = await req.close().timeout(const Duration(seconds: 10));
    final body = await _readResponseText(
      resp,
    ).timeout(const Duration(seconds: 12));
    final decoded = jsonDecode(body);
    return decoded is Map
        ? decoded.cast<String, dynamic>()
        : <String, dynamic>{};
  }

  /// 带 UA/Referer/cookie 的 B站纯文本/XML 请求（直连）。
  ///
  /// 弹幕列表接口固定返回 raw deflate（即使请求 identity），必须由
  /// [_readResponseText] 解压后再 UTF-8 解码。
  Future<String> _getBiliText(String url) async {
    final req = await _client
        .getUrl(Uri.parse(url))
        .timeout(const Duration(seconds: 8));
    req.headers
      ..set('User-Agent', _ua)
      ..set('Referer', _referer)
      ..set('Accept-Encoding', 'identity');
    final cookie = _cookieHeader;
    if (cookie.isNotEmpty) req.headers.set('Cookie', cookie);
    final resp = await req.close().timeout(const Duration(seconds: 10));
    return _readResponseText(
      resp,
      allowMalformed: true,
    ).timeout(const Duration(seconds: 12));
  }

  bool _isBiliError(Map<String, dynamic> json) =>
      (_asInt(json['code']) ?? 0) != 0;

  /// 健康检查：拉取 nav 接口（同时刷新 WBI 密钥与匿名 cookie）。
  /// 能拿到响应即说明 B 站接口可达。
  @override
  Future<void> initialize() async {
    _health = SourceHealth.initializing;
    try {
      await _ensureSession(force: true);
      _health = SourceHealth.ready;
    } catch (_) {
      _health = SourceHealth.failed;
    }
  }

  /// 时长解析：兼容 B站返回的 "419:2"（分:秒）、"1:02:03"（时:分:秒）与纯秒数。
  Duration? _parseDuration(Object? raw) {
    if (raw == null) return null;
    if (raw is int) return Duration(seconds: raw);
    if (raw is num) return Duration(seconds: raw.round());
    final text = raw.toString().trim();
    if (text.isEmpty) return null;
    if (text.contains(':')) {
      final parts = text.split(':').map((p) => int.tryParse(p.trim())).toList();
      if (parts.length == 2 && parts[0] != null && parts[1] != null) {
        return Duration(minutes: parts[0]!, seconds: parts[1]!);
      }
      if (parts.length == 3 &&
          parts[0] != null &&
          parts[1] != null &&
          parts[2] != null) {
        return Duration(
          hours: parts[0]!,
          minutes: parts[1]!,
          seconds: parts[2]!,
        );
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

  static String _stripHtml(String input) {
    var text = input.replaceAll(RegExp(r'<[^>]+>'), '');
    return text
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&nbsp;', ' ');
  }

  @override
  Future<List<SongResult>> search(String keyword, {int page = 1}) async {
    final json = await _getWbiJson(
      'https://api.bilibili.com/x/web-interface/wbi/search/type',
      {
        'search_type': 'video',
        'keyword': keyword,
        'page': '$page',
        'page_size': '20',
        if (searchOrder.isNotEmpty) 'order': searchOrder,
        if (searchDuration.isNotEmpty) 'duration': searchDuration,
      },
    );
    final code = _asInt(json['code']) ?? -1;
    if (code != 0) {
      throw SourceException(
        sourceId,
        '搜索失败（$code：${json['message'] ?? '请求被拒绝'}）',
      );
    }
    final data = json['data'];
    if (data is! Map) return const [];
    final list = data['result'];
    if (list is! List) return const [];
    final results = <SongResult>[];
    for (final raw in list.whereType<Map>()) {
      final map = raw.cast<String, dynamic>();
      final bvid = (map['bvid'] ?? '').toString();
      if (bvid.isEmpty) continue;
      final author = (map['author'] ?? '').toString();
      results.add(
        SongResult(
          id: bvid,
          name: _stripHtml((map['title'] ?? '').toString()).trim(),
          artist: author,
          album: '',
          sourceId: sourceId,
          coverUrl: _asUrl(map['pic']),
          duration: _parseDuration(map['duration']),
          isVideo: true,
          upName: author,
          playCount: _asInt(map['play']),
          raw: map,
        ),
      );
    }
    return results;
  }

  /// 取音频流（播放器实际播放的音轨）：DASH 最高码率音轨直连；
  /// 没有 DASH 音频时回退合流 `durl`（mp4/flv）。
  @override
  Future<MediaUrl> resolveMediaUrl(
    SongResult song, {
    String? quality,
    int? cid,
  }) async {
    final realCid = cid ?? _selectedCid[song.id];
    final cacheKey = '${song.id}|${realCid ?? ''}';
    final cached = _streamCache.get(cacheKey);
    if (cached != null) return cached;
    final resolvedCid = await _resolveCid(song, cid: realCid);
    final result = await _resolveAudioByCid(song, resolvedCid);
    _streamCache.set(cacheKey, result);
    return result;
  }

  /// 解析音频直链：优先 DASH 音频轨（码率最高者），失败/不存在时回退合流流。
  Future<MediaUrl> _resolveAudioByCid(SongResult song, int cid) async {
    try {
      final json = await _fetchPlayUrl(song, cid: cid, qn: 80, fnval: 16);
      final rawData = json['data'];
      if (rawData is Map) {
        final data = rawData.cast<String, dynamic>();
        final dash = data['dash'];
        String? rawUrl;
        var best = -1;
        if (dash is Map && dash['audio'] is List) {
          for (final a in (dash['audio'] as List).whereType<Map>()) {
            final bw = _asInt(a['bandwidth']) ?? 0;
            if (bw <= best) continue;
            final url = _asUrl(a['baseUrl'] ?? a['base_url'] ?? a['url']);
            if (url.isEmpty) continue;
            best = bw;
            rawUrl = url;
          }
        }
        if (rawUrl != null && rawUrl.isNotEmpty) {
          return MediaUrl(
            url: rawUrl,
            userAgent: _ua,
            headers: directMediaHeaders,
          );
        }
      }
    } catch (_) {
      // 落到合流流兜底。
    }

    // 回退：合流 durl（音视频一体）。播放器只取音轨，mp4/flv 均可播。
    final mp4 = await _fetchPlayUrl(song, cid: cid, qn: 80, fnval: 1);
    final d = mp4['data'];
    String? url;
    if (d is Map) {
      final durl = d['durl'];
      if (durl is List && durl.isNotEmpty && durl.first is Map) {
        final first = durl.first as Map;
        url = _asUrl(first['url']);
        if (url.isEmpty) {
          final backup = first['backup_url'];
          if (backup is List && backup.isNotEmpty) {
            url = _asUrl(backup.first);
          }
        }
      }
    }
    if (url == null || url.isEmpty) {
      throw SourceException(sourceId, '该视频没有可用的音频流');
    }
    return MediaUrl(url: url, userAgent: _ua, headers: directMediaHeaders);
  }

  /// 记住 view/play 响应中的 aid、cid，供评论/弹幕/选集复用。
  void _rememberIds(SongResult song, Map<String, dynamic> data) {
    final cid = _asInt(data['cid']);
    if (cid != null) _cidCache[song.id] = cid;
    final aid = _asInt(data['aid']);
    if (aid != null) _aidCache[song.id] = aid;
  }

  /// 取（并缓存）视频 cid：优先显式传入 / 选集中记住的 cid，否则查 view。
  Future<int> _resolveCid(SongResult song, {int? cid}) async {
    final known = cid ?? _selectedCid[song.id] ?? _cidCache[song.id];
    if (known != null) return known;
    final info = await videoInfo(song);
    final resolved = _asInt(info['cid']);
    if (resolved == null) {
      throw SourceException(sourceId, '拿不到视频 cid');
    }
    _cidCache[song.id] = resolved;
    return resolved;
  }

  // ---------------------------------------------------------------------------
  // 视频：一次解析同时拿画质 + 地址（带缓存/在途合并）
  // ---------------------------------------------------------------------------

  /// B站 playurl 直连（带缓存）。
  ///
  /// - `fnval=1`：合流 mp4/flv（`durl`）+ 实际可用的 `accept_quality`；
  /// - `fnval=16`：DASH（音频轨 / 视频轨）。
  Future<Map<String, dynamic>> _fetchPlayUrl(
    SongResult song, {
    required int cid,
    required int qn,
    required int fnval,
  }) async {
    final key = '${song.id}|$cid|$qn|$fnval';
    final cached = _playUrlCache.get(key);
    if (cached != null) return cached;
    final url =
        'https://api.bilibili.com/x/player/playurl'
        '?bvid=${Uri.encodeQueryComponent(song.id)}'
        '&cid=$cid&qn=$qn&fnval=$fnval&fnver=0&fourk=1';
    final json = await _getBiliJson(url);
    final code = _asInt(json['code']) ?? -1;
    if (code != 0) {
      throw SourceException(
        sourceId,
        '播放地址解析失败（$code：${json['message'] ?? '请求被拒绝'}）',
      );
    }
    _playUrlCache.set(key, json);
    return json;
  }

  static String _qualityLabelFor(int? qn) => switch (qn) {
    127 => '8K',
    126 => '杜比视界',
    125 => 'HDR',
    120 => '4K',
    116 => '1080P60',
    112 => '1080P+',
    80 => '1080P',
    74 => '720P60',
    64 => '720P',
    32 => '480P',
    16 => '360P',
    _ => qn == null ? '清晰度' : '${qn}P',
  };

  List<Map<String, dynamic>> _qualitiesFromPlayUrl(
    Map<String, dynamic> data,
  ) {
    final aq = data['accept_quality'];
    final ad = data['accept_description'];
    final result = <Map<String, dynamic>>[];
    if (aq is List) {
      for (var i = 0; i < aq.length; i++) {
        final q = _asInt(aq[i]);
        if (q == null) continue;
        final label = ad is List && i < ad.length
            ? ad[i].toString()
            : _qualityLabelFor(q);
        result.add({'quality': q, 'label': label});
      }
    }
    final cur = _asInt(data['quality']);
    if (result.isEmpty && cur != null) {
      result.add({'quality': cur, 'label': _qualityLabelFor(cur)});
    }
    return result;
  }

  /// 一次解析：返回画质列表 + 视频源（缓存与 [qualities] 共用）。
  ///
  /// 打开播放页时调用一次即可同时完成「取清晰度」与「预热视频地址」；
  /// 点击播放视频时再用相同 (qn, cid) 调用会直接命中缓存，不再等待解析。
  Future<BilibiliPlayData> playData(
    SongResult song, {
    int? qn,
    int? cid,
  }) async {
    final requested = qn ?? 80;
    final realCid = await _resolveCid(song, cid: cid);
    final key = '${song.id}|$realCid|$requested';
    final cached = _playCache.get(key);
    if (cached != null) return cached;
    final inflight = _playInflight[key];
    if (inflight != null) return inflight;
    final future = () async {
      try {
        final info = await videoInfo(song);
        final data = await _buildPlayData(
          song,
          info: info,
          cid: realCid,
          qn: requested,
        );
        _playCache.set(key, data);
        return data;
      } finally {
        _playInflight.remove(key);
      }
    }();
    _playInflight[key] = future;
    return future;
  }

  Future<BilibiliPlayData> _buildPlayData(
    SongResult song, {
    required Map<String, dynamic> info,
    required int cid,
    required int qn,
  }) async {
    final json = await _fetchPlayUrl(song, cid: cid, qn: qn, fnval: 1);
    final raw = json['data'];
    if (raw is! Map) {
      throw SourceException(sourceId, '未返回播放信息');
    }
    final data = raw.cast<String, dynamic>();
    final qualities = _qualitiesFromPlayUrl(data);
    final actualQn = _asInt(data['quality']);

    // 合流流（音视频一体）：主地址 + backup_url 备用线路。
    final candidates = <String>[];
    String? combinedUrl;
    final durl = data['durl'];
    if (durl is List && durl.isNotEmpty && durl.first is Map) {
      final first = durl.first as Map;
      final main = _asUrl(first['url']);
      if (main.isNotEmpty) {
        combinedUrl = main;
        candidates.add(main);
      }
      final backup = first['backup_url'];
      if (backup is List) {
        for (final b in backup) {
          final u = _asUrl(b);
          if (u.isNotEmpty && !candidates.contains(u)) candidates.add(u);
        }
      }
    }

    // 极少数视频不提供合流流：退回 DASH 视频轨（无声，UI 会提示）。
    String? bestVideoUrl;
    String? bestVideoLabel;
    if (combinedUrl == null || combinedUrl.isEmpty) {
      try {
        final dashJson = await _fetchPlayUrl(
          song,
          cid: cid,
          qn: qn,
          fnval: 16,
        );
        final dashData = dashJson['data'];
        if (dashData is Map) {
          final dash = dashData['dash'];
          if (dash is Map) {
            final videos = dash['video'];
            if (videos is List) {
              Map<String, dynamic>? best;
              var bestBw = -1;
              for (final v in videos.whereType<Map>()) {
                final bw = _asInt(v['bandwidth']) ?? 0;
                if (bw <= bestBw) continue;
                final url = _asUrl(v['baseUrl'] ?? v['base_url']);
                if (url.isEmpty) continue;
                bestBw = bw;
                best = v.cast<String, dynamic>();
              }
              if (best != null) {
                final url = _asUrl(best['baseUrl'] ?? best['base_url']);
                if (url.isNotEmpty) {
                  bestVideoUrl = url;
                  bestVideoLabel = _qualityLabelFor(_asInt(best['id']));
                }
              }
            }
          }
        }
      } catch (_) {
        // 兜底解析失败不覆盖主错误。
      }
    }

    String? combinedLabel;
    for (final q in qualities) {
      if (_asInt(q['quality']) == actualQn) {
        combinedLabel = q['label']?.toString();
        break;
      }
    }

    final owner = info['owner'];
    final duration = _asInt(info['duration']);
    return BilibiliPlayData(
      qualities: qualities,
      combinedUrl: combinedUrl,
      combinedLabel: combinedLabel ?? _qualityLabelFor(actualQn),
      combinedQuality: actualQn,
      bestVideoUrl: bestVideoUrl,
      bestVideoLabel: bestVideoLabel,
      alternativeUrls: candidates,
      cid: cid,
      aid: _asInt(info['aid']),
      title: info['title']?.toString(),
      ownerName: owner is Map ? owner['name']?.toString() : null,
      duration: duration == null ? null : Duration(seconds: duration),
    );
  }

  /// 可用画质列表（来自 playurl 的 `accept_quality`）。
  Future<List<Map<String, dynamic>>> qualities(SongResult song) async {
    final data = await playData(song, qn: 80);
    return data.qualities;
  }

  /// 取视频合流地址（音视频一体，供视频播放页使用）。
  ///
  /// 优先 `combined`（合流 mp4），没有则退回 DASH 视频轨（无音轨）。
  Future<MediaUrl> resolveVideoUrl(SongResult song, {int? qn, int? cid}) async {
    final info = await playData(song, qn: qn, cid: cid);
    final rawUrl = info.mediaRawUrl;
    if (rawUrl == null || rawUrl.isEmpty) {
      throw SourceException(sourceId, '该视频没有可用的视频流');
    }
    return MediaUrl(url: rawUrl, userAgent: _ua, headers: directMediaHeaders);
  }

  /// 视频播放候选线路：主地址 + `backup_url` 备用线路（同一份解析结果），
  /// 初始化失败时调用方按顺序尝试下一个。
  Future<List<MediaUrl>> resolveVideoSources(
    SongResult song, {
    int? qn,
    int? cid,
  }) async {
    final info = await playData(song, qn: qn, cid: cid);
    final urls = <String>[];
    void add(String? u) {
      if (u == null || u.isEmpty || urls.contains(u)) return;
      urls.add(u);
    }

    add(info.combinedUrl);
    info.alternativeUrls.forEach(add);
    add(info.bestVideoUrl);
    if (urls.isEmpty) {
      throw SourceException(sourceId, '该视频没有可用的视频流');
    }
    final headers = directMediaHeaders;
    return [
      for (final u in urls)
        MediaUrl(url: u, userAgent: _ua, headers: headers),
    ];
  }

  // ---------------------------------------------------------------------------
  // 视频信息 / 评论 / 弹幕 / 音频轨道（全部直连 B站官方接口）
  // ---------------------------------------------------------------------------

  /// 视频信息（含分 P / 选集 / 标题 / UP 主 / aid / cid）：直连 view 接口。
  Future<Map<String, dynamic>> videoInfo(SongResult song) {
    final cached = _viewCache.get(song.id);
    if (cached != null) return Future.value(cached);
    final inflight = _viewInflight[song.id];
    if (inflight != null) return inflight;
    final future = () async {
      try {
        final json = await _getBiliJson(
          'https://api.bilibili.com/x/web-interface/view'
          '?bvid=${Uri.encodeQueryComponent(song.id)}',
        );
        if (_isBiliError(json)) {
          throw SourceException(
            sourceId,
            '视频信息获取失败（${_asInt(json['code'])}：${json['message'] ?? ''}）',
          );
        }
        final data = json['data'];
        final map = data is Map
            ? data.cast<String, dynamic>()
            : <String, dynamic>{};
        if (map.isEmpty) {
          throw SourceException(sourceId, '视频不存在或已下架');
        }
        _viewCache.set(song.id, map);
        _rememberIds(song, map);
        return map;
      } finally {
        _viewInflight.remove(song.id);
      }
    }();
    _viewInflight[song.id] = future;
    return future;
  }

  /// B站视频评论一页（供播放页评论区分页加载）。
  ///
  /// 直连 `/x/v2/reply`（`sort=2` 按热度）。匿名访问只返回 3 条热评且
  /// `page.count` 仍是总数，所以按实际返回条数判断 `hasMore`，拿不全时
  /// 置 `limited` 让 UI 提示「仅显示部分热评」。
  Future<BiliCommentPage> commentsPage(
    SongResult song, {
    int page = 1,
    int pageSize = 20,
    int? aid,
  }) async {
    var realAid = aid ?? _aidCache[song.id];
    if (realAid == null) {
      final info = await videoInfo(song);
      realAid = _asInt(info['aid']);
      if (realAid != null) _aidCache[song.id] = realAid;
    }
    if (realAid == null) {
      throw SourceException(sourceId, '拿不到视频 avid，无法加载评论');
    }
    final json = await _getBiliJson(
      'https://api.bilibili.com/x/v2/reply?type=1&oid=$realAid'
      '&pn=$page&ps=$pageSize&sort=2',
    );
    final code = _asInt(json['code']) ?? 0;
    if (code != 0) {
      final msg = json['message']?.toString() ?? '未知错误';
      throw SourceException(sourceId, '评论接口返回 $code：$msg');
    }
    final data = json['data'];
    if (data is! Map) {
      return BiliCommentPage(items: const [], page: page, hasMore: false);
    }
    final pageInfo = data['page'];
    final count = pageInfo is Map ? _asInt(pageInfo['count']) : null;
    final rawReplies = data['replies'];
    final items = <Map<String, dynamic>>[];
    final seen = <String>{};
    void addReply(Object? raw) {
      if (raw is! Map) return;
      final map = raw.cast<String, dynamic>();
      final id = '${map['rpid'] ?? map['rpid_str'] ?? ''}';
      if (id.isNotEmpty && !seen.add(id)) return;
      items.add(map);
    }

    if (page == 1) {
      // 置顶评论：旧版在 data.top，新版在 data.top_replies（可能为 null）。
      addReply(data['top']);
      final tops = data['top_replies'];
      if (tops is List) tops.forEach(addReply);
    }
    if (rawReplies is List) rawReplies.forEach(addReply);
    // 只有返回满一页才认为「可能还有下一页」；匿名只给 3 条时据此停止翻页。
    final hasMore =
        rawReplies is List &&
        rawReplies.length >= pageSize &&
        (count == null || page * pageSize < count);
    final limited =
        page == 1 && !hasMore && count != null && items.length < count;
    return BiliCommentPage(
      items: items,
      page: page,
      hasMore: hasMore,
      limited: limited,
      total: count,
    );
  }

  /// 兼容旧调用：只返回评论列表。
  Future<List<Map<String, dynamic>>> comments(
    SongResult song, {
    int page = 1,
  }) async {
    final result = await commentsPage(song, page: page);
    return result.items;
  }

  /// 弹幕列表（时间秒 + 文本 + 类型/颜色，供 canvas_danmaku 绘制）。
  ///
  /// 直连 `/x/v1/dm/list.so` 解析 `<d p="时间,模式,字号,颜色,...">文本</d>`。
  Future<List<BiliDanmakuItem>> danmaku(SongResult song, {int? cid}) async {
    final key = '${song.id}|${cid ?? ''}';
    final cached = _danmakuCache.get(key);
    if (cached != null) return cached;
    final realCid = await _resolveCid(song, cid: cid);
    final xml = await _getBiliText(
      'https://api.bilibili.com/x/v1/dm/list.so?oid=$realCid',
    );
    final result = _parseDanmakuXml(xml);
    _danmakuCache.set(key, result);
    return result;
  }

  /// 解析弹幕 XML；先按时间排序，剔除空文本与代码/高级弹幕（mode 7/8）。
  static List<BiliDanmakuItem> _parseDanmakuXml(String xml) {
    if (!xml.contains('<i>') && !xml.contains('<d ') && !xml.contains('<d>')) {
      // 被风控/离线页返回 HTML 时不能当成「没有弹幕」。
      throw SourceException(SourceId.bilibili, '弹幕接口返回异常');
    }
    final result = <BiliDanmakuItem>[];
    try {
      final doc = XmlDocument.parse(xml);
      for (final node in doc.findAllElements('d')) {
        final p = node.getAttribute('p');
        if (p == null) continue;
        final parts = p.split(',');
        final time = double.tryParse(parts.isNotEmpty ? parts[0] : '');
        if (time == null) continue;
        final mode = parts.length > 1 ? int.tryParse(parts[1]) ?? 1 : 1;
        if (mode == 7 || mode == 8) continue;
        final fontSize = parts.length > 2
            ? double.tryParse(parts[2]) ?? 25
            : 25.0;
        final color = parts.length > 3
            ? int.tryParse(parts[3]) ?? 0xFFFFFF
            : 0xFFFFFF;
        final text = node.innerText.trim();
        if (text.isEmpty) continue;
        result.add(
          BiliDanmakuItem(
            time: time,
            text: text,
            mode: mode,
            color: color,
            fontSize: fontSize,
          ),
        );
      }
    } on SourceException {
      rethrow;
    } catch (_) {
      throw SourceException(SourceId.bilibili, '弹幕数据解析失败');
    }
    result.sort((a, b) => a.time.compareTo(b.time));
    return result;
  }

  /// 可选音频轨道（用于下载时选音质）：直连 DASH `dash.audio`。
  Future<List<Map<String, dynamic>>> audioOptions(SongResult song) async {
    final cid = await _resolveCid(song);
    final json = await _fetchPlayUrl(song, cid: cid, qn: 80, fnval: 16);
    final rawData = json['data'];
    if (rawData is! Map) return const [];
    final dash = rawData['dash'];
    if (dash is! Map) return const [];
    final audios = dash['audio'];
    if (audios is! List) return const [];
    final list = <Map<String, dynamic>>[];
    for (final a in audios.whereType<Map>()) {
      final url = _asUrl(a['baseUrl'] ?? a['base_url'] ?? a['url']);
      if (url.isEmpty) continue;
      final id = _asInt(a['id']) ?? 0;
      final codecs = (a['codecs'] ?? '').toString().toLowerCase();
      final mime = (a['mimeType'] ?? '').toString();
      final isFlac = codecs.contains('flac') || mime.contains('flac');
      list.add(<String, dynamic>{
        'id': id,
        'label': _audioTrackLabel(id, codecs),
        'bandwidth': _asInt(a['bandwidth']) ?? 0,
        'url': url,
        'kind': isFlac ? 'flac' : 'aac',
        'mime': mime,
      });
    }
    list.sort(
      (a, b) => (b['bandwidth'] as int).compareTo(a['bandwidth'] as int),
    );
    return list;
  }

  static String _audioTrackLabel(int id, String codecs) {
    if (codecs.contains('flac')) return 'Hi-Res 无损';
    return switch (id) {
      30250 => '杜比全景声',
      30280 => '192K',
      30232 => '132K',
      30216 => '64K',
      _ => '音频',
    };
  }

  /// 下载选中的音频轨道到 [targetPath]（直连 CDN，带 Referer/UA）。
  Future<void> downloadAudio(
    SongResult song,
    Map<String, dynamic> option,
    String targetPath, {
    void Function(int received, int total)? onProgress,
  }) async {
    final raw = (option['url'] ?? '').toString();
    if (raw.isEmpty) throw SourceException(sourceId, '该音轨没有下载地址');
    final req = await _client
        .getUrl(Uri.parse(raw))
        .timeout(const Duration(seconds: 10));
    directMediaHeaders.forEach(req.headers.set);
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

/// 一次 playurl 解析结果：画质列表 + 合流地址 + 视频元信息。
///
/// 播放页打开时取一次即可同时完成「清晰度列表」「视频地址预热」「cid/aid 缓存」。
class BilibiliPlayData {
  const BilibiliPlayData({
    this.qualities = const [],
    this.combinedUrl,
    this.combinedLabel,
    this.combinedQuality,
    this.bestVideoUrl,
    this.bestVideoLabel,
    this.alternativeUrls = const [],
    this.cid,
    this.aid,
    this.title,
    this.ownerName,
    this.duration,
  });

  /// 可选清晰度（`quality` + `label`）。
  final List<Map<String, dynamic>> qualities;

  /// 音视频合流地址（mp4/flv，可直接播放）。
  final String? combinedUrl;
  final String? combinedLabel;
  final int? combinedQuality;

  /// DASH 视频轨（无音轨，仅在缺少合流流时兜底）。
  final String? bestVideoUrl;
  final String? bestVideoLabel;

  /// 合流流的备用线路（B 站 `backup_url`），直连主地址失败时按序切换。
  final List<String> alternativeUrls;

  /// 默认分 P 的 cid / 视频 avid / 标题 / UP 主 / 时长。
  final int? cid;
  final int? aid;
  final String? title;
  final String? ownerName;
  final Duration? duration;

  /// 优先合流流，其次 DASH 视频轨。
  String? get mediaRawUrl => (combinedUrl != null && combinedUrl!.isNotEmpty)
      ? combinedUrl
      : bestVideoUrl;

  /// 实际拿到的清晰度文案（用于提示用户，避免“选了 4K 实际 720P”说不清）。
  String? get actualQualityLabel => combinedLabel ?? bestVideoLabel;

  bool get hasVideo => mediaRawUrl != null;

  /// 是否有音视频合流流；false 时只能退回 DASH 视频轨（无声），需要提示用户。
  bool get hasCombined => combinedUrl != null && combinedUrl!.isNotEmpty;
}

/// 一条 B站弹幕（已剔除高级/代码弹幕）。
class BiliDanmakuItem {
  const BiliDanmakuItem({
    required this.time,
    required this.text,
    this.mode = 1,
    this.color = 0xFFFFFF,
    this.fontSize = 25,
  });

  /// 相对视频开头的出现时间（秒）。
  final double time;
  final String text;

  /// B站弹幕模式：1/2/3 滚动，4 底部，5 顶部，6 逆向滚动。
  final int mode;

  /// RGB 颜色（如 0xFFFFFF）。
  final int color;

  /// B站原始字号（25 为默认）。
  final double fontSize;
}

/// 评论一页结果。
class BiliCommentPage {
  const BiliCommentPage({
    required this.items,
    required this.page,
    required this.hasMore,
    this.limited = false,
    this.total,
  });

  final List<Map<String, dynamic>> items;
  final int page;
  final bool hasMore;

  /// 匿名/接口限制导致只拿到部分评论（总数 > 实际条数），UI 展示提示而非“加载更多”。
  final bool limited;
  final int? total;
}

/// 极简 TTL 缓存；超过容量时丢弃最早写入的键，避免长时间播放无限增长。
class _TtlCache<T> {
  _TtlCache(this.ttl);

  final Duration ttl;
  final Map<String, ({T value, DateTime storedAt})> _entries = {};

  T? get(String key) {
    final entry = _entries[key];
    if (entry == null) return null;
    if (DateTime.now().difference(entry.storedAt) > ttl) {
      _entries.remove(key);
      return null;
    }
    return entry.value;
  }

  void set(String key, T value) {
    _entries[key] = (value: value, storedAt: DateTime.now());
    if (_entries.length > 64) {
      final first = _entries.keys.first;
      _entries.remove(first);
    }
  }

  void clear() => _entries.clear();
}
