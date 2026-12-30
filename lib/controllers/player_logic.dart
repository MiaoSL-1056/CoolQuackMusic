import 'dart:convert';
import 'dart:math' as math;

import '../models/music_models.dart';

abstract final class PlayerLyricLogic {
  static int activeIndex(List<LyricLine> lyrics, Duration position) {
    if (lyrics.isEmpty) {
      return -1;
    }
    var index = 0;
    for (var i = 0; i < lyrics.length; i++) {
      if (position >= lyrics[i].time) {
        index = i;
      } else {
        break;
      }
    }
    return index;
  }

  static Duration? estimatedLineDuration(
    List<LyricLine> lyrics,
    Duration totalDuration,
    int index,
  ) {
    if (index < 0 || index >= lyrics.length) {
      return null;
    }
    final explicit = lyrics[index].duration;
    if (explicit != null && explicit > Duration.zero) {
      return explicit;
    }
    if (index + 1 < lyrics.length) {
      final nextDuration = lyrics[index + 1].time - lyrics[index].time;
      if (nextDuration > Duration.zero) {
        return nextDuration;
      }
    }
    if (totalDuration > lyrics[index].time) {
      final tailDuration = totalDuration - lyrics[index].time;
      if (tailDuration > Duration.zero) {
        return tailDuration;
      }
    }
    return null;
  }
}

abstract final class PlayerLyricProgressLogic {
  static double forLine({
    required LyricLine line,
    required Duration position,
    Duration? lineDuration,
  }) {
    final fromWords = _fromWords(line.words, line.text.length, position);
    if (fromWords != null) return fromWords;

    final resolved = lineDuration ?? line.duration;
    final totalMs = resolved?.inMilliseconds ?? 0;
    if (totalMs <= 0) return 1.0;
    final elapsed = position.inMilliseconds - line.time.inMilliseconds;
    return (elapsed / totalMs).clamp(0.0, 1.0);
  }

  static double? _fromWords(
    List<LyricWord> words,
    int lineLength,
    Duration position,
  ) {
    if (words.isEmpty || lineLength <= 0) return null;
    var wordsLength = 0;
    for (final word in words) {
      wordsLength += word.text.length;
    }
    if (wordsLength <= 0) return null;

    var prefix = 0;
    for (var i = 0; i < words.length; i++) {
      final word = words[i];
      final startFrac = (prefix / lineLength).clamp(0.0, 1.0);
      final endFrac = ((prefix + word.text.length) / lineLength).clamp(
        0.0,
        1.0,
      );
      final wordStartMs = word.time.inMilliseconds;

      if (position.inMilliseconds < wordStartMs) {
        return startFrac;
      }
      final spanMs = word.duration.inMilliseconds;
      if (spanMs > 0 && position.inMilliseconds < wordStartMs + spanMs) {
        final ratio = (position.inMilliseconds - wordStartMs) / spanMs;
        return (startFrac + (endFrac - startFrac) * ratio).clamp(0.0, 1.0);
      }

      if (i == words.length - 1) return 1.0;
      prefix += word.text.length;
    }
    return 1.0;
  }
}

abstract final class PlayerLyricOffsetLogic {
  static Duration clamp(Duration value, Duration limit) {
    if (value > limit) return limit;
    if (value < -limit) return -limit;
    return value;
  }

  static String formatSeconds(Duration value) {
    final milliseconds = value.inMilliseconds.abs();
    final seconds = milliseconds / 1000;
    final text = seconds == seconds.roundToDouble()
        ? seconds.round().toString()
        : seconds.toStringAsFixed(1);
    return '$text 秒';
  }

  static String describe(Duration value) {
    if (value == Duration.zero) return '无偏移';
    final direction = value > Duration.zero ? '提前' : '延后';
    return '歌词$direction ${formatSeconds(value)}';
  }

  static String formatSigned(Duration value) {
    if (value == Duration.zero) return '0 秒';
    final sign = value > Duration.zero ? '+' : '−';
    return '$sign${formatSeconds(value)}';
  }
}

abstract final class PlayerPositionLogic {
  static Duration clamp(Duration value, Duration duration) {
    if (value < Duration.zero) {
      return Duration.zero;
    }
    if (duration > Duration.zero && value > duration) {
      return duration;
    }
    return value;
  }
}

abstract final class PlayerPlaybackLogic {
  static bool shouldRestartTrackOnPlay({
    required bool completed,
    required Duration? duration,
    required Duration position,
  }) {
    if (!completed) return false;
    if (duration == null || duration <= Duration.zero) return true;
    return position >= duration - const Duration(seconds: 1);
  }

  static bool isTailStalled({
    required bool ctrlPlaying,
    required Duration builtAt,
    required Duration now,
    Duration positionEpsilon = const Duration(milliseconds: 150),
  }) {
    if (!ctrlPlaying) return false;
    return (now - builtAt).inMilliseconds.abs() <=
        positionEpsilon.inMilliseconds;
  }
}

abstract final class PlayerNetworkRecoveryLogic {
  static bool shouldGiveUp({
    required bool disposed,
    required bool playing,
    required bool preparing,
    required bool changingSource,
    required bool tailSkipExhausted,
    required bool hasError,
    required bool sameSong,
    required DateTime? since,
    required DateTime now,
    required Duration budget,
    required int attempts,
    required int maxAttempts,
  }) {
    if (disposed) return true;
    if (playing || preparing || changingSource) return true;
    if (!hasError || tailSkipExhausted) return true;
    if (!sameSong) return true;
    if (attempts >= maxAttempts) return true;
    if (since != null && now.difference(since) >= budget) return true;
    return false;
  }
}

abstract final class PlayerQualityLogic {
  static AudioQuality? nextLowerQuality(AudioQuality quality) {
    switch (quality) {
      case AudioQuality.lossless:
        return AudioQuality.high;
      case AudioQuality.high:
        return AudioQuality.standard;
      case AudioQuality.standard:
        return null;
    }
  }
}

abstract final class PlayerEqualizerLogic {
  static List<int> levelsForBandCount(List<int> source, int count) {
    if (count <= 0) {
      return const [];
    }
    if (source.length == count) {
      return List<int>.of(source);
    }
    if (source.length == 1) {
      return List<int>.filled(count, source.first);
    }

    return [
      for (var index = 0; index < count; index++)
        source[((index / math.max(1, count - 1)) * (source.length - 1))
            .round()],
    ];
  }

  static List<int> restoreLevels(String? raw, List<int> defaultLevels) {
    if (raw == null || raw.isEmpty) {
      return List<int>.of(defaultLevels);
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        final levels = decoded
            .whereType<num>()
            .map((value) => value.round())
            .toList();
        if (levels.isNotEmpty) {
          return levelsForBandCount(levels, defaultLevels.length);
        }
      }
    } catch (_) {}
    return List<int>.of(defaultLevels);
  }
}
