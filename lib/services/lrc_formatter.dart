import '../models/music_models.dart';

abstract final class LrcFormatter {
  static String formatTimestamp(Duration time) {
    final safe = time.isNegative ? Duration.zero : time;
    final minutes = safe.inMinutes.toString().padLeft(2, '0');
    final seconds = safe.inSeconds.remainder(60).toString().padLeft(2, '0');
    final centiseconds = (safe.inMilliseconds.remainder(1000) ~/ 10)
        .toString()
        .padLeft(2, '0');
    return '$minutes:$seconds.$centiseconds';
  }

  static String? buildFullLrc(List<LyricLine> lines) {
    if (lines.isEmpty) return null;
    final buffer = StringBuffer();
    for (var index = 0; index < lines.length; index++) {
      final line = lines[index];
      if (index > 0) {
        buffer.write('\n');
      }
      buffer
        ..write('[')
        ..write(formatTimestamp(line.time))
        ..write(']')
        ..write(line.text);
    }
    return buffer.toString();
  }

  static final RegExp _timestampTag = RegExp(
    r'\[[0-9]+:[0-9]{2}(?:[.:][0-9]{1,3})?\]',
  );

  static String? toPlainText(String? lrc) {
    if (lrc == null || lrc.isEmpty) return null;
    final plain = lrc
        .split('\n')
        .map((line) {
          var text = line;
          while (true) {
            final match = _timestampTag.matchAsPrefix(text);
            if (match == null) break;
            text = text.substring(match.end);
          }
          return text.trimRight();
        })
        .join('\n');
    return plain.trim().isEmpty ? null : plain;
  }
}
