part of 'player_controller.dart';

enum LocalPlaybackIssue { missing, unsupportedFormat }

mixin _PlayerPlayback on _PlayerControllerBase {
  double get volume => userVolume;

  Future<void> setVolume(double value) async {
    final clamped = value.clamp(0.0, 1.0);
    userVolume = clamped;
    _volumePersistDebounce?.cancel();
    _volumePersistDebounce = Timer(const Duration(milliseconds: 500), () {
      _volumePersistDebounce = null;
      unawaited(_persistUserVolume(clamped));
    });
    await _applyLoudnessGain(instant: true);
    notifyListeners();
  }

  Future<void> _persistUserVolume(double clamped) async {
    _persistedUserVolume = clamped;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_userVolumeSettingKey, clamped);
  }

  void _flushPendingVolumePersist() {
    final pending = _volumePersistDebounce?.isActive ?? false;
    _volumePersistDebounce?.cancel();
    _volumePersistDebounce = null;
    if (pending && userVolume != _persistedUserVolume) {
      unawaited(_persistUserVolume(userVolume));
    }
  }

  bool _engineMutedForSwitch = false;
  int _switchMuteGeneration = 0;

  int _muteEngineForSourceSwitch({required Song from, required Song to}) {
    final generation = ++_switchMuteGeneration;
    _engineMutedForSwitch = true;

    unawaited(audioPlayer.setVolume(0.0));
    debugPrint(
      '[KGGM][player] 切歌静音旧音频(代际=$generation): '
      '${from.title} → ${to.title}（不 pause，保持焦点/WakeLock）',
    );
    return generation;
  }

  Future<void> _unmuteEngineForSourceSwitch(
    int? generation, {
    required String reason,
  }) async {
    if (generation == null ||
        generation != _switchMuteGeneration ||
        !_engineMutedForSwitch) {
      return;
    }
    _engineMutedForSwitch = false;
    debugPrint('[KGGM][player] 解除切歌静音(代际=$generation, 原因=$reason)');
    await _applyLoudnessGain(instant: true);
  }

  String get playbackSpeedLabel {
    if (playbackSpeed == playbackSpeed.roundToDouble()) {
      return '${playbackSpeed.round()}x';
    }
    return '${playbackSpeed}x';
  }

  @override
  Future<void> playSong(
    Song song, {
    List<Song>? queue,
    bool isRetry = false,
    Duration? initialPosition,
    bool preserveClimax = false,
    bool preservePersonalFmSession = false,
    bool userInitiated = true,
    int? expectedIntent,
  }) async {
    if (userInitiated) _handleManualPlay();

    _currentPlaybackIsAutomatic = _nextPlaybackIsAutomatic;
    _nextPlaybackIsAutomatic = false;
    final intentSerial = expectedIntent ?? _playbackIntentSerial;
    _pendingPlaybackIntent = intentSerial;

    _resumePosition = null;

    final targetQueue = queue != null && queue.isNotEmpty ? queue : this.queue;
    final replacesQueue =
        queue != null &&
        queue.isNotEmpty &&
        !identical(queue, this.queue) &&
        !_isSameQueue(queue, this.queue);
    final songInTargetQueue = targetQueue.any(
      (item) => song.hash.isNotEmpty
          ? item.hash == song.hash
          : identical(item, song) || item.id == song.id,
    );
    final isPlayingWithinCurrentQueue =
        _isPersonalFmActive && !replacesQueue && songInTargetQueue;
    if (!preservePersonalFmSession && !isPlayingWithinCurrentQueue) {
      _isPersonalFmActive = false;

      if (replacesQueue || !songInTargetQueue) {
        _isPersonalFmQueue = false;
      }
      _isLoadingPersonalFm = false;
      _personalFmRequestSerial++;
    }

    final isSameSong = _isSameSongIdentity(currentSong, song);
    if (!preserveClimax) {
      _climaxEndTime = null;
      climax = null;
    }
    _completionFallbackTimer?.cancel();
    _nearEndStallRecheck?.cancel();
    _fallbackTimerBuiltAtPosition = null;
    _nearEndStallChecks = 0;
    _completedSongHash = null;

    _playCacheTimer?.cancel();
    unawaited(downloadController?.cancelActivePlayCache());

    _endOfSongLoggedForHash = null;
    _precachedForSongHash = null;
    _pendingIdlePosition = null;

    if (initialPosition != null && initialPosition > Duration.zero) {
      _pendingInitialPosition = initialPosition;
      _setPositionBase(initialPosition, playing: false);
      _lastSmoothPosition = initialPosition;
      _emitPosition();
    } else {
      _pendingInitialPosition = null;
      _setPositionBase(Duration.zero, playing: false);
      _lastSmoothPosition = Duration.zero;
      _emitPosition();
    }

    var local = downloadController?.localPathFor(song, audioQuality);

    local ??= downloadController?.localPathForAnyQuality(
      song,
      preferredQuality: audioQuality,
    );
    final hasLocalAudio = local != null || song.source == SongSource.local;

    final wasPlaying =
        isPlaying &&
        audioPlayer.processingState != ProcessingState.completed &&
        !_isHandlingCompletion;

    int? switchMuteGeneration;

    if (!isSameSong) {
      if (wasPlaying) {
        switchMuteGeneration = _muteEngineForSourceSwitch(
          from: currentSong ?? song,
          to: song,
        );
      } else {
        debugPrint(
          '[KGGM][player] 切歌不静音不暂停: isPlaying=$isPlaying '
          'state=${audioPlayer.processingState.name} '
          'handlingCompletion=$_isHandlingCompletion',
        );
      }
      duration = song.duration ?? Duration.zero;
      lyrics = const [];
      _lastDesktopLyricIndex = -1;

      _lastBluetoothLyricIndex = -1;
      _lastBluetoothPlaying = true;
      _lastBluetoothBroadcastAt = null;

      _syncDesktopLyrics();
    }

    isPreparing = !isSameSong || !hasLocalAudio;
    _changingSourceDepth++;
    errorMessage = null;

    lastPlaybackFailureToast = null;
    _tailSkipExhausted = false;
    currentSong = song;

    _loadLyricOffsetForSong(song);
    final queueChanged = queue != null && !listEquals(this.queue, queue);
    if (queue != null && queue.isNotEmpty) {
      this.queue = queue;
    } else if (this.queue.isEmpty) {
      this.queue = [song];
    }
    if (playbackMode == PlaybackMode.shuffle) {
      final songIndex = currentIndex;
      if (queueChanged || _shuffleQueue.length != this.queue.length) {
        _shuffleQueue.reset(
          this.queue.length,
          currentIndex: songIndex >= 0 ? songIndex : 0,
        );
      } else if (songIndex >= 0) {
        _shuffleQueue.syncCurrentIndex(this.queue.length, songIndex);
      }
    }
    notifyListeners();

    _nextLog(
      'playSong 请求: ${song.title} isSameSong=$isSameSong isRetry=$isRetry '
      'initialPosition=${initialPosition?.inMilliseconds}ms | ${_nextSnapshot()}',
    );

    _precacheCover(song);
    unawaited(_syncDesktopLyricsVisibility());

    unawaited(_loudness.cancelAnalysis());

    unawaited(_loadClimax(song));

    try {
      String url;
      String? networkUrl;
      Map<String, String>? playHeaders;
      if (local != null) {
        url = local;
      } else if (song.source == SongSource.local) {
        url = song.id;
      } else {
        final playUrl = await _resolvePlayUrl(song);

        if (currentSong?.hash != song.hash) {
          debugPrint('[KGGM][player] 地址解析期间已切歌，丢弃旧结果: ${song.title}');
          _nextLog('playSong 放弃(解析期间已切歌): ${song.title}');
          return;
        }
        if (playUrl.url.isEmpty) {
          throw NoPlayableSourceException(
            song.isCloudDrive ? '云盘歌曲暂时没有可播放地址' : '这首歌暂时没有可播放地址',
          );
        }
        url = playUrl.url;
        networkUrl = playUrl.url;
        playHeaders = playUrl.headers;
      }

      if (!_isRemoteAudioUrl(url)) {
        url = await _resolveLocalSourceUrl(song, url);

        if (currentSong?.hash != song.hash) {
          debugPrint('[KGGM][player] 预检期间已切歌，丢弃旧结果: ${song.title}');
          _nextLog('playSong 放弃(预检期间已切歌): ${song.title}');
          return;
        }
      }

      _currentLoudnessUrl = url;
      final pre = _loudness.gainFromCache(song.hash);
      if (pre.fromCache) {
        _pendingGainDb = pre.gainDb;

        if (!_engineMutedForSwitch) {
          unawaited(_applyLoudnessGain(instant: true));
        }
      } else if (_engineMutedForSwitch) {
        _pendingGainDb = null;
      } else {
        _resetStaleLoudnessGain();
      }

      final deferLoudnessAnalysis = _engineMutedForSwitch;
      if (!deferLoudnessAnalysis) {
        unawaited(_analyzeAndApplyLoudness(song: song, url: url));
      }
      await _audioHandler.loadSong(
        song: song,
        url: url,
        queueSongs: this.queue,
        queueIndex: currentIndex,
        headers: playHeaders,
      );

      if (currentSong?.hash != song.hash) {
        debugPrint('[KGGM][player] 加载期间已切歌，中止旧歌后续动作: ${song.title}');
        _nextLog('playSong 放弃(加载期间已切歌): ${song.title}');
        return;
      }

      _positionOwnerHash = song.hash;

      _cancelNetworkRecovery();
      _noteStablePlaybackStarted(song);
      if (initialPosition != null && initialPosition > Duration.zero) {
        await seek(initialPosition);
      }

      await _unmuteEngineForSourceSwitch(
        switchMuteGeneration,
        reason: 'loadSong-ready',
      );
      if (deferLoudnessAnalysis) {
        unawaited(_analyzeAndApplyLoudness(song: song, url: url));
      }
      _pendingInitialPosition = null;
      isPreparing = false;
      notifyListeners();
      unawaited(loadLyrics(song));

      final confirm = await _requestPlayback(expectedIntent: intentSerial);
      if (confirm == PlayConfirm.blocked) {
        unawaited(_saveCurrentPosition());
        _nextLog('playSong 起播被状态机拒绝: ${song.title}');
        return;
      }
      if (confirm == PlayConfirm.timeoutSilent) {
        _nextLog('playSong 起播未确认(引擎静默): ${song.title} | ${_nextSnapshot()}');
        return;
      }

      _consecutivePlayFailures = 0;
      _autoSkippedInStreak = 0;
      _autoSkipStreakSince = null;

      _localRescanRequested = false;

      _autoSkippedNoSourceInStreak = 0;
      _noSourceSkipStreakSince = null;

      _nearEndSkipStreakSince = null;
      _nextLog('playSong 起播成功: ${song.title} | ${_nextSnapshot()}');

      unawaited(_historyService.record(song));
      unawaited(_statsService.recordPlay(song));

      if (networkUrl != null && isAudioPrecacheAllowed) {
        _schedulePlayCache(song, audioQuality, networkUrl);
      } else if (networkUrl != null) {
        debugPrint('[KGGM][player] 蜂窝网络跳过播后缓存: ${song.title}');
      }
    } catch (error) {
      if (_disposed) return;

      final localIssue = error is LocalAudioMissingException
          ? LocalPlaybackIssue.missing
          : error is LocalAudioFormatException
          ? LocalPlaybackIssue.unsupportedFormat
          : null;
      var noSource = error is NoPlayableSourceException || localIssue != null;

      if (!isRetry && error is VipRequiredException && vipClaim != null) {
        final outcome = await _tryClaimVipAndRetry(
          song,
          queue: queue,
          initialPosition: initialPosition,
          preserveClimax: preserveClimax,

          expectedIntent: intentSerial,
        );
        if (outcome == VipRetryOutcome.resumed) return;
        if (outcome == VipRetryOutcome.noSource) noSource = true;
      }

      if (!isRetry &&
          error is! VipRequiredException &&
          !noSource &&
          _autoSkippedInStreak == 0) {
        if (currentSong?.hash != song.hash) {
          debugPrint('[KGGM][player] 重试前歌曲已切换，放弃重试: ${song.title}');
          return;
        }
        errorMessage = '播放失败，正在重试...';
        notifyListeners();
        await Future<void>.delayed(const Duration(seconds: 2));
        if (_disposed) return;
        if (currentSong?.hash != song.hash) {
          debugPrint('[KGGM][player] 重试等待期间歌曲已切换，放弃重试: ${song.title}');
          return;
        }
        debugPrint('[KGGM][player] 播放失败，自动重试: ${song.title} ($error)');
        await playSong(
          song,
          queue: queue,
          isRetry: true,
          initialPosition: initialPosition,
          preserveClimax: preserveClimax,

          userInitiated: false,

          expectedIntent: intentSerial,
        );
        return;
      }

      if (currentSong?.hash != song.hash) {
        debugPrint('[KGGM][player] 失败落错误态前歌曲已切换，跳过: ${song.title}');
        return;
      }
      unawaited(_audioHandler.pause(userInitiated: false));

      await _unmuteEngineForSourceSwitch(
        switchMuteGeneration,
        reason: 'play-failed',
      );
      duration = song.duration ?? Duration.zero;
      _pendingInitialPosition = null;

      final resumeAt = position;
      _setPositionBase(Duration.zero, playing: false);
      _lastSmoothPosition = Duration.zero;
      _emitPosition();

      errorMessage = switch (error) {
        LocalAudioMissingException() => '本地文件已不存在，可能已被移动或删除',
        final LocalAudioFormatException e => e.message,
        _ => error.toString(),
      };
      isPreparing = false;
      notifyListeners();
      _nextLog('playSong 落错误态: ${song.title} → $error');

      if (!noSource) _armNetworkRecovery(song, resumeAt);

      _registerPlaybackFailure(
        song,
        noSource: noSource,
        localIssue: localIssue,
        automatic: _currentPlaybackIsAutomatic,
      );
    } finally {
      if (!_disposed) {
        unawaited(
          _unmuteEngineForSourceSwitch(
            switchMuteGeneration,
            reason: 'playSong-finally',
          ),
        );
      }
      var depth = _changingSourceDepth;
      if (depth > 0) {
        depth = --_changingSourceDepth;
      }
      if (!_disposed) {
        if (depth == 0) {
          _pendingInitialPosition = null;
          if (isPreparing) {
            isPreparing = false;
            notifyListeners();
          }
        }
        _nextLog(
          'playSong 收尾: ${song.title} chgDepth=$_changingSourceDepth '
          'preparing=$isPreparing',
        );
        _scheduleSavePlaybackState();
      }
      if (_pendingPlaybackIntent == intentSerial) _pendingPlaybackIntent = null;
    }
  }

  void _handleMidPlaybackError(PlayerException error) {
    if (_disposed) return;
    final song = currentSong;
    if (song == null) return;

    if (isPreparing || _isChangingSource) {
      _nextLog(
        '引擎错误忽略(加载/换源在途): $error | preparing=$isPreparing '
        'chgDepth=$_changingSourceDepth',
      );
      return;
    }

    if (!isPlaying) {
      _nextLog('引擎错误忽略(已不在播): $error | ${_nextSnapshot()}');
      return;
    }

    if (audioPlayer.processingState == ProcessingState.completed) {
      _nextLog('引擎错误忽略(已 completed，属迟到错误): $error | ${_nextSnapshot()}');
      return;
    }

    final errorPosition = audioPlayer.position > position
        ? audioPlayer.position
        : position;
    final songDuration = duration > Duration.zero
        ? duration
        : (song.duration ?? Duration.zero);
    if (songDuration > Duration.zero &&
        songDuration - errorPosition <= _kNearEndDecodeErrorThreshold) {
      unawaited(_audioHandler.pause(userInitiated: false));
      isPlaying = false;
      notifyListeners();

      if (!_willHandleCompletion(song)) {
        _nextLog(
          '曲末错误按播完处理，但完成会被去重吞掉 → 不推进: ${song.title} '
          'completedHash=$_completedSongHash handling=$_isHandlingCompletion '
          'handlingHash=$_handlingCompletedHash',
        );
        return;
      }

      _consecutiveNearEndSkips = 0;
      _nearEndSkipStreakSince = null;
      debugPrint(
        '[KGGM][player] 曲末解码失败，按播完自动切歌: ${song.title} '
        '(${errorPosition.inMilliseconds}/${songDuration.inMilliseconds}ms, $error)',
      );
      _nextLog(
        '曲末错误 → 按播完自动切歌: ${song.title} '
        'errorPos=${errorPosition.inMilliseconds}ms '
        'songDur=${songDuration.inMilliseconds}ms err=$error',
      );
      unawaited(_handleCompleted());
      return;
    }

    debugPrint('[KGGM][player] 播放中出错: ${song.title} ($error)');
    _nextLog(
      '引擎错误 → 非曲末，落"播放中断"失败路径: ${song.title} '
      'errorPos=${errorPosition.inMilliseconds}ms '
      'songDur=${songDuration.inMilliseconds}ms err=$error',
    );
    unawaited(_audioHandler.pause(userInitiated: false));

    isPlaying = false;
    duration = song.duration ?? duration;
    _setPositionBase(Duration.zero, playing: false);
    _lastSmoothPosition = Duration.zero;
    _emitPosition();
    errorMessage = '播放中断，请稍后重试';
    notifyListeners();

    _armNetworkRecovery(song, errorPosition);
    _registerPlaybackFailure(song, automatic: _currentPlaybackIsAutomatic);
  }

  bool _tryConsumeNearEndSkipBudget(Song song) {
    if (_disposed) return false;

    final queueLength = queue.length;
    final skipLimit = queueLength < _kMaxAutoSkipsPerStreak
        ? queueLength
        : _kMaxAutoSkipsPerStreak;
    final effectiveLimit = skipLimit < 1 ? 1 : skipLimit;

    final since = _nearEndSkipStreakSince ??= DateTime.now();
    final overBudget =
        DateTime.now().difference(since) >= _kAutoSkipWallClockBudget;
    if (_consecutiveNearEndSkips >= effectiveLimit || overBudget) {
      debugPrint(
        '[KGGM][player] 曲末跳过已达上限 '
        '($_consecutiveNearEndSkips/$effectiveLimit'
        '${overBudget ? '，已超墙钟预算' : ''})，停止自动切歌: ${song.title}',
      );
      _nextLog(
        '曲末跳过预算耗尽 → 停住不切歌: ${song.title} '
        'skips=$_consecutiveNearEndSkips/$effectiveLimit overBudget=$overBudget '
        'since=$_nearEndSkipStreakSince',
      );
      const toastMessage = '连续多次在曲末播放失败，已停止自动切歌';
      lastPlaybackFailureToast = toastMessage;
      Toast.error(toastMessage);
      return false;
    }
    _consecutiveNearEndSkips++;
    _nextLog(
      '曲末跳过计入预算 ($_consecutiveNearEndSkips/$effectiveLimit): ${song.title}',
    );
    debugPrint(
      '[KGGM][player] 曲末失败计入跳过预算 '
      '($_consecutiveNearEndSkips/$effectiveLimit): ${song.title}',
    );
    return true;
  }

  static String _localFailureToast(Song song, LocalPlaybackIssue? issue) {
    return switch (issue) {
      LocalPlaybackIssue.missing => '《${song.title}》本地文件已不存在',
      LocalPlaybackIssue.unsupportedFormat => '《${song.title}》格式不受支持',
      null => '《${song.title}》暂无可播放音源',
    };
  }

  void _registerPlaybackFailure(
    Song song, {
    bool noSource = false,
    LocalPlaybackIssue? localIssue,
    bool automatic = false,
  }) {
    if (_disposed) return;
    if (automatic) {
      debugPrint('[KGGM][player] 自动续播失败（不计入失败阈值）: ${song.title}');
      return;
    }
    if (localIssue == LocalPlaybackIssue.missing) {
      _scheduleLocalRescanAfterMissing();
    }
    if (!noSource) {
      _consecutivePlayFailures++;
      if (_consecutivePlayFailures < _kAutoSkipFailureThreshold) {
        final toastMessage = _localFailureToast(song, localIssue);
        lastPlaybackFailureToast = toastMessage;
        Toast.error(toastMessage);
        return;
      }
    }

    final queueLength = queue.length;
    if (queueLength <= 1) {
      final toastMessage = _localFailureToast(song, localIssue);
      lastPlaybackFailureToast = toastMessage;
      Toast.error(toastMessage);
      return;
    }
    final cap = noSource
        ? _kMaxNoSourceSkipsPerStreak
        : _kMaxAutoSkipsPerStreak;
    final skipLimit = queueLength < cap ? queueLength : cap;
    final skipped = noSource
        ? _autoSkippedNoSourceInStreak
        : _autoSkippedInStreak;
    final since = noSource
        ? (_noSourceSkipStreakSince ??= DateTime.now())
        : (_autoSkipStreakSince ??= DateTime.now());
    final overBudget =
        DateTime.now().difference(since) >= _kAutoSkipWallClockBudget;
    if (skipped >= skipLimit || overBudget) {
      debugPrint(
        '[KGGM][player] ${noSource ? '无音源' : '连续失败 $_consecutivePlayFailures 次'}'
        '，本轮已自动跳过 $skipped 首（上限 $skipLimit'
        '${overBudget ? '，已超墙钟预算 $_kAutoSkipWallClockBudget' : ''}），停止跳转',
      );
      final toastMessage = noSource
          ? (localIssue == null ? '连续多首歌曲无音源，已停止自动跳过' : '连续多首本地文件无法播放，已停止自动跳过')
          : '连续多首歌曲播放失败，已停止播放';
      lastPlaybackFailureToast = toastMessage;
      Toast.error(toastMessage);

      _tailSkipExhausted = true;
      _cancelNetworkRecovery();
      return;
    }
    if (noSource) {
      _autoSkippedNoSourceInStreak++;
    } else {
      _autoSkippedInStreak++;
    }
    debugPrint(
      '[KGGM][player] ${noSource ? '无音源' : '连续失败 $_consecutivePlayFailures 次'}'
      '，自动跳过: ${song.title}',
    );
    final toastMessage = noSource
        ? (localIssue == null
              ? '《${song.title}》暂无音源，已跳过'
              : '${_localFailureToast(song, localIssue)}，已跳过')
        : '《${song.title}》播放失败，已跳过';
    lastPlaybackFailureToast = toastMessage;

    if (!noSource || _autoSkippedNoSourceInStreak == 1) {
      Toast.show(toastMessage);
    }

    Future<void>.delayed(Duration.zero, () {
      if (_disposed) return;

      if (!_isSameSongIdentity(currentSong, song)) {
        debugPrint('[KGGM][player] 自动跳过放弃(已切歌): ${song.title}');
        return;
      }
      unawaited(_advanceToNext());
    });
  }

  void _precacheCover(Song song) {
    final coverUrl = song.coverUrl;
    if (coverUrl == null || coverUrl.isEmpty) return;

    if (coverUrl.startsWith('content://') ||
        LocalArtworkService.isArtworkUrl(coverUrl)) {
      return;
    }
    final provider = ResizeImage(
      NetworkImage(coverUrl),
      width: 150,
      height: 150,
    );

    final stream = provider.resolve(ImageConfiguration.empty);
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (_, _) => stream.removeListener(listener),
      onError: (_, _) => stream.removeListener(listener),
    );
    stream.addListener(listener);
  }

  final Map<String, MediaUrl> _externalUrls = {};

  void registerExternalUrl(Song song, MediaUrl media) {
    _externalUrls[song.hash] = media;
  }

  MediaUrl? takeExternalUrl(Song song) => _externalUrls.remove(song.hash);

  @override
  Future<PlayUrl> _resolvePlayUrl(Song song) async {
    if (song.source == SongSource.removed) {
      throw const NoPlayableSourceException('这首歌的来源已下线');
    }

    final external = takeExternalUrl(song);
    if (external != null) {
      return PlayUrl(
        url: external.url,
        hash: song.hash,
        headers: external.headers.isEmpty ? null : external.headers,
      );
    }
    if (song.source == SongSource.local) {
      return PlayUrl(url: song.id, hash: song.hash);
    }
    if (song.isCloudDrive) {
      return _api.cloudSongUrl(song);
    }

    try {
      final playUrl = await _api.songUrl(
        song,
        quality: audioQuality,
        hashOnly: _isPersonalFmQueue,
      );
      if (playUrl.url.isNotEmpty || !smartQualityEnabled) {
        return playUrl;
      }

      final fallback = PlayerQualityLogic.nextLowerQuality(audioQuality);
      if (fallback == null) return playUrl;
      return await _api.songUrl(
        song,
        quality: fallback,
        hashOnly: _isPersonalFmQueue,
      );
    } catch (error) {
      if (!smartQualityEnabled) rethrow;

      final fallback = PlayerQualityLogic.nextLowerQuality(audioQuality);
      if (fallback == null) rethrow;
      try {
        final retryUrl = await _api.songUrl(
          song,
          quality: fallback,
          hashOnly: _isPersonalFmQueue,
        );
        if (retryUrl.url.isNotEmpty) {
          debugPrint(
            '[KGGM][smart-quality] ${audioQuality.badge} 失败，'
            '已降级为 ${fallback.badge}',
          );
          return retryUrl;
        }
      } catch (_) {}
      rethrow;
    }
  }

  @override
  Future<VipRetryOutcome> _tryClaimVipAndRetry(
    Song song, {
    List<Song>? queue,
    Duration? initialPosition,
    bool preserveClimax = false,
    int? expectedIntent,
  }) async {
    try {
      final result = await vipClaim!.claimNow(null);
      final claimed =
          result.status == VipClaimStatus.success ||
          result.status == VipClaimStatus.alreadyClaimed;
      if (!claimed) return VipRetryOutcome.failed;
      debugPrint('[KGGM][player] VIP 已领取，重试播放: ${song.title}');
      final PlayUrl playUrl;
      try {
        playUrl = await _api.songUrl(
          song,
          quality: audioQuality,
          hashOnly: _isPersonalFmQueue,
        );
      } on VipRequiredException {
        if (result.status == VipClaimStatus.alreadyClaimed) {
          debugPrint('[KGGM][player] 今日已领 VIP 仍被拒，按无音源处理: ${song.title}');
          return VipRetryOutcome.noSource;
        }
        rethrow;
      }
      if (playUrl.url.isEmpty) {
        debugPrint('[KGGM][player] VIP 已领取但仍无地址，按无音源处理: ${song.title}');
        return VipRetryOutcome.noSource;
      }
      errorMessage = null;

      unawaited(
        playSong(
          song,
          queue: queue,
          initialPosition: initialPosition,
          preserveClimax: preserveClimax,
          isRetry: true,

          userInitiated: false,

          expectedIntent: expectedIntent,
        ),
      );
      return VipRetryOutcome.resumed;
    } catch (e) {
      debugPrint('[KGGM][player] VIP 领取/重试失败: $e');
      return VipRetryOutcome.failed;
    }
  }

  @override
  void _schedulePlayCache(Song song, AudioQuality quality, String networkUrl) {
    _playCacheTimer?.cancel();
    _playCacheTimer = Timer(const Duration(seconds: 5), () {
      if (_disposed || currentSong?.hash != song.hash || !isPlaying) {
        return;
      }
      unawaited(
        downloadController?.cacheForPlayback(song, quality, networkUrl),
      );
    });
  }

  Future<void> setPlaybackSpeed(double speed) async {
    final clamped = speed.clamp(0.5, 3.0);
    if ((playbackSpeed - clamped).abs() < 0.001) {
      return;
    }
    playbackSpeed = clamped;
    await audioPlayer.setSpeed(clamped);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_playbackSpeedSettingKey, clamped);
    notifyListeners();
  }

  Future<void> _fadeEngineTo(double target, {int durationMs = 150}) async {
    final start = audioPlayer.volume;
    if ((start - target).abs() < .01) return;
    const steps = 6;
    final step = Duration(milliseconds: durationMs ~/ steps);
    for (var i = 1; i <= steps; i++) {
      await Future<void>.delayed(step);
      await audioPlayer.setVolume(start + (target - start) * i / steps);
    }
  }

  @override
  Future<void> togglePlay() async {
    if (isPlaying) {
      _cancelAutomaticResume();

      _cancelNetworkRecovery();
      final targetVolume = audioPlayer.volume;
      await _fadeEngineTo(0.0);
      await _audioHandler.pause(userInitiated: false);

      await audioPlayer.setVolume(targetVolume);

      unawaited(_saveCurrentPosition());
      return;
    }

    _handleManualPlay();
    final intentSerial = _playbackIntentSerial;
    _pendingPlaybackIntent = intentSerial;

    await _applyLoudnessGain(instant: true);
    final targetVolume = audioPlayer.volume;
    await audioPlayer.setVolume(0.0);
    try {
      if (audioPlayer.processingState == ProcessingState.idle) {
        final song = currentSong;
        if (song != null) {
          final initPos =
              _pendingIdlePosition ??
              _resumePosition ??
              (position > Duration.zero ? position : null);
          _pendingIdlePosition = null;
          await playSong(
            song,
            queue: queue,
            initialPosition: initPos,
            userInitiated: false,
          );
          await _fadeEngineTo(targetVolume);
          return;
        }
      }
      if (audioPlayer.processingState == ProcessingState.completed) {
        _resetCompletionLatchForReplay();
        await _audioHandler.pause(userInitiated: false);
        await _audioHandler.seek(Duration.zero);
        await _requestPlayback(expectedIntent: intentSerial);
        await _fadeEngineTo(targetVolume);
        return;
      }
      await _requestPlayback(expectedIntent: intentSerial);
      await _fadeEngineTo(targetVolume);
    } finally {
      if (_pendingPlaybackIntent == intentSerial) _pendingPlaybackIntent = null;
    }
  }

  void previewSeek(Duration position) {
    _isScrubbing = true;
    _isSeeking = true;
    _setPositionBase(position, playing: false);
    _emitPosition();
  }

  @override
  Future<void> seek(Duration position) async {
    final serial = ++_seekSerial;
    final target = _clampPosition(position);
    _lastSmoothPosition = Duration.zero;

    _climaxEndTime = null;
    _isScrubbing = false;
    _isSeeking = true;
    _setPositionBase(target, playing: isPlaying);
    _emitPosition();

    if (audioPlayer.processingState == ProcessingState.idle) {
      _pendingIdlePosition = target;
    }

    try {
      await _audioHandler.seek(target);
      if (serial != _seekSerial) {
        return;
      }
      _setPositionBase(target, playing: isPlaying);
      _emitPosition();
    } catch (_) {
      if (audioPlayer.processingState != ProcessingState.idle) {
        rethrow;
      }
    } finally {
      if (serial == _seekSerial) {
        _isSeeking = false;
        _isScrubbing = false;
      }
    }
  }

  Future<void> seekToAndPlay(Duration position) async {
    final song = currentSong;
    if (song == null) return;
    final target = _clampPosition(position);

    if (audioPlayer.processingState == ProcessingState.idle) {
      _pendingIdlePosition = null;
      await playSong(song, queue: queue, initialPosition: target);
    } else {
      try {
        await seek(target);
      } catch (error) {
        debugPrint('[KGGM][player] seekToAndPlay 失败: $error');
        return;
      }

      try {
        await _ensurePlaying();
      } catch (error) {
        debugPrint('[KGGM][player] seekToAndPlay 起播失败: $error');
      }
    }
  }

  Future<void> _ensurePlaying() async {
    if (isPlaying) return;

    _handleManualPlay();
    final intentSerial = _playbackIntentSerial;
    if (audioPlayer.processingState == ProcessingState.completed) {
      _resetCompletionLatchForReplay();
    }
    await _audioHandler.pause(userInitiated: false);
    await _requestPlayback(expectedIntent: intentSerial);
  }

  void _resetCompletionLatchForReplay() {
    _completedSongHash = null;
    _completionFallbackTimer?.cancel();
    _nearEndStallRecheck?.cancel();
    _tailSkipExhausted = false;
    errorMessage = null;
  }

  bool _willHandleCompletion(Song song) {
    if (_completedSongHash == song.hash) return false;
    if (_isHandlingCompletion && _handlingCompletedHash == song.hash) {
      return false;
    }
    return true;
  }

  Future<void> _handleCompleted() async {
    final song = currentSong;
    if (song == null) {
      _nextLog('完成处理放弃: currentSong=null');
      return;
    }
    if (!_willHandleCompletion(song)) {
      _nextLog(
        '完成处理放弃(去重): ${song.title} completedHash=$_completedSongHash '
        'handling=$_isHandlingCompletion handlingHash=$_handlingCompletedHash',
      );
      return;
    }
    if (_isHandlingCompletion) {
      debugPrint('[KGGM][player] 上一首完成处理中，新歌又完成，直接处理新歌');
    }
    _isHandlingCompletion = true;
    _handlingCompletedHash = song.hash;
    _completionFallbackTimer?.cancel();
    _nearEndStallRecheck?.cancel();
    _completedSongHash = song.hash;
    _nextLog(
      '完成处理开始: ${song.title} mode=${playbackMode.name} '
      'index=$currentIndex queueLen=${queue.length} '
      'sleepFinish=$_sleepFinishCurrentSong | ${_nextSnapshot()}',
    );

    try {
      final biliHook = biliCompletionHandler;
      if (song.hash.startsWith('ext_bilibili_')) {
        if (biliHook != null) {
          try {
            final handled = await biliHook();
            if (handled) {
              _nextLog('完成处理分支: B站源交由播放页处理');
              return;
            }
          } catch (e) {
            debugPrint('[KGGM][player] B站完成处理异常: $e');
          }
        }

        _nextLog('完成处理分支: B站源无页面接管 → 停止');
        return;
      }

      final intentSerial = _playbackIntentSerial;
      if (_sleepFinishCurrentSong) {
        _sleepFinishCurrentSong = false;
        _sleepFinishCurrentSongOption = false;
        sleepTimerRemaining = null;
        notifyListeners();
        unawaited(_audioHandler.pause(userInitiated: false));
        _nextLog('完成处理分支: 睡眠定时"播完这首再停" → 暂停，不切歌');
        return;
      }

      if (_isPersonalFmActive && _isAtQueueEnd) {
        _nextLog('完成处理分支: 私人 FM 队列末尾 → 续拉下一批');
        await _loadNextPersonalFmBatch(isOverplay: true);
        return;
      }

      if (!_isPersonalFmActive && playbackMode == PlaybackMode.singleLoop) {
        _nextLog('完成处理分支: 单曲循环 → 重播本曲');
        await _audioHandler.pause(userInitiated: false);
        await seek(Duration.zero);
        if (currentSong?.hash != song.hash) return;

        await _requestPlayback(expectedIntent: intentSerial);
        _completedSongHash = null;
        return;
      }

      final nextSong = _nextSong();
      if (nextSong == null) {
        _nextLog('完成处理分支: 无下一首 → 回零停住');
        await seek(Duration.zero);
        return;
      }
      _nextLog(
        '完成处理分支: 自动切下一首 → ${nextSong.title} '
        '(hash=${nextSong.hash} isSameSong=${nextSong.hash == song.hash})',
      );

      await playSong(nextSong, queue: queue, userInitiated: false);
    } catch (error) {
      debugPrint('[KGGM][player] 完成处理失败: $error');
      _nextLog('完成处理异常: ${song.title} → $error');
      if (currentSong?.hash == song.hash) {
        errorMessage = error.toString();
        notifyListeners();
      }
    } finally {
      if (_handlingCompletedHash == song.hash) {
        _isHandlingCompletion = false;
        _handlingCompletedHash = null;
      }
      _nextLog(
        '完成处理结束: ${song.title} → now=${currentSong?.title ?? '-'} '
        'errorMessage=${errorMessage ?? '-'}',
      );
    }
  }

  void _maybeCompleteFromPosition(Duration value) {
    if (duration > Duration.zero) {
      final remaining = duration - value;
      final songHash = currentSong?.hash;
      if (remaining.inMilliseconds <= 750 &&
          remaining.inMilliseconds >= -3000 &&
          songHash != null &&
          _endOfSongLoggedForHash != songHash) {
        _endOfSongLoggedForHash = songHash;
        final blocker = _isSeeking
            ? 'seeking'
            : _isScrubbing
            ? 'scrubbing'
            : !isPlaying
            ? 'ctrlPlaying=false'
            : audioPlayer.processingState == ProcessingState.completed
            ? 'alreadyCompleted'
            : (_completionFallbackTimer?.isActive == true
                  ? 'timerActive'
                  : 'none(将建立兜底 timer)');
        _nextLog(
          '接近曲尾: remaining=${remaining.inMilliseconds}ms '
          'blockedBy=$blocker | ${_nextSnapshot()}',
        );
      }
    }
    if (_isSeeking || _isScrubbing || !isPlaying || duration <= Duration.zero) {
      return;
    }
    if (audioPlayer.processingState == ProcessingState.completed) {
      return;
    }

    final remaining = duration - value;
    if (remaining.inMilliseconds <= 750 &&
        (_completionFallbackTimer?.isActive != true)) {
      final delay =
          (remaining > Duration.zero ? remaining : Duration.zero) +
          const Duration(milliseconds: 180);

      final songHash = currentSong?.hash;

      _fallbackTimerBuiltAtPosition = value;
      _nearEndStallChecks = 0;
      _nextLog(
        '建立曲末兜底 timer: delay=${delay.inMilliseconds}ms '
        'remaining=${remaining.inMilliseconds}ms song=${currentSong?.title}',
      );
      _completionFallbackTimer = Timer(delay, () {
        if (_disposed || _isSeeking || _isScrubbing) {
          _nextLog(
            '曲末兜底 timer 放弃: disposed=$_disposed seeking=$_isSeeking '
            'scrubbing=$_isScrubbing',
          );
          return;
        }
        if (currentSong?.hash != songHash) {
          _nextLog(
            '曲末兜底 timer 放弃(已切歌): timerSong=$songHash '
            'now=${currentSong?.hash}',
          );
          return;
        }

        final engineCompleted =
            audioPlayer.processingState == ProcessingState.completed;
        if (!engineCompleted && !isPlaying) {
          _nextLog(
            '曲末兜底 timer 放弃(未在播且引擎未宣告 completed): '
            'ctrlPlaying=$isPlaying | ${_nextSnapshot()}',
          );
          return;
        }
        final currentPosition = audioPlayer.position;
        final nearEnd =
            duration > Duration.zero &&
            duration - currentPosition <= const Duration(milliseconds: 220);
        if (engineCompleted || nearEnd) {
          _nextLog(
            '曲末兜底 timer → 补推完成处理: engineCompleted=$engineCompleted '
            'nearEnd=$nearEnd | ${_nextSnapshot()}',
          );
          unawaited(_handleCompleted());
        } else {
          _nextLog(
            '曲末兜底 timer 未到曲尾: engineCompleted=false '
            'enginePos=${currentPosition.inMilliseconds}ms '
            'dur=${duration.inMilliseconds}ms',
          );
          _checkTailStall(songHash);
        }
      });
    }
  }

  void _checkTailStall(String? songHash) {
    final builtAt = _fallbackTimerBuiltAtPosition;
    final stalled =
        builtAt != null &&
        PlayerPlaybackLogic.isTailStalled(
          ctrlPlaying: isPlaying,
          builtAt: builtAt,
          now: audioPlayer.position,
        );
    if (!stalled) {
      _nearEndStallChecks = 0;
      _nextLog(
        '曲末停滞 watchdog 放弃(位置已前进或已暂停): ctrlPlaying=$isPlaying '
        'builtAt=${builtAt?.inMilliseconds}ms '
        'now=${audioPlayer.position.inMilliseconds}ms | ${_nextSnapshot()}',
      );
      return;
    }
    if (_nearEndStallChecks >= _kTailStallMaxChecks) {
      _nearEndStallChecks = 0;
      final song = currentSong;
      if (song == null || song.hash != songHash) return;

      if (!_willHandleCompletion(song)) {
        _nextLog(
          '曲末停滞 watchdog 强制推进，但完成会被去重吞掉 → 不推进: ${song.title} '
          'completedHash=$_completedSongHash handling=$_isHandlingCompletion '
          'handlingHash=$_handlingCompletedHash',
        );
        return;
      }

      if (!_tryConsumeNearEndSkipBudget(song)) {
        unawaited(_audioHandler.pause(userInitiated: false));
        isPlaying = false;
        errorMessage = '连续多次在曲末播放失败，已停止自动切歌';
        _tailSkipExhausted = true;
        _setPositionBase(audioPlayer.position, playing: false);
        _lastSmoothPosition = audioPlayer.position;
        _emitPosition();
        notifyListeners();
        return;
      }
      _nextLog(
        '曲末停滞 watchdog → 强制按播完推进: '
        'pos=${audioPlayer.position.inMilliseconds}ms '
        'dur=${duration.inMilliseconds}ms | ${_nextSnapshot()}',
      );
      unawaited(_handleCompleted());
      return;
    }
    _nearEndStallChecks++;
    _nextLog(
      '曲末停滞 watchdog 复检($_nearEndStallChecks/$_kTailStallMaxChecks): '
      'pos=${audioPlayer.position.inMilliseconds}ms | ${_nextSnapshot()}',
    );
    _nearEndStallRecheck?.cancel();
    _nearEndStallRecheck = Timer(_kTailStallRecheckInterval, () {
      if (_disposed || _isSeeking || _isScrubbing) return;
      if (currentSong?.hash != songHash) return;

      if (audioPlayer.processingState == ProcessingState.completed) return;
      _checkTailStall(songHash);
    });
  }

  Future<bool> playClimaxPreview() async {
    final song = currentSong;
    if (song == null) return false;
    try {
      final climax = await _api.songClimax(song.hash);
      if (climax == null) return false;

      if (currentSong?.hash != song.hash) return false;
      this.climax = climax;
      if (audioPlayer.processingState == ProcessingState.idle) {
        await playSong(
          song,
          queue: queue,
          initialPosition: climax.startTime,
          preserveClimax: true,
        );
      } else {
        await seek(climax.startTime);

        await _ensurePlaying();
      }
      if (currentSong?.hash != song.hash) return false;
      _climaxEndTime = climax.endTime;
      return true;
    } catch (_) {
      return false;
    }
  }

  void _maybeStopClimaxPreview(Duration value) {
    final end = _climaxEndTime;
    if (end == null || value < end) return;
    _climaxEndTime = null;

    if (isPlaying) {
      unawaited(togglePlay());
    }
  }

  @override
  Future<void> _loadClimax(Song song) async {
    if (song.source == SongSource.removed) {
      if (currentSong?.hash == song.hash) {
        climax = null;
      }
      return;
    }
    try {
      final result = await _api.songClimax(song.hash);
      if (currentSong?.hash != song.hash) return;
      climax = result;
      notifyListeners();
    } catch (_) {
      if (currentSong?.hash == song.hash) {
        climax = null;
      }
    }
  }

  Future<bool> resumePlayback({bool userInitiated = true}) async {
    if (currentSong == null || queue.isEmpty) return false;

    final maxAttempts = queue.length;
    var songToPlay = currentSong!;

    final resumePosition = _resumePosition;
    _resumePosition = null;

    for (var attempt = 0; attempt < maxAttempts; attempt++) {
      errorMessage = null;
      await playSong(
        songToPlay,
        queue: queue,
        initialPosition: attempt == 0 ? resumePosition : null,

        userInitiated: userInitiated && attempt == 0,
      );

      if (currentSong?.hash != songToPlay.hash) return true;
      if (errorMessage == null) return true;

      if (playbackMode == PlaybackMode.singleLoop) {
        return false;
      }

      final nextSong = _nextSong();
      if (nextSong == null) return false;
      songToPlay = nextSong;
    }

    return false;
  }
}
