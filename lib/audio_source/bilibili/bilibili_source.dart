import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:xml/xml.dart';

import '../adapter/audio_source_adapter.dart';
import '../models.dart';

/// B 站内置音源。
///
/// 走自建解析服务 `blm.wisp.uno`（备用 `78.154.103.35:14887`），
/// 服务端已处理 WBI 签名与 DASH 提取，客户端只做三件事：
/// 1. `GET /api/bili/search?keyword=` 搜索；
/// 2. `GET /api/bili/play?bvid=` 一次拿到画质列表 + 视频流；
/// 3. `GET /api/bili/proxy?url=` 或直连 CDN 取媒体。
///
/// 鉴权：请求头 `X-Access-Key`（密钥由用户在音源管理页填写）。
///
/// 性能约定（B站播放页“加载慢/切换卡”的修复基础）：
/// - `/api/bili/play` 单次响应同时带 qualities / combined / video(cid, aid)，
///   这里按 `bvid|qn|cid` 做短 TTL 缓存与在途请求合并：打开播放页取画质时
///   就把默认画质的视频地址一并缓存，用户点“播放视频”时不再二次解析；
/// - 视频信息（view）与评论直连 B站接口（带 UA/Referer），失败才回退服务端代理，
///   避免每次都绕一圈慢代理；
/// - 评论/弹幕不再手工解压 gzip：Dart HttpClient 默认 autoUncompress 已解压，
///   旧实现再次 gzip.decode 会抛 FormatException 并被静默吞掉（评论/弹幕为空）。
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

  // ---------------------------------------------------------------------------
  // 共享缓存：所有 BilibiliSource 实例共用，切页/重进/下载都受益。
  // 静态缓存是纯性能优化，不会改变接口语义；TTL 到期自动回源。
  // ---------------------------------------------------------------------------

  /// `/api/bili/play` 原始 data，key = `bvid|qn|cid`。
  static final _playCache = _TtlCache<Map<String, dynamic>>(
    const Duration(minutes: 2),
  );
  static final _playInflight = <String, Future<Map<String, dynamic>>>{};

  /// view 接口（分P/标题），key = bvid。
  static final _viewCache = _TtlCache<Map<String, dynamic>>(
    const Duration(minutes: 10),
  );
  static final _viewInflight = <String, Future<Map<String, dynamic>>>{};

  /// 弹幕，key = `bvid|cid`。
  static final _danmakuCache = _TtlCache<List<BiliDanmakuItem>>(
    const Duration(minutes: 30),
  );

  /// 音频流解析结果，key = `bvid|cid`（切回同一首时少等一次 `/stream`）。
  static final _streamCache = _TtlCache<MediaUrl>(const Duration(minutes: 2));

  /// 选集 cid 感知的 playurl 原始 JSON，key = `bvid|cid|qn|fnval`。
  static final _playUrlCache = _TtlCache<Map<String, dynamic>>(
    const Duration(minutes: 2),
  );

  /// 选集切换后的当前 cid（按 bvid）；供播放器重试/重解析时沿用。
  static final Map<String, int> _selectedCid = {};

  /// 从 play/view 响应里顺手记下 aid / cid，评论与弹幕可直接复用，省一次 view。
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
    _commentsUseProxy = false;
  }

  /// 记录/清除某视频的选集 cid（B站 /play、/stream 接口忽略 cid，
  /// 选集必须走 cid 感知的 playurl；页面切走时清掉，避免影响下次起播）。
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

  /// 把 CDN 直链包成服务端代理 URL。
  ///
  /// B站 CDN 对缺 `Origin`/`Referer` 的请求返回 403，且直链可能 302 到其它域名。
  /// 正常情况下客户端直连 CDN（带 [directMediaHeaders]，首字节实测比代理快数倍），
  /// 直连失败时回退到这里（实测 206 video/mp4）。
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
    // 媒体流不做压缩，避免 autoUncompress=false 时下载到压缩后的字节。
    'Accept-Encoding': 'identity',
  };

  /// 直连 B站 CDN 需要的请求头（缺 Referer/Origin 会 403）。
  Map<String, String> get directMediaHeaders => {
    'User-Agent': _ua,
    'Referer': 'https://www.bilibili.com/',
    'Origin': 'https://www.bilibili.com',
    'Accept-Encoding': 'identity',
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
        final body = await _readResponseText(resp);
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
    final extra =
        '${searchOrder.isEmpty ? '' : '&order=$searchOrder'}'
        '${searchDuration.isEmpty ? '' : '&duration=$searchDuration'}';
    final json = await _getJson(
      '/api/bili/search?keyword=${Uri.encodeQueryComponent(keyword)}'
      '&page=$page$extra',
    );
    final data = json['data'];
    if (data is! List) return const [];
    return data
        .whereType<Map>()
        .map((e) {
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
            coverUrl: (e['cover'] ?? '').toString().replaceFirst(
              'http://',
              'https://',
            ),
            duration: _parseDuration(e['duration']),
            isVideo: true,
            upName: (e['author'] ?? '').toString(),
            playCount: int.tryParse('${e['play'] ?? 0}'),
            raw: e,
          );
        })
        .where((s) => s.id.isNotEmpty)
        .toList();
  }

  /// 取音频流（播放器实际播放的音轨）。
  ///
  /// 走 `/api/bili/stream`（返回 `url` + `audios[]`，与参考站点一致），
  /// 拿到直链后包成 `/api/bili/proxy?url=&type=audio&key=` 再交给播放器。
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
    if (realCid != null) {
      final result = await _resolveAudioByCid(song, realCid);
      _streamCache.set(cacheKey, result);
      return result;
    }
    final json = await _getJson(
      '/api/bili/stream?bvid=${Uri.encodeQueryComponent(song.id)}',
    );
    final video = json['video'];
    if (video is Map) _rememberIds(song, {'video': video});
    // 选码率最高的音轨。
    final audios = json['audios'];
    String? rawUrl;
    var kind = 'audio';
    if (audios is List && audios.isNotEmpty) {
      final sorted = audios.whereType<Map>().toList()
        ..sort(
          (a, b) => (int.tryParse('${b['bandwidth'] ?? 0}') ?? 0).compareTo(
            int.tryParse('${a['bandwidth'] ?? 0}') ?? 0,
          ),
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
    final result = MediaUrl(
      url: proxyUrl(rawUrl, type: kind),
      userAgent: _ua,
      headers: mediaHeaders,
    );
    _streamCache.set(cacheKey, result);
    return result;
  }

  /// 记住 play/view/stream 响应中的 aid、cid，供评论/弹幕/选集复用。
  void _rememberIds(SongResult song, Map<String, dynamic> data) {
    final video = data['video'];
    if (video is Map) {
      final cid = _asInt(video['cid']);
      if (cid != null) _cidCache[song.id] = cid;
      final stat = video['stat'];
      if (stat is Map) {
        final aid = _asInt(stat['aid']) ?? _asInt(stat['avid']);
        if (aid != null) _aidCache[song.id] = aid;
      }
    }
    final cid = _asInt(data['cid']);
    if (cid != null) _cidCache[song.id] = cid;
    final aid = _asInt(data['aid']);
    if (aid != null) _aidCache[song.id] = aid;
  }

  // ---------------------------------------------------------------------------
  // 视频：一次解析同时拿画质 + 地址（带缓存/在途合并）
  // ---------------------------------------------------------------------------

  /// `/api/bili/play` 原始 data；同 key 并发调用共享同一个请求。
  Future<Map<String, dynamic>> _playRaw(SongResult song, {int? qn, int? cid}) {
    final key = '${song.id}|${qn ?? 120}|${cid ?? ''}';
    final cached = _playCache.get(key);
    if (cached != null) return Future.value(cached);
    final inflight = _playInflight[key];
    if (inflight != null) return inflight;
    final future = () async {
      try {
        final json = await _getJson(
          '/api/bili/play?bvid=${Uri.encodeQueryComponent(song.id)}'
          '&qn=${qn ?? 120}${cid == null ? '' : '&cid=$cid'}',
        );
        final data = json['data'];
        if (data is! Map) {
          throw SourceException(sourceId, '未返回播放信息');
        }
        final casted = data.cast<String, dynamic>();
        _playCache.set(key, casted);
        _rememberIds(song, casted);
        return casted;
      } finally {
        _playInflight.remove(key);
      }
    }();
    _playInflight[key] = future;
    return future;
  }

  BilibiliPlayData _parsePlay(Map<String, dynamic> data) {
    final rawQualities = data['qualities'];
    final qualities = rawQualities is List
        ? rawQualities
              .whereType<Map>()
              .map((e) => e.cast<String, dynamic>())
              .toList()
        : const <Map<String, dynamic>>[];
    final combined = data['combined'];
    final dash = data['dash'];
    String? combinedUrl;
    String? combinedLabel;
    int? combinedQuality;
    if (combined is Map) {
      combinedUrl = combined['url']?.toString();
      combinedLabel = combined['label']?.toString();
      combinedQuality = _asInt(combined['quality']);
    }
    String? dashUrl;
    String? dashLabel;
    if (dash is Map) {
      final best = dash['bestVideo'];
      if (best is Map) {
        dashUrl = best['url']?.toString();
        dashLabel = best['label']?.toString();
      }
    }
    final video = data['video'];
    int? cid;
    int? aid;
    String? title;
    String? ownerName;
    int? duration;
    if (video is Map) {
      cid = _asInt(video['cid']);
      title = video['title']?.toString();
      duration = _asInt(video['duration']);
      final owner = video['owner'];
      if (owner is Map) ownerName = owner['name']?.toString();
      final stat = video['stat'];
      if (stat is Map) {
        aid = _asInt(stat['aid']) ?? _asInt(stat['avid']);
      }
    }
    cid ??= _asInt(data['cid']);
    aid ??= _asInt(data['aid']);
    return BilibiliPlayData(
      qualities: qualities,
      combinedUrl: combinedUrl,
      combinedLabel: combinedLabel,
      combinedQuality: combinedQuality,
      bestVideoUrl: dashUrl,
      bestVideoLabel: dashLabel,
      cid: cid,
      aid: aid,
      title: title,
      ownerName: ownerName,
      duration: duration == null ? null : Duration(seconds: duration),
    );
  }

  /// 一次解析：返回画质列表 + 视频源（默认 qn=120，与 [qualities] 共用缓存）。
  ///
  /// 打开播放页时调用一次即可同时完成「取清晰度」与「预热视频地址」；
  /// 点击播放视频时再用相同 (qn, cid) 调用会直接命中缓存，不再等 1~3 秒解析。
  Future<BilibiliPlayData> playData(
    SongResult song, {
    int? qn,
    int? cid,
  }) async {
    if (cid != null) return _cidPlayData(song, cid: cid, qn: qn);
    final data = await _playRaw(song, qn: qn, cid: cid);
    return _parsePlay(data);
  }

  /// 选集用：cid 感知的 playurl 解析（服务端 /play、/stream 会忽略 cid，
  /// 永远返回第一 P，正是「切选集仍播第一集」的根因）。
  Future<Map<String, dynamic>> _fetchPlayUrl(
    SongResult song, {
    required int cid,
    required int qn,
    required int fnval,
  }) async {
    final key = '${song.id}|$cid|$qn|$fnval';
    final cached = _playUrlCache.get(key);
    if (cached != null) return cached;
    final target =
        'https://api.bilibili.com/x/player/playurl?bvid=${Uri.encodeQueryComponent(song.id)}'
        '&cid=$cid&qn=$qn&fnval=$fnval&fourk=1';
    Map<String, dynamic> json;
    try {
      json = await _getBiliJsonViaProxy(target);
      final code = _asInt(json['code']) ?? -1;
      if (code != 0) {
        throw SourceException(sourceId, '选集解析失败（$code）');
      }
    } catch (e) {
      // 代理失败再试直连（部分网络下直连可用）。
      json = await _getBiliJson(target);
      final code = _asInt(json['code']) ?? -1;
      if (code != 0) {
        throw SourceException(
          sourceId,
          '选集解析失败（$code）：${json['message'] ?? e}',
        );
      }
    }
    _playUrlCache.set(key, json);
    return json;
  }

  List<Map<String, dynamic>> _qualitiesFromPlayUrl(Map<String, dynamic> data) {
    final aq = data['accept_quality'];
    final ad = data['accept_description'];
    final result = <Map<String, dynamic>>[];
    if (aq is List) {
      for (var i = 0; i < aq.length; i++) {
        final q = _asInt(aq[i]);
        if (q == null) continue;
        final label = ad is List && i < ad.length ? ad[i].toString() : '$q';
        result.add({'quality': q, 'label': label});
      }
    }
    final cur = _asInt(data['quality']);
    if (result.isEmpty && cur != null) {
      result.add({'quality': cur, 'label': '$cur'});
    }
    return result;
  }

  Future<BilibiliPlayData> _cidPlayData(
    SongResult song, {
    required int cid,
    int? qn,
  }) async {
    final requested = qn ?? 80;
    // fnval=1：返回音视频合流 mp4（video_player 可直接播放，且 cid 正确）。
    final json = await _fetchPlayUrl(song, cid: cid, qn: requested, fnval: 1);
    final raw = json['data'];
    if (raw is! Map) {
      throw SourceException(sourceId, '该选集未返回播放信息');
    }
    final data = raw.cast<String, dynamic>();
    final qualities = _qualitiesFromPlayUrl(data);
    String? url;
    final durl = data['durl'];
    if (durl is List && durl.isNotEmpty && durl.first is Map) {
      final first = durl.first as Map;
      url = (first['url'] ?? '').toString();
    }
    if (url == null || url.isEmpty) {
      throw SourceException(sourceId, '该选集没有可用的视频流');
    }
    final quality = _asInt(data['quality']);
    String? label;
    for (final q in qualities) {
      if (_asInt(q['quality']) == quality) label = q['label']?.toString();
    }
    final info = await videoInfo(song);
    return BilibiliPlayData(
      qualities: qualities,
      combinedUrl: url,
      combinedLabel: label ?? (quality == null ? null : '$quality'),
      combinedQuality: quality,
      cid: cid,
      aid: _asInt(info['aid']),
      title: info['title']?.toString(),
      ownerName: info['owner'] is Map
          ? (info['owner'] as Map)['name']?.toString()
          : null,
      duration: _asInt(info['duration']) == null
          ? null
          : Duration(seconds: _asInt(info['duration'])!),
    );
  }

  /// cid 感知的音频解析：playurl 的 DASH 音频轨（或 durl mp4 兜底），
  /// 包装为服务端代理地址，供 just_audio 播放。
  Future<MediaUrl> _resolveAudioByCid(SongResult song, int cid) async {
    final json = await _fetchPlayUrl(song, cid: cid, qn: 80, fnval: 16);
    final rawData = json['data'];
    if (rawData is! Map) {
      throw SourceException(sourceId, '该选集未返回音频信息');
    }
    final data = rawData.cast<String, dynamic>();
    String? rawUrl;
    var kind = 'audio';
    var best = -1;
    final dash = data['dash'];
    if (dash is Map && dash['audio'] is List) {
      for (final a in (dash['audio'] as List).whereType<Map>()) {
        final bw = _asInt(a['bandwidth']) ?? 0;
        if (bw <= best) continue;
        final url = (a['baseUrl'] ?? a['base_url'] ?? a['url'] ?? '')
            .toString();
        if (url.isEmpty) continue;
        best = bw;
        rawUrl = url;
        final codecs = (a['codecs'] ?? '').toString().toLowerCase();
        if (codecs.contains('flac')) kind = 'flac';
      }
    }
    if (rawUrl == null || rawUrl.isEmpty) {
      // 极少数视频没有 DASH 音频：退回合流 mp4 的 URL 作为音频源。
      final mp4 = await _fetchPlayUrl(song, cid: cid, qn: 80, fnval: 1);
      final d = mp4['data'];
      if (d is Map) {
        final durl = d['durl'];
        if (durl is List && durl.isNotEmpty && durl.first is Map) {
          rawUrl = ((durl.first as Map)['url'] ?? '').toString();
        }
      }
    }
    if (rawUrl == null || rawUrl.isEmpty) {
      throw SourceException(sourceId, '该选集没有可用的音频流');
    }
    return MediaUrl(
      url: proxyUrl(rawUrl, type: kind),
      userAgent: _ua,
      headers: mediaHeaders,
    );
  }

  /// 可用画质列表（来自 /api/bili/play 的 qualities）。
  Future<List<Map<String, dynamic>>> qualities(SongResult song) async {
    final data = await _playRaw(song, qn: 120);
    return _parsePlay(data).qualities;
  }

  /// 取视频合流地址（音视频一体，供视频播放页使用）。
  ///
  /// 优先 `combined`（mp4 合流），没有则退回 `dash.bestVideo`（无音轨）。
  /// 默认返回服务端代理地址；播放页请用 [resolveVideoSources] 以获得
  /// 「直连优先 + 代理兜底」的候选列表。
  Future<MediaUrl> resolveVideoUrl(SongResult song, {int? qn, int? cid}) async {
    final info = await playData(song, qn: qn, cid: cid);
    final rawUrl = info.mediaRawUrl;
    if (rawUrl == null || rawUrl.isEmpty) {
      throw SourceException(sourceId, '该视频没有可用的视频流');
    }
    return MediaUrl(
      url: proxyUrl(rawUrl, type: 'video'),
      userAgent: _ua,
      headers: mediaHeaders,
    );
  }

  /// 视频播放候选线路：直连 CDN 优先（带 Referer/Origin，通常快数倍），
  /// 直连初始化失败时调用方再尝试第二个（服务端代理）。
  ///
  /// 顺序即优先级；两端 URL 来自同一次 `/api/bili/play` 解析。
  Future<List<MediaUrl>> resolveVideoSources(
    SongResult song, {
    int? qn,
    int? cid,
  }) async {
    final info = await playData(song, qn: qn, cid: cid);
    final rawUrl = info.mediaRawUrl;
    if (rawUrl == null || rawUrl.isEmpty) {
      throw SourceException(sourceId, '该视频没有可用的视频流');
    }
    return [
      MediaUrl(url: rawUrl, userAgent: _ua, headers: directMediaHeaders),
      MediaUrl(
        url: proxyUrl(rawUrl, type: 'video'),
        userAgent: _ua,
        headers: mediaHeaders,
      ),
    ];
  }

  // ---------------------------------------------------------------------------
  // B站原生接口：直连优先、代理兜底
  // ---------------------------------------------------------------------------

  /// 带 UA/Referer 的 B站 JSON 请求（直连，按 content-encoding 解码）。
  ///
  /// 旧实现：手动 `Accept-Encoding: gzip, deflate` + autoUncompress 已解压后
  /// 再 `gzip.decode(bytes)` → FormatException 被上层 catch 吞掉，评论/弹幕
  /// 恒为空。现在统一走 [_readResponseText]（见构造函数注释）。
  Future<Map<String, dynamic>> _getBiliJson(String url) async {
    final req = await _client
        .getUrl(Uri.parse(url))
        .timeout(const Duration(seconds: 8));
    req.headers
      ..set('User-Agent', _ua)
      ..set('Referer', 'https://www.bilibili.com')
      ..set('Accept-Encoding', 'identity');
    final resp = await req.close().timeout(const Duration(seconds: 10));
    final body = await _readResponseText(
      resp,
    ).timeout(const Duration(seconds: 12));
    final decoded = jsonDecode(body);
    return decoded is Map
        ? decoded.cast<String, dynamic>()
        : <String, dynamic>{};
  }

  /// 带 UA/Referer 的 B站纯文本/XML 请求（直连）。
  ///
  /// 弹幕列表接口固定返回 raw deflate（即使请求 identity），必须由
  /// [_readResponseText] 解压后再 UTF-8 解码。
  Future<String> _getBiliText(String url) async {
    final req = await _client
        .getUrl(Uri.parse(url))
        .timeout(const Duration(seconds: 8));
    req.headers
      ..set('User-Agent', _ua)
      ..set('Referer', 'https://www.bilibili.com');
    final resp = await req.close().timeout(const Duration(seconds: 10));
    return _readResponseText(
      resp,
      allowMalformed: true,
    ).timeout(const Duration(seconds: 12));
  }

  bool _isBiliError(Map<String, dynamic> json) =>
      (_asInt(json['code']) ?? 0) != 0;

  /// 通过服务端代理取纯文本（弹幕 XML 等）；返回的不是弹幕数据就抛错，
  /// 不能把代理的离线 HTML 页当成“没有弹幕”。
  Future<String> _getBiliTextViaProxy(String target) async {
    Object? lastError;
    for (final base in const [primaryBase, fallbackBase]) {
      try {
        final req = await _client
            .getUrl(
              Uri.parse(
                '$base/api/bili/proxy?url=${Uri.encodeComponent(target)}'
                '${accessKey.isEmpty ? '' : '&key=${Uri.encodeQueryComponent(accessKey)}'}',
              ),
            )
            .timeout(const Duration(seconds: 6));
        _headers.forEach(req.headers.set);
        final resp = await req.close().timeout(const Duration(seconds: 8));
        final body = await _readResponseText(resp, allowMalformed: true);
        if (body.contains('<i>') || body.contains('<d ')) return body;
        lastError = '返回内容不是弹幕数据';
      } catch (e) {
        lastError = '$e';
      }
    }
    throw SourceException(sourceId, '弹幕加载失败：${lastError ?? '请求失败'}');
  }

  /// B站接口代理兜底（直连失败 / 被风控时走服务端）。
  Future<Map<String, dynamic>> _getBiliJsonViaProxy(String target) async {
    final json = await _getJson(
      '/api/bili/proxy?url=${Uri.encodeComponent(target)}'
      '${accessKey.isEmpty ? '' : '&key=${Uri.encodeQueryComponent(accessKey)}'}',
    );
    return json;
  }

  /// 视频信息（含分 P / 选集）：直连 B站 view，失败回退服务端代理。
  Future<Map<String, dynamic>> videoInfo(SongResult song) {
    final cached = _viewCache.get(song.id);
    if (cached != null) return Future.value(cached);
    final inflight = _viewInflight[song.id];
    if (inflight != null) return inflight;
    final future = () async {
      try {
        final target =
            'https://api.bilibili.com/x/web-interface/view?bvid=${song.id}';
        Map<String, dynamic> json;
        try {
          json = await _getBiliJson(target);
          if (_isBiliError(json)) json = await _getBiliJsonViaProxy(target);
        } catch (_) {
          json = await _getBiliJsonViaProxy(target);
        }
        final data = json['data'];
        final map = data is Map
            ? data.cast<String, dynamic>()
            : <String, dynamic>{};
        if (map.isNotEmpty) {
          _viewCache.set(song.id, map);
          _rememberIds(song, map);
        }
        return map;
      } finally {
        _viewInflight.remove(song.id);
      }
    }();
    _viewInflight[song.id] = future;
    return future;
  }

  /// 评论是否改用服务端代理：直连匿名只能拿到 3 条热评，服务端带登录态
  /// cookie 能拿到完整一页（实测 20 条/页且可翻页），一旦确认代理更全就记住。
  static bool _commentsUseProxy = false;

  /// B站视频评论一页（供播放页评论区分页加载）。
  ///
  /// 根因记录（实测，2026-12）：
  /// - 直连 `/x/v2/reply` 匿名只返回 3 条热评，且 `page.count` 仍是总数，
  ///   若用 `count > page*size` 判断“还有更多”会反复请求空页；
  /// - 服务端代理带登录态 cookie 可拿 20 条/页并正常翻页，但慢 2~3 秒。
  /// 所以：直连优先；若不足一页则改用代理拿完整列表（代理失败保留直连结果）；
  /// `hasMore` 按实际返回条数判断，拿不全时用 `limited` 提示用户“仅显示部分热评”。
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
    final target =
        'https://api.bilibili.com/x/v2/reply?type=1&oid=$realAid'
        '&pn=$page&ps=$pageSize&sort=2';
    Map<String, dynamic>? json;
    if (!_commentsUseProxy) {
      try {
        final direct = await _getBiliJson(target);
        if (!_isBiliError(direct)) json = direct;
      } catch (_) {}
    }
    if (json == null) {
      try {
        json = await _getBiliJsonViaProxy(target);
        if (!_isBiliError(json)) {
          final d = json['data'];
          final r = d is Map ? d['replies'] : null;
          if (r is List && r.isNotEmpty) _commentsUseProxy = true;
        }
      } catch (_) {
        // 之前记录过“代理可用”但代理挂了：清掉标记，退回直连（至少 3 条热评）。
        if (_commentsUseProxy) {
          _commentsUseProxy = false;
          try {
            final direct = await _getBiliJson(target);
            if (!_isBiliError(direct)) json = direct;
          } catch (_) {}
        }
        if (json == null) rethrow;
      }
    }
    // 直连匿名只给少量热评时，用带登录态的代理再取一次完整列表。
    final directData = json['data'];
    final directReplies = directData is Map ? directData['replies'] : null;
    if (page == 1 &&
        !_commentsUseProxy &&
        directReplies is List &&
        directReplies.length < pageSize) {
      try {
        final proxied = await _getBiliJsonViaProxy(target);
        final pd = proxied['data'];
        final pr = pd is Map ? pd['replies'] : null;
        if (!_isBiliError(proxied) &&
            pr is List &&
            pr.length > directReplies.length) {
          json = proxied;
          _commentsUseProxy = true;
        }
      } catch (_) {
        // 保留直连结果，下面照常展示少量热评 + limited 提示。
      }
    }
    final response = json;
    if (response == null) {
      throw SourceException(sourceId, '评论接口无响应');
    }
    final code = _asInt(response['code']) ?? 0;
    if (code != 0) {
      final msg = response['message']?.toString() ?? '未知错误';
      throw SourceException(sourceId, '评论接口返回 $code：$msg');
    }
    final data = response['data'];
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
    // 只有返回满一页才认为“可能还有下一页”；匿名只给 3 条时据此停止翻页。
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
  /// 直连 `/x/v1/dm/list.so`（返回 gzip XML，HttpClient 自动解压），
  /// 解析 `<d p="时间,模式,字号,颜色,...">文本</d>`；跳过代码/高级弹幕。
  Future<List<BiliDanmakuItem>> danmaku(SongResult song, {int? cid}) async {
    final key = '${song.id}|${cid ?? ''}';
    final cached = _danmakuCache.get(key);
    if (cached != null) return cached;
    var realCid = cid ?? _cidCache[song.id];
    if (realCid == null) {
      final info = await videoInfo(song);
      realCid = _asInt(info['cid']);
      if (realCid != null) _cidCache[song.id] = realCid;
    }
    if (realCid == null) {
      throw SourceException(sourceId, '拿不到视频 cid，无法加载弹幕');
    }
    final target = 'https://api.bilibili.com/x/v1/dm/list.so?oid=$realCid';
    String xml;
    try {
      xml = await _getBiliText(target);
      // 直连被风控时可能返回 HTML 错误页（HTTP 200），要识别并回退代理。
      if (!xml.contains('<i>') &&
          !xml.contains('<d ') &&
          !xml.contains('<d>')) {
        xml = await _getBiliTextViaProxy(target);
      }
    } catch (_) {
      // 列表接口一般直连可用；直连失败时再试服务端代理（返回非弹幕内容则报错）。
      xml = await _getBiliTextViaProxy(target);
    }
    final result = _parseDanmakuXml(xml);
    _danmakuCache.set(key, result);
    return result;
  }

  /// 解析弹幕 XML；先按时间排序，剔除空文本与代码/高级弹幕（mode 7/8）。
  static List<BiliDanmakuItem> _parseDanmakuXml(String xml) {
    if (!xml.contains('<i>') && !xml.contains('<d ') && !xml.contains('<d>')) {
      // 代理返回离线页/HTML 时不能当成“没有弹幕”。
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

  /// 可选音频轨道（用于下载时选音质）。
  Future<List<Map<String, dynamic>>> audioOptions(SongResult song) async {
    final json = await _getJson(
      '/api/bili/stream?bvid=${Uri.encodeQueryComponent(song.id)}',
    );
    final video = json['video'];
    if (video is Map) _rememberIds(song, {'video': video});
    final audios = json['audios'];
    if (audios is! List) return const [];
    final list =
        audios.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList()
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

/// 一次 `/api/bili/play` 解析结果：画质列表 + 合流地址 + 视频元信息。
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
    this.cid,
    this.aid,
    this.title,
    this.ownerName,
    this.duration,
  });

  /// 服务端返回的可选清晰度（`quality` + `label`）。
  final List<Map<String, dynamic>> qualities;

  /// 音视频合流地址（mp4，可直接播放）。
  final String? combinedUrl;
  final String? combinedLabel;
  final int? combinedQuality;

  /// DASH 视频轨（无音轨，仅在缺少合流流时兜底）。
  final String? bestVideoUrl;
  final String? bestVideoLabel;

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
