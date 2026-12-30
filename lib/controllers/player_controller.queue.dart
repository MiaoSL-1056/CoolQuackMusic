part of 'player_controller.dart';

mixin _PlayerQueue on _PlayerControllerBase {
  String get playbackModeLabel {
    return switch (playbackMode) {
      PlaybackMode.playlistLoop => '歌单循环',
      PlaybackMode.shuffle => '随机播放',
      PlaybackMode.singleLoop => '单曲循环',
    };
  }

  PlaybackMode cyclePlaybackMode() {
    playbackMode = switch (playbackMode) {
      PlaybackMode.playlistLoop => PlaybackMode.shuffle,
      PlaybackMode.shuffle => PlaybackMode.singleLoop,
      PlaybackMode.singleLoop => PlaybackMode.playlistLoop,
    };
    if (playbackMode == PlaybackMode.shuffle) {
      _shuffleQueue.reset(queue.length, currentIndex: currentIndex);
    }
    _scheduleSavePlaybackState();
    notifyListeners();
    return playbackMode;
  }

  Future<bool> addToQueue(Song song) async {
    final added = await addSongsToQueue([song]);
    return added > 0;
  }

  Future<bool> insertNext(Song song) => addToQueue(song);

  Future<void> playSongKeepingQueue(
    Song song, {
    List<Song>? fallbackQueue,
    Duration? initialPosition,
  }) async {
    if (queue.isEmpty) {
      final nextQueue = fallbackQueue != null && fallbackQueue.isNotEmpty
          ? List<Song>.of(fallbackQueue)
          : <Song>[song];
      await playSong(song, queue: nextQueue, initialPosition: initialPosition);
      return;
    }

    final current = currentSong;
    if (current != null && _isSameSongIdentity(current, song)) {
      if (!isPlaying) {
        await togglePlay();
      }
      return;
    }

    final existingIndex = queue.indexWhere(
      (item) => _isSameSongIdentity(item, song),
    );
    if (existingIndex >= 0) {
      await playSong(song, queue: queue, initialPosition: initialPosition);
      return;
    }

    final insertAt = (currentIndex >= 0 ? currentIndex + 1 : 0).clamp(
      0,
      queue.length,
    );
    final nextQueue = List<Song>.of(queue)..insert(insertAt, song);
    await playSong(song, queue: nextQueue, initialPosition: initialPosition);
  }

  Future<void> replaceQueue(List<Song> songs) async {
    if (songs.isEmpty) return;

    _isPersonalFmQueue = false;
    queue = List<Song>.of(songs);
    if (playbackMode == PlaybackMode.shuffle) {
      _shuffleQueue.reset(queue.length, currentIndex: currentIndex);
    }
    await _audioHandler.setSongQueue(
      queueSongs: queue,
      queueIndex: currentIndex,
      currentSong: currentSong,
    );
    _scheduleSavePlaybackState();
    notifyListeners();
  }

  Future<int> addSongsToQueue(List<Song> songs) async {
    if (songs.isEmpty) return 0;

    final currentSongKey = currentSong == null
        ? ''
        : (currentSong!.hash.isNotEmpty ? currentSong!.hash : currentSong!.id);
    final nextQueue = List<Song>.of(queue);
    final seen = <String>{};
    final toInsert = <Song>[];

    for (final song in songs) {
      final songKey = song.hash.isNotEmpty ? song.hash : song.id;
      if (songKey.isEmpty || songKey == currentSongKey) continue;
      if (!seen.add(songKey)) continue;

      final existingIndex = nextQueue.indexWhere((item) {
        final itemKey = item.hash.isNotEmpty ? item.hash : item.id;
        return itemKey.isNotEmpty && itemKey == songKey;
      });
      if (existingIndex >= 0) {
        nextQueue.removeAt(existingIndex);
      }
      toInsert.add(song);
    }

    if (toInsert.isEmpty) return 0;

    if (nextQueue.isEmpty) {
      nextQueue.addAll(toInsert);
    } else {
      final index = currentIndex;
      final insertIndex = index < 0
          ? 0
          : (index + 1).clamp(0, nextQueue.length);
      nextQueue.insertAll(insertIndex, toInsert);
    }

    queue = nextQueue;
    if (playbackMode == PlaybackMode.shuffle) {
      _shuffleQueue.reset(queue.length, currentIndex: currentIndex);
    }
    await _audioHandler.setSongQueue(
      queueSongs: queue,
      queueIndex: currentIndex,
      currentSong: currentSong,
    );
    _scheduleSavePlaybackState();
    notifyListeners();
    return toInsert.length;
  }

  @override
  Future<void> next() async {
    _handleManualPlay();
    await _advanceToNext();
  }

  @override
  Future<void> _advanceToNext() async {
    if (_isPersonalFmActive && _isAtQueueEnd) {
      await _loadNextPersonalFmBatch(isOverplay: false);
      return;
    }
    final nextSong = _nextSong();
    if (nextSong == null) return;
    await playSong(
      nextSong,
      queue: queue,
      preservePersonalFmSession: _isPersonalFmActive,
      userInitiated: false,
    );
  }

  Future<void> _seekToStartSafe() async {
    try {
      await seek(Duration.zero);
    } catch (error) {
      debugPrint('[KGGM][player] 回零失败: $error');
      errorMessage = '定位失败，请重试';
      notifyListeners();
    }
  }

  @override
  Future<void> previous() async {
    _handleManualPlay();
    if (queue.isEmpty) {
      await _seekToStartSafe();
      return;
    }

    if (_isPersonalFmActive) {
      final fmIndex = currentIndex;
      if (fmIndex > 0) {
        await playSong(
          queue[fmIndex - 1],
          queue: queue,
          preservePersonalFmSession: true,
          userInitiated: false,
        );
      } else {
        await _seekToStartSafe();
      }
      return;
    }

    if (playbackMode == PlaybackMode.shuffle) {
      if (queue.length == 1) {
        await _seekToStartSafe();
        return;
      }
      final prevIndex = _shuffleQueue.previous(queue.length);
      if (prevIndex >= 0 && prevIndex < queue.length) {
        await playSong(queue[prevIndex], queue: queue, userInitiated: false);
        return;
      }
    }

    final index = currentIndex;
    if (index > 0) {
      await playSong(queue[index - 1], queue: queue, userInitiated: false);
    } else {
      await _seekToStartSafe();
    }
  }

  void _maybePrecacheNext(Duration position) {
    final song = currentSong;
    if (song == null || duration <= Duration.zero) return;
    if (_precachedForSongHash == song.hash || _isPrecaching) return;

    final totalMs = duration.inMilliseconds;
    final currentMs = position.inMilliseconds;

    if (currentMs < 15000) return;
    final progress = totalMs > 0 ? currentMs / totalMs : 0.0;
    final remainMs = totalMs - currentMs;

    if (progress >= 0.70 || remainMs <= 25000) {
      _precachedForSongHash = song.hash;
      final next = _nextSong(peek: true);
      if (next != null && next.hash != song.hash) {
        unawaited(_precacheTrack(next));
      }
    }
  }

  Future<void> _precacheTrack(Song song) async {
    _isPrecaching = true;
    try {
      unawaited(loadLyrics(song));

      if (!isAudioPrecacheAllowed) {
        debugPrint('[KGGM][player] 蜂窝网络跳过音频预缓存: ${song.title}');
        return;
      }

      final local = downloadController?.localPathFor(song, audioQuality);
      if (local != null || song.source == SongSource.local) {
        return;
      }

      final playUrl = await _resolvePlayUrl(song);
      if (playUrl.url.isNotEmpty) {
        await downloadController?.cacheForPlayback(
          song,
          audioQuality,
          playUrl.url,
        );
      }
    } catch (e) {
      debugPrint('[KGGM][player] 预缓存失败静默忽略: ${song.title} ($e)');
    } finally {
      _isPrecaching = false;
    }
  }

  @visibleForTesting
  String? get precachedForSongHash => _precachedForSongHash;

  @visibleForTesting
  bool get isPrecaching => _isPrecaching;

  @visibleForTesting
  void maybePrecacheNext(Duration position) => _maybePrecacheNext(position);

  @visibleForTesting
  Future<void> precacheTrack(Song song) => _precacheTrack(song);

  @visibleForTesting
  Song? nextSong({bool peek = false}) => _nextSong(peek: peek);
}
