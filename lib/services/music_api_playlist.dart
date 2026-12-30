part of 'music_api.dart';

mixin _MusicApiPlaylist on _MusicApiBase {
  final Map<String, ({DateTime at, Map<String, Song> songs})>
  _shieldedMetaCache = {};

  Future<List<PlaylistSummary>> userPlaylists({
    int page = 1,
    int pageSize = 30,
  }) async {
    final json = asMap(
      await _client.get('/user/playlist', {'page': page, 'pagesize': pageSize}),
    );
    final currentUserId = asString(json['userid']);
    final rawItems = asList(json['info']).whereType<Map<String, dynamic>>();
    final playlists = rawItems
        .map(
          (item) =>
              PlaylistSummary.fromUser(item, currentUserId: currentUserId),
        )
        .where((item) => item.id.isNotEmpty)
        .toList();
    return _orderUserPlaylistsForDisplay(playlists);
  }

  Future<List<PlaylistSummary>> recommendedPlaylists({
    int categoryId = 0,
    int page = 1,
  }) async {
    final json = asMap(
      await _client.get('/top/playlist', {
        'category_id': categoryId,
        'page': page,
      }),
    );
    return asList(json['special_list'])
        .whereType<Map<String, dynamic>>()
        .map(PlaylistSummary.fromRecommend)
        .where((item) => item.id.isNotEmpty)
        .toList();
  }

  Future<List<PlaylistSummary>> similarPlaylists(String ids) async {
    final raw = await _client.get('/playlist/similar', {'ids': ids});
    final json = asMap(raw);
    final groups = (raw is List ? raw : asList(json['data']))
        .whereType<Map<String, dynamic>>()
        .toList();
    final items = groups.isEmpty
        ? const <Map<String, dynamic>>[]
        : asList(
            groups.first['collection_list'],
          ).whereType<Map<String, dynamic>>();
    return items
        .map(PlaylistSummary.fromSimilar)
        .where((playlist) => playlist.id.isNotEmpty)
        .toList();
  }

  Future<PlaylistSummary> playlistInfo(String id) async {
    final json = asMap(await _client.get('/playlist/detail', {'ids': id}));
    return PlaylistSummary.fromDetail(json);
  }

  Future<List<Song>> playlistSongs(
    String id, {
    int page = 1,
    int pageSize = 80,
    bool fetchAll = false,
  }) async {
    if (!fetchAll) {
      final songPage = await playlistSongPage(
        id,
        page: page,
        pageSize: pageSize,
      );
      return songPage.songs;
    }
    return (await playlistSongsPageAll(id)).songs;
  }

  Future<SongPage> playlistSongsPageAll(
    String id, {
    bool includeShieldedMeta = false,
    String? listId,
  }) async {
    var allSongs = <Song>[];
    final playableSongs = <Song>[];
    var rawItemCount = 0;
    var currentPage = 1;
    const perPage = 200;

    const maxPages = 30;
    while (currentPage <= maxPages) {
      final songPage = await playlistSongPage(
        id,
        page: currentPage,
        pageSize: perPage,
      );
      allSongs.addAll(songPage.orderedSongs);
      playableSongs.addAll(songPage.songs);
      rawItemCount += songPage.rawItemCount;
      if (songPage.rawItemCount < perPage) break;
      currentPage++;
    }
    if (includeShieldedMeta && allSongs.any((song) => song.hash.isEmpty)) {
      allSongs = await _fillShieldedMeta(allSongs, id, listId: listId);
    }
    return SongPage(
      songs: playableSongs,
      rawItemCount: rawItemCount,
      allSongs: allSongs,
    );
  }

  Future<SongPage> playlistSongPage(
    String id, {
    int page = 1,
    int pageSize = 80,
    bool includeShieldedMeta = false,
    String? listId,
  }) async {
    final json = asMap(
      await _client.get('/playlist/track/all', {
        'id': id,
        'page': page,
        'pagesize': pageSize,
      }),
    );
    final items = asList(json['songs']);

    var ordered = items
        .whereType<Map<String, dynamic>>()
        .map(Song.fromPlaylist)
        .toList();
    if (includeShieldedMeta && ordered.any((song) => song.hash.isEmpty)) {
      ordered = await _fillShieldedMeta(ordered, id, listId: listId);
    }
    final songs = ordered.where((song) => song.hash.isNotEmpty).toList();
    return SongPage(
      songs: songs,
      rawItemCount: items.length,
      allSongs: ordered,
    );
  }

  Future<Map<String, Song>> playlistUnavailableMeta(
    String playlistId, {
    String? listId,
  }) async {
    final numericListId = (listId != null && listId.trim().isNotEmpty)
        ? listId.trim()
        : _parseListId(playlistId);
    if (numericListId == null || numericListId.isEmpty) {
      return const <String, Song>{};
    }
    final cached = _shieldedMetaCache[numericListId];
    if (cached != null &&
        DateTime.now().difference(cached.at) < const Duration(minutes: 5)) {
      return cached.songs;
    }
    final meta = <String, Song>{};
    const pageSize = 200;

    const maxPages = 20;
    for (var page = 1; page <= maxPages; page++) {
      final json = asMap(
        await _client.get('/playlist/track/all/new', {
          'listid': numericListId,
          'page': page,
          'pagesize': pageSize,
        }),
      );
      final info = asList(
        json['info'],
      ).whereType<Map<String, dynamic>>().toList();
      for (final item in info) {
        final song = _songFromCloudList(item);
        if (song.id.isNotEmpty) meta[song.id] = song;
      }
      final count = asInt(json['count']) ?? 0;
      if (info.length < pageSize || meta.length >= count) break;
    }
    _shieldedMetaCache[numericListId] = (at: DateTime.now(), songs: meta);
    return meta;
  }

  String? _parseListId(String playlistId) {
    final match = RegExp(
      r'^collection_3_\d+_(\d+)_0$',
    ).firstMatch(playlistId.trim());
    return match?.group(1);
  }

  Future<List<Song>> _fillShieldedMeta(
    List<Song> songs,
    String playlistId, {
    String? listId,
  }) async {
    if (!songs.any((song) => song.hash.isEmpty)) return songs;
    try {
      final meta = await playlistUnavailableMeta(playlistId, listId: listId);
      if (meta.isEmpty) return songs;
      return [
        for (final song in songs)
          song.hash.isEmpty ? (meta[song.id] ?? song) : song,
      ];
    } catch (_) {
      return songs;
    }
  }

  Song _songFromCloudList(Map<String, dynamic> json) {
    var name = (asString(json['name']) ?? '').trim();
    name = name.replaceFirst(
      RegExp(r'\.(mp3|flac|m4a|aac|wav|ogg|ape|wma)$', caseSensitive: false),
      '',
    );
    var prefixArtist = '';
    final separator = name.indexOf(' - ');
    if (separator > 0) {
      prefixArtist = name.substring(0, separator).trim();
      name = name.substring(separator + 3).trim();
    }
    final singerNames = asList(json['singerinfo'])
        .whereType<Map<String, dynamic>>()
        .map((item) => asString(item['name']) ?? '')
        .where((item) => item.isNotEmpty)
        .toList();
    final artist = singerNames.isNotEmpty
        ? singerNames.join(' / ')
        : prefixArtist;
    final album = asMap(json['albuminfo']);
    final albumName = asString(album['name']);
    return Song(
      id: asString(json['fileid']) ?? '',
      title: name.isEmpty ? '未知歌曲' : name,
      rawTitle: name.isEmpty ? null : name,
      artist: artist.isEmpty ? '未知艺人' : artist,
      hash: '',
      albumId: asString(json['album_id']),
      albumAudioId: asString(json['mixsongid']),
      albumName: albumName != null && albumName.isNotEmpty ? albumName : null,
      coverUrl: normalizeImageUrl(asString(json['cover'])),
      duration: durationFromMilliseconds(json['timelen']),
      artists: artist.isEmpty ? const [] : [ArtistRef(id: '', name: artist)],
    );
  }

  Future<PlaylistDetail> playlistDetail(String id) async {
    final results = await Future.wait([
      playlistInfo(id),
      playlistSongs(id, pageSize: 50),
    ]);
    return PlaylistDetail(
      info: results[0] as PlaylistSummary,
      songs: results[1] as List<Song>,
    );
  }

  Future<ExternalPlaylistParseResult> parseExternalPlaylist(
    String sourceText,
  ) async {
    final qqUri = QqPlaylistService.shareUri(sourceText);
    if (qqUri != null) {
      final client = http.Client();
      try {
        return await QqPlaylistService(client).load(qqUri);
      } finally {
        client.close();
      }
    }
    final json = asMap(
      await _client.post(
        '/playlist/external/parse',
        body: {'sourceText': sourceText},
      ),
    );
    return ExternalPlaylistParseResult.fromJson(json);
  }

  Future<void> createPlaylist(String name, {bool private = false}) async {
    await _client.post(
      '/playlist/create',
      query: {'name': name, 'type': private ? 1 : 0},
    );
  }

  Future<void> collectPlaylist({
    required String name,
    required String globalCollectionId,
  }) async {
    await _client.post(
      '/playlist/add',
      query: {'name': name, 'list_create_gid': globalCollectionId},
    );
  }

  Future<void> deletePlaylist(String listId) async {
    await _client.post('/playlist/del', query: {'listid': listId});
  }

  Future<Map<String, dynamic>?> addToPlaylist(String listId, Song song) {
    return addSongsToPlaylist(listId, [song]);
  }

  Future<Map<String, dynamic>?> addSongsToPlaylist(
    String listId,
    List<Song> songs,
  ) async {
    if (songs.isEmpty) return null;
    final result = await _client.post(
      '/playlist/tracks/add',
      body: {'listId': listId, 'songs': songs.map(_songAddPayload).toList()},
    );
    final map = result is Map<String, dynamic> ? result : null;
    _ensurePlaylistOpSuccess(map, '添加');
    return map;
  }

  Future<Map<String, dynamic>?> removeFromPlaylist(String listId, Song song) {
    return removeSongsFromPlaylist(listId, [song]);
  }

  Future<Map<String, dynamic>?> removeSongsFromPlaylist(
    String listId,
    List<Song> songs, {
    List<int>? fileIds,
  }) async {
    final ids =
        fileIds ??
        songs
            .map((song) => int.tryParse(song.id) ?? 0)
            .where((id) => id != 0)
            .toList();
    if (ids.isEmpty) return null;
    final result = await _client.post(
      '/playlist/tracks/del',
      query: {'listid': listId, 'fileids': ids.join(',')},
    );
    final map = result is Map<String, dynamic> ? result : null;

    _ensurePlaylistOpSuccess(map, '删除');
    return map;
  }

  void _ensurePlaylistOpSuccess(Map<String, dynamic>? resp, String action) {
    if (resp == null) return;
    final status = resp['status'];
    final errorCode = resp['error_code'] ?? resp['errcode'];
    final okStatus = status == null || status == 1 || status == 200;
    final okCode = errorCode == null || errorCode == 0;
    if (okStatus && okCode) return;
    final msg = resp['error'] ?? resp['err'] ?? resp['msg'] ?? resp['message'];
    final detail = msg is String && msg.trim().isNotEmpty
        ? '：$msg'
        : errorCode != null
        ? '（错误码 $errorCode）'
        : '';
    throw ApiException('$action失败$detail');
  }

  Map<String, Object?> _songAddPayload(Song song) {
    return {
      'name': song.title,
      'hash': song.hash,
      'albumId': song.albumId,
      'mixSongId': song.albumAudioId ?? song.id,
    };
  }
}

List<PlaylistSummary> _orderUserPlaylistsForDisplay(
  List<PlaylistSummary> playlists,
) {
  if (playlists.length <= 2) {
    return playlists;
  }
  return [...playlists.take(2), ...playlists.skip(2).toList().reversed];
}
