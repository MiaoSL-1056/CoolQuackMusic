import 'model_parsing.dart';

class ExternalPlaylistTrack {
  const ExternalPlaylistTrack({
    required this.title,
    this.artist = '',
    this.duration,
  });

  final String title;
  final String artist;
  final Duration? duration;

  String get displayName => artist.isEmpty ? title : '$artist - $title';

  factory ExternalPlaylistTrack.fromJson(Map<String, dynamic> json) {
    final artistValue = json['artist'] ?? json['singer'];
    final durationMs = asInt(json['durationMs']);
    final seconds = asInt(json['duration']);
    return ExternalPlaylistTrack(
      title: asString(json['title'] ?? json['name']) ?? '',

      artist: artistValue is String ? artistValue.trim() : '',
      duration: durationMs != null
          ? Duration(milliseconds: durationMs)
          : seconds == null || seconds <= 0
          ? null
          : Duration(seconds: seconds),
    );
  }
}

class ExternalPlaylistParseResult {
  const ExternalPlaylistParseResult({
    required this.sourcePlatform,
    required this.playlistName,
    required this.songNames,
    this.tracks = const [],
    this.totalSongCount,
  });

  final String sourcePlatform;
  final String playlistName;
  final List<String> songNames;

  final List<ExternalPlaylistTrack> tracks;

  final int? totalSongCount;

  List<ExternalPlaylistTrack> get importTracks => tracks.isNotEmpty
      ? tracks
      : songNames.map((name) => ExternalPlaylistTrack(title: name)).toList();

  factory ExternalPlaylistParseResult.fromJson(Map<String, dynamic> json) {
    return ExternalPlaylistParseResult(
      sourcePlatform: asString(json['sourcePlatform']) ?? '',
      playlistName: asString(json['playlistName']) ?? '未命名歌单',
      songNames: asList(json['songNames'])
          .map((item) => item?.toString() ?? '')
          .where((name) => name.isNotEmpty)
          .toList(),

      tracks: asList(json['tracks'])
          .map((item) => ExternalPlaylistTrack.fromJson(asMap(item)))
          .where((track) => track.title.isNotEmpty)
          .toList(),
      totalSongCount: asInt(json['totalSongCount']),
    );
  }
}
