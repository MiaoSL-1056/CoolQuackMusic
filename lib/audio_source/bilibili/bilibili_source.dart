import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xml/xml.dart';

import '../adapter/audio_source_adapter.dart';
import '../models.dart';

class BilibiliSource implements AudioSourceAdapter {
  BilibiliSource({HttpClient? client}) : _client = client ?? HttpClient() {
    _client.autoUncompress = false;
  }

  final HttpClient _client;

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
        raw = ZLibDecoder().convert(bytes);
      }
    }
    return utf8.decode(raw, allowMalformed: allowMalformed);
  }

  static const primaryBase = 'https://blm.wisp.uno';
  static const fallbackBase = 'http://78.154.103.35:14887';

  static String accessKey = 'wisp-7a3f6b51c1a63793a4df6a61';

  static const _keyPrefsKey = 'bilibili_access_key';
  static const _useMirrorPrefsKey = 'bilibili_use_mirror';

  /// 是否优先使用镜像接口（默认 true）；关闭后只走官方接口。
  static bool useMirror = true;

  static Future<void> setUseMirror(bool value) async {
    useMirror = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_useMirrorPrefsKey, value);
    } catch (_) {}
  }

  static Future<void> loadAccessKey() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getString(_keyPrefsKey);
      if (stored != null) accessKey = stored;
      useMirror = prefs.getBool(_useMirrorPrefsKey) ?? true;
    } catch (_) {}
  }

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

  static const _wbiMixTab = <int>[
    46,
    47,
    18,
    2,
    53,
    8,
    23,
    32,
    15,
    50,
    10,
    31,
    58,
    3,
    45,
    35,
    27,
    43,
    5,
    49,
    33,
    9,
    42,
    19,
    29,
    28,
    14,
    39,
    12,
    38,
    41,
    13,
    37,
    48,
    7,
    16,
    24,
    55,
    40,
    61,
    26,
    17,
    0,
    1,
    60,
    51,
    30,
    4,
    22,
    25,
    54,
    21,
    56,
    59,
    6,
    63,
    57,
    62,
    11,
    36,
    20,
    34,
    44,
    52,
  ];

  static const _wbiTtl = Duration(hours: 6);

  static String? _wbiMixinKey;
  static DateTime? _wbiFetchedAt;
  static String? _buvid3;
  static String? _buvid4;
  static Future<void>? _sessionInflight;

  static String _wbiKeyFromUrl(String url) {
    if (url.isEmpty) return '';
    final last = url.split('/').last;
    final dot = last.lastIndexOf('.');
    return dot > 0 ? last.substring(0, dot) : last;
  }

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
          } catch (_) {}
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

  static final _playCache = _TtlCache<BilibiliPlayData>(
    const Duration(minutes: 2),
  );
  static final _playInflight = <String, Future<BilibiliPlayData>>{};

  static final _viewCache = _TtlCache<Map<String, dynamic>>(
    const Duration(minutes: 10),
  );
  static final _viewInflight = <String, Future<Map<String, dynamic>>>{};

  static final _danmakuCache = _TtlCache<List<BiliDanmakuItem>>(
    const Duration(minutes: 30),
  );

  static final _streamCache = _TtlCache<MediaUrl>(const Duration(minutes: 2));

  static final _playUrlCache = _TtlCache<Map<String, dynamic>>(
    const Duration(minutes: 2),
  );

  static final Map<String, int> _selectedCid = {};

  static final _aidCache = <String, int>{};
  static final _cidCache = <String, int>{};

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

  static String _asUrl(Object? raw) {
    if (raw == null) return '';
    final text = raw.toString().trim();
    if (text.isEmpty) return '';
    if (text.startsWith('//')) return 'https:$text';
    if (text.startsWith('http://'))
      return text.replaceFirst('http://', 'https://');
    return text;
  }

  Map<String, String> get directMediaHeaders => {
    'User-Agent': _ua,
    'Referer': _referer,
    'Origin': 'https://www.bilibili.com',
    'Accept-Encoding': 'identity',
  };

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

  bool _wispAvailable = false;
  Future<bool>? _wispProbeInflight;

  Map<String, String> get _wispHeaders => {
    'User-Agent': _ua,
    'Accept': 'application/json',
    if (accessKey.isNotEmpty) 'X-Access-Key': accessKey,
  };

  Future<Map<String, dynamic>> _getWispJson(String path) async {
    final req = await _client
        .getUrl(Uri.parse('$primaryBase$path'))
        .timeout(const Duration(seconds: 6));
    _wispHeaders.forEach(req.headers.set);
    final resp = await req.close().timeout(const Duration(seconds: 8));
    final body = await _readResponseText(resp);
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) {
      throw SourceException(sourceId, '镜像返回格式异常');
    }
    if (decoded['ok'] == false) {
      throw SourceException(
        sourceId,
        decoded['msg']?.toString() ?? '镜像请求被拒绝',
      );
    }
    return decoded;
  }

  Future<bool> _probeWisp() {
    final inflight = _wispProbeInflight;
    if (inflight != null) return inflight;
    final future = () async {
      try {
        final health = await _getWispJson('/api/health');
        final data = health['data'];
        final ok = data is Map && data['service'] != null;
        _wispAvailable = ok;
        return ok;
      } catch (_) {
        _wispAvailable = false;
        return false;
      } finally {
        _wispProbeInflight = null;
      }
    }();
    _wispProbeInflight = future;
    return future;
  }

  Future<List<SongResult>> _wispSearch(String keyword, int page) async {
    final extra =
        '${searchOrder.isEmpty ? '' : '&order=$searchOrder'}'
        '${searchDuration.isEmpty ? '' : '&duration=$searchDuration'}';
    final json = await _getWispJson(
      '/api/bili/search?keyword=${Uri.encodeQueryComponent(keyword)}'
      '&page=$page$extra',
    );
    final data = json['data'];
    if (data is! List) return const [];
    return data
        .whereType<Map>()
        .map((e) {
          return SongResult(
            id: (e['bvid'] ?? '').toString(),
            name: _stripHtml((e['title'] ?? '').toString()).trim(),
            artist: (e['author'] ?? '').toString(),
            album: '',
            sourceId: sourceId,
            coverUrl: _asUrl(e['cover']),
            duration: _parseDuration(e['duration']),
            isVideo: true,
            upName: (e['author'] ?? '').toString(),
            playCount: _asInt(e['play']),
            raw: e,
          );
        })
        .where((s) => s.id.isNotEmpty)
        .toList();
  }

  @override
  Future<void> initialize() async {
    _health = SourceHealth.initializing;
    if (useMirror) {
      final wispOk = await _probeWisp();
      if (wispOk) {
        _health = SourceHealth.ready;
        return;
      }
    } else {
      _wispAvailable = false;
    }
    try {
      await _ensureSession(force: true);
      _health = SourceHealth.ready;
    } catch (_) {
      _health = SourceHealth.failed;
    }
  }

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

  String searchOrder = '';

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

  Future<List<SongResult>> _officialSearch(String keyword, int page) async {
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

  @override
  Future<List<SongResult>> search(String keyword, {int page = 1}) async {
    Object? officialError;
    if (useMirror && _wispAvailable) {
      try {
        final list = await _wispSearch(keyword, page);
        if (list.isNotEmpty) return list;
      } catch (_) {
        _wispAvailable = false;
      }
    }
    try {
      final list = await _officialSearch(keyword, page);
      if (list.isNotEmpty) return list;
    } catch (e) {
      officialError = e;
    }
    // 官方接口失败或无结果时再试一次镜像（启动时未探测到也可临时恢复）。
    try {
      if (useMirror && !_wispAvailable) await _probeWisp();
      if (useMirror && _wispAvailable) {
        final list = await _wispSearch(keyword, page);
        if (list.isNotEmpty) return list;
      }
    } catch (_) {
      _wispAvailable = false;
    }
    if (officialError != null && !_wispAvailable) throw officialError;
    return const [];
  }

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
    try {
      final resolvedCid = await _resolveCid(song, cid: realCid);
      final result = await _resolveAudioByCid(song, resolvedCid);
      _streamCache.set(cacheKey, result);
      return result;
    } catch (e) {
      if (useMirror && (_wispAvailable || await _probeWisp())) {
        try {
          final result = await _resolveViaWisp(song);
          _streamCache.set(cacheKey, result);
          return result;
        } catch (_) {}
      }
      rethrow;
    }
  }

  Future<MediaUrl> _resolveViaWisp(SongResult song) async {
    final json = await _getWispJson(
      '/api/bili/stream?bvid=${Uri.encodeQueryComponent(song.id)}',
    );
    final audios = json['audios'];
    String? rawUrl;
    var kind = 'audio';
    if (audios is List && audios.isNotEmpty) {
      final sorted = audios.whereType<Map>().toList()
        ..sort(
          (a, b) => (_asInt(b['bandwidth']) ?? 0).compareTo(
            _asInt(a['bandwidth']) ?? 0,
          ),
        );
      final best = sorted.first;
      rawUrl = best['url']?.toString();
      if (best['kind']?.toString() == 'flac') kind = 'flac';
    }
    rawUrl ??= json['url']?.toString();
    if (rawUrl == null || rawUrl.isEmpty) {
      throw SourceException(sourceId, '该视频没有可用的音频流');
    }
    final keyPart = accessKey.isEmpty
        ? ''
        : '&key=${Uri.encodeComponent(accessKey)}';
    return MediaUrl(
      url:
          '$primaryBase/api/bili/proxy?url=${Uri.encodeComponent(rawUrl)}'
          '&type=$kind$keyPart',
      userAgent: _ua,
      headers: {
        if (accessKey.isNotEmpty) 'X-Access-Key': accessKey,
        'User-Agent': _ua,
        'Accept-Encoding': 'identity',
      },
    );
  }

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
    } catch (_) {}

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

  void _rememberIds(SongResult song, Map<String, dynamic> data) {
    final cid = _asInt(data['cid']);
    if (cid != null) _cidCache[song.id] = cid;
    final aid = _asInt(data['aid']);
    if (aid != null) _aidCache[song.id] = aid;
  }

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

  List<Map<String, dynamic>> _qualitiesFromPlayUrl(Map<String, dynamic> data) {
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

    String? bestVideoUrl;
    String? bestVideoLabel;
    if (combinedUrl == null || combinedUrl.isEmpty) {
      try {
        final dashJson = await _fetchPlayUrl(song, cid: cid, qn: qn, fnval: 16);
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
      } catch (_) {}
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

  Future<List<Map<String, dynamic>>> qualities(SongResult song) async {
    final data = await playData(song, qn: 80);
    return data.qualities;
  }

  Future<MediaUrl> resolveVideoUrl(SongResult song, {int? qn, int? cid}) async {
    final info = await playData(song, qn: qn, cid: cid);
    final rawUrl = info.mediaRawUrl;
    if (rawUrl == null || rawUrl.isEmpty) {
      throw SourceException(sourceId, '该视频没有可用的视频流');
    }
    return MediaUrl(url: rawUrl, userAgent: _ua, headers: directMediaHeaders);
  }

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
      for (final u in urls) MediaUrl(url: u, userAgent: _ua, headers: headers),
    ];
  }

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
      addReply(data['top']);
      final tops = data['top_replies'];
      if (tops is List) tops.forEach(addReply);
    }
    if (rawReplies is List) rawReplies.forEach(addReply);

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

  Future<List<Map<String, dynamic>>> comments(
    SongResult song, {
    int page = 1,
  }) async {
    final result = await commentsPage(song, page: page);
    return result.items;
  }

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

  static List<BiliDanmakuItem> _parseDanmakuXml(String xml) {
    if (!xml.contains('<i>') && !xml.contains('<d ') && !xml.contains('<d>')) {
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

  final List<Map<String, dynamic>> qualities;

  final String? combinedUrl;
  final String? combinedLabel;
  final int? combinedQuality;

  final String? bestVideoUrl;
  final String? bestVideoLabel;

  final List<String> alternativeUrls;

  final int? cid;
  final int? aid;
  final String? title;
  final String? ownerName;
  final Duration? duration;

  String? get mediaRawUrl => (combinedUrl != null && combinedUrl!.isNotEmpty)
      ? combinedUrl
      : bestVideoUrl;

  String? get actualQualityLabel => combinedLabel ?? bestVideoLabel;

  bool get hasVideo => mediaRawUrl != null;

  bool get hasCombined => combinedUrl != null && combinedUrl!.isNotEmpty;
}

class BiliDanmakuItem {
  const BiliDanmakuItem({
    required this.time,
    required this.text,
    this.mode = 1,
    this.color = 0xFFFFFF,
    this.fontSize = 25,
  });

  final double time;
  final String text;

  final int mode;

  final int color;

  final double fontSize;
}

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

  final bool limited;
  final int? total;
}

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
