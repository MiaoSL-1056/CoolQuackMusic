enum VoiceSearchControl { next, previous, pause, play }

class VoiceSearchCommand {
  const VoiceSearchCommand.control(this.control) : query = null;

  const VoiceSearchCommand.search(this.query) : control = null;

  final VoiceSearchControl? control;

  final String? query;

  @override
  String toString() => control != null
      ? 'VoiceSearchCommand.control(${control!.name})'
      : 'VoiceSearchCommand.search(${query == null ? 'null' : '"$query"'})';
}

const String _edgeChars = '。！？，、,.!?~～：:；;…—《》「」『』【】（）()“”"‘’\'';

const List<String> _politePrefixes = <String>[
  '请帮我播放一下',
  '请帮我播放',
  '帮我播放一下',
  '给我播放一下',
  '帮我放一下',
  '给我放一下',
  '帮我搜一下',
  '麻烦播放一下',
  '麻烦播放',
  '麻烦放',
  '请播放',
  '请放',
  '帮我播放',
  '帮我放',
  '帮我搜',
  '帮我找',
  '给我播放',
  '给我放',
  '帮我点一首',
  '给我来一首',
  '给我点一首',
  '播放一下',
  '播放',
  '放一首',
  '放一下',
  '来一首',
  '来首',
  '点一首',
  '点首歌',
  '点歌',
  '我要听一下',
  '我要听',
  '我想听一下',
  '我想听',
  '搜一下',
  '搜索',
  '搜',
  '听一下',
  '唱一首',
  '唱首',
];

const Set<String> _fillerOnlyPhrases = <String>{
  '一下',
  '吧',
  '啊',
  '呀',
  '嘛',
  '呢',
  '歌曲',
  '歌',
  '一首',
  '首歌',
  '一首歌',
};

final List<String> _politePrefixesLongestFirst = List<String>.of(
  _politePrefixes,
)..sort((a, b) => b.length.compareTo(a.length));

const List<String> _trailingParticles = <String>['一下', '吧', '啊', '呀', '嘛', '呢'];

const Set<String> _searchOnlyPrefixes = <String>{
  '帮我搜',
  '帮我找',
  '搜一下',
  '搜索',
  '搜',
};

const Set<String> _nextPhrases = <String>{
  '下一首',
  '下一曲',
  '下首',
  '下首歌',
  '下一首歌',
  '下一首歌曲',
  '下一支',
  '切歌',
  '切下一首',
  '换一首',
  '换下一首',
  '换歌',
  '跳一首',
  '跳下一首',
  '跳过',
  '再来一首',
  '再来一曲',
  '往后切',
  'next',
  'next song',
  'next track',
  'next one',
  'skip',
  'skip track',
};

const Set<String> _previousPhrases = <String>{
  '上一首',
  '上一曲',
  '上首',
  '上首歌',
  '上一首歌',
  '上一支',
  '上一曲目',
  '回上一首',
  '回上一曲',
  '回退一首',
  '切上一首',
  '前一首',
  '前一首歌',
  '退一首',
  '退一曲',
  '倒一首',
  '往前切',
  'previous',
  'prev track',
  'prev',
  'previous track',
  'previous one',
};

const Set<String> _pausePhrases = <String>{
  '暂停',
  '暂停播放',
  '暂停一下',
  '暂停这首歌',
  '停止',
  '停止播放',
  '停止这首歌',
  '停下来',
  '停下',
  '停一下',
  '停一停',
  '停',
  '停了',
  '别放了',
  '别唱了',
  '别唱',
  '不要放了',
  '不要唱了',
  'pause',
  'pause music',
  'stop',
  'stop music',
};

const Set<String> _playPhrases = <String>{
  '继续',
  '继续播放',
  '接着放',
  '接着播',
  '开始播放',
  '开始',
  '播放',
  'play',
  'play music',
  'resume',
  'resume music',
};

VoiceSearchCommand resolveVoiceSearchCommand(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) {
    return const VoiceSearchCommand.search(null);
  }
  final normalized = _normalize(trimmed);
  if (normalized.isEmpty) {
    return const VoiceSearchCommand.search(null);
  }

  final stripped = _normalize(_stripPolitePrefix(normalized));
  if (stripped.isEmpty || _fillerOnlyPhrases.contains(stripped.toLowerCase())) {
    if (_searchOnlyPrefixes.contains(normalized.toLowerCase())) {
      return const VoiceSearchCommand.search(null);
    }
    return const VoiceSearchCommand.control(VoiceSearchControl.play);
  }
  final control = _matchControl(stripped);
  if (control != null) {
    return VoiceSearchCommand.control(control);
  }

  return VoiceSearchCommand.search(stripped);
}

String _normalize(String input) {
  var start = 0;
  var end = input.length;
  bool isEdge(String unit) => unit.trim().isEmpty || _edgeChars.contains(unit);
  while (start < end && isEdge(input[start])) {
    start++;
  }
  while (end > start && isEdge(input[end - 1])) {
    end--;
  }

  return input.substring(start, end).replaceAll(RegExp(r'\s+'), ' ');
}

String _stripPolitePrefix(String text) {
  final lower = text.toLowerCase();
  for (final prefix in _politePrefixesLongestFirst) {
    if (!lower.startsWith(prefix)) {
      continue;
    }

    return text.substring(prefix.length).trim();
  }
  return text;
}

VoiceSearchControl? _matchControl(String text) {
  final candidate = _stripTrailingParticles(text.toLowerCase());
  if (_matchesPhraseTable(_nextPhrases, candidate)) {
    return VoiceSearchControl.next;
  }
  if (_matchesPhraseTable(_previousPhrases, candidate)) {
    return VoiceSearchControl.previous;
  }
  if (_matchesPhraseTable(_pausePhrases, candidate)) {
    return VoiceSearchControl.pause;
  }
  if (_matchesPhraseTable(_playPhrases, candidate)) {
    return VoiceSearchControl.play;
  }
  return null;
}

bool _matchesPhraseTable(Set<String> table, String sentence) {
  if (table.contains(sentence)) {
    return true;
  }
  final words = sentence.split(' ');
  if (words.length < 2) {
    return false;
  }
  for (final phrase in table) {
    final phraseWords = phrase.split(' ');
    if (phraseWords.length != words.length) {
      continue;
    }
    var same = true;
    for (var i = 0; i < words.length; i++) {
      if (words[i] != phraseWords[i]) {
        same = false;
        break;
      }
    }
    if (same) {
      return true;
    }
  }
  return false;
}

String _stripTrailingParticles(String text) {
  var result = text;
  var stripped = true;
  while (stripped) {
    stripped = false;
    for (final particle in _trailingParticles) {
      if (result.length <= particle.length || !result.endsWith(particle)) {
        continue;
      }
      result = result.substring(0, result.length - particle.length).trim();
      stripped = true;
      break;
    }
  }
  return result;
}
