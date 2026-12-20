import 'dart:convert';
import 'dart:io';

import '../adapter/audio_source_adapter.dart';
import '../models.dart';

/// 网易云音乐内置源（官方 Web API）。
///
/// 已实测：搜索 `/api/search/get/web`、播放 `/api/song/enhance/player/url`
/// 与歌词 `/api/song/lyric` 均可用，音频直链返回 audio/mpeg。
class NeteaseSource implements AudioSourceAdapter {
  NeteaseSource({
    required this.sourceId,
    required this.displayName,
    this.base = 'https://music.163.com',
    this.bitrate = 128000,
  });

  @override
  final String sourceId;
  @override
  final String displayName;
  final String base;
  final int bitrate;

  final _client = HttpClient();
  SourceHealth _health = SourceHealth.unknown;
  String? _lastError;

  @override
  SourceHealth get health => _health;

  @override
  SourceCapabilities get capabilities => const SourceCapabilities(
    search: true,
    mediaUrl: true,
    lyric: true,
    recommend: false,
  );

  Future<dynamic> _get(String path) async {
    final req = await _client
        .getUrl(Uri.parse('$base$path'))
        .timeout(const Duration(seconds: 6));
    req.headers
      ..set('User-Agent', 'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36')
      ..set('Referer', '$base/');
    final resp = await req.close().timeout(const Duration(seconds: 10));
    final body = await resp.transform(utf8.decoder).join();
    return jsonDecode(body);
  }

  @override
  Future<void> initialize() async {
    _health = SourceHealth.initializing;
    try {
      final data = await _get('/api/search/get/web?s=test&type=1&limit=1');
      final songs = (data is Map ? data['result'] : null)?['songs'];
      _health = songs is List ? SourceHealth.ready : SourceHealth.failed;
    } catch (e) {
      _lastError = '$e';
      _health = SourceHealth.failed;
    }
  }

  @override
  Future<List<SongResult>> search(String keyword, {int page = 1}) async {
    final offset = (page - 1) * 30;
    final data = await _get(
      '/api/search/get/web?s=${Uri.encodeQueryComponent(keyword)}'
      '&type=1&offset=$offset&limit=30',
    );
    final result = data is Map ? data['result'] : null;
    final songs = result is Map ? result['songs'] : null;
    if (songs is! List) return const [];
    // 搜索接口的 album 不带 picUrl，批量拉一次详情补封面。
    final covers = await _coversOf(songs.whereType<Map>().toList());
    return songs.whereType<Map>().map((e) {
      final artists = e['artists'];
      final artist = artists is List
          ? artists
                .whereType<Map>()
                .map((a) => a['name']?.toString() ?? '')
                .where((s) => s.isNotEmpty)
                .join(' / ')
          : '';
      final album = e['album'];
      final albumMap = album is Map ? album : null;
      return SongResult(
        id: (e['id'] ?? '').toString(),
        name: (e['name'] ?? '').toString(),
        artist: artist,
        album: albumMap?['name']?.toString() ?? '',
        sourceId: sourceId,
        coverUrl:
            albumMap?['picUrl']?.toString()?.replaceFirst('http://', 'https://') ??
            covers['${e['id']}'],
        duration: e['duration'] is int
            ? Duration(milliseconds: e['duration'])
            : null,
        raw: e,
      );
    }).where((s) => s.id.isNotEmpty).toList();
  }

  /// 批量取封面（搜索接口不返回 album.picUrl）。
  Future<Map<String, String>> _coversOf(List<Map> songs) async {
    if (songs.isEmpty) return const {};
    final ids = songs
        .map((e) => e['id'])
        .whereType<Object>()
        .take(30)
        .toList();
    if (ids.isEmpty) return const {};
    final result = <String, String>{};
    void collect(Object? list) {
      if (list is! List) return;
      for (final s in list.whereType<Map>()) {
        final album = s['album'] ?? s['al'];
        final pic = album is Map ? album['picUrl']?.toString() : null;
        if (pic != null && pic.isNotEmpty) {
          result['${s['id']}'] = pic.replaceFirst('http://', 'https://');
        }
      }
    }

    // 一次请求 30 个 ID 在部分网络下会超时；按 10 个分批，失败不影响其它批。
    for (var i = 0; i < ids.length; i += 10) {
      final batch = ids.sublist(i, i + 10 > ids.length ? ids.length : i + 10);
      try {
        final data = await _get(
          '/api/song/detail?ids=[${batch.join(',')}]',
        );
        collect(data is Map ? data['songs'] : null);
      } catch (_) {
        // 这一批失败，后面会对缺失的歌曲逐首补取
      }
    }
    // 批量失败的兜底：逐首补封面（最多 8 首，避免慢网卡住搜索）。
    final missing = ids
        .where((id) => !result.containsKey('$id'))
        .take(8)
        .toList();
    for (final id in missing) {
      try {
        final data = await _get('/api/song/detail?ids=[$id]');
        collect(data is Map ? data['songs'] : null);
      } catch (_) {}
    }
    return result;
  }

  @override
  Future<MediaUrl> resolveMediaUrl(SongResult song, {String? quality}) async {
    final id = song.id;
    final data = await _get(
      '/api/song/enhance/player/url?id=$id&ids=[$id]&br=$bitrate',
    );
    final list = (data is Map ? data['data'] : null);
    if (list is! List || list.isEmpty) {
      throw SourceException(sourceId, '未返回播放地址');
    }
    final first = list.first;
    final url = first is Map ? (first['url'] ?? '').toString() : '';
    if (url.isEmpty) throw SourceException(sourceId, '该歌曲暂无权限播放');
    return MediaUrl(url: url, headers: {'Referer': '$base/'});
  }

  @override
  Future<String?> lyric(SongResult song) async {
    try {
      final data = await _get('/api/song/lyric?id=${song.id}&lv=1&kv=1&tv=-1');
      final lrc = data is Map ? data['lrc'] : null;
      return lrc is Map ? lrc['lyric']?.toString() : null;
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
