part of 'music_api.dart';

mixin _MusicApiSearch on _MusicApiBase, _MusicApiArtist {
  Future<List<SearchHotCategory>> searchHotKeywords() async {
    final json = asMap(await _client.get('/search/hot'));
    return asList(json['list'])
        .whereType<Map<String, dynamic>>()
        .map(SearchHotCategory.fromJson)
        .toList();
  }

  Future<List<String>> searchSuggest(String keywords) async {
    final raw = await _client.get('/search/suggest', {'keywords': keywords});

    final List<dynamic> groups;
    if (raw is List) {
      groups = raw;
    } else {
      final json = asMap(raw);
      if (json['data'] is List) {
        groups = asList(json['data']);
      } else {
        return asList(json['music'])
            .whereType<Map<String, dynamic>>()
            .map((item) => asString(item['keyword']) ?? '')
            .where((keyword) => keyword.isNotEmpty)
            .toList();
      }
    }
    if (groups.isEmpty) return const [];

    List<String> readGroup(Object? group) => asList(asMap(group)['RecordDatas'])
        .whereType<Map>()
        .map((item) => asString(asMap(item)['HintInfo']) ?? '')
        .where((hint) => hint.isNotEmpty)
        .toList();

    final primary = readGroup(groups.first);
    final source = primary.isNotEmpty
        ? primary
        : groups.skip(1).expand(readGroup).toList();

    final result = <String>[];
    final seen = <String>{};
    for (final hint in source) {
      if (seen.add(hint)) result.add(hint);
    }
    return result;
  }

  Future<List<Song>> searchSongs(
    String keywords, {
    int page = 1,
    int pageSize = 30,
  }) async {
    final raw = await _client.get('/search', {
      'keywords': keywords,
      'page': page,
      'pagesize': pageSize,
      'type': 'song',
    });

    final List songs;
    if (raw is List) {
      songs = raw;
    } else {
      final json = asMap(raw);
      songs = asList(json['songs'] ?? json['song'] ?? json['lists']);
    }

    return songs
        .whereType<Map<String, dynamic>>()
        .map(Song.fromSearch)
        .where((song) => song.hash.isNotEmpty)
        .toList();
  }

  Future<List<SearchArtistResult>> searchArtists(
    String keywords, {
    int page = 1,
    int pageSize = 30,
  }) async {
    final songs = await searchSongs(keywords, page: page, pageSize: pageSize);
    final seen = <String>{};
    final artists = <SearchArtistResult>[];
    for (final song in songs) {
      for (final artist in song.artists) {
        if (artist.id.isNotEmpty && seen.add(artist.id)) {
          artists.add(
            SearchArtistResult(
              id: artist.id,
              name: artist.name,
              avatarUrl: artist.avatarUrl,
            ),
          );
        } else if (artist.id.isEmpty &&
            artist.name.isNotEmpty &&
            seen.add('name:${artist.name}')) {
          artists.add(SearchArtistResult(id: '', name: artist.name));
        }
      }
    }

    final needAvatar = artists
        .where(
          (a) =>
              a.id.isNotEmpty && (a.avatarUrl == null || a.avatarUrl!.isEmpty),
        )
        .toList();
    if (needAvatar.isNotEmpty) {
      final details = await Future.wait(
        needAvatar.map((a) async {
          try {
            return await artistDetail(a.id);
          } catch (_) {
            return null;
          }
        }),
      );
      for (var i = 0; i < needAvatar.length; i++) {
        final detail = details[i];
        if (detail != null &&
            detail.avatarUrl != null &&
            detail.avatarUrl!.isNotEmpty) {
          final idx = artists.indexOf(needAvatar[i]);
          if (idx >= 0) {
            artists[idx] = SearchArtistResult(
              id: needAvatar[i].id,
              name: needAvatar[i].name,
              avatarUrl: detail.avatarUrl,
              songCount: needAvatar[i].songCount,
            );
          }
        }
      }
    }
    return artists;
  }

  Future<List<SearchAlbumResult>> searchAlbums(
    String keywords, {
    int page = 1,
    int pageSize = 30,
  }) async {
    final raw = await _client.get('/search', {
      'keywords': keywords,
      'page': page,
      'pagesize': pageSize,
      'type': 'album',
    });
    final List items;
    if (raw is List) {
      items = raw;
    } else {
      final json = asMap(raw);

      items = asList(
        json['info'] ??
            json['album'] ??
            json['albums'] ??
            json['list'] ??
            json['lists'] ??
            json['items'] ??
            asMap(json['album'])['info'] ??
            asMap(json['data'])['info'],
      );
    }
    return items
        .whereType<Map<String, dynamic>>()
        .map(SearchAlbumResult.fromJson)
        .where((a) => a.albumId.isNotEmpty)
        .toList();
  }

  Future<List<PlaylistSummary>> searchPlaylists(
    String keywords, {
    int page = 1,
  }) async {
    final raw = await _client.get('/search', {
      'keywords': keywords,
      'page': page,
      'pagesize': 30,
      'type': 'special',
    });
    final List items;
    if (raw is List) {
      items = raw;
    } else {
      final json = asMap(raw);
      final data = asMap(json['data']);

      items = json['data'] is List
          ? asList(json['data'])
          : asList(
              json['info'] ??
                  json['list'] ??
                  json['lists'] ??
                  json['items'] ??
                  data['info'] ??
                  data['list'] ??
                  data['lists'] ??
                  data['items'],
            );
    }
    return items
        .whereType<Map<String, dynamic>>()
        .map(PlaylistSummary.fromSearch)
        .where((playlist) => playlist.id.isNotEmpty)
        .toList();
  }
}
