part of 'player_controller.dart';

mixin _PlayerSettings on _PlayerControllerBase {
  Future<void> setAddListeningTimeEnabled(bool enabled) async {
    if (addListeningTimeEnabled == enabled) {
      return;
    }
    addListeningTimeEnabled = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_listenTimeSettingKey, enabled);
    if (!enabled) {
      _absorbListenTimeStall();
      _flushListenTimeToStats(force: true);
      _resetListeningTimeTracker();
    } else {
      _syncListeningTimeTracker();
    }
    notifyListeners();
  }

  Future<void> setKeepScreenOnEnabled(bool enabled) async {
    if (keepScreenOnEnabled == enabled) {
      return;
    }
    keepScreenOnEnabled = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keepScreenOnSettingKey, enabled);
    notifyListeners();
  }

  Future<void> setLyricPageSkipButtonsEnabled(bool enabled) async {
    if (lyricPageSkipButtonsEnabled == enabled) return;
    lyricPageSkipButtonsEnabled = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_lyricPageSkipButtonsSettingKey, enabled);
    notifyListeners();
  }

  Future<void> setLyricMotionStyle(LyricMotionStyle style) async {
    if (lyricMotionStyle == style) return;
    lyricMotionStyle = style;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_lyricMotionStyleSettingKey, style.storageValue);
    notifyListeners();
  }

  Future<void> setLyricAppearance(LyricAppearance appearance) async {
    if (lyricAppearance == appearance) return;
    lyricAppearance = appearance;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_lyricAppearanceSettingKey, appearance.encode());
    notifyListeners();
  }

  Future<void> setCarPlayerLayout(CarPlayerLayout layout) async {
    if (carPlayerLayout == layout) return;
    carPlayerLayout = layout;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_carPlayerLayoutSettingKey, layout.storageValue);
    notifyListeners();
  }

  Future<void> setStartupPlaySelection(StartupPlaySelection selection) async {
    if (startupPlaySelection == selection) return;
    startupPlaySelection = selection;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _startupPlaySelectionKey,
      jsonEncode(selection.toJson()),
    );
    notifyListeners();
  }

  Future<void> setSearchPlayReplaceQueue(bool enabled) async {
    if (searchPlayReplaceQueue == enabled) return;
    searchPlayReplaceQueue = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_searchPlayReplaceQueueSettingKey, enabled);
    notifyListeners();
  }

  Future<void> setVoiceSearchMode(String mode) async {
    final normalized = mode == 'first' ? 'first' : 'all';
    if (voiceSearchMode == normalized) return;
    voiceSearchMode = normalized;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_voiceSearchModeSettingKey, normalized);
    notifyListeners();
  }

  Future<void> setShowUnavailableSongs(bool enabled) async {
    if (showUnavailableSongs == enabled) return;
    showUnavailableSongs = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_showUnavailableSongsSettingKey, enabled);
    notifyListeners();
  }

  Future<void> setAudioQuality(
    AudioQuality quality, {
    bool reloadCurrent = false,
  }) async {
    final sameQuality = audioQuality == quality;
    if (sameQuality && !reloadCurrent) {
      return;
    }

    audioQuality = quality;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_audioQualitySettingKey, quality.apiValue);
    notifyListeners();

    if (reloadCurrent && currentSong != null && !sameQuality) {
      await _reloadCurrentSongForQuality();
    }
  }

  Future<void> setSmartQualityEnabled(bool enabled) async {
    if (smartQualityEnabled == enabled) return;
    smartQualityEnabled = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_smartQualitySettingKey, enabled);
    notifyListeners();
  }

  Future<void> setAllowCellularPrecache(bool enabled) async {
    if (allowCellularPrecache == enabled) return;
    allowCellularPrecache = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_allowCellularPrecacheSettingKey, enabled);
    notifyListeners();
  }

  Future<void> setAutoPlayOnStartupEnabled(bool enabled) async {
    if (autoPlayOnStartupEnabled == enabled) return;
    autoPlayOnStartupEnabled = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_autoPlayOnStartupSettingKey, enabled);
    notifyListeners();
  }

  Future<void> setAutoPlayOnDeviceConnected(bool enabled) async {
    if (autoPlayOnDeviceConnected == enabled) return;
    autoPlayOnDeviceConnected = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_autoPlayOnDeviceConnectedSettingKey, enabled);
    notifyListeners();
  }

  Future<PlaybackStats> getPlaybackStats() => _statsService.getStats();

  Future<void> clearPlaybackStats() => _statsService.clear();

  Future<List<Song>> getPlaybackHistory({int limit = 100}) =>
      _historyService.getHistory(limit: limit);

  Future<int> getPlaybackHistoryCount() => _historyService.count();

  Future<void> clearPlaybackHistory() => _historyService.clear();

  Future<void> _reloadCurrentSongForQuality() async {
    final song = currentSong;
    if (song == null) {
      return;
    }

    final resumePlayback = isPlaying;
    final targetPosition = smoothPosition;

    final intentSerial = _playbackIntentSerial;
    if (resumePlayback) _pendingPlaybackIntent = intentSerial;
    isPreparing = true;
    errorMessage = null;
    _tailSkipExhausted = false;
    _changingSourceDepth++;

    unawaited(_loudness.cancelAnalysis());
    notifyListeners();

    try {
      String url;
      String? networkUrl;
      final local = downloadController?.localPathFor(song, audioQuality);
      if (local != null) {
        url = local;
      } else if (song.source == SongSource.local) {
        url = song.id;
      } else {
        final playUrl = await _resolvePlayUrl(song);

        if (currentSong?.hash != song.hash ||
            (resumePlayback && intentSerial != _playbackIntentSerial)) {
          debugPrint('[KGGM][player] 切音质解析期间已切歌/暂停，丢弃旧结果');
          return;
        }
        if (playUrl.url.isEmpty) {
          throw Exception('当前音质暂时没有可播放地址');
        }
        url = playUrl.url;
        networkUrl = playUrl.url;
      }

      if (!_isRemoteAudioUrl(url)) {
        url = await _resolveLocalSourceUrl(song, url);

        if (currentSong?.hash != song.hash) {
          debugPrint('[KGGM][player] 切音质预检期间已切歌，丢弃旧结果');
          return;
        }
      }

      _currentLoudnessUrl = url;
      final pre = _loudness.gainFromCache(song.hash);
      if (pre.fromCache) {
        _pendingGainDb = pre.gainDb;
        unawaited(_applyLoudnessGain(instant: true));
      } else {
        _resetStaleLoudnessGain();
      }
      unawaited(_analyzeAndApplyLoudness(song: song, url: url));
      await _audioHandler.loadSong(
        song: song,
        url: url,
        queueSongs: queue,
        queueIndex: currentIndex,
      );

      if (currentSong?.hash != song.hash ||
          (resumePlayback && intentSerial != _playbackIntentSerial)) {
        debugPrint('[KGGM][player] 切音质加载期间已切歌/暂停，中止旧后续动作');
        return;
      }

      _positionOwnerHash = song.hash;
      if (targetPosition > Duration.zero) {
        await seek(targetPosition);
      }
      if (currentSong?.hash != song.hash ||
          (resumePlayback && intentSerial != _playbackIntentSerial)) {
        return;
      }
      if (resumePlayback) {
        final confirm = await _requestPlayback(expectedIntent: intentSerial);
        if (confirm == PlayConfirm.blocked) {
          unawaited(_saveCurrentPosition(allowWhilePreparing: true));
          debugPrint('[KGGM][player] 切音质起播被状态机拒绝: ${song.title}');
          return;
        }
      }

      if (networkUrl != null && isAudioPrecacheAllowed) {
        _schedulePlayCache(song, audioQuality, networkUrl);
      }
    } catch (error) {
      if (_disposed) return;

      if (error is VipRequiredException && vipClaim != null) {
        final outcome = await _tryClaimVipAndRetry(
          song,
          queue: queue,
          initialPosition: targetPosition > Duration.zero
              ? targetPosition
              : null,
          preserveClimax: true,

          expectedIntent: intentSerial,
        );

        if (outcome == VipRetryOutcome.resumed) return;
      }
      if (currentSong?.hash != song.hash) {
        debugPrint('[KGGM][player] 切音质失败时歌曲已切换，跳过错误态');
        return;
      }
      errorMessage = switch (error) {
        LocalAudioMissingException() => '本地文件已不存在，可能已被移动或删除',
        final LocalAudioFormatException e => e.message,
        _ => error.toString(),
      };
    } finally {
      var depth = _changingSourceDepth;
      if (depth > 0) {
        depth = --_changingSourceDepth;
      }
      if (!_disposed) {
        if (depth == 0 && isPreparing) {
          isPreparing = false;
          notifyListeners();
        }
      }

      if (_pendingPlaybackIntent == intentSerial) {
        _pendingPlaybackIntent = null;
      }
    }
  }

  bool get isSleepTimerActive =>
      sleepTimerRemaining != null && sleepTimerRemaining! > Duration.zero;

  bool get isSleepFinishCurrentSong => _sleepFinishCurrentSong;
  bool get sleepFinishCurrentSongOption => _sleepFinishCurrentSongOption;

  static const sleepFadeWindow = Duration(seconds: 30);

  double? _sleepFadeBaseVolume;

  void _restoreSleepFadeVolume() {
    final base = _sleepFadeBaseVolume;
    if (base == null) return;
    _sleepFadeBaseVolume = null;
    unawaited(audioPlayer.setVolume(base));
  }

  void setSleepTimer(Duration duration, {bool finishCurrentSong = false}) {
    _restoreSleepFadeVolume();
    _sleepFinishCurrentSongOption = finishCurrentSong;
    _sleepFinishCurrentSong = false;
    _sleepTimer?.cancel();
    _sleepTimerEnd = DateTime.now().add(duration);
    sleepTimerRemaining = duration;
    notifyListeners();

    _sleepTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final end = _sleepTimerEnd;
      if (end == null) return;
      final remaining = end.difference(DateTime.now());
      if (remaining <= Duration.zero) {
        _restoreSleepFadeVolume();
        if (_sleepFinishCurrentSongOption) {
          _sleepTimer?.cancel();
          _sleepTimer = null;
          _sleepTimerEnd = null;

          if (!isPlaying) {
            _executeSleepTimer();
          } else {
            _sleepFinishCurrentSong = true;
            notifyListeners();
          }
        } else {
          _executeSleepTimer();
        }
      } else {
        sleepTimerRemaining = remaining;

        if (!_sleepFinishCurrentSongOption && remaining <= sleepFadeWindow) {
          _sleepFadeBaseVolume ??= audioPlayer.volume;
          final factor =
              (remaining.inMilliseconds / sleepFadeWindow.inMilliseconds).clamp(
                0.06,
                1.0,
              );
          unawaited(audioPlayer.setVolume(_sleepFadeBaseVolume! * factor));
        }
        notifyListeners();
      }
    });
  }

  void setSleepTimerFinishSong(Duration duration) {
    setSleepTimer(duration, finishCurrentSong: true);
  }

  void updateSleepTimerOption(bool finishCurrentSong) {
    if (finishCurrentSong) _restoreSleepFadeVolume();
    _sleepFinishCurrentSongOption = finishCurrentSong;

    if (!finishCurrentSong && _sleepFinishCurrentSong) {
      _executeSleepTimer();
      return;
    }
    notifyListeners();
  }

  void cancelSleepTimer() {
    _restoreSleepFadeVolume();
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _sleepTimerEnd = null;
    _sleepFinishCurrentSong = false;
    _sleepFinishCurrentSongOption = false;
    sleepTimerRemaining = null;
    notifyListeners();
  }

  void _executeSleepTimer() {
    _restoreSleepFadeVolume();
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _sleepTimerEnd = null;
    _sleepFinishCurrentSong = false;
    _sleepFinishCurrentSongOption = false;
    sleepTimerRemaining = null;
    notifyListeners();
    unawaited(_audioHandler.pause(userInitiated: false));
  }

  @override
  void _scheduleSavePlaybackState() {
    _saveStateTimer?.cancel();
    _saveStateTimer = Timer(const Duration(milliseconds: 500), () {
      unawaited(_savePlaybackStateGuarded());
    });
  }

  Future<bool> _savePlaybackStateGuarded() async {
    try {
      await _savePlaybackState();
      return true;
    } catch (error) {
      debugPrint('[KGGM][player] 播放状态写盘失败（忽略本次）: $error');
      return false;
    }
  }

  Future<void> flushPlaybackState() async {
    await _saveCurrentPosition();
    _saveStateTimer?.cancel();
    _saveStateTimer = null;

    if (!await _savePlaybackStateGuarded()) _scheduleSavePlaybackState();
  }

  bool _isResumablePosition(Song song, Duration saved) {
    final total = song.duration;
    if (total == null || total <= Duration.zero) return true;
    return total - saved > const Duration(seconds: 3);
  }

  Future<void> _savePlaybackState() async {
    final prefs = await SharedPreferences.getInstance();
    final total = queue.length;
    final index = currentIndex;

    const max = _playbackStateMaxQueueSize;
    final base = total <= max || index < 0
        ? 0
        : (index - max ~/ 2).clamp(0, total - max);
    final end = (base + max).clamp(0, total);
    final state = {
      'queueBaseIndex': base,
      'currentSongHash': currentSong?.hash ?? '',
      'queue': queue.sublist(base, end).map((s) => s.toCache()).toList(),
      'currentIndex': index < 0 ? -1 : index - base,
      'playbackMode': playbackMode.name,
    };
    await prefs.setString(_playbackStateKey, jsonEncode(state));
  }

  Future<void> _restoreSettings() async {
    final prefs = await SharedPreferences.getInstance();
    addListeningTimeEnabled =
        prefs.getBool(_listenTimeSettingKey) ?? addListeningTimeEnabled;

    try {
      final savedPendingListenTimeMs =
          prefs.getInt(_pendingListenTimeMsKey) ?? 0;
      if (savedPendingListenTimeMs > 0) {
        _pendingListenTime = Duration(milliseconds: savedPendingListenTimeMs);
      }
    } catch (_) {}
    keepScreenOnEnabled =
        prefs.getBool(_keepScreenOnSettingKey) ?? keepScreenOnEnabled;
    lyricPageSkipButtonsEnabled =
        prefs.getBool(_lyricPageSkipButtonsSettingKey) ??
        lyricPageSkipButtonsEnabled;
    lyricMotionStyle = LyricMotionStyle.fromStorageValue(
      prefs.getString(_lyricMotionStyleSettingKey),
    );
    lyricAppearance = LyricAppearance.decode(
      prefs.getString(_lyricAppearanceSettingKey),
    );
    carPlayerLayout = CarPlayerLayout.fromStorageValue(
      prefs.getString(_carPlayerLayoutSettingKey),
    );
    try {
      final rawSelection = prefs.getString(_startupPlaySelectionKey);
      if (rawSelection != null && rawSelection.isNotEmpty) {
        final decoded = jsonDecode(rawSelection);
        if (decoded is Map<String, dynamic>) {
          startupPlaySelection = StartupPlaySelection.fromJson(decoded);
        }
      }
    } catch (_) {
      startupPlaySelection = const StartupPlaySelection();
    }
    searchPlayReplaceQueue =
        prefs.getBool(_searchPlayReplaceQueueSettingKey) ??
        searchPlayReplaceQueue;

    voiceSearchMode = prefs.getString(_voiceSearchModeSettingKey) == 'first'
        ? 'first'
        : 'all';
    showUnavailableSongs =
        prefs.getBool(_showUnavailableSongsSettingKey) ?? showUnavailableSongs;
    audioQuality = AudioQuality.fromApiValue(
      prefs.getString(_audioQualitySettingKey),
    );
    smartQualityEnabled =
        prefs.getBool(_smartQualitySettingKey) ?? smartQualityEnabled;
    allowCellularPrecache =
        prefs.getBool(_allowCellularPrecacheSettingKey) ??
        allowCellularPrecache;
    autoPlayOnStartupEnabled =
        prefs.getBool(_autoPlayOnStartupSettingKey) ?? autoPlayOnStartupEnabled;
    equalizerEnabled =
        prefs.getBool(_equalizerEnabledSettingKey) ?? equalizerEnabled;
    equalizerPresetName =
        prefs.getString(_equalizerPresetSettingKey) ?? equalizerPresetName;
    equalizerLevels = PlayerEqualizerLogic.restoreLevels(
      prefs.getString(_equalizerLevelsSettingKey),
      _defaultEqualizerLevels,
    );
    equalizerConfig = EqualizerConfig.fallback(equalizerLevels);
    bassBoostEnabled =
        prefs.getBool(_bassBoostEnabledSettingKey) ?? bassBoostEnabled;
    bassBoostStrength =
        prefs.getDouble(_bassBoostStrengthSettingKey) ?? bassBoostStrength;
    surroundEnabled =
        prefs.getBool(_surroundEnabledSettingKey) ?? surroundEnabled;
    surroundStrength =
        prefs.getDouble(_surroundStrengthSettingKey) ?? surroundStrength;
    audioInterruptionEnabled =
        prefs.getBool(_audioInterruptionEnabledSettingKey) ??
        audioInterruptionEnabled;
    autoResumeAfterInterruption =
        prefs.getBool(_autoResumeAfterInterruptionSettingKey) ??
        autoResumeAfterInterruption;
    autoPlayOnDeviceConnected =
        prefs.getBool(_autoPlayOnDeviceConnectedSettingKey) ??
        autoPlayOnDeviceConnected;
    autoPauseOnDeviceDisconnect =
        prefs.getBool(_autoPauseOnDeviceDisconnectSettingKey) ??
        autoPauseOnDeviceDisconnect;
    bluetoothLyricsEnabled =
        prefs.getBool(_bluetoothLyricsEnabledSettingKey) ??
        bluetoothLyricsEnabled;
    final statusBarLyricsRaw = prefs.getString(_statusBarLyricsSettingsKey);
    if (statusBarLyricsRaw != null && statusBarLyricsRaw.isNotEmpty) {
      try {
        final decoded = jsonDecode(statusBarLyricsRaw);
        if (decoded is Map<String, dynamic>) {
          statusBarLyricsSettings = StatusBarLyricsSettings.fromMap(decoded);
        }
      } catch (_) {}
    }

    bluetoothLyricsTitleSyncEnabled =
        prefs.getBool(_bluetoothLyricsTitleSyncSettingKey) ??
        bluetoothLyricsTitleSyncEnabled;
    final effectiveBluetoothTitleSync =
        bluetoothLyricsEnabled && bluetoothLyricsTitleSyncEnabled;
    if (effectiveBluetoothTitleSync) {
      _bluetoothLyricsTitleSyncApplied = true;
      _audioHandler.setBluetoothLyricsTitleSync(true);
    }

    _restoreLyricOffsets(prefs);
    playbackSpeed = prefs.getDouble(_playbackSpeedSettingKey) ?? playbackSpeed;
    userVolume = (prefs.getDouble(_userVolumeSettingKey) ?? userVolume).clamp(
      0.0,
      1.0,
    );
    desktopLyricsEnabled =
        prefs.getBool(_desktopLyricsEnabledSettingKey) ?? desktopLyricsEnabled;
    final dlVersion = prefs.getInt(_desktopLyricsSettingsVersionKey) ?? 0;
    if (dlVersion >= _desktopLyricsSettingsVersion) {
      final dlSettingsRaw = prefs.getString(_desktopLyricsSettingsKey);
      if (dlSettingsRaw != null && dlSettingsRaw.isNotEmpty) {
        try {
          final map = jsonDecode(dlSettingsRaw);
          if (map is Map<String, dynamic>) {
            desktopLyricsSettings = DesktopLyricsSettings.fromMap(map);

            final alignmentMigrated =
                prefs.getBool(_desktopLyricsAlignmentMigratedKey) ?? false;
            if (!alignmentMigrated) {
              if (desktopLyricsSettings.alignment ==
                  DesktopLyricsAlignment.center) {
                desktopLyricsSettings = desktopLyricsSettings.copyWith(
                  alignment: DesktopLyricsAlignment.split,
                );
                await prefs.setString(
                  _desktopLyricsSettingsKey,
                  jsonEncode(desktopLyricsSettings.toMap()),
                );
              }
              await prefs.setBool(_desktopLyricsAlignmentMigratedKey, true);
            }
          }
        } catch (_) {}
      } else {
        desktopLyricsSettings = DesktopLyricsSettings.platformDefault(
          isDesktop: isDesktopFormFactor,
        );
      }
    } else {
      desktopLyricsSettings = DesktopLyricsSettings.platformDefault(
        isDesktop: isDesktopFormFactor,
      );
      await prefs.remove(_desktopLyricsSettingsKey);
      await prefs.setInt(
        _desktopLyricsSettingsVersionKey,
        _desktopLyricsSettingsVersion,
      );
    }

    if (_disposed) return;
    unawaited(audioPlayer.setSpeed(playbackSpeed));

    unawaited(audioPlayer.setVolume(userVolume));

    unawaited(_desktopLyrics.updateSettings(desktopLyricsSettings));
    _syncListeningTimeTracker();
    unawaited(_refreshEqualizerConfig());
    unawaited(_applyEqualizer());
    unawaited(_applyBassBoost());
    unawaited(_applySurround());

    final offsetSong = currentSong;
    if (offsetSong != null && _lyricOffsets.containsKey(offsetSong.hash)) {
      _loadLyricOffsetForSong(offsetSong);
    }
    notifyListeners();
  }

  Future<void> _restorePlaybackState() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_playbackStateKey);
    if (raw == null || raw.isEmpty) return;

    try {
      final state = jsonDecode(raw) as Map<String, dynamic>;
      final queueList = (state['queue'] as List? ?? [])
          .whereType<Map<String, dynamic>>()
          .map(Song.fromCache)
          .toList();
      if (queueList.isEmpty) return;

      if (_disposed) return;

      if (currentSong != null) {
        if (_disposed) return;
        final modeName = state['playbackMode'] as String?;
        if (modeName != null) {
          playbackMode = PlaybackMode.values.firstWhere(
            (m) => m.name == modeName,
            orElse: () => PlaybackMode.playlistLoop,
          );
        }
        if (playbackMode == PlaybackMode.shuffle) {
          _shuffleQueue.reset(queue.length, currentIndex: currentIndex);
        }
        hasRestoredPlaybackState = true;
        _scheduleSavePlaybackState();
        notifyListeners();
        return;
      }

      queue = queueList;
      final savedIndex = state['currentIndex'] as int? ?? 0;
      final savedHash = state['currentSongHash'] as String? ?? '';

      var index = savedHash.isEmpty
          ? -1
          : queueList.indexWhere((song) => song.hash == savedHash);
      if (index < 0) {
        index = (savedIndex >= 0 ? savedIndex : 0).clamp(
          0,
          queueList.length - 1,
        );
      }
      currentSong = queueList[index];

      final modeName = state['playbackMode'] as String?;
      if (modeName != null) {
        playbackMode = PlaybackMode.values.firstWhere(
          (m) => m.name == modeName,
          orElse: () => PlaybackMode.playlistLoop,
        );
      }

      if (playbackMode == PlaybackMode.shuffle) {
        _shuffleQueue.reset(queue.length, currentIndex: index);
      }

      duration = currentSong?.duration ?? Duration.zero;

      final restoredSong = currentSong;
      final savedPosition = restoredSong == null
          ? null
          : parseSavedPosition(
              prefs.getString(_currentPositionKey),
              restoredSong.hash,
            );
      if (restoredSong != null &&
          savedPosition != null &&
          _isResumablePosition(restoredSong, savedPosition)) {
        _setPositionBase(savedPosition, playing: false);
        _lastSmoothPosition = savedPosition;
        _emitPosition();
        _resumePosition = savedPosition;
      } else {
        _resumePosition = null;
      }

      if (_disposed) return;
      hasRestoredPlaybackState = true;
      notifyListeners();
      final restored = currentSong;
      if (restored != null) {
        _loadLyricOffsetForSong(restored);
        unawaited(loadLyrics(restored));
        unawaited(_loadClimax(restored));
      }
    } catch (error) {
      debugPrint('[KGGM][player] 播放状态恢复失败（跳过）: $error');
    }
  }

  void _syncListeningTimeTracker() {
    final shouldTrack =
        addListeningTimeEnabled && isPlaying && currentSong != null;
    if (shouldTrack) {
      final startedAt = _listenTimeStartedAt ??= _listenClock();
      _statsListenAnchor ??= startedAt;
      _listenTimeHeartbeat ??= startedAt;
      _listenTimeTimer ??= Timer.periodic(
        _listenTimeCheckInterval,
        (_) => _tickListeningTime(),
      );
      return;
    }

    _pauseListeningTimeTracker();
  }

  void _tickListeningTime() {
    _absorbListenTimeStall();

    _flushListenTimeToStats();
    unawaited(_maybeReportListeningTime());
  }

  void _pauseListeningTimeTracker() {
    _absorbListenTimeStall();
    final startedAt = _listenTimeStartedAt;
    if (startedAt != null) {
      _pendingListenTime += _listenClock().difference(startedAt);
      _listenTimeStartedAt = null;

      unawaited(_savePendingListenTime());
    }

    _flushListenTimeToStats(force: true);
    _statsListenAnchor = null;
    _listenTimeHeartbeat = null;
    _listenTimeHeartbeatPosition = null;
    _listenTimeTimer?.cancel();
    _listenTimeTimer = null;
  }

  void _absorbListenTimeStall() {
    final heartbeat = _listenTimeHeartbeat;

    if (heartbeat == null) return;
    final now = _listenClock();
    _listenTimeHeartbeat = now;

    final position = _readPlaybackPosition();
    final previousPosition = _listenTimeHeartbeatPosition;
    _listenTimeHeartbeatPosition = position;
    final gap = now.difference(heartbeat);
    if (gap.abs() <= _listenTimeStallThreshold) return;

    if (gap > Duration.zero &&
        _listenGapBackedByProgress(previousPosition, position, gap)) {
      debugPrint('[KGGM][listen-time] 空档有播放位置证据，照常计入 ${gap.inSeconds}s');
      return;
    }

    final anchor = _statsListenAnchor;
    if (anchor != null) {
      final observed = heartbeat.difference(anchor);
      if (observed > Duration.zero) {
        unawaited(_statsService.addListenTime(observed));
      }
      _statsListenAnchor = now;
    }
    final startedAt = _listenTimeStartedAt;
    if (startedAt != null) {
      final observed = heartbeat.difference(startedAt);
      if (observed > Duration.zero) _pendingListenTime += observed;
      _listenTimeStartedAt = now;
    }
    debugPrint(
      '[KGGM][listen-time] 跳过未观测空档 ${gap.inSeconds}s'
      '（休眠/长卡顿/时钟跳变）',
    );
  }

  Duration? _readPlaybackPosition() {
    try {
      return audioPlayer.position;
    } catch (_) {
      return null;
    }
  }

  bool _listenGapBackedByProgress(
    Duration? before,
    Duration? after,
    Duration gap,
  ) {
    if (before == null || after == null) return false;
    final advanced = after - before;
    return advanced >= gap ~/ 2;
  }

  void _flushListenTimeToStats({bool force = false}) {
    final anchor = _statsListenAnchor;
    if (anchor == null) return;
    final now = _listenClock();
    final delta = now.difference(anchor);
    if (delta <= Duration.zero) return;
    if (!force) {
      final interval = isDesktopFormFactor
          ? _statsListenFlushIntervalDesktop
          : _statsListenFlushInterval;
      if (delta < interval) return;
    }
    _statsListenAnchor = now;
    unawaited(_statsService.addListenTime(delta));
  }

  void _resetListeningTimeTracker() {
    _listenTimeStartedAt = null;
    _statsListenAnchor = null;
    _listenTimeHeartbeat = null;
    _listenTimeHeartbeatPosition = null;
    _pendingListenTime = Duration.zero;
    _listenTimeTimer?.cancel();
    _listenTimeTimer = null;

    unawaited(_savePendingListenTime());
  }

  Duration _trackedListeningTime() {
    final startedAt = _listenTimeStartedAt;
    if (startedAt == null) {
      return _pendingListenTime;
    }
    return _pendingListenTime + _listenClock().difference(startedAt);
  }

  Future<void> _maybeReportListeningTime() async {
    if (_isReportingListenTime || !addListeningTimeEnabled) {
      return;
    }

    _absorbListenTimeStall();
    if (_trackedListeningTime() < _listenTimeReportInterval) {
      return;
    }

    _isReportingListenTime = true;
    try {
      await _api.addListeningTime();

      _absorbListenTimeStall();

      final stillPlaying = isPlaying && currentSong != null;
      final remainder = _trackedListeningTime() - _listenTimeReportInterval;
      _pendingListenTime = remainder > Duration.zero
          ? remainder
          : Duration.zero;
      _listenTimeStartedAt = stillPlaying ? _listenClock() : null;
      if (!stillPlaying) {
        _flushListenTimeToStats(force: true);
        _statsListenAnchor = null;
        _listenTimeHeartbeat = null;
        _listenTimeHeartbeatPosition = null;
        _listenTimeTimer?.cancel();
        _listenTimeTimer = null;
      }

      unawaited(_savePendingListenTime());
    } catch (error) {
      debugPrint('[KGGM][listen-time] report failed: $error');
    } finally {
      _isReportingListenTime = false;
    }
  }

  Future<void> _savePendingListenTime() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(
        _pendingListenTimeMsKey,
        _pendingListenTime.inMilliseconds,
      );
    } catch (_) {}
  }

  @visibleForTesting
  Duration get pendingListenTimeForTest => _pendingListenTime;

  @visibleForTesting
  Future<void> reportListeningTimeForTest() => _maybeReportListeningTime();

  @visibleForTesting
  void tickListeningTimeForTest() => _tickListeningTime();

  @visibleForTesting
  void setListenClockForTest(DateTime Function() clock) {
    _listenClock = clock;
  }
}
