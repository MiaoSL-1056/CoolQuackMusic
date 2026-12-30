part of 'player_controller.dart';

mixin _PlayerDesktop on _PlayerControllerBase {
  Future<void> _setupAudioSessionListeners() async {
    try {
      final session = await _audioSessionProvider();
      await session.configure(_audioSessionConfiguration);
      _interruptionSub = session.interruptionEventStream.listen(
        handleInterruptionEvent,
      );
      _becomingNoisySub = session.becomingNoisyEventStream.listen(
        (_) => handleBecomingNoisy(),
      );
      _previousDevices = await session.getDevices();
      _devicesSub = session.devicesStream.listen(handleDevicesChanged);
    } catch (_) {}
  }

  @visibleForTesting
  void handleInterruptionEvent(AudioInterruptionEvent event) {
    if (event.begin) {
      _autoResumeTimer?.cancel();
      _autoResumeSerial++;

      if (!_isAudioInterrupted) {
        _wasPlayingAtInterruption =
            audioPlayer.playing ||
            _pendingPlaybackIntent == _playbackIntentSerial;
      }
      _isAudioInterrupted = true;
      if (event.type == AudioInterruptionType.duck) {
        return;
      }
      _interruptionRequiresPause = true;
      if (audioInterruptionEnabled) {
        unawaited(_audioHandler.pause(userInitiated: false));
      } else if (_wasPlayingAtInterruption) {
        _scheduleAutomaticResume(
          const Duration(milliseconds: 300),
          allowDuringInterruption: true,
        );
      }
      return;
    }

    final shouldResume = _wasPlayingAtInterruption;
    _wasPlayingAtInterruption = false;
    _isAudioInterrupted = false;
    _interruptionRequiresPause = false;
    if (event.type != AudioInterruptionType.duck &&
        audioInterruptionEnabled &&
        (!autoResumeAfterInterruption ||
            event.type != AudioInterruptionType.pause)) {
      _cancelAutomaticResume();
    }
    // 短暂性打断（通知音、其他应用短促提示音等）：Android 上 lossTransient
    // 对应 pause 类型，这类打断结束后若此前在播就自动续播；永久失焦才看
    // 自动恢复设置。否则任何提示音都会让音乐像「莫名其妙暂停」一样不恢复。
    final transient =
        event.type == AudioInterruptionType.pause &&
        audioInterruptionEnabled &&
        shouldResume &&
        currentSong != null &&
        !_resumeBlockedByDisconnect;
    if (transient ||
        (event.type == AudioInterruptionType.pause &&
            shouldResume &&
            autoResumeAfterInterruption &&
            currentSong != null)) {
      _scheduleAutomaticResume(const Duration(milliseconds: 500));
    }
  }

  @visibleForTesting
  void handleBecomingNoisy() {
    if (autoPauseOnDeviceDisconnect) {
      _resumeBlockedByDisconnect = true;
      _cancelAutomaticResume();
      unawaited(_audioHandler.pause(userInitiated: false));
      return;
    }
    if (!audioInterruptionEnabled) {
      return;
    }

    final wasPlaying = audioPlayer.playing;
    unawaited(_audioHandler.pause(userInitiated: false));
    if (wasPlaying && autoResumeAfterInterruption && currentSong != null) {
      _scheduleAutomaticResume(const Duration(milliseconds: 500));
    }
  }

  @visibleForTesting
  void handleDevicesChanged(Set<AudioDevice> devices) {
    if (_previousDevices != null) {
      final addedDevices = devices.difference(_previousDevices!);
      if (addedDevices.isNotEmpty) {
        // ignore: experimental_member_use
        final hasNewAudioDevice = addedDevices.any(
          (d) =>
              // ignore: experimental_member_use
              d.type == AudioDeviceType.bluetoothA2dp ||
              // ignore: experimental_member_use
              d.type == AudioDeviceType.bluetoothLe ||
              // ignore: experimental_member_use
              d.type == AudioDeviceType.bluetoothSco ||
              // ignore: experimental_member_use
              d.type == AudioDeviceType.wiredHeadset ||
              // ignore: experimental_member_use
              d.type == AudioDeviceType.wiredHeadphones ||
              // ignore: experimental_member_use
              d.type == AudioDeviceType.carAudio,
        );

        if (hasNewAudioDevice &&
            autoPlayOnDeviceConnected &&
            currentSong != null &&
            !isPlaying &&
            !_isAudioInterrupted) {
          _resumeBlockedByDisconnect = false;
          _scheduleAutomaticResume(const Duration(milliseconds: 500));
        }
      }
    }
    _previousDevices = devices;
  }

  AudioSessionConfiguration get _audioSessionConfiguration {
    if (audioInterruptionEnabled) {
      return const AudioSessionConfiguration.music();
    }

    return const AudioSessionConfiguration(
      androidAudioAttributes: AndroidAudioAttributes(
        contentType: AndroidAudioContentType.music,
        usage: AndroidAudioUsage.media,
      ),
      androidAudioFocusGainType: AndroidAudioFocusGainType.gain,

      androidWillPauseWhenDucked: false,
    );
  }

  Future<void> setAudioInterruptionEnabled(bool enabled) async {
    if (audioInterruptionEnabled == enabled) return;
    audioInterruptionEnabled = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_audioInterruptionEnabledSettingKey, enabled);

    unawaited(_reconfigureAudioSession());
    notifyListeners();
  }

  Future<void> _reconfigureAudioSession() async {
    try {
      final session = await _audioSessionProvider();
      await session.configure(_audioSessionConfiguration);
    } catch (_) {}
  }

  Future<void> setAutoResumeAfterInterruption(bool enabled) async {
    if (autoResumeAfterInterruption == enabled) return;
    autoResumeAfterInterruption = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_autoResumeAfterInterruptionSettingKey, enabled);
    notifyListeners();
  }

  Future<void> setAutoPauseOnDeviceDisconnect(bool enabled) async {
    if (autoPauseOnDeviceDisconnect == enabled) return;
    autoPauseOnDeviceDisconnect = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_autoPauseOnDeviceDisconnectSettingKey, enabled);
    notifyListeners();
  }

  Future<void> setDesktopLyricsEnabled(bool enabled) async {
    if (desktopLyricsEnabled == enabled) return;
    desktopLyricsEnabled = enabled;

    _desktopLyricsUserDismissed = false;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_desktopLyricsEnabledSettingKey, enabled);
    notifyListeners();

    if (enabled) {
      final hasPermission = await _desktopLyrics.checkPermission();
      if (!hasPermission) {
        debugPrint('[KGGM][桌面歌词] 开启失败：checkPermission=false');
        desktopLyricsEnabled = false;
        await prefs.setBool(_desktopLyricsEnabledSettingKey, false);
        notifyListeners();
        await _desktopLyrics.requestPermission();
        return;
      }
      final song = currentSong;
      if (song != null) {
        await _syncDesktopLyricsVisibility();
      }
    } else {
      await _desktopLyrics.hide();
    }
  }

  Future<void> toggleDesktopLyricsFromNotification() async {
    debugPrint(
      '[SYNOTIF] 通知卡片词按钮触发：当前 desktopLyricsEnabled='
      '$desktopLyricsEnabled dismissed=$_desktopLyricsUserDismissed',
    );

    if (_desktopLyricsUserDismissed) {
      _desktopLyricsUserDismissed = false;
      await _syncDesktopLyricsVisibility();
      return;
    }
    if (desktopLyricsEnabled) {
      await setDesktopLyricsEnabled(false);
      return;
    }
    final granted = await _desktopLyrics.checkPermission();
    debugPrint('[SYNOTIF] 悬浮窗权限检查结果: $granted');
    if (!granted) {
      await _desktopLyrics.showToast('开启桌面歌词需要悬浮窗权限，请先在应用内开启一次桌面歌词');
      return;
    }
    await setDesktopLyricsEnabled(true);
  }

  bool get _shouldShowDesktopLyrics {
    if (!desktopLyricsEnabled || currentSong == null) return false;

    if (_desktopLyricsPreviewVisible) return true;

    if (desktopLyricsSettings.hideOnPause && !isPlaying && !isBuffering) {
      return false;
    }

    if (isDesktopFormFactor) return true;

    if (_desktopLyricsUserDismissed) return false;
    return !_isAppForeground;
  }

  bool _desktopVisibilitySyncInFlight = false;
  bool _desktopVisibilitySyncPending = false;

  bool _desktopLyricsShown = false;

  @override
  Future<void> _syncDesktopLyricsVisibility() async {
    if (_desktopVisibilitySyncInFlight) {
      _desktopVisibilitySyncPending = true;
      return;
    }
    _desktopVisibilitySyncInFlight = true;
    try {
      do {
        _desktopVisibilitySyncPending = false;
        await _syncDesktopLyricsVisibilityInner();
      } while (_desktopVisibilitySyncPending);
    } finally {
      _desktopVisibilitySyncInFlight = false;
    }
  }

  Future<void> _syncDesktopLyricsVisibilityInner() async {
    if (!_shouldShowDesktopLyrics) {
      _desktopLyricsShown = false;

      await _desktopLyrics.hide(
        transient:
            desktopLyricsEnabled &&
            currentSong != null &&
            !_desktopLyricsUserDismissed,
      );
      return;
    }

    final song = currentSong;
    if (song == null) return;

    _syncDesktopLyrics();

    _desktopLyricsShown = true;
    final shown = await _desktopLyrics.show(
      title: song.title,
      artist: song.artist,
    );
    if (!shown) {
      _desktopLyricsShown = false;
      debugPrint(
        '[KGGM][桌面歌词] 悬浮窗创建失败：检查 desktop_multi_window/window_manager 插件注册与窗口权限',
      );
    } else {
      unawaited(_desktopLyrics.updateSettings(desktopLyricsSettings));
      _syncDesktopPlayState();
      _syncDesktopKaraokeProgress();
    }
  }

  @override
  void _syncDesktopLyrics() {
    final index = activeLyricIndex;
    if (lyrics.isEmpty) {
      if (_shouldShowDesktopLyrics) {
        _desktopLyrics.updateLyrics(
          current: '',
          next: '',
          activeOnBottom: false,
        );
      } else if (desktopLyricsEnabled && !_desktopLyricsUserDismissed) {
        unawaited(
          _desktopLyrics.cacheNativeLyrics(
            current: '',
            next: '',
            activeOnBottom: false,
          ),
        );
      } else {
        _desktopLyrics.cacheLyrics(
          current: '',
          next: '',
          activeOnBottom: false,
        );
      }
      return;
    }
    final clamped = index.clamp(0, lyrics.length - 1);
    final current = lyrics[clamped].text;
    final nextIndex = clamped + 1;
    final next = nextIndex < lyrics.length ? lyrics[nextIndex].text : '';

    final activeOnBottom = clamped.isOdd;

    final currentTranslation = lyrics[clamped].translation ?? '';
    final hasTranslation = _lyricsHaveTranslation;
    if (!_shouldShowDesktopLyrics) {
      if (desktopLyricsEnabled && !_desktopLyricsUserDismissed) {
        unawaited(
          _desktopLyrics.cacheNativeLyrics(
            current: current,
            next: next,
            activeOnBottom: activeOnBottom,
            currentTranslation: currentTranslation,
            hasTranslation: hasTranslation,
          ),
        );
      } else {
        _desktopLyrics.cacheLyrics(
          current: current,
          next: next,
          activeOnBottom: activeOnBottom,
          currentTranslation: currentTranslation,
          hasTranslation: hasTranslation,
        );
      }
      return;
    }
    _desktopLyrics.updateLyrics(
      current: current,
      next: next,
      activeOnBottom: activeOnBottom,
      currentTranslation: currentTranslation,
      hasTranslation: hasTranslation,
    );
  }

  bool get _lyricsHaveTranslation =>
      lyrics.any((line) => line.translation?.isNotEmpty == true);

  void _syncDesktopPlayState() {
    if (desktopLyricsSettings.hideOnPause &&
        _shouldShowDesktopLyrics != _desktopLyricsShown) {
      unawaited(_syncDesktopLyricsVisibility());
    }
    if (!_shouldShowDesktopLyrics) return;
    _desktopLyrics.updatePlayState(isPlaying: isPlaying);
  }

  void _maybeSyncDesktopLyricFromPosition() {
    if (lyrics.isEmpty) return;
    final index = activeLyricIndex;
    if (index != _lastDesktopLyricIndex) {
      _lastDesktopLyricIndex = index;
      _syncDesktopLyrics();
    }

    if (_shouldShowDesktopLyrics) {
      _syncDesktopKaraokeProgress();
    }
  }

  @override
  void _syncDesktopKaraokeProgress() {
    if (!_shouldShowDesktopLyrics || lyrics.isEmpty) return;
    final index = activeLyricIndex;
    final line = lyrics[index.clamp(0, lyrics.length - 1)];

    final position = lyricPosition;
    final lineDuration = line.duration ?? _estimatedLineDuration(index);

    final progress = PlayerLyricProgressLogic.forLine(
      line: line,
      position: position,
      lineDuration: lineDuration,
    );
    _desktopLyrics.updateKaraokeProgress(
      progress: progress,
      lineDuration: lineDuration,
      isPlaying: isPlaying,
    );
  }

  Future<void> updateDesktopLyricsSettings(
    DesktopLyricsSettings settings,
  ) async {
    desktopLyricsSettings = settings;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _desktopLyricsSettingsKey,
      jsonEncode(settings.toMap()),
    );
    await prefs.setInt(
      _desktopLyricsSettingsVersionKey,
      _desktopLyricsSettingsVersion,
    );
    debugPrint(
      '[KGGM][桌面歌词] 设置已保存 opacity=${settings.opacity} '
      'fontSize=${settings.fontSize}',
    );
    notifyListeners();
    await _desktopLyrics.updateSettings(settings);
  }

  bool get isDesktopLyricsSupported => DesktopLyricsService.isSupportedPlatform;

  void setAppForeground(bool isForeground) {
    if (isForeground) _desktopLyricsUserDismissed = false;
    if (_isAppForeground == isForeground) return;
    _isAppForeground = isForeground;
    if (desktopLyricsEnabled) {
      _desktopLyrics.setAppForeground(isForeground: isForeground);
      unawaited(_syncDesktopLyricsVisibility());
    }
  }

  Future<void> setDesktopLyricsPreviewVisible(bool visible) async {
    if (visible) _desktopLyricsUserDismissed = false;
    if (_desktopLyricsPreviewVisible == visible) return;
    _desktopLyricsPreviewVisible = visible;
    await _syncDesktopLyricsVisibility();
  }

  Future<void> _handleDesktopLyricsVisibility({
    required bool visible,
    required bool userClosed,
  }) async {
    if (!userClosed || !desktopLyricsEnabled) {
      return;
    }
    _desktopLyricsPreviewVisible = false;
    if (isDesktopFormFactor) {
      desktopLyricsEnabled = false;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_desktopLyricsEnabledSettingKey, false);
    } else {
      _desktopLyricsUserDismissed = true;
    }
    notifyListeners();

    await _desktopLyrics.hide();
  }

  void _handleDesktopLyricsPlaybackAction(String action) {
    switch (action) {
      case 'previous':
        unawaited(previous());
      case 'togglePlay':
        unawaited(togglePlay());
      case 'next':
        unawaited(next());

      case 'lyricOffsetEarlier':
        unawaited(adjustLyricOffset(kLyricOffsetStep));
      case 'lyricOffsetLater':
        unawaited(adjustLyricOffset(-kLyricOffsetStep));
      case 'lyricOffsetReset':
        unawaited(resetLyricOffset());
      default:
        debugPrint('[KGGM][player] 未知桌面歌词播控指令: $action');
    }
  }

  bool get desktopLyricsLocked => desktopLyricsSettings.locked;

  Future<void> setDesktopLyricsLocked(bool locked) async {
    if (desktopLyricsSettings.locked == locked) return;
    await updateDesktopLyricsSettings(
      desktopLyricsSettings.copyWith(locked: locked),
    );
  }

  Future<void> unlockDesktopLyrics() => setDesktopLyricsLocked(false);

  void _handleDesktopLyricsLockChanged(bool locked) {
    if (desktopLyricsSettings.locked == locked) return;
    unawaited(setDesktopLyricsLocked(locked));
  }

  Future<bool> checkDesktopLyricsPermission() =>
      _desktopLyrics.checkPermission();

  Future<void> requestDesktopLyricsPermission() =>
      _desktopLyrics.requestPermission();

  void _setupDesktopLyricsListeners() {
    _desktopLyrics.setVisibilityChangedHandler(_handleDesktopLyricsVisibility);
    _desktopLyrics.setPlaybackActionHandler(_handleDesktopLyricsPlaybackAction);
    _desktopLyrics.setLockChangedHandler(_handleDesktopLyricsLockChanged);
    _desktopLyrics.setSettingsChangedHandler((settings) async {
      await updateDesktopLyricsSettings(settings);
    });
    _desktopLyrics.setOpenSettingsHandler(_handleDesktopLyricsOpenSettings);
    _desktopLyrics.setLikeToggleHandler(_handleDesktopLyricsLikeToggle);
  }

  void _handleDesktopLyricsOpenSettings() {
    openDesktopLyricsSettingsPage();
  }

  Future<void> syncDesktopLyricsLikeState({
    required bool liked,
    required bool canLike,
    required String songHash,
  }) => _desktopLyrics.updateLikeState(
    liked: liked,
    canLike: canLike,
    songHash: songHash,
  );

  void _handleDesktopLyricsLikeToggle(String songHash) {
    final song = currentSong;
    if (song == null || song.hash != songHash) return;
    final toggle = onDesktopLyricsToggleLike;
    if (toggle == null) return;
    unawaited(toggle(song));
  }

  void openDesktopLyricsSettingsPage() {
    if (_disposed) return;
    openLyricsSettingsRequest.value = false;
    openLyricsSettingsRequest.value = true;
    onOpenDesktopLyricsSettings?.call();
  }
}
