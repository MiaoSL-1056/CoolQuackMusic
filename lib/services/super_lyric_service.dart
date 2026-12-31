import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/music_models.dart';

class SuperLyricWordData {
  const SuperLyricWordData({
    required this.word,
    required this.startTime,
    required this.endTime,
  });

  final String word;
  final Duration startTime;
  final Duration endTime;

  Map<String, dynamic> toMap() => {
    'word': word,
    'startTime': startTime.inMilliseconds,
    'endTime': endTime.inMilliseconds,
  };
}

class SuperLyricService {
  static const _channel = MethodChannel('coolquack_music/super_lyric');

  bool _registered = false;

  static bool get isSupportedPlatform {
    return !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  }

  Future<bool> isAvailable() async {
    if (!isSupportedPlatform) return false;
    try {
      final result = await _channel.invokeMethod<bool>('isAvailable');
      return result ?? false;
    } on MissingPluginException {
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> registerPublisher() async {
    if (!isSupportedPlatform) return false;
    if (_registered) return true;
    try {
      final result = await _channel.invokeMethod<bool>('registerPublisher');
      final ok = result ?? false;
      _registered = ok;
      debugPrint('[SuperLyric] registerPublisher -> $ok');
      return ok;
    } on MissingPluginException {
      debugPrint('[SuperLyric] registerPublisher: MissingPluginException');
      return false;
    } catch (e) {
      debugPrint('[SuperLyric] registerPublisher failed: $e');
      return false;
    }
  }

  Future<void> unregisterPublisher() async {
    if (!isSupportedPlatform || !_registered) return;
    try {
      await _channel.invokeMethod<void>('unregisterPublisher');
      _registered = false;
    } on MissingPluginException {
    } catch (_) {}
  }

  Future<void> sendLyric({
    required Song song,
    required LyricLine line,
    Duration? lineEndTime,
  }) async {
    if (!isSupportedPlatform) return;
    final int endMs;
    if (lineEndTime != null) {
      endMs = lineEndTime.inMilliseconds;
    } else if (line.duration != null) {
      endMs = line.time.inMilliseconds + line.duration!.inMilliseconds;
    } else {
      endMs = line.time.inMilliseconds;
    }

    final List<Map<String, dynamic>> words;
    if (line.words.isNotEmpty) {
      words = line.words.map((w) {
        final start = w.time.inMilliseconds;
        return SuperLyricWordData(
          word: w.text,
          startTime: Duration(milliseconds: start),
          endTime: Duration(milliseconds: start + w.duration.inMilliseconds),
        ).toMap();
      }).toList();
    } else {
      words = const [];
    }

    if (!_registered) {
      final ok = await registerPublisher();
      if (!ok) {
        debugPrint('[SuperLyric] sendLyric skipped: not registered');
        return;
      }
    }

    try {
      await _channel.invokeMethod<void>('sendLyric', {
        'title': song.title,
        'artist': song.artist,
        'album': song.albumName ?? '',
        'lyricText': line.text,
        'lyricStartTime': line.time.inMilliseconds,
        'lyricEndTime': endMs,
        'secondaryText': line.romanization,
        'translationText': line.translation,
        'words': words,
      });
    } on MissingPluginException {
      debugPrint('[SuperLyric] sendLyric: MissingPluginException');
    } catch (e) {
      debugPrint('[SuperLyric] sendLyric failed: $e');
    }
  }

  Future<void> sendStop() async {
    if (!isSupportedPlatform) return;
    if (!_registered) {
      final ok = await registerPublisher();
      if (!ok) return;
    }
    try {
      await _channel.invokeMethod<void>('sendStop');
    } on MissingPluginException {
      debugPrint('[SuperLyric] sendStop: MissingPluginException');
    } catch (e) {
      debugPrint('[SuperLyric] sendStop failed: $e');
    }
  }

  Future<Map<String, dynamic>?> debugState() async {
    if (!isSupportedPlatform) return null;
    try {
      final result = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'debugState',
      );
      return result?.cast<String, dynamic>();
    } catch (e) {
      debugPrint('[SuperLyric] debugState failed: $e');
      return null;
    }
  }
}
