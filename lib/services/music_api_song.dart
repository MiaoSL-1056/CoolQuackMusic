part of 'music_api.dart';

mixin _MusicApiSong on _MusicApiBase {
  Future<MusicCommentResponse> musicComments(
    String mixsongid, {
    int page = 1,
    int pageSize = 30,
  }) async {
    final json = asMap(
      await _client.get('/comment/music', {
        'mixsongid': mixsongid,
        'page': page,
        'pagesize': pageSize,
      }),
    );
    final response = MusicCommentResponse.fromJson(json);

    final status = response.status ?? asInt(json['status']);
    final errorCode = response.errorCode ?? asInt(json['error_code']);
    final ok =
        (status == null || status == 1 || status == 200) &&
        (errorCode == null || errorCode == 0);
    if (!ok && (response.list == null || response.list!.isEmpty)) {
      throw ApiException(
        response.message ?? response.msg ?? '评论服务暂不可用',
        statusCode: errorCode,
      );
    }
    return response;
  }

  Future<SongClimax?> songClimax(String hash) async {
    final raw = await _client.get('/song/climax', {'hash': hash});
    final json = asMap(raw);
    final items = raw is List ? raw : asList(json['data']);
    for (final item in items.whereType<Map<String, dynamic>>()) {
      final climax = SongClimax.fromJson(item);
      if (climax.isValid) return climax;
    }
    return null;
  }

  Future<PlayUrl> songUrl(
    Song song, {
    AudioQuality quality = AudioQuality.standard,
    bool hashOnly = false,
  }) async {
    final albumAudioId = song.albumAudioId;
    final numericAlbumAudioId =
        albumAudioId != null && RegExp(r'^\d+$').hasMatch(albumAudioId)
        ? albumAudioId
        : null;
    final albumId = song.albumId;
    final raw = await _client.get('/song/url', {
      'hash': song.hash,
      'quality': quality.apiValue,
      if (!hashOnly) ...{
        if (albumId != null && albumId.isNotEmpty) 'album_id': albumId,
        'album_audio_id': ?numericAlbumAudioId,
      },
      'free_part': false,
    });

    if (raw == null) {
      throw ApiException('播放地址响应为空，请稍后重试');
    }
    final json = asMap(raw);
    if (json.isEmpty) {
      throw ApiException('播放地址响应异常，请稍后重试');
    }
    final status = asInt(json['status']);
    final errorCode = asInt(json['error_code']);
    final ok =
        (status == null || status == 1 || status == 200) &&
        (errorCode == null || errorCode == 0);
    final playUrl = PlayUrl.fromJson(json);
    if (!ok) {
      if (playUrl.requiresVip) throw const VipRequiredException();
      throw ApiException(
        asString(json['msg']) ?? asString(json['message']) ?? '播放地址获取失败',
      );
    }
    if (playUrl.url.isEmpty && playUrl.requiresVip) {
      throw const VipRequiredException();
    }
    return playUrl;
  }

  Future<CloudDriveResult> cloudDrive({int page = 1, int pageSize = 30}) async {
    final json = asMap(
      await _client.get('/user/cloud', {'page': page, 'pagesize': pageSize}),
    );
    final info = CloudDriveInfo.fromJson(json);
    final songs = asList(json['list'])
        .whereType<Map<String, dynamic>>()
        .map(CloudDriveSongMeta.fromJson)
        .where((item) => item.song.hash.isNotEmpty)
        .map((item) => item.song)
        .toList();
    return CloudDriveResult(info: info, songs: songs);
  }

  Future<PlayUrl> cloudSongUrl(Song song) async {
    final json = asMap(
      await _client.get('/user/cloud/url', {
        'hash': song.hash,
        'album_audio_id': song.albumAudioId,
        'audio_id': song.albumAudioId,
        'name': song.title,
      }),
    );
    final url = asString(json['url']) ?? '';
    final hash = asString(json['hash']) ?? song.hash;
    return PlayUrl(url: url, hash: hash);
  }
}
