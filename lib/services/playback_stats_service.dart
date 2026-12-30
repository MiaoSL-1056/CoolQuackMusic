import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/music_models.dart';

class PlaybackStats {
  const PlaybackStats({
    this.totalPlays = 0,
    this.totalListenTime = Duration.zero,
    this.artistPlayCount = const {},
    this.songPlayCount = const {},
    this.firstPlayDate,
  });

  final int totalPlays;

  final Duration totalListenTime;

  final Map<String, int> artistPlayCount;

  final Map<String, int> songPlayCount;

  final DateTime? firstPlayDate;

  factory PlaybackStats.fromJson(Map<String, dynamic> json) {
    return PlaybackStats(
      totalPlays: json['totalPlays'] as int? ?? 0,
      totalListenTime: Duration(
        milliseconds: json['totalListenMs'] as int? ?? 0,
      ),
      artistPlayCount: Map<String, int>.from(
        json['artistPlayCount'] as Map? ?? const {},
      ),
      songPlayCount: Map<String, int>.from(
        json['songPlayCount'] as Map? ?? const {},
      ),
      firstPlayDate: json['firstPlayDate'] != null
          ? DateTime.fromMillisecondsSinceEpoch(json['firstPlayDate'] as int)
          : null,
    );
  }

  Map<String, dynamic> toJson() => {
    'totalPlays': totalPlays,
    'totalListenMs': totalListenTime.inMilliseconds,
    'artistPlayCount': artistPlayCount,
    'songPlayCount': songPlayCount,
    'firstPlayDate': firstPlayDate?.millisecondsSinceEpoch,
  };

  String get formattedListenTime {
    final h = totalListenTime.inHours;
    final m = totalListenTime.inMinutes.remainder(60);
    if (h > 0) return '$h小时$m分钟';
    if (m > 0) return '$m分钟';
    final s = totalListenTime.inSeconds;
    return s > 0 ? '$s秒' : '0秒';
  }

  List<MapEntry<String, int>> get topArtists {
    final entries = artistPlayCount.entries.toList();
    entries.sort((a, b) => b.value.compareTo(a.value));
    return entries.take(10).toList();
  }

  List<MapEntry<String, int>> get topSongs {
    final entries = songPlayCount.entries.toList();
    entries.sort((a, b) => b.value.compareTo(a.value));
    return entries.take(10).toList();
  }
}

class PlaybackStatsService {
  static const _key = 'playback_stats';

  Future<void> _mutationLock = Future.value();

  Future<void> _enqueueMutation(Future<void> Function() task) {
    final result = _mutationLock.then((_) => task());
    _mutationLock = result.catchError((Object _) {});
    return result;
  }

  Future<PlaybackStats> getStats() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return const PlaybackStats();
    try {
      final json = jsonDecode(raw);
      if (json is Map<String, dynamic>) {
        return PlaybackStats.fromJson(json);
      }
    } catch (_) {}
    return const PlaybackStats();
  }

  Future<void> recordPlay(Song song) {
    return _enqueueMutation(() async {
      final stats = await getStats();
      final artistCount = Map<String, int>.of(stats.artistPlayCount);
      final songCount = Map<String, int>.of(stats.songPlayCount);

      final artistKey = song.artist.trim().isEmpty ? '未知艺人' : song.artist;
      final songKey = song.title.trim().isEmpty ? '未知歌曲' : song.title;
      artistCount[artistKey] = (artistCount[artistKey] ?? 0) + 1;
      songCount[songKey] = (songCount[songKey] ?? 0) + 1;

      final updated = PlaybackStats(
        totalPlays: stats.totalPlays + 1,
        totalListenTime: stats.totalListenTime,
        artistPlayCount: artistCount,
        songPlayCount: songCount,
        firstPlayDate: stats.firstPlayDate ?? DateTime.now(),
      );
      await _save(updated);
    });
  }

  Future<void> addListenTime(Duration duration) {
    return _enqueueMutation(() async {
      if (duration <= Duration.zero) return;
      final stats = await getStats();
      final updated = PlaybackStats(
        totalPlays: stats.totalPlays,
        totalListenTime: stats.totalListenTime + duration,
        artistPlayCount: stats.artistPlayCount,
        songPlayCount: stats.songPlayCount,
        firstPlayDate: stats.firstPlayDate,
      );
      await _save(updated);
    });
  }

  Future<void> clear() {
    return _enqueueMutation(() async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_key);
    });
  }

  Future<void> _save(PlaybackStats stats) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(stats.toJson()));
  }
}
