import 'package:flutter/foundation.dart';

/// 统一音源标识。
class SourceId {
  /// 主源（酷狗）：发现型区域永远绑定它。
  static const primary = 'kg';
  static const bilibili = 'bilibili';
}

/// 音源能力（探测得到，UI 据此置灰不支持的操作）。
@immutable
class SourceCapabilities {
  const SourceCapabilities({
    this.search = false,
    this.mediaUrl = false,
    this.lyric = false,
    this.recommend = false,
  });

  final bool search;
  final bool mediaUrl;
  final bool lyric;

  /// 推荐 / 排行榜：只有主源为 true。
  final bool recommend;

  SourceCapabilities copyWith({
    bool? search,
    bool? mediaUrl,
    bool? lyric,
    bool? recommend,
  }) => SourceCapabilities(
    search: search ?? this.search,
    mediaUrl: mediaUrl ?? this.mediaUrl,
    lyric: lyric ?? this.lyric,
    recommend: recommend ?? this.recommend,
  );
}

/// 音源初始化状态（UI 展示「初始化成功 / 失败」）。
enum SourceHealth { unknown, initializing, ready, failed }

/// 统一歌曲结果：所有适配器都映射到这里。
@immutable
class SongResult {
  const SongResult({
    required this.id,
    required this.name,
    required this.artist,
    required this.sourceId,
    this.album = '',
    this.coverUrl,
    this.duration,
    this.raw,
    this.isVideo = false,
    this.upName,
    this.playCount,
  });

  final String id;
  final String name;
  final String artist;
  final String sourceId;
  final String album;
  final String? coverUrl;
  final Duration? duration;

  /// 原始对象（播放时回查用，例如 B 站需要 bvid/cid）。
  final Object? raw;

  /// B 站条目是视频：UI 用 16:9 封面与「UP 主 + 播放量」副标题。
  final bool isVideo;
  final String? upName;
  final int? playCount;

  /// 跨源去重键：歌名 + 歌手归一化（去空格、小写、去括号内容）。
  String get dedupeKey {
    String norm(String s) {
      var t = s.toLowerCase();
      t = t.replaceAll(RegExp(r'[\(（\[【].*?[\)）\]】]'), '');
      t = t.replaceAll(RegExp(r'\s+'), '');
      return t;
    }

    return '${norm(name)}|${norm(artist)}';
  }

  Map<String, Object?> toMap() => {
    'id': id,
    'name': name,
    'artist': artist,
    'sourceId': sourceId,
    'album': album,
    'coverUrl': coverUrl,
    'isVideo': isVideo,
    'upName': upName,
    'playCount': playCount,
  };

  @override
  String toString() => 'SongResult($sourceId:$id $name - $artist)';
}

/// 播放地址解析结果。
@immutable
class MediaUrl {
  const MediaUrl({
    required this.url,
    this.headers = const {},
    this.userAgent,
  });

  final String url;
  final Map<String, String> headers;
  final String? userAgent;
}

/// 音源故障（桥接层统一包装，UI 只认这个）。
class SourceException implements Exception {
  SourceException(this.sourceId, this.message, {this.timeout = false});

  final String sourceId;
  final String message;
  final bool timeout;

  @override
  String toString() => '[$sourceId] $message${timeout ? '（超时）' : ''}';
}
