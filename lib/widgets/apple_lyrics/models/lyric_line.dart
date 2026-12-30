library;

import 'package:flutter/foundation.dart';

class LyricWord {
  final int startTime;

  final int duration;

  final String text;

  const LyricWord({
    required this.startTime,
    required this.duration,
    required this.text,
  });

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LyricWord &&
          runtimeType == other.runtimeType &&
          startTime == other.startTime &&
          duration == other.duration &&
          text == other.text;

  @override
  int get hashCode => Object.hash(startTime, duration, text);

  @override
  String toString() =>
      'LyricWord(startTime: $startTime, duration: $duration, text: \'$text\')';
}

class LyricLine {
  final int startTime;

  final int duration;

  final String text;

  final List<LyricWord> words;

  final String? translation;

  final String? roma;

  final String? agentId;

  const LyricLine({
    required this.startTime,
    required this.duration,
    required this.text,
    this.words = const [],
    this.translation,
    this.roma,
    this.agentId,
  });

  bool get hasWordTiming => words.isNotEmpty;

  int get endTime => startTime + duration;

  LyricLine copyWith({
    int? startTime,
    int? duration,
    String? text,
    List<LyricWord>? words,
    String? translation,
    String? roma,
    String? agentId,
    bool clearTranslation = false,
    bool clearRoma = false,
    bool clearAgentId = false,
  }) {
    return LyricLine(
      startTime: startTime ?? this.startTime,
      duration: duration ?? this.duration,
      text: text ?? this.text,
      words: words ?? this.words,
      translation: clearTranslation ? null : (translation ?? this.translation),
      roma: clearRoma ? null : (roma ?? this.roma),
      agentId: clearAgentId ? null : (agentId ?? this.agentId),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LyricLine &&
          runtimeType == other.runtimeType &&
          startTime == other.startTime &&
          duration == other.duration &&
          text == other.text &&
          translation == other.translation &&
          roma == other.roma &&
          agentId == other.agentId &&
          listEquals(words, other.words);

  @override
  int get hashCode => Object.hash(
    startTime,
    duration,
    text,
    translation,
    roma,
    agentId,
    Object.hashAll(words),
  );

  @override
  String toString() =>
      'LyricLine(startTime: $startTime, duration: $duration, text: \'$text\', '
      'words: ${words.length}, translation: ${translation == null ? 'null' : '\'$translation\''}, '
      'roma: ${roma == null ? 'null' : '\'$roma\''}, '
      'agentId: ${agentId == null ? 'null' : '\'$agentId\''})';
}
