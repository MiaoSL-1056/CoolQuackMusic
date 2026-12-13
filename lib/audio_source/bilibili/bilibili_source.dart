import 'dart:convert';
import 'dart:io';

import '../adapter/audio_source_adapter.dart';
import '../models.dart';
import 'wbi.dart';

/// B 站内置音源：原生解析（搜索 → cid → WBI playurl → DASH 音频流）。
///
/// 不依赖任何第三方脚本，作为 `sourceId = bilibili` 注册到统一管理器。
class BilibiliSource implements AudioSourceAdapter {
  BilibiliSource({HttpClient? client}) : _client = client ?? HttpClient();

  final HttpClient _client;

  static const _ua =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/122.0 Safari/537.36';

  WbiSigner? _signer;
  DateTime? _signerAt;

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

  Map<String, String> get _baseHeaders => {
    'User-Agent': _ua,
    'Referer': 'https://www.bilibili.com',
    'Accept': 'application/json',
  };

  Future<Map<String, dynamic>> _getJson(
    String url, {
    Map<String, String>? headers,
  }) async {
    final req = await _client.getUrl(Uri.parse(url));
    (_baseHeaders.entries.fold(headers ?? <String, String>{}, (m, e) {
      m[e.key] = e.value;
      return m;
    })).forEach(req.headers.set);
    final resp = await req.close().timeout(const Duration(seconds: 8));
    final body = await resp.transform(utf8.decoder).join();
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) {
      throw SourceException(sourceId, '返回格式异常');
    }
    return decoded;
  }

  @override
  Future<void> initialize() async {
    _health = SourceHealth.initializing;
    try {
      await _ensureSigner();
      _health = SourceHealth.ready;
    } catch (_) {
      // B 站搜索本身不强制签名，签名字段失败也允许使用。
      _health = SourceHealth.ready;
    }
  }

  Future<WbiSigner> _ensureSigner() async {
    final cached = _signer;
    final at = _signerAt;
    if (cached != null &&
        at != null &&
        DateTime.now().difference(at) < const Duration(hours: 6)) {
      return cached;
    }
    final nav = await _getJson('https://api.bilibili.com/x/web-interface/nav');
    final data = nav['data'];
    final wbi = data is Map ? data['wbi_img'] : null;
    final img = (wbi is Map ? wbi['img_url'] : null)?.toString() ?? '';
    final sub = (wbi is Map ? wbi['sub_url'] : null)?.toString() ?? '';
    if (img.isEmpty || sub.isEmpty) {
      throw SourceException(sourceId, '未能获取 WBI 密钥');
    }
    final signer = WbiSigner(WbiSigner.mixinKeyFrom(img, sub));
    _signer = signer;
    _signerAt = DateTime.now();
    return signer;
  }

  @override
  Future<List<SongResult>> search(String keyword, {int page = 1}) async {
    final uri = Uri.https('api.bilibili.com', '/x/web-interface/search/type', {
      'search_type': 'video',
      'keyword': keyword,
      'page': '$page',
    });
    final json = await _getJson(uri.toString());
    final list = (json['data'] is Map ? json['data']['result'] : null) as List?;
    if (list == null) return const [];
    return list.whereType<Map>().map((e) {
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
        coverUrl: (e['pic'] ?? '').toString().replaceFirst('http://', 'https://'),
        duration: _parseDuration(e['duration']),
        isVideo: true,
        upName: (e['author'] ?? '').toString(),
        playCount: int.tryParse('${e['play'] ?? 0}'),
        raw: e,
      );
    }).where((s) => s.id.isNotEmpty).toList();
  }

  Duration? _parseDuration(Object? raw) {
    final text = (raw ?? '').toString();
    final parts = text.split(':');
    if (parts.length == 2) {
      final m = int.tryParse(parts[0]);
      final s = int.tryParse(parts[1]);
      if (m != null && s != null) return Duration(minutes: m, seconds: s);
    }
    return null;
  }

  /// 从 bvid 取 cid。
  Future<int> _cidOf(String bvid) async {
    final json = await _getJson(
      'https://api.bilibili.com/x/web-interface/view?bvid=$bvid',
    );
    final cid = (json['data'] is Map ? json['data']['cid'] : null);
    final value = cid is int ? cid : int.tryParse('$cid');
    if (value == null) throw SourceException(sourceId, '未取到 cid');
    return value;
  }

  @override
  Future<MediaUrl> resolveMediaUrl(SongResult song, {String? quality}) async {
    final bvid = song.id;
    final cid = await _cidOf(bvid);
    final signer = await _ensureSigner();
    final signed = signer.sign({
      'bvid': bvid,
      'cid': '$cid',
      'fnval': '4048',
      'fourk': '1',
      'platform': 'web',
    });
    final query = signed.entries
        .map((e) => '${e.key}=${Uri.encodeQueryComponent(e.value)}')
        .join('&');
    final json = await _getJson(
      'https://api.bilibili.com/x/player/playurl?$query',
    );
    final data = json['data'];
    final dash = data is Map ? data['dash'] : null;
    final audios = (dash is Map ? dash['audio'] : null) as List?;
    if (audios == null || audios.isEmpty) {
      throw SourceException(sourceId, '该视频没有可用的音频流');
    }
    // 按 bandwidth 降序取最高码率。
    final best = audios.whereType<Map>().toList()
      ..sort(
        (a, b) => (int.tryParse('${b['bandwidth'] ?? 0}') ?? 0)
            .compareTo(int.tryParse('${a['bandwidth'] ?? 0}') ?? 0),
      );
    final url = (best.first['baseUrl'] ?? best.first['base_url'] ?? '').toString();
    if (url.isEmpty) throw SourceException(sourceId, '未取到音频地址');
    return MediaUrl(
      url: url,
      userAgent: _ua,
      headers: {'Referer': 'https://www.bilibili.com', 'User-Agent': _ua},
    );
  }

  @override
  Future<String?> lyric(SongResult song) async => null;

  @override
  Future<void> dispose() async {
    _client.close(force: true);
    _health = SourceHealth.unknown;
  }
}
