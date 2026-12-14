import '../../models/song.dart';
import '../../services/music_api.dart';
import '../models.dart';
import '../netease/netease_source.dart';

/// 外部音源（网易云 / bilibili）的稳定歌词源。
///
/// - 网易云：直接用该源的 `/api/song/lyric`
/// - bilibili：B站不提供歌词，用歌名在网易云检索后再取歌词
class ExternalLyricsService {
  ExternalLyricsService._();

  static final ExternalLyricsService instance = ExternalLyricsService._();

  final _netease = NeteaseSource(
    sourceId: 'netease',
    displayName: 'netease',
  );

  /// 返回解析后的歌词；取不到返回 null。
  Future<List<LyricLine>?> lyrics(SongResult result) async {
    try {
      if (result.sourceId == 'netease') {
        final text = await _netease.lyric(result);
        if (text != null && text.trim().isNotEmpty) return parseLyrics(text);
      }
      // 其他源（含 bilibili）：用清理后的歌名在网易云检索。
      final keyword = _keyword(result.name, result.artist);
      if (keyword.isEmpty) return null;
      final hits = await _netease.search(keyword);
      if (hits.isEmpty) return null;
      final text = await _netease.lyric(hits.first);
      if (text == null || text.trim().isEmpty) return null;
      return parseLyrics(text);
    } catch (_) {
      return null;
    }
  }

  static String _keyword(String name, String artist) {
    var n = name.replaceAll(RegExp(r'[【\[]..*?[】\]]'), ' ');
    n = n.replaceAll(RegExp(r'[\(（].*?[\)）]'), ' ');
    n = n.trim();
    final a = artist.trim();
    return a.isEmpty ? n : '$n $a';
  }
}
