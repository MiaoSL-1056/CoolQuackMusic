import 'package:flutter/foundation.dart';

class SourceId {
  static const primary = 'kg';
  static const bilibili = 'bilibili';
}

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

enum SourceHealth { unknown, initializing, ready, failed }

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

  final Object? raw;

  final bool isVideo;
  final String? upName;
  final int? playCount;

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

@immutable
class MediaUrl {
  const MediaUrl({required this.url, this.headers = const {}, this.userAgent});

  final String url;
  final Map<String, String> headers;
  final String? userAgent;
}

class SourceException implements Exception {
  SourceException(this.sourceId, this.message, {this.timeout = false});

  final String sourceId;
  final String message;
  final bool timeout;

  @override
  String toString() => '[$sourceId] $message${timeout ? '（超时）' : ''}';
}
