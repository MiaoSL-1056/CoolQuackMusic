part of 'player_controller.dart';

mixin _PlayerLyrics on _PlayerControllerBase {
  LocalLyricsService? _localLyricsService;

  LocalLyricsService _ensureLocalLyricsService() =>
      _localLyricsService ??= LocalLyricsService(
        api: _api,
        cache: cacheService,
        embeddedLyricsReader: (song) async {
          final reader = localMusic;
          if (reader == null) return null;
          return reader.getEmbeddedLyrics(
            song.id,
            contentUri: song.localContentUri,
          );
        },
      );

  Future<void> setBluetoothLyricsEnabled(bool enabled) async {
    if (bluetoothLyricsEnabled == enabled) return;
    bluetoothLyricsEnabled = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_bluetoothLyricsEnabledSettingKey, enabled);

    _applyBluetoothLyricsTitleSyncSetting();
    if (!enabled && currentSong != null) {
      unawaited(
        _bluetoothLyrics.broadcastMetaChanged(
          title: currentSong!.title,
          artist: currentSong!.artist,
          album: currentSong!.albumName,
          lyric: '',
          position: position,
          duration: currentSong!.duration ?? Duration.zero,
          playing: isPlaying,
          trackIndex: currentIndex,
          listSize: queue.length,
        ),
      );
    } else if (enabled) {
      _pushBluetoothLyricForCurrentLine(force: true);
    }
    notifyListeners();
  }

  @override
  Future<void> loadLyrics(Song song) async {
    final lyricCache = LyricCacheService.instance;

    final biliExt = SourceManager.instance.externalSongForSong(song);
    if (biliExt?.sourceId == SourceId.bilibili) {
      if (lyrics.isNotEmpty) {
        lyrics = const <LyricLine>[];
        notifyListeners();
        _syncDesktopLyrics();
      }
      return;
    }

    if (song.source == SongSource.local) {
      final lines = await _ensureLocalLyricsService().load(song);
      if (currentSong?.hash == song.hash) {
        lyrics = lines;
        notifyListeners();
        _syncDesktopLyrics();
      }
      return;
    }

    if (lyricCache.enabled) {
      try {
        final cached = await lyricCache.read(song.hash);
        if (cached != null &&
            !listEquals(lyrics, cached) &&
            currentSong?.hash == song.hash) {
          lyrics = cached;
          notifyListeners();
          _syncDesktopLyrics();
        }
      } catch (_) {}
    }

    try {
      final external = SourceManager.instance.externalSongForSong(song);
      final fresh = external != null
          ? (await ExternalLyricsService.instance.lyrics(external) ??
                const <LyricLine>[])
          : await _api.lyrics(song);
      if (currentSong?.hash == song.hash && !listEquals(lyrics, fresh)) {
        lyrics = fresh;
        notifyListeners();
      }

      if (lyricCache.enabled) {
        unawaited(lyricCache.write(song.hash, fresh));
      }
    } catch (_) {}
    if (currentSong?.hash == song.hash) {
      _syncDesktopLyrics();
    }
  }

  Future<void> ensureLyricsLoaded() async {
    final song = currentSong;
    if (song == null || lyrics.isNotEmpty) return;

    if (_lyricsFetchInFlightHash == song.hash) return;
    _lyricsFetchInFlightHash = song.hash;
    try {
      await loadLyrics(song);
    } finally {
      if (_lyricsFetchInFlightHash == song.hash) {
        _lyricsFetchInFlightHash = null;
      }
    }
  }

  @override
  Future<void> adjustLyricOffset(Duration delta) =>
      setLyricOffset(lyricOffset + delta);

  @override
  Future<void> setLyricOffset(Duration value) async {
    final next = PlayerLyricOffsetLogic.clamp(value, kLyricOffsetLimit);
    if (next == lyricOffset) return;
    lyricOffset = next;
    final song = currentSong;
    if (song != null) {
      _lyricOffsets.remove(song.hash);
      if (next != Duration.zero) {
        _lyricOffsets[song.hash] = next.inMilliseconds;
      }
      while (_lyricOffsets.length > kLyricOffsetStoreLimit) {
        _lyricOffsets.remove(_lyricOffsets.keys.first);
      }
    }
    _notifyLyricOffsetChanged();
    await _scheduleLyricOffsetPersist();
  }

  Future<void> _scheduleLyricOffsetPersist() async {
    if (_lyricOffsetPersistDebounce != null) {
      _lyricOffsetPersistDirty = true;
      return;
    }
    await _persistLyricOffsets();
    if (_disposed) return;
    _lyricOffsetPersistDebounce = Timer(
      _kLyricOffsetPersistWindow,
      _onLyricOffsetPersistWindow,
    );
  }

  void _onLyricOffsetPersistWindow() {
    _lyricOffsetPersistDebounce = null;
    if (_lyricOffsetPersistDirty) {
      _lyricOffsetPersistDirty = false;
      unawaited(_persistLyricOffsets());
      if (!_disposed) {
        _lyricOffsetPersistDebounce = Timer(
          _kLyricOffsetPersistWindow,
          _onLyricOffsetPersistWindow,
        );
      }
    }
  }

  void _flushPendingLyricOffsetPersist() {
    final pending = _lyricOffsetPersistDebounce?.isActive ?? false;
    _lyricOffsetPersistDebounce?.cancel();
    _lyricOffsetPersistDebounce = null;
    if (pending && _lyricOffsetPersistDirty) {
      _lyricOffsetPersistDirty = false;
      unawaited(_persistLyricOffsets());
    }
  }

  @override
  Future<void> resetLyricOffset() async {
    _lyricOffsetPersistDebounce?.cancel();
    _lyricOffsetPersistDebounce = null;
    _lyricOffsetPersistDirty = false;
    await setLyricOffset(Duration.zero);
  }

  @override
  void _loadLyricOffsetForSong(Song? song) {
    final next = Duration(
      milliseconds: song == null ? 0 : (_lyricOffsets[song.hash] ?? 0),
    );
    if (next == lyricOffset) return;
    lyricOffset = next;
    _notifyLyricOffsetChanged();
  }

  void _notifyLyricOffsetChanged() {
    if (_disposed) return;
    _lastDesktopLyricIndex = -1;
    _lastSuperLyricIndex = -1;
    _lastBluetoothLyricIndex = -1;
    notifyListeners();
    _syncDesktopLyrics();
    _syncDesktopKaraokeProgress();
    _syncSuperLyricFromPosition();
    _syncBluetoothLyricsFromPosition();

    _lastStatusBarLyricText = null;
    _syncStatusBarLyricsFromPosition(force: true);
  }

  Future<void> _persistLyricOffsets() async {
    final prefs = await SharedPreferences.getInstance();
    if (_lyricOffsets.isEmpty) {
      await prefs.remove(_lyricOffsetsSettingKey);
      return;
    }
    await prefs.setString(_lyricOffsetsSettingKey, jsonEncode(_lyricOffsets));
  }

  @override
  void _restoreLyricOffsets(SharedPreferences prefs) {
    final raw = prefs.getString(_lyricOffsetsSettingKey);
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        for (final entry in decoded.entries) {
          final key = entry.key;
          final value = entry.value;
          if (key is String && value is num) {
            _lyricOffsets.putIfAbsent(key, () => value.round());
          }
        }
      }
    } catch (error) {
      debugPrint('[KGGM][歌词] 歌词进度偏移恢复失败（跳过）: $error');
    }
  }

  void _syncSuperLyricFromPosition() {
    if (currentSong == null) return;
    if (lyrics.isEmpty) {
      if (!isPlaying && _lastSuperLyricPlaying) {
        _lastSuperLyricPlaying = false;
        _lastSuperLyricIndex = -1;
        unawaited(_superLyric.sendStop());
      } else if (isPlaying && !_lastSuperLyricPlaying) {
        _lastSuperLyricPlaying = true;
      }
      return;
    }
    final index = activeLyricIndex;
    final lineChanged = isPlaying && (index != _lastSuperLyricIndex);
    final resumed = isPlaying && !_lastSuperLyricPlaying;
    if (lineChanged || resumed) {
      _lastSuperLyricIndex = index;
      _lastSuperLyricPlaying = true;
      final clampedIndex = index.clamp(0, lyrics.length - 1);
      final line = lyrics[clampedIndex];
      final lineEndTime =
          line.time +
          (line.duration ??
              _estimatedLineDuration(clampedIndex) ??
              Duration.zero);
      unawaited(
        _superLyric.sendLyric(
          song: currentSong!,
          line: line,
          lineEndTime: lineEndTime,
        ),
      );
    } else if (!isPlaying && _lastSuperLyricPlaying) {
      _lastSuperLyricPlaying = false;
      unawaited(_superLyric.sendStop());
    }
  }

  Future<void> setStatusBarLyricsEnabled(bool enabled) =>
      updateStatusBarLyricsSettings(
        statusBarLyricsSettings.copyWith(enabled: enabled),
      );

  Future<void> updateStatusBarLyricsSettings(
    StatusBarLyricsSettings settings,
  ) async {
    if (statusBarLyricsSettings == settings) return;
    final wasEnabled = statusBarLyricsSettings.enabled;
    statusBarLyricsSettings = settings;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _statusBarLyricsSettingsKey,
        jsonEncode(settings.toMap()),
      );
    } catch (_) {}
    notifyListeners();
    if (!settings.enabled) {
      _hideStatusBarLyrics();
      return;
    }
    if (!wasEnabled || _statusBarLyricsShown) {
      _syncStatusBarLyricsFromPosition(force: true);
    }
  }

  Future<bool> hasStatusBarLyricsOverlayPermission() =>
      _statusBarLyrics.hasOverlayPermission();

  Future<bool> requestStatusBarLyricsOverlayPermission() =>
      _statusBarLyrics.requestOverlayPermission();

  void _hideStatusBarLyrics() {
    if (!_statusBarLyricsShown) return;
    _statusBarLyricsShown = false;
    _lastStatusBarLyricText = null;
    _lastStatusBarLyricSongIdentity = null;
    unawaited(_statusBarLyrics.hide());
  }

  void _syncStatusBarLyricsFromPosition({bool force = false}) {
    final settings = statusBarLyricsSettings;
    if (!settings.enabled) {
      _hideStatusBarLyrics();
      return;
    }
    final song = currentSong;
    if (song == null) {
      _hideStatusBarLyrics();
      return;
    }
    if (!isPlaying && !settings.showWhenPaused) {
      _hideStatusBarLyrics();
      return;
    }
    final identity = _songIdentity(song);
    final index = lyrics.isEmpty ? -1 : activeLyricIndex;
    final lyricLine = index < 0
        ? song.title
        : lyrics[index.clamp(0, lyrics.length - 1)].text;
    final text = switch (settings.contentMode) {
      StatusBarLyricsContentMode.songName => song.title,
      StatusBarLyricsContentMode.lyric => lyricLine,
    };
    final changed =
        force ||
        identity != _lastStatusBarLyricSongIdentity ||
        text != _lastStatusBarLyricText;
    if (!changed) return;
    _lastStatusBarLyricSongIdentity = identity;
    _lastStatusBarLyricText = text;
    _statusBarLyricsShown = true;
    unawaited(_statusBarLyrics.update(text: text, settings: settings));
  }

  void _syncBluetoothLyricsFromPosition() {
    _syncMediaSessionLyricFromPosition();
    if (!bluetoothLyricsEnabled) return;
    if (currentSong == null) return;
    final index = lyrics.isEmpty ? -1 : activeLyricIndex;
    final lineChanged = index != _lastBluetoothLyricIndex;
    final playingChanged = isPlaying != _lastBluetoothPlaying;
    if (lineChanged || playingChanged) {
      _pushBluetoothLyricForCurrentLine(
        index: index,
        forcePlayState: playingChanged,
      );
    }

    _maybePushBluetoothPositionHeartbeat();
  }

  void _maybePushBluetoothPositionHeartbeat() {
    if (!isPlaying || lyrics.isEmpty) return;
    final now = bluetoothLyricNow();
    final last = _lastBluetoothBroadcastAt;
    if (last != null && now.difference(last) < _kBluetoothLyricHeartbeat) {
      return;
    }
    _pushBluetoothLyricForCurrentLine(force: true);
  }

  void _pushBluetoothLyricForCurrentLine({
    bool force = false,
    int? index,
    bool forcePlayState = false,
  }) {
    if (!bluetoothLyricsEnabled || currentSong == null) return;
    final song = currentSong!;
    final resolvedIndex = index ?? (lyrics.isEmpty ? -1 : activeLyricIndex);
    final prevIndex = _lastBluetoothLyricIndex;

    final String lyricText;
    if (lyrics.isEmpty || resolvedIndex < 0) {
      lyricText = '';
      _lastBluetoothLyricIndex = -1;
    } else {
      final clampedIndex = resolvedIndex.clamp(0, lyrics.length - 1);
      lyricText = lyrics[clampedIndex].text;
      _lastBluetoothLyricIndex = clampedIndex;
    }

    _lastBluetoothPlaying = isPlaying;

    final lineChanged = force || prevIndex != _lastBluetoothLyricIndex;
    if (lineChanged) {
      _lastBluetoothBroadcastAt = bluetoothLyricNow();
      unawaited(
        _bluetoothLyrics.broadcastMetaChanged(
          title: song.title,
          artist: song.artist,
          album: song.albumName,
          lyric: lyricText,

          fullLyric: _mediaSessionFullLrc,
          position: position,
          duration: song.duration ?? Duration.zero,
          playing: isPlaying,
          trackIndex: currentIndex,
          listSize: queue.length,
        ),
      );
    }
    if (forcePlayState) {
      unawaited(
        _bluetoothLyrics.broadcastPlayStateChanged(
          title: song.title,
          artist: song.artist,
          album: song.albumName,
          position: position,
          duration: song.duration ?? Duration.zero,
          playing: isPlaying,
        ),
      );
    }
  }

  static bool get _isMediaSessionLyricPlatform =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  String? get _mediaSessionFullLrc {
    if (!identical(_mediaSessionFullLrcSource, lyrics)) {
      _mediaSessionFullLrcSource = lyrics;
      _mediaSessionFullLrcCache = LrcFormatter.buildFullLrc(lyrics);
    }
    return _mediaSessionFullLrcCache;
  }

  String? _nonEmptyLyricText(String? value) =>
      value == null || value.isEmpty ? null : value;

  void _syncMediaSessionLyricFromPosition() {
    if (!_isMediaSessionLyricPlatform) return;
    final song = currentSong;
    final identity = song == null ? null : _songIdentity(song);
    final sameSong =
        identity != null && _mediaSessionLyricSongIdentity == identity;
    final songChanged = !sameSong;
    final lyricsChanged = !identical(_mediaSessionLyricLines, lyrics);
    final wasPlaying = _mediaSessionLyricPlaying;
    _mediaSessionLyricSongIdentity = identity;
    _mediaSessionLyricLines = lyrics;
    _mediaSessionLyricPlaying = isPlaying;

    if (song == null || songChanged || !isPlaying) {
      if (_mediaSessionLyricIndex != -1) {
        _mediaSessionLyricIndex = -1;
        _audioHandler.updateLyricMetadata();
      }
      if (song == null || !isPlaying) return;
    }

    final index = lyrics.isEmpty ? -1 : activeLyricIndex;
    final lineChanged = index != _mediaSessionLyricIndex;
    final resumed = !wasPlaying;

    if (!lineChanged && !resumed && !lyricsChanged) return;
    _mediaSessionLyricIndex = index;
    if (index < 0) {
      return;
    }
    final clampedIndex = index.clamp(0, lyrics.length - 1);
    final line = lyrics[clampedIndex];
    _audioHandler.updateLyricMetadata(
      lyricText: _nonEmptyLyricText(line.text),
      translationText: _nonEmptyLyricText(line.translation),
      romanizationText: _nonEmptyLyricText(line.romanization),
      fullLyricLrc: _mediaSessionFullLrc,
      positionMs: position.inMilliseconds,
      durationMs: duration.inMilliseconds,
      playing: isPlaying,
    );
  }

  Future<void> setBluetoothLyricsTitleSyncEnabled(bool enabled) async {
    if (bluetoothLyricsTitleSyncEnabled == enabled) return;
    bluetoothLyricsTitleSyncEnabled = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_bluetoothLyricsTitleSyncSettingKey, enabled);
    _applyBluetoothLyricsTitleSyncSetting();
    notifyListeners();
  }

  void _applyBluetoothLyricsTitleSyncSetting() {
    final effective = bluetoothLyricsEnabled && bluetoothLyricsTitleSyncEnabled;
    if (effective == _bluetoothLyricsTitleSyncApplied) return;
    _bluetoothLyricsTitleSyncApplied = effective;
    _audioHandler.setBluetoothLyricsTitleSync(effective);
  }
}
