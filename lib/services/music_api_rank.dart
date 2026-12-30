part of 'music_api.dart';

mixin _MusicApiRank on _MusicApiBase {
  Future<DailyRecommend> dailyRecommend() async {
    final json = asMap(await _client.get('/recommend/songs'));
    return DailyRecommend.fromJson(json);
  }

  Future<List<Song>> personalFm({
    String? hash,
    String? songId,
    int? playtime,
    bool isOverplay = false,
  }) async {
    final hasPlaybackFeedback =
        hash != null || songId != null || playtime != null;
    final raw = await _client.get('/personal/fm', {
      'mode': 'normal',
      'song_pool_id': 0,

      'action': 'play',
      if (hasPlaybackFeedback) ...{
        'hash': hash,
        'songid': songId,
        'playtime': playtime,
        'is_overplay': isOverplay,
        'remain_song_cnt': 0,
      },
    });
    final json = asMap(raw);

    final songList = asList(
      json['song_list'] ?? asMap(json['data'])['song_list'],
    );
    final songs = <Song>[];
    final identities = <String>{};
    for (final item in songList.whereType<Map>()) {
      final song = Song.fromPersonalFm(asMap(item));
      final identity = song.hash.isNotEmpty ? song.hash : song.id;
      if (identity.isEmpty || !identities.add(identity)) {
        continue;
      }
      songs.add(song);
      if (songs.length == 5) {
        break;
      }
    }
    if (songs.isEmpty) {
      final status = asInt(json['status']);
      final errorCode = asInt(json['error_code'] ?? json['errcode']);
      final ok =
          (status == null || status == 1 || status == 200) &&
          (errorCode == null || errorCode == 0);
      if (!ok) {
        throw ApiException(
          '猜你喜欢推荐服务暂不可用（${json['error'] ?? json['msg'] ?? errorCode ?? status}）',
          statusCode: errorCode ?? status,
        );
      }
    }
    return songs;
  }

  Future<List<RecommendedSongCard>> recommendedSongCards() async {
    const definitions = <(int, String)>[
      (1, '私人专属好歌'),
      (2, '经典怀旧金曲'),
      (3, '热门好歌精选'),
      (4, '小众宝藏佳作'),
      (5, '潮流尝鲜'),
      (6, 'VIP 专属推荐'),
    ];
    final cards = await Future.wait(
      definitions.map((definition) async {
        try {
          final json = asMap(
            await _client.get('/top/card', {'card_id': definition.$1}),
          );
          final card = RecommendedSongCard.fromJson(
            cardId: definition.$1,
            title: definition.$2,
            json: json,
          );
          return card.songs.isEmpty ? null : card;
        } catch (error, stackTrace) {
          debugPrint(
            'Failed to load recommended song card ${definition.$1}: $error\n'
            '$stackTrace',
          );
          return null;
        }
      }),
    );
    return cards.whereType<RecommendedSongCard>().toList();
  }

  Future<List<Song>> topSongs({int type = 21608, int page = 1}) async {
    final raw = await _client.get('/top/song', {'type': type, 'page': page});
    final json = asMap(raw);
    final items = raw is List
        ? raw
        : asList(json['data'] ?? json['song_list'] ?? _firstListValue(json));
    return items
        .whereType<Map<String, dynamic>>()
        .map(Song.fromTopSong)
        .where((song) => song.hash.isNotEmpty)
        .toList();
  }

  Future<List<RankCategory>> rankList({int withSong = 0}) async {
    final json = asMap(await _client.get('/rank/list', {'withsong': withSong}));
    final data = asMap(json['data']);
    final items = asList(
      data['info'] ?? json['info'] ?? json['list'] ?? json['ranks'],
    );
    return items
        .whereType<Map<String, dynamic>>()
        .map(RankCategory.fromJson)
        .where((c) => c.rankId > 0)
        .toList();
  }

  Future<RankSongPage> rankAudio({
    required int rankId,
    int rankCid = 0,
    int page = 1,
    int pageSize = 30,
  }) async {
    final raw = await _client.get('/rank/audio', {
      'rankid': rankId,
      'rank_cid': rankCid,
      'page': page,
      'pagesize': pageSize,
    });
    final List items;
    if (raw is List) {
      items = raw;
    } else {
      final json = asMap(raw);
      final nested = asMap(json['data']);
      items = asList(
        json['songlist'] ??
            json['info'] ??
            json['songs'] ??
            json['list'] ??
            json['items'] ??
            nested['songlist'] ??
            nested['info'] ??
            nested['songs'] ??
            nested['list'],
      );
    }
    final songs = items
        .whereType<Map<String, dynamic>>()
        .map(Song.fromRank)
        .where((s) => s.hash.isNotEmpty)
        .toList();

    final total = raw is List
        ? 0
        : asInt(asMap(raw)['total'] ?? asMap(asMap(raw)['data'])['total']) ?? 0;
    return RankSongPage(songs: songs, total: total);
  }

  Future<List<Song>> rankAudioAll({
    required int rankId,
    int rankCid = 0,
    int pageSize = 50,
    int maxPages = 30,
  }) async {
    final allSongs = <Song>[];
    for (var page = 1; page <= maxPages; page++) {
      final result = await rankAudio(
        rankId: rankId,
        rankCid: rankCid,
        page: page,
        pageSize: pageSize,
      );
      allSongs.addAll(result.songs);
      if (result.songs.isEmpty) break;
      if (result.total > 0) {
        if (allSongs.length >= result.total) break;
      } else if (result.songs.length < pageSize) {
        break;
      }
    }
    return allSongs;
  }

  Future<List<Song>> newSongs({int rankId = 0, int page = 1}) async {
    final json = asMap(
      await _client.get('/top/song', {'rank_id': rankId, 'page': page}),
    );
    final data = asMap(json['data']);
    final items = asList(data['songs'] ?? data['info'] ?? data['list']);
    return items
        .whereType<Map<String, dynamic>>()
        .map(Song.fromRank)
        .where((s) => s.hash.isNotEmpty)
        .toList();
  }

  Future<List<FmStation>> fmRecommendedStations() async {
    final raw = await _client.get('/fm/recommend');
    final items = raw is List ? raw : asList(asMap(raw)['data']);
    return items
        .whereType<Map>()
        .map((item) => FmStation.fromJson(asMap(item)))
        .where((station) => station.id.isNotEmpty)
        .toList();
  }

  Future<List<FmClassGroup>> fmClassGroups() async {
    final raw = await _client.get('/fm/class');
    final json = asMap(raw);
    return asList(json['class_list'] ?? json['data'])
        .whereType<Map>()
        .map((item) => FmClassGroup.fromJson(asMap(item)))
        .where((group) => group.stations.isNotEmpty)
        .toList();
  }

  Future<List<Song>> fmSongs(
    FmStation station, {
    int offset = -1,
    int size = 20,
  }) async {
    final raw = await _client.get('/fm/songs', {
      'fmid': station.id,
      'type': station.type,
      'offset': offset,
      'size': size,
    });
    final items = raw is List ? raw : asList(asMap(raw)['data']);
    final pages = items
        .whereType<Map>()
        .map((item) => FmSongPage.fromJson(asMap(item)))
        .toList();
    if (pages.isEmpty) {
      return const [];
    }
    return pages.expand((page) => page.songs).toList();
  }

  Future<Map<String, FmImage>> fmImages(List<String> fmids) async {
    final ids = fmids.where((id) => id.isNotEmpty).toSet().join(',');
    if (ids.isEmpty) {
      return const {};
    }
    final raw = await _client.get('/fm/image', {'fmid': ids});
    final items = raw is List ? raw : asList(asMap(raw)['data']);
    return {
      for (final image
          in items
              .whereType<Map>()
              .map((item) => FmImage.fromJson(asMap(item)))
              .where((image) => image.fmid.isNotEmpty))
        image.fmid: image,
    };
  }
}
