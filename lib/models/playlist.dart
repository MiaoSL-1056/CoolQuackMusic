import 'model_parsing.dart';
import 'song.dart';

class PlaylistSummary {
  const PlaylistSummary({
    required this.id,
    required this.title,
    this.subtitle,
    this.coverUrl,
    this.songCount,
    this.playCount,
    this.isDefault,
    this.creatorName,
    this.creatorUserId,
    this.currentUserId,
    this.sourceGlobalId,
    this.sourceListId,
    this.type,
    this.source,
    this.listId,
    this.musiclibId,
  });

  final String id;
  final String title;
  final String? subtitle;
  final String? coverUrl;
  final int? songCount;
  final int? playCount;
  final int? isDefault;
  final String? creatorName;
  final String? creatorUserId;
  final String? currentUserId;
  final String? sourceGlobalId;
  final String? sourceListId;

  final int? type;

  final int? source;

  final String? listId;

  final String? musiclibId;

  bool get isLikedPlaylist => isDefault == 2 || title.trim() == '我喜欢';

  bool get isSystemDefaultCollect => isDefault == 1 || title.trim() == '默认收藏';

  bool get isCollectedAlbum {
    if (isLikedPlaylist) {
      return false;
    }

    if (type == 0 || type == 1) {
      return false;
    }
    if (isDefault == 0 || isDefault == 1 || isDefault == 2) {
      return false;
    }
    if (musiclibId != null && musiclibId!.isNotEmpty) {
      return sourceGlobalId == null || sourceGlobalId!.isEmpty;
    }

    if (sourceGlobalId != null && sourceGlobalId!.isNotEmpty) {
      return false;
    }
    return sourceListId != null && sourceListId!.isNotEmpty;
  }

  String? get albumId {
    if (!isCollectedAlbum) {
      return null;
    }
    if (musiclibId?.isNotEmpty == true) {
      return musiclibId;
    }
    if (sourceListId?.isNotEmpty == true) {
      return sourceListId;
    }
    return null;
  }

  bool get isCreatedPlaylist {
    if (isLikedPlaylist || isCollectedAlbum || isSystemDefaultCollect) {
      return false;
    }
    if (type == 0) {
      return true;
    }
    if (type == 1) {
      return false;
    }
    if (currentUserId != null &&
        currentUserId!.isNotEmpty &&
        creatorUserId != null &&
        creatorUserId!.isNotEmpty) {
      return currentUserId == creatorUserId;
    }
    return false;
  }

  bool get canEditTracks =>
      isLikedPlaylist || isCreatedPlaylist || isSystemDefaultCollect;

  bool get canDeleteOrUncollect =>
      !isLikedPlaylist &&
      !isSystemDefaultCollect &&
      (isCreatedPlaylist || type == 1 || isCollectedAlbum);

  bool get hasCollectionSource {
    return (sourceGlobalId != null && sourceGlobalId!.isNotEmpty) ||
        (sourceListId != null && sourceListId!.isNotEmpty);
  }

  PlaylistSummary copyWith({
    String? id,
    String? title,
    String? subtitle,
    String? coverUrl,
    int? songCount,
    int? playCount,
    int? isDefault,
    String? creatorName,
    String? creatorUserId,
    String? currentUserId,
    String? sourceGlobalId,
    String? sourceListId,
    int? type,
    int? source,
    String? listId,
    String? musiclibId,
  }) {
    return PlaylistSummary(
      id: id ?? this.id,
      title: title ?? this.title,
      subtitle: subtitle ?? this.subtitle,
      coverUrl: coverUrl ?? this.coverUrl,
      songCount: songCount ?? this.songCount,
      playCount: playCount ?? this.playCount,
      isDefault: isDefault ?? this.isDefault,
      creatorName: creatorName ?? this.creatorName,
      creatorUserId: creatorUserId ?? this.creatorUserId,
      currentUserId: currentUserId ?? this.currentUserId,
      sourceGlobalId: sourceGlobalId ?? this.sourceGlobalId,
      sourceListId: sourceListId ?? this.sourceListId,
      type: type ?? this.type,
      source: source ?? this.source,
      listId: listId ?? this.listId,
      musiclibId: musiclibId ?? this.musiclibId,
    );
  }

  PlaylistSummary mergeWithDetail(PlaylistSummary detail) {
    return copyWith(
      id: detail.id.isNotEmpty ? detail.id : null,
      title: detail.title,
      subtitle: detail.subtitle ?? subtitle,
      coverUrl: detail.coverUrl ?? coverUrl,
      songCount: detail.songCount ?? songCount,
      playCount: detail.playCount ?? playCount,
      isDefault: detail.isDefault ?? isDefault,
      creatorName: detail.creatorName ?? creatorName,
      creatorUserId: detail.creatorUserId ?? creatorUserId,
      currentUserId: detail.currentUserId ?? currentUserId,
      sourceGlobalId: detail.sourceGlobalId ?? sourceGlobalId,
      sourceListId: detail.sourceListId ?? sourceListId,
      type: detail.type ?? type,
      source: detail.source ?? source,
      listId: detail.listId ?? listId,
      musiclibId: detail.musiclibId ?? musiclibId,
    );
  }

  factory PlaylistSummary.fromRecommend(Map<String, dynamic> json) {
    final globalCollectionId = asString(json['global_collection_id']);
    final id = globalCollectionId ?? asString(json['specialid']) ?? '';
    return PlaylistSummary(
      id: id,
      title: asString(json['specialname']) ?? '未命名歌单',
      subtitle: asString(json['nickname']) ?? asString(json['intro']),
      coverUrl: normalizeImageUrl(asString(json['flexible_cover'])),
      playCount: asInt(json['play_count']),

      sourceGlobalId: globalCollectionId ?? id,
    );
  }

  factory PlaylistSummary.fromSearch(Map<String, dynamic> json) {
    final id = asString(json['gid']) ?? '';
    final nickname = asString(json['nickname']);
    return PlaylistSummary(
      id: id,
      title: asString(json['specialname']) ?? '未命名歌单',
      subtitle: nickname,
      coverUrl: normalizeImageUrl(asString(json['img'])),
      songCount: asInt(json['song_count']),
      playCount: asInt(json['total_play_count']),
      creatorName: nickname,
      sourceGlobalId: id.isEmpty ? null : id,
    );
  }

  factory PlaylistSummary.fromSimilar(Map<String, dynamic> json) {
    return PlaylistSummary(
      id: asString(json['global_collection_id']) ?? '',
      title: asString(json['collection_name']) ?? '未知歌单',
      coverUrl: normalizeImageUrl(
        asString(json['flexible_cover']) ?? asString(json['cover']),
      ),
      songCount: asInt(json['song_count']) ?? asInt(json['count']),
      playCount: asInt(json['heat']),
      creatorName: asString(json['user_name']),
    );
  }

  factory PlaylistSummary.fromUser(
    Map<String, dynamic> json, {
    String? currentUserId,
  }) {
    final creatorName = asString(json['list_create_username']);
    final sourceGlobalId = asString(json['list_create_gid']);
    final sourceListId = asString(json['list_create_listid']);
    return PlaylistSummary(
      id:
          sourceGlobalId ??
          asString(json['global_collection_id']) ??
          asString(json['listid']) ??
          '',
      title: asString(json['name']) ?? '我的歌单',
      subtitle: creatorName,
      coverUrl: normalizeImageUrl(asString(json['pic'])),
      songCount: asInt(json['count']),
      isDefault: asInt(json['is_def']) ?? asInt(json['is_default']),
      creatorName: creatorName,
      creatorUserId: asString(json['list_create_userid']),
      currentUserId: currentUserId,
      sourceGlobalId: sourceGlobalId,
      sourceListId: sourceListId,
      type: asInt(json['type']),
      source: asInt(json['source']),
      listId: asString(json['listid']),
      musiclibId: asString(json['musiclib_id']),
    );
  }

  factory PlaylistSummary.fromDetail(Map<String, dynamic> json) {
    return PlaylistSummary(
      id:
          asString(json['global_collection_id']) ??
          asString(json['listid']) ??
          '',
      title: asString(json['name']) ?? '歌单',
      subtitle:
          asString(json['list_create_username']) ?? asString(json['intro']),
      coverUrl: normalizeImageUrl(asString(json['pic'])),
      songCount: asInt(json['count']),
      playCount: asInt(json['heat']),
      isDefault: asInt(json['is_def']) ?? asInt(json['is_default']),
      creatorName: asString(json['list_create_username']),
      creatorUserId: asString(json['list_create_userid']),
      sourceGlobalId:
          asString(json['global_collection_id']) ??
          asString(json['list_create_gid']),
      sourceListId: asString(json['list_create_listid']),
      type: asInt(json['type']),
      source: asInt(json['source']),
      listId: asString(json['listid']),
      musiclibId: asString(json['musiclib_id']),
    );
  }

  factory PlaylistSummary.fromCache(Map<String, dynamic> json) {
    return PlaylistSummary(
      id: asString(json['id']) ?? '',
      title: asString(json['title']) ?? '我的歌单',
      subtitle: asString(json['subtitle']),
      coverUrl: asString(json['coverUrl']),
      songCount: asInt(json['songCount']),
      playCount: asInt(json['playCount']),
      isDefault: asInt(json['isDefault']),
      creatorName: asString(json['creatorName']),
      creatorUserId: asString(json['creatorUserId']),
      currentUserId: asString(json['currentUserId']),
      sourceGlobalId: asString(json['sourceGlobalId']),
      sourceListId: asString(json['sourceListId']),
      type: asInt(json['type']),
      source: asInt(json['source']),
      listId: asString(json['listId']),
      musiclibId: asString(json['musiclibId']),
    );
  }

  Map<String, dynamic> toCache() {
    return {
      'id': id,
      'title': title,
      'subtitle': subtitle,
      'coverUrl': coverUrl,
      'songCount': songCount,
      'playCount': playCount,
      'isDefault': isDefault,
      'creatorName': creatorName,
      'creatorUserId': creatorUserId,
      'currentUserId': currentUserId,
      'sourceGlobalId': sourceGlobalId,
      'sourceListId': sourceListId,
      'type': type,
      'source': source,
      'listId': listId,
      'musiclibId': musiclibId,
    };
  }
}

class PlaylistDetail {
  const PlaylistDetail({required this.info, required this.songs});

  final PlaylistSummary info;
  final List<Song> songs;
}

class SongPage {
  const SongPage({
    required this.songs,
    required this.rawItemCount,
    this.allSongs,
  });

  final List<Song> songs;

  final List<Song>? allSongs;

  final int rawItemCount;

  List<Song> get orderedSongs => allSongs ?? songs;

  int get unavailableCount =>
      rawItemCount > songs.length ? rawItemCount - songs.length : 0;
}

class ArtistIntroSection {
  const ArtistIntroSection({required this.title, required this.content});

  final String title;
  final String content;

  factory ArtistIntroSection.fromJson(Map<String, dynamic> json) {
    return ArtistIntroSection(
      title: asString(json['title']) ?? '',
      content: asString(json['content']) ?? '',
    );
  }
}

class ArtistDetail {
  const ArtistDetail({
    required this.id,
    required this.name,
    this.avatarUrl,
    this.birthday,
    this.intro,
    this.introSections = const [],
  });

  final String id;
  final String name;
  final String? avatarUrl;
  final String? birthday;

  final String? intro;

  final List<ArtistIntroSection> introSections;

  String get introText {
    final buffer = <String>[];
    final introBody = intro?.trim() ?? '';
    if (introBody.isNotEmpty) buffer.add(introBody);
    for (final section in introSections) {
      final title = section.title.trim();
      final content = section.content.trim();

      if (content.isEmpty) continue;

      if (content == introBody) continue;
      buffer.add(title.isEmpty ? content : '$title\n$content');
    }
    return buffer.join('\n\n');
  }

  factory ArtistDetail.fromJson(
    Map<String, dynamic> json, {
    required String id,
  }) {
    return ArtistDetail(
      id: id,
      name: asString(json['author_name']) ?? '未知歌手',
      avatarUrl: normalizeImageUrl(
        asString(json['sizable_avatar']) ?? asString(json['avatar']),
      ),
      birthday: asString(json['birthday']),
      intro: asString(json['intro']),
      introSections: asList(json['long_intro'])
          .whereType<Map<String, dynamic>>()
          .map(ArtistIntroSection.fromJson)
          .toList(),
    );
  }
}

class DailyRecommend {
  const DailyRecommend({
    required this.title,
    this.subtitle,
    this.coverUrl,
    required this.songs,
    this.fetchedAtMs,
  });

  final String title;
  final String? subtitle;
  final String? coverUrl;
  final List<Song> songs;

  final int? fetchedAtMs;

  bool get isForToday {
    final ms = fetchedAtMs;
    if (ms == null) return false;
    final fetched = DateTime.fromMillisecondsSinceEpoch(ms);
    final now = DateTime.now();
    return fetched.year == now.year &&
        fetched.month == now.month &&
        fetched.day == now.day;
  }

  factory DailyRecommend.fromJson(Map<String, dynamic> json) {
    final date = asString(json['creation_date']);
    return DailyRecommend(
      title: date == null ? '每日推荐' : '每日推荐 $date',
      subtitle: asString(json['sub_title']),
      coverUrl: normalizeImageUrl(asString(json['cover_img_url'])),
      songs: asList(json['song_list'])
          .whereType<Map<String, dynamic>>()
          .map(Song.fromDaily)
          .where((song) => song.hash.isNotEmpty)
          .toList(),

      fetchedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
  }

  Map<String, dynamic> toCache() => {
    'title': title,
    'subtitle': subtitle,
    'coverUrl': coverUrl,
    'songs': songs.map((s) => s.toCache()).toList(),
    'fetchedAtMs': fetchedAtMs,
  };

  factory DailyRecommend.fromCache(Map<String, dynamic> json) {
    return DailyRecommend(
      title: asString(json['title']) ?? '每日推荐',
      subtitle: asString(json['subtitle']),
      coverUrl: asString(json['coverUrl']),
      songs: asList(json['songs'])
          .whereType<Map<String, dynamic>>()
          .map(Song.fromCache)
          .where((song) => song.hash.isNotEmpty)
          .toList(),
      fetchedAtMs: asInt(json['fetchedAtMs']),
    );
  }
}

class ArtistAlbum {
  const ArtistAlbum({
    required this.id,
    required this.name,
    this.coverUrl,
    this.authorName,
    this.publishDate,
    this.intro,
    this.language,
  });

  final String id;
  final String name;
  final String? coverUrl;
  final String? authorName;
  final String? publishDate;
  final String? intro;

  final String? language;

  factory ArtistAlbum.fromJson(Map<String, dynamic> json) {
    return ArtistAlbum(
      id: asString(json['album_id']) ?? asString(json['id']) ?? '',
      name: asString(json['album_name']) ?? asString(json['name']) ?? '未知专辑',
      coverUrl: normalizeImageUrl(
        asString(json['sizable_cover']) ?? asString(json['cover']),
      ),
      authorName: asString(json['author_name']),
      publishDate: asString(json['publish_date']),
      intro: asString(json['intro']),
      language: asString(json['language']),
    );
  }
}
