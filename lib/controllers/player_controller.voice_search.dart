part of 'player_controller.dart';

mixin _PlayerVoiceSearch on _PlayerControllerBase {
  int _voiceSearchSeq = 0;

  String? _lastVoiceQueryText;
  DateTime? _lastVoiceQueryAt;

  Future<void> voiceSearchPlay(String query) async {
    if (_disposed) {
      return;
    }
    final normalizedQuery = query.trim();
    final now = DateTime.now();
    final lastAt = _lastVoiceQueryAt;
    if (normalizedQuery.isNotEmpty &&
        normalizedQuery == _lastVoiceQueryText &&
        lastAt != null &&
        now.difference(lastAt) < const Duration(milliseconds: 800)) {
      debugPrint('[coolquack][voice] 丢弃重复投递的语音: $normalizedQuery');
      return;
    }
    _lastVoiceQueryText = normalizedQuery;
    _lastVoiceQueryAt = now;
    final command = resolveVoiceSearchCommand(query);
    final control = command.control;
    var keyword = command.query;
    if (control != null) {
      _voiceSearchSeq++;

      final idle = currentSong == null && queue.isEmpty;
      final isToggle =
          control == VoiceSearchControl.play ||
          control == VoiceSearchControl.pause;
      if (idle && isToggle) {
        keyword = query.trim();
      } else {
        await _runVoiceSearchControl(control);
        return;
      }
    }

    if (keyword == null || keyword.isEmpty) {
      if (query.trim().isNotEmpty) {
        debugPrint('[coolquack][voice] 未解析出关键词: "$query"');
        _voiceNotify('没听清要听什么歌');
      }
      return;
    }

    final seq = ++_voiceSearchSeq;

    final intentSerial = _playbackIntentSerial;
    try {
      final songs = await _api.searchSongs(keyword, page: 1, pageSize: 100);
      if (seq != _voiceSearchSeq || _disposed) {
        debugPrint('[coolquack][voice] 丢弃过期搜索结果: "$keyword"');
        return;
      }
      if (intentSerial != _playbackIntentSerial) {
        debugPrint('[coolquack][voice] 用户已接管播放，丢弃搜索结果: "$keyword"');
        return;
      }
      if (songs.isEmpty) {
        _voiceNotify('没有找到「$keyword」');
        return;
      }
      final song = songs.first;
      if (voiceSearchMode == 'first') {
        final existingIndex = song.hash.isEmpty
            ? queue.indexWhere((item) => _isSameSongIdentity(item, song))
            : queue.indexWhere((item) => item.hash == song.hash);
        if (existingIndex >= 0) {
          await playSong(queue[existingIndex], queue: queue);
        } else {
          final newQueue = List<Song>.of(queue);

          final insertAt = currentIndex < 0 ? 0 : currentIndex + 1;
          newQueue.insert(insertAt, song);
          await playSong(song, queue: newQueue);
        }
      } else {
        await playSong(song, queue: songs);
      }

      if (errorMessage != null) {
        debugPrint('[coolquack][voice] 起播失败「${song.title}」: $errorMessage');
      } else if (!isPlaying && !isPreparing) {
        debugPrint('[coolquack][voice] 起播被状态机拦下「${song.title}」');
        _voiceNotify('暂时无法播放，请稍后重试');
      } else {
        debugPrint(
          '[coolquack][voice] 已起播「${song.title}」'
          '（mode=$voiceSearchMode, results=${songs.length}）',
        );
      }
    } catch (error) {
      if (seq != _voiceSearchSeq || _disposed) {
        return;
      }

      debugPrint('[coolquack][voice] 搜索失败: $error');
      _voiceNotify('语音点歌失败');
    }
  }

  void _voiceNotify(String message) {
    debugPrint('[coolquack][voice] 反馈: $message');
    unawaited(VoiceSearchService.instance.notifyUser(message));
  }

  Future<void> _runVoiceSearchControl(VoiceSearchControl control) async {
    debugPrint('[coolquack][voice] 播控指令: ${control.name}');
    final action = switch (control) {
      VoiceSearchControl.next => next(),
      VoiceSearchControl.previous => previous(),
      VoiceSearchControl.pause =>
        isPlaying ? togglePlay() : Future<void>.value(),
      VoiceSearchControl.play =>
        isPlaying ? Future<void>.value() : togglePlay(),
    };
    await action;
  }
}
