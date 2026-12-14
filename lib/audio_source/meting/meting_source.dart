import 'dart:convert';
import 'dart:io';

import '../adapter/audio_source_adapter.dart';
import '../models.dart';

/// 通用 Meting 音源（公开实例 + 平台参数）。
///
/// 搜索返回自带播放地址的列表：搜索结果的 `url` 就是可播放直链。
class MetingSource implements AudioSourceAdapter {
  MetingSource({
    required this.sourceId,
    required this.displayName,
    required this.platform,
    this.base = 'https://api.i-meto.com/meting/api',
  });

  @override
  final String sourceId;

  /// 展示名（如 O1 / O2）。
  final String displayName;

  /// netease / kugou / tencent / kuwo / migu / baidu
  final String platform;
  final String base;

  final _client = HttpClient();
  SourceHealth _health = SourceHealth.unknown;

  @override
  SourceHealth get health => _health;

  @override
  SourceCapabilities get capabilities => const SourceCapabilities(
    search: true,
    mediaUrl: true,
    lyric: false,
    recommend: false,
  );

  Future<dynamic> _get(String url) async {
    final req = await _client
        .getUrl(Uri.parse(url))
        .timeout(const Duration(seconds: 6));
    req.headers
      ..set('User-Agent', 'Mozilla/5.0 (Linux; Android 14)')
      ..set('Accept', 'application/json');
    final resp = await req.close().timeout(const Duration(seconds: 10));
    final body = await resp.transform(utf8.decoder).join();
    return jsonDecode(body);
  }

  String _searchUrl(String keyword, {int page = 1, int limit = 30}) =>
      '$base?server=$platform&type=search&id=${Uri.encodeQueryComponent(keyword)}'
      '&limit=$limit&page=$page';

  @override
  Future<void> initialize() async {
    _health = SourceHealth.initializing;
    try {
      final data = await _get(_searchUrl('test', limit: 1));
      _health = data is List ? SourceHealth.ready : SourceHealth.failed;
    } catch (_) {
      _health = SourceHealth.failed;
    }
  }

  @override
  Future<List<SongResult>> search(String keyword, {int page = 1}) async {
    final data = await _get(_searchUrl(keyword, page: page));
    if (data is! List) return const [];
    return data.whereType<Map>().map((e) {
      final url = (e['url'] ?? '').toString();
      return SongResult(
        id: url,
        name: (e['title'] ?? '').toString(),
        artist: (e['author'] ?? '').toString(),
        sourceId: sourceId,
        coverUrl: (e['pic'] ?? '').toString(),
        raw: e,
      );
    }).where((s) => s.id.isNotEmpty).toList();
  }

  @override
  Future<MediaUrl> resolveMediaUrl(SongResult song, {String? quality}) async {
    final raw = song.raw;
    final url = raw is Map ? (raw['url'] ?? '').toString() : '';
    if (url.isEmpty) throw SourceException(sourceId, '未返回播放地址');
    return MediaUrl(url: url);
  }

  @override
  Future<String?> lyric(SongResult song) async {
    final raw = song.raw;
    final lrc = raw is Map ? (raw['lrc'] ?? '').toString() : '';
    if (lrc.isEmpty) return null;
    try {
      final req = await _client.getUrl(Uri.parse(lrc));
      final resp = await req.close().timeout(const Duration(seconds: 8));
      return await resp.transform(utf8.decoder).join();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> dispose() async {
    _client.close(force: true);
    _health = SourceHealth.unknown;
  }
}
