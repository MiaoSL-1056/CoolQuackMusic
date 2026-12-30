import 'dart:convert';
import 'dart:io';

import 'package:charset/charset.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../models/music_models.dart';
import 'cache_service.dart';
import 'local_song_matcher.dart';
import 'music_api.dart';

class LocalLyricsService {
  LocalLyricsService({
    required MusicApi api,
    CacheService? cache,
    Future<String?> Function(Song song)? embeddedLyricsReader,
    Duration requestTimeout = _defaultRequestTimeout,
  }) : _api = api,
       _cache = cache,
       _embeddedLyricsReader = embeddedLyricsReader ?? _noEmbeddedLyrics,
       _requestTimeout = requestTimeout;

  final MusicApi _api;
  final CacheService? _cache;

  final Future<String?> Function(Song song) _embeddedLyricsReader;

  final Duration _requestTimeout;

  static const _defaultRequestTimeout = Duration(seconds: 10);

  static const _maxSidecarBytes = 2 * 1024 * 1024;

  static const _maxCandidateAttempts = 3;

  static const _searchPageSize = 20;

  final Map<String, Future<List<LyricLine>>> _inFlight = {};

  Future<List<LyricLine>> load(Song song) {
    final key = song.id;
    final running = _inFlight[key];
    if (running != null) {
      return running;
    }

    final future = _load(song).then((lines) {
      debugPrint('[KGGM][歌词] 本地歌词就绪: ${song.title} → ${lines.length} 行');
      return lines;
    });
    _inFlight[key] = future;

    future.whenComplete(() => _inFlight.remove(key)).ignore();
    return future;
  }

  Future<List<LyricLine>> _load(Song song) async {
    final sidecarLines = await _readSidecarLyrics(song.id);
    if (sidecarLines.isNotEmpty) {
      return sidecarLines;
    }

    String? plainEmbeddedLyrics;
    try {
      final embedded = await _embeddedLyricsReader(song);
      final lines = parseLyrics(embedded);
      if (lines.isNotEmpty) {
        return lines;
      }
      if (embedded != null && embedded.trim().isNotEmpty) {
        plainEmbeddedLyrics = embedded.trim();
      }
    } catch (error) {
      debugPrint('[KGGM][歌词] 读取本地内嵌歌词失败: $error');
    }

    final signature = await _signature(song);
    final cacheKey = _cacheKey(song.id);
    try {
      final cached = await _cache?.read<List<LyricLine>>(
        cacheKey,
        decode: (json) => json['signature'] == signature
            ? (json['lines'] as List? ?? const [])
                  .whereType<Map<String, dynamic>>()
                  .map(LyricLine.fromCache)
                  .toList()
            : const [],

        ttl: const Duration(days: 30),
      );
      if (cached != null && cached.data.isNotEmpty) {
        return cached.data;
      }
    } catch (error) {
      debugPrint('[KGGM][歌词] 读取本地歌词缓存失败: $error');
    }

    final identity = LocalSongIdentity.fromSong(song);
    if (identity.isSearchable) {
      try {
        final results = await _api
            .searchSongs(identity.query, pageSize: _searchPageSize)
            .timeout(_requestTimeout);
        for (final candidate
            in identity.matchCandidates(results).take(_maxCandidateAttempts)) {
          try {
            final lines = await _api.lyrics(candidate).timeout(_requestTimeout);
            if (lines.isEmpty) {
              continue;
            }
            await _writeCache(cacheKey, signature, candidate.hash, lines);
            return lines;
          } catch (error) {
            debugPrint('[KGGM][歌词] 拉取匹配候选歌词失败: $error');
          }
        }
      } catch (error) {
        debugPrint('[KGGM][歌词] 本地歌曲在线匹配失败（静默降级）: $error');
      }
    }

    return _plainLyricsFallback(plainEmbeddedLyrics);
  }

  Future<List<LyricLine>> _readSidecarLyrics(String audioPath) async {
    final dot = audioPath.lastIndexOf('.');
    final slash = audioPath.lastIndexOf(RegExp(r'[/\\]'));
    final stem = dot > slash ? audioPath.substring(0, dot) : audioPath;
    for (final extension in const ['.lrc', '.LRC']) {
      try {
        final sidecar = File('$stem$extension');
        if (!await sidecar.exists()) {
          continue;
        }
        if (await sidecar.length() > _maxSidecarBytes) {
          debugPrint('[KGGM][歌词] 跳过超过 2MB 的歌词文件: ${sidecar.path}');
          continue;
        }
        final content = decodeLocalLyricBytes(await sidecar.readAsBytes());
        final lines = parseLyrics(content);
        if (lines.isNotEmpty) {
          return lines;
        }
      } catch (error) {
        debugPrint('[KGGM][歌词] 读取同名 .lrc 失败: $error');
      }
    }
    return const [];
  }

  Future<String> _signature(Song song) async {
    var fileSize = 0;
    var fileModifiedMs = 0;
    try {
      final stat = await File(song.id).stat();
      fileSize = stat.size;
      fileModifiedMs = stat.modified.millisecondsSinceEpoch;
    } catch (error) {
      debugPrint('[KGGM][歌词] 读取本地音频文件信息失败（按未知签名处理）: $error');
    }
    return jsonEncode([
      song.title,
      song.artist,
      song.duration?.inMilliseconds,
      fileSize,
      fileModifiedMs,
    ]);
  }

  Future<void> _writeCache(
    String key,
    String signature,
    String matchedHash,
    List<LyricLine> lines,
  ) async {
    final cache = _cache;
    if (cache == null) {
      return;
    }
    try {
      await cache.write(key, {
        'signature': signature,
        'matchedHash': matchedHash,
        'lines': lines.map((line) => line.toCache()).toList(),
      });
    } catch (error) {
      debugPrint('[KGGM][歌词] 写入本地歌词缓存失败: $error');
    }
  }

  static String _cacheKey(String path) =>
      'cache_local_lyric_v1_${sha1.convert(utf8.encode(path))}';

  static List<LyricLine> _plainLyricsFallback(String? plainText) {
    if (plainText == null) {
      return const [];
    }
    return [LyricLine(time: Duration.zero, text: plainText)];
  }

  static Future<String?> _noEmbeddedLyrics(Song song) async => null;
}

String decodeLocalLyricBytes(List<int> bytes) {
  if (bytes.length >= 2 &&
      ((bytes[0] == 0xff && bytes[1] == 0xfe) ||
          (bytes[0] == 0xfe && bytes[1] == 0xff))) {
    if (bytes.length.isOdd) {
      throw const FormatException('Truncated UTF-16 lyric');
    }
    final littleEndian = bytes[0] == 0xff;
    return String.fromCharCodes([
      for (var i = 2; i + 1 < bytes.length; i += 2)
        littleEndian
            ? bytes[i] | (bytes[i + 1] << 8)
            : (bytes[i] << 8) | bytes[i + 1],
    ]);
  }
  try {
    return utf8.decode(bytes);
  } on FormatException {
    return gbk.decode(bytes);
  }
}
