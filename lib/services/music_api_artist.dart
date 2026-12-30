part of 'music_api.dart';

mixin _MusicApiArtist on _MusicApiBase {
  Future<ArtistDetail> artistDetail(String id) async {
    final json = asMap(await _client.get('/artist/detail', {'id': id}));
    return ArtistDetail.fromJson(json, id: id);
  }

  Future<List<ArtistAlbum>> artistAlbums(
    String id, {
    int page = 1,
    int pageSize = 20,
  }) async {
    final raw = await _client.get('/artist/albums', {
      'id': id,
      'page': page,
      'pagesize': pageSize,
      'sort': 'new',
    });
    final json = asMap(raw);
    final items = raw is List
        ? raw
        : asList(
            json['data'] ??
                json['albums'] ??
                json['list'] ??
                _firstListValue(json),
          );
    return items
        .whereType<Map<String, dynamic>>()
        .map(ArtistAlbum.fromJson)
        .where((album) => album.id.isNotEmpty)
        .toList();
  }

  Future<ArtistAlbum?> albumDetail(String albumId) async {
    if (albumId.trim().isEmpty) return null;
    final raw = await _client.get('/album/detail', {'album_id': albumId});
    final json = asMap(raw);
    final items = raw is List
        ? raw
        : asList(
            json['data'] ??
                json['albums'] ??
                json['list'] ??
                _firstListValue(json),
          );
    for (final item in items.whereType<Map<String, dynamic>>()) {
      final album = ArtistAlbum.fromJson(item);
      if (album.id.isNotEmpty) return album;
    }
    return null;
  }

  Future<List<Song>> artistAudios(
    String id, {
    int page = 1,
    int pageSize = 30,
    String sort = 'hot',
  }) async {
    final raw = await _client.get('/artist/audios', {
      'id': id,
      'page': page,
      'pagesize': pageSize,
      'sort': sort,
    });

    final json = asMap(raw);
    final items = raw is List
        ? raw
        : asList(
            json['data'] ??
                json['songs'] ??
                json['song'] ??
                json['list'] ??
                json['info'] ??
                _firstListValue(json),
          );
    return items
        .whereType<Map<String, dynamic>>()
        .map((item) => Song.fromArtistAudio(item, artistId: id))
        .where((song) => song.hash.isNotEmpty)
        .toList();
  }

  Future<List<Song>> albumSongs(
    String id, {
    int page = 1,
    int pageSize = 30,
  }) async {
    final songPage = await albumSongsPageAll(
      id,
      startPage: page,
      pageSize: pageSize,
    );
    return songPage.songs;
  }

  Future<SongPage> albumSongsPageAll(
    String id, {
    int startPage = 1,
    int pageSize = 50,
  }) async {
    final limit = pageSize.clamp(1, 50);
    final allSongs = <Song>[];
    final playableSongs = <Song>[];
    var rawItemCount = 0;
    var currentPage = startPage;

    const maxPages = 30;
    for (var fetched = 0; fetched < maxPages; fetched++) {
      final songPage = await albumSongPage(
        id,
        page: currentPage,
        pageSize: limit,
      );
      allSongs.addAll(songPage.orderedSongs);
      playableSongs.addAll(songPage.songs);
      rawItemCount += songPage.rawItemCount;
      if (songPage.rawItemCount < limit) break;
      currentPage++;
    }
    return SongPage(
      songs: playableSongs,
      rawItemCount: rawItemCount,
      allSongs: allSongs,
    );
  }

  Future<SongPage> albumSongPage(
    String id, {
    int page = 1,
    int pageSize = 30,
  }) async {
    final raw = await _client.get('/album/songs', {
      'id': id,
      'page': page,
      'pagesize': pageSize,
    });
    final json = asMap(raw);
    final items = raw is List
        ? raw
        : asList(
            json['songs'] ??
                json['data'] ??
                json['info'] ??
                _firstListValue(json),
          );
    final parsed = items
        .whereType<Map<String, dynamic>>()
        .map(Song.fromAlbum)
        .toList();
    final songs = parsed.where((song) => song.hash.isNotEmpty).toList();
    return SongPage(songs: songs, rawItemCount: items.length, allSongs: parsed);
  }
}
