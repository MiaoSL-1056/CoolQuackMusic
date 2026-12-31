import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'lrc_formatter.dart';

class BluetoothLyricsService {
  static const _channel = MethodChannel('coolquack_music/bluetooth_lyrics');

  static const maxFullLyricChars = 32 * 1024;

  String? _lastLoggedSignature;

  static bool get isSupportedPlatform {
    return !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  }

  static String clip(String text, int max) {
    if (text.length <= max) return text;
    var end = max;
    final unit = text.codeUnitAt(end - 1);
    if (unit >= 0xD800 && unit <= 0xDBFF) end -= 1;
    return text.substring(0, end);
  }

  void _logResult({
    required bool ok,
    required String title,
    required String lyric,
    required String fullLyric,
    required int positionMs,
    required bool playing,
  }) {
    final summary =
        'title="$title" lyric="${clip(lyric, 24)}" '
        'pos=${positionMs}ms playing=$playing fullLrcLen=${fullLyric.length}';
    if (!ok) {
      debugPrint('[BluetoothLyrics] 广播失败（原生层返回 false）：$summary');
      return;
    }
    final signature = '$title|${fullLyric.isNotEmpty}';
    if (signature == _lastLoggedSignature) return;
    _lastLoggedSignature = signature;
    debugPrint('[BluetoothLyrics] 广播成功：$summary');
  }

  Future<void> broadcastMetaChanged({
    required String title,
    required String artist,
    String? album,
    String? lyric,
    String? fullLyric,
    required Duration position,
    required Duration duration,
    required bool playing,
    required int trackIndex,
    required int listSize,
  }) async {
    if (!isSupportedPlatform) return;

    final full = (fullLyric != null && fullLyric.length <= maxFullLyricChars)
        ? fullLyric
        : '';
    final plain = LrcFormatter.toPlainText(full) ?? '';
    try {
      final ok =
          await _channel.invokeMethod<bool>('broadcastMetaChanged', {
            'title': title,
            'artist': artist,
            'album': album ?? '',
            'lyric': lyric ?? '',
            'fullLyric': full,
            'plainLyric': plain,
            'positionMs': position.inMilliseconds,
            'durationMs': duration.inMilliseconds,
            'playing': playing,
            'track': trackIndex,
            'listSize': listSize,
          }) ??
          true;
      _logResult(
        ok: ok,
        title: title,
        lyric: lyric ?? '',
        fullLyric: full,
        positionMs: position.inMilliseconds,
        playing: playing,
      );
    } on MissingPluginException {
    } catch (e) {
      debugPrint('[BluetoothLyrics] 广播异常: $e');
    }
  }

  Future<void> broadcastPlayStateChanged({
    required String title,
    required String artist,
    String? album,
    required Duration position,
    required Duration duration,
    required bool playing,
  }) async {
    if (!isSupportedPlatform) return;
    try {
      await _channel.invokeMethod<void>('broadcastPlayStateChanged', {
        'title': title,
        'artist': artist,
        'album': album ?? '',
        'positionMs': position.inMilliseconds,
        'durationMs': duration.inMilliseconds,
        'playing': playing,
      });
    } on MissingPluginException {
    } catch (_) {}
  }
}
