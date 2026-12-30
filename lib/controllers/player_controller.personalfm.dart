part of 'player_controller.dart';

const _kPersonalFmMaxQueueLength = _playbackStateMaxQueueSize;

mixin _PlayerPersonalFm on _PlayerControllerBase {
  @override
  bool get _isAtQueueEnd {
    final index = currentIndex;
    return index >= 0 && index == queue.length - 1;
  }

  @override
  bool _isSameQueue(List<Song> a, List<Song> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (_songIdentity(a[i]) != _songIdentity(b[i])) return false;
    }
    return true;
  }

  @override
  Future<bool> startPersonalFm({List<Song>? initialSongs}) async {
    if (_disposed || _isLoadingPersonalFm) {
      return false;
    }

    _handleManualPlay();
    final intentSerial = _playbackIntentSerial;
    _pendingPlaybackIntent = intentSerial;

    _isLoadingPersonalFm = true;
    final requestSerial = ++_personalFmRequestSerial;
    errorMessage = null;
    notifyListeners();
    try {
      final songs = initialSongs?.isNotEmpty == true
          ? List<Song>.of(initialSongs!)
          : await _api.personalFm();
      if (_disposed || requestSerial != _personalFmRequestSerial) {
        return false;
      }
      if (intentSerial != _playbackIntentSerial && isPlaying) {
        return true;
      }
      if (songs.isEmpty) {
        errorMessage = '暂时没有新的私人 FM 推荐';
        return false;
      }

      _isPersonalFmActive = true;

      _isPersonalFmQueue = true;
      await playSong(
        songs.first,
        queue: songs,
        preservePersonalFmSession: true,

        userInitiated: false,
        expectedIntent: intentSerial,
      );
      return errorMessage == null;
    } catch (error) {
      if (requestSerial == _personalFmRequestSerial) {
        errorMessage = error.toString();
      }
      return false;
    } finally {
      if (requestSerial == _personalFmRequestSerial) {
        if (_pendingPlaybackIntent == intentSerial) {
          _pendingPlaybackIntent = null;
        }
        _isLoadingPersonalFm = false;
        if (!_disposed) {
          notifyListeners();
        }
      }
    }
  }

  @override
  Future<void> _loadNextPersonalFmBatch({required bool isOverplay}) async {
    final song = currentSong;
    if (_disposed || !_isPersonalFmActive || song == null || !_isAtQueueEnd) {
      return;
    }
    if (_isLoadingPersonalFm) {
      return;
    }

    _isLoadingPersonalFm = true;
    final requestSerial = ++_personalFmRequestSerial;
    errorMessage = null;
    notifyListeners();
    try {
      var incoming = await _api.personalFm(
        hash: song.hash.isEmpty ? null : song.hash,
        songId: song.id.isEmpty ? null : song.id,
        playtime: smoothPosition.inSeconds,
        isOverplay: isOverplay,
      );
      if (_disposed || requestSerial != _personalFmRequestSerial) {
        return;
      }
      if (!_isPersonalFmActive || currentSong != song || !_isAtQueueEnd) {
        return;
      }

      var additions = _personalFmAdditions(incoming, song);
      if (additions.isEmpty) {
        incoming = await _api.personalFm();
        if (_disposed ||
            requestSerial != _personalFmRequestSerial ||
            !_isPersonalFmActive ||
            currentSong != song ||
            !_isAtQueueEnd) {
          return;
        }
        additions = _personalFmAdditions(incoming, song);
      }
      if (additions.isEmpty) {
        errorMessage = '私人 FM 暂时没有新的推荐歌曲';
        if (!_disposed) {
          Toast.info('私人 FM 暂时没有新的推荐歌曲，稍后再试');
        }
        return;
      }

      queue = [...queue, ...additions];
      if (queue.length > _kPersonalFmMaxQueueLength) {
        queue = queue.sublist(queue.length - _kPersonalFmMaxQueueLength);
      }
      await playSong(
        additions.first,
        queue: queue,
        preservePersonalFmSession: true,

        userInitiated: false,
      );
    } catch (error) {
      if (requestSerial == _personalFmRequestSerial) {
        errorMessage = error.toString();

        _completedSongHash = null;
        if (!_disposed) {
          Toast.error('私人 FM 加载失败，请稍后再试');
        }
      }
    } finally {
      if (requestSerial == _personalFmRequestSerial) {
        _isLoadingPersonalFm = false;
        if (!_disposed) {
          notifyListeners();
        }
      }
    }
  }

  List<Song> _personalFmAdditions(List<Song> incoming, Song current) {
    final currentIdentity = _songIdentity(current);
    final known = queue
        .map(_songIdentity)
        .where((identity) => identity.isNotEmpty)
        .toSet();
    final additions = <Song>[];
    for (final song in incoming) {
      final identity = _songIdentity(song);
      if (identity.isEmpty ||
          identity == currentIdentity ||
          !known.add(identity)) {
        continue;
      }
      additions.add(song);
      if (additions.length == 5) {
        break;
      }
    }
    return additions;
  }
}
