import 'package:flutter_lyric/core/lyric_model.dart' as fl;
import '../models/music_models.dart' as models;

fl.LyricModel convertToFlutterLyricModel(
  List<models.LyricLine> lyrics, {
  bool showTranslation = true,
  bool showRomanization = false,
}) {
  final lines = <fl.LyricLine>[];

  for (var i = 0; i < lyrics.length; i++) {
    final line = lyrics[i];
    final start = line.time;

    final end = i + 1 < lyrics.length
        ? lyrics[i + 1].time
        : start + const Duration(seconds: 5);

    List<fl.LyricWord>? words;
    if (line.words.isNotEmpty) {
      words = line.words.map((w) {
        final wordStart = w.time;
        final wordEnd = w.time + w.duration;
        return fl.LyricWord(text: w.text, start: wordStart, end: wordEnd);
      }).toList();
    }

    String? translationText;
    if (showTranslation &&
        line.translation != null &&
        line.translation!.isNotEmpty) {
      translationText = line.translation;
    } else if (showRomanization &&
        line.romanization != null &&
        line.romanization!.isNotEmpty) {
      translationText = line.romanization;
    }

    lines.add(
      fl.LyricLine(
        start: start,
        end: end,
        text: line.text,
        translation: translationText,
        words: words,
      ),
    );
  }

  return fl.LyricModel(lines: lines);
}
