import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../core/rust_api_client.dart';
import '../models/model_parsing.dart' show normalizeImageUrl;
import '../models/song.dart' show ArtistRef, PlayUrl, Song;
import '../src/rust/api.dart' as rust;

import '../src/rust/services/identify.dart' show IdentifyCandidate;

abstract class IdentifyCaptureBackend {
  Future<void> start({String source = 'mic'});

  Future<Uint8List?> stopAndCollect({int durationMs = 10000});

  Future<void> cancel();
}

class IdentifyService {
  IdentifyService._();

  static const Duration entryDebounce = Duration(milliseconds: 700);

  static DateTime? _lastEntryAt;

  static bool tryConsumeEntry() {
    final now = DateTime.now();
    final last = _lastEntryAt;
    if (last != null && now.difference(last) < entryDebounce) return false;
    _lastEntryAt = now;
    return true;
  }

  static const int _deadLinkProbeLimit = 8;

  static bool get isSupported {
    if (kIsWeb) return false;
    return Platform.isAndroid || Platform.isWindows || Platform.isLinux;
  }

  static bool get _useRustCapture =>
      !kIsWeb && (Platform.isWindows || Platform.isLinux);

  static IdentifyCaptureBackend platformDefault() =>
      _useRustCapture ? _RustCaptureBackend() : _AndroidCaptureBackend();

  static Future<List<({Song song, double confidence})>> identify(
    RustApiClient api,
    Uint8List pcm,
  ) async {
    final candidates = await api.identify(pcm);
    final seenHashes = <String>{};
    var matches = candidates.map(candidateToSong).where((match) {
      final hash = match.song.hash;
      if (hash.isEmpty || seenHashes.contains(hash)) return false;
      seenHashes.add(hash);
      return true;
    }).toList()..sort((a, b) => b.confidence.compareTo(a.confidence));
    matches = await _dropDeadLinks(api, matches);
    return matches;
  }

  static Future<List<({Song song, double confidence})>> _dropDeadLinks(
    RustApiClient api,
    List<({Song song, double confidence})> matches,
  ) async {
    if (matches.isEmpty) return matches;
    final probe = matches.take(_deadLinkProbeLimit).toList();
    final playable = await Future.wait(
      probe.map((match) => _isPlayable(api, match.song)),
    );
    final dead = <int>{};
    for (var i = 0; i < probe.length; i++) {
      if (!playable[i]) dead.add(i);
    }
    if (dead.isEmpty) return matches;
    debugPrint('[IdentifyService] 过滤 ${dead.length} 条死链候选');
    return [
      for (var i = 0; i < matches.length; i++)
        if (i >= probe.length || !dead.contains(i)) matches[i],
    ];
  }

  static Future<bool> _isPlayable(RustApiClient api, Song song) async {
    try {
      final json = await api.get('/song/url', {
        'hash': song.hash,
        'album_id': song.albumId,
        'album_audio_id': song.albumAudioId,
      });
      if (json is! Map) return true;
      final playUrl = PlayUrl.fromJson(Map<String, dynamic>.from(json));
      return playUrl.url.isNotEmpty || playUrl.privStatus != 0;
    } catch (_) {
      return true;
    }
  }

  static ({Song song, double confidence}) candidateToSong(IdentifyCandidate c) {
    final song = Song(
      id: c.albumAudioId.isNotEmpty ? c.albumAudioId : c.hash,
      title: c.name.isNotEmpty ? c.name : '未知歌曲',
      artist: c.singer.isNotEmpty ? c.singer : '未知艺人',
      hash: c.hash,
      albumId: c.albumId.isNotEmpty ? c.albumId : null,
      albumAudioId: c.albumAudioId.isNotEmpty ? c.albumAudioId : null,
      albumName: c.albumName.isNotEmpty ? c.albumName : null,
      coverUrl: c.cover.isNotEmpty ? _normalizeCover(c.cover) : null,
      duration: c.durationMs > 0 ? Duration(milliseconds: c.durationMs) : null,
      artists: c.singer.isNotEmpty
          ? [ArtistRef(id: '', name: c.singer)]
          : const [],
    );
    return (song: song, confidence: 1.0 - c.dist.clamp(0.0, 1.0));
  }

  static String _normalizeCover(String raw) {
    final url = raw.startsWith('http') ? raw : 'https://imge.kugou.com/$raw';

    return normalizeImageUrl(url)!;
  }
}

class _RustCaptureBackend implements IdentifyCaptureBackend {
  @override
  Future<void> start({String source = 'mic'}) {
    debugPrint('[IdentifyService] _RustCaptureBackend.start(source: $source)');
    return rust.identifyStartCapture(source: source);
  }

  @override
  Future<Uint8List?> stopAndCollect({int durationMs = 10000}) async {
    debugPrint(
      '[IdentifyService] _RustCaptureBackend.stopAndCollect(durationMs: $durationMs)',
    );
    try {
      final pcm = await rust.identifyCaptureSnapshot(durationMs: durationMs);
      debugPrint(
        '[IdentifyService] _RustCaptureBackend 收到 PCM 大小: ${pcm.length} 字节',
      );
      return pcm;
    } finally {
      await rust.identifyCancelCapture();
    }
  }

  @override
  Future<void> cancel() {
    debugPrint('[IdentifyService] _RustCaptureBackend.cancel()');
    return rust.identifyCancelCapture();
  }
}

class _AndroidCaptureBackend implements IdentifyCaptureBackend {
  static const _channel = MethodChannel('coolquack_music/audio_capture');

  @override
  Future<void> start({String source = 'mic'}) async {
    final granted = await _channel.invokeMethod<bool>('requestPermission');
    if (granted != true) {
      throw Exception('麦克风权限未授权');
    }
    await _channel.invokeMethod<dynamic>('start');
  }

  @override
  Future<Uint8List?> stopAndCollect({int durationMs = 10000}) =>
      _channel.invokeMethod<Uint8List>('stop', {'durationMs': durationMs});

  @override
  Future<void> cancel() => _channel.invokeMethod<dynamic>('cancel');
}
