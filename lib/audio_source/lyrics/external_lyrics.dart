import '../../models/song.dart';
import '../../services/music_api.dart';
import '../models.dart';
import '../netease/netease_source.dart';

class ExternalLyricsService {
  ExternalLyricsService._();

  static final ExternalLyricsService instance = ExternalLyricsService._();

  final _netease = NeteaseSource(sourceId: 'netease', displayName: 'netease');

  Future<List<LyricLine>?> lyrics(SongResult result) async {
    try {
      if (result.sourceId == 'netease') {
        final text = await _netease.lyric(result);
        if (text != null && text.trim().isNotEmpty) return parseLyrics(text);
      }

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
