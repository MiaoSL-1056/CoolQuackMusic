part of 'player_controller.dart';

mixin _PlayerEffects on _PlayerControllerBase {
  bool get isAudioEffectsSupported => _audioEffects.isAudioEffectsSupported;
  bool get isBassBoostSupported => _audioEffects.isBassBoostSupported;
  bool get isSurroundSupported => _audioEffects.isSurroundSupported;
  bool get loudnessEnabled => _loudness.isEnabled;
  bool get isLoudnessAnalysisSupported => _loudness.isAnalysisSupported;
  String get audioEffectsLabel {
    if (!isAudioEffectsSupported) {
      return '当前平台暂不支持';
    }
    if (equalizerEnabled) {
      return '均衡器：$equalizerPresetName';
    }
    if (bassBoostEnabled) {
      return 'Bass ${(bassBoostStrength * 100).round()}%';
    }
    if (surroundEnabled && isSurroundSupported) {
      return '环绕 ${(surroundStrength * 100).round()}%';
    }
    return '关闭';
  }

  Future<void> setBassBoostEnabled(bool enabled) async {
    if (bassBoostEnabled == enabled) {
      return;
    }
    bassBoostEnabled = enabled;

    if (enabled && bassBoostStrength < 0.05) {
      bassBoostStrength = 0.45;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_bassBoostEnabledSettingKey, enabled);
    await prefs.setDouble(_bassBoostStrengthSettingKey, bassBoostStrength);
    await _applyBassBoost();
    notifyListeners();
  }

  Future<void> setBassBoostStrength(
    double strength, {
    bool persist = true,
  }) async {
    final nextStrength = strength.clamp(0.0, 1.0);
    if ((bassBoostStrength - nextStrength).abs() < 0.001) {
      return;
    }
    bassBoostStrength = nextStrength;
    if (bassBoostEnabled) {
      unawaited(_applyBassBoost());
    }
    notifyListeners();

    if (persist) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(_bassBoostStrengthSettingKey, nextStrength);
    }
  }

  Future<void> setEqualizerEnabled(bool enabled) async {
    if (equalizerEnabled == enabled) {
      return;
    }
    equalizerEnabled = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_equalizerEnabledSettingKey, enabled);
    await _applyEqualizer();
    notifyListeners();
  }

  Future<void> setEqualizerBandLevel(
    int index,
    int levelMillibels, {
    bool persist = true,
  }) async {
    if (index < 0 || index >= equalizerLevels.length) {
      return;
    }
    final clamped = levelMillibels.clamp(
      equalizerConfig.minMillibels,
      equalizerConfig.maxMillibels,
    );
    if (equalizerLevels[index] == clamped) {
      return;
    }
    equalizerLevels = List<int>.of(equalizerLevels)..[index] = clamped;
    equalizerPresetName = '自定义';
    if (equalizerEnabled) {
      unawaited(_applyEqualizer());
    }
    notifyListeners();

    if (persist) {
      await _persistEqualizer();
    }
  }

  Future<void> applyEqualizerPreset(AudioEffectPreset preset) async {
    equalizerEnabled = true;
    equalizerPresetName = preset.name;
    equalizerLevels = PlayerEqualizerLogic.levelsForBandCount(
      preset.levels,
      equalizerLevels.length,
    );
    await _persistEqualizer();
    await _applyEqualizer();
    notifyListeners();
  }

  Future<void> resetEqualizer() async {
    await applyEqualizerPreset(PlayerController.equalizerPresets.first);
  }

  Future<void> disableAllAudioEffects() async {
    equalizerEnabled = false;
    bassBoostEnabled = false;
    surroundEnabled = false;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_equalizerEnabledSettingKey, false);
    await prefs.setBool(_bassBoostEnabledSettingKey, false);
    await prefs.setBool(_surroundEnabledSettingKey, false);
    await _applyEqualizer();
    await _applyBassBoost();
    await _applySurround();
    notifyListeners();
  }

  Future<void> _persistEqualizer() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_equalizerEnabledSettingKey, equalizerEnabled);
    await prefs.setString(_equalizerPresetSettingKey, equalizerPresetName);
    await prefs.setString(
      _equalizerLevelsSettingKey,
      jsonEncode(equalizerLevels),
    );
  }

  @override
  Future<void> _refreshEqualizerConfig() async {
    if (!_audioEffects.isAndroidEffectsChannel) {
      return;
    }
    final config = await _audioEffects.equalizerConfig(
      audioSessionId:
          _androidAudioSessionId ?? audioPlayer.androidAudioSessionId,
    );
    if (config == null || config.bands.isEmpty) {
      return;
    }
    equalizerConfig = config;
    if (equalizerLevels.length != config.bands.length) {
      equalizerLevels = PlayerEqualizerLogic.levelsForBandCount(
        equalizerLevels,
        config.bands.length,
      );
      unawaited(_persistEqualizer());
    }
    notifyListeners();
  }

  @override
  Future<void> _applyEqualizer() async {
    if (_audioEffects.isAndroidEffectsChannel) {
      await _audioEffects.configureEqualizer(
        audioSessionId:
            _androidAudioSessionId ?? audioPlayer.androidAudioSessionId,
        enabled: equalizerEnabled,
        levels: equalizerLevels,
      );
      return;
    }
    await _applyDesktopAudioFilters();
  }

  @override
  Future<void> _applyBassBoost() async {
    if (_audioEffects.isAndroidEffectsChannel) {
      await _audioEffects.configureBassBoost(
        audioSessionId:
            _androidAudioSessionId ?? audioPlayer.androidAudioSessionId,
        enabled: bassBoostEnabled,
        strength: bassBoostStrength,
      );
      return;
    }
    await _applyDesktopAudioFilters();
  }

  Future<void> setSurroundEnabled(bool enabled) async {
    if (surroundEnabled == enabled) {
      return;
    }
    surroundEnabled = enabled;

    if (enabled && surroundStrength < 0.05) {
      surroundStrength = 0.6;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_surroundEnabledSettingKey, enabled);
    await prefs.setDouble(_surroundStrengthSettingKey, surroundStrength);
    await _applySurround();
    notifyListeners();
  }

  Future<void> setSurroundStrength(
    double strength, {
    bool persist = true,
  }) async {
    final nextStrength = strength.clamp(0.0, 1.0);
    if ((surroundStrength - nextStrength).abs() < 0.001) {
      return;
    }
    surroundStrength = nextStrength;
    if (surroundEnabled) {
      unawaited(_applySurround());
    }
    notifyListeners();

    if (persist) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(_surroundStrengthSettingKey, nextStrength);
    }
  }

  Future<void> applyAudioEffectProfile(AudioEffectProfile profile) async {
    equalizerEnabled = true;
    equalizerPresetName = profile.name;
    equalizerLevels = PlayerEqualizerLogic.levelsForBandCount(
      profile.eqLevels,
      equalizerLevels.length,
    );
    bassBoostEnabled = profile.bassBoost;
    bassBoostStrength = profile.bassStrength;
    surroundEnabled = profile.surround;
    surroundStrength = profile.surroundStrength;
    await _persistEqualizer();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_bassBoostEnabledSettingKey, bassBoostEnabled);
    await prefs.setDouble(_bassBoostStrengthSettingKey, bassBoostStrength);
    await prefs.setBool(_surroundEnabledSettingKey, surroundEnabled);
    await prefs.setDouble(_surroundStrengthSettingKey, surroundStrength);
    await _applyEqualizer();
    await _applyBassBoost();
    await _applySurround();
    notifyListeners();
  }

  @override
  Future<void> _applySurround() async {
    if (_audioEffects.isAndroidEffectsChannel) {
      await _audioEffects.configureVirtualizer(
        audioSessionId:
            _androidAudioSessionId ?? audioPlayer.androidAudioSessionId,
        enabled: surroundEnabled,
        strength: surroundStrength,
      );
      return;
    }
    await _applyDesktopAudioFilters();
  }

  Future<void> _applyDesktopAudioFilters() async {
    if (!_audioEffects.isDesktopEffectsPlatform) {
      return;
    }

    final players = MediaKitPlayer.activeInstances;
    if (players.isEmpty) {
      return;
    }
    try {
      final filters = DesktopAudioFilters.build(
        equalizerEnabled: equalizerEnabled,
        centerHz: [for (final band in equalizerConfig.bands) band.centerHz],
        levelsMillibels: equalizerLevels,
        bassEnabled: bassBoostEnabled,
        bassStrength: bassBoostStrength,
        surroundEnabled: surroundEnabled,
        surroundStrength: surroundStrength,

        surroundAvailable: isSurroundSupported,
      );
      for (final player in players) {
        await player.setAudioEffectFilters(filters);
      }
    } catch (error) {
      debugPrint('[KGGM][audio-effects] Desktop filters failed: $error');
    }
  }

  @override
  Future<void> _analyzeAndApplyLoudness({
    required Song song,
    required String url,
  }) async {
    final serial = ++_loudnessSerial;

    _emaGainDb = null;
    _emaStartWallTime = DateTime.now();

    if (url.startsWith('content://')) {
      LoudnessService.log('controller analyze SKIP content:// 源（响度均衡跳过）');
      return;
    }
    LoudnessService.log(
      'controller analyze 开始 serial=$serial hash=${song.hash.length > 8 ? song.hash.substring(0, 8) : song.hash}',
    );
    final gain = await _loudness.analyzeAndComputeGain(
      songHash: song.hash,
      url: url,
      onProgress: (gainDb, lufs, analyzedMs, isFinal) {
        if (serial != _loudnessSerial) {
          LoudnessService.log(
            'controller PROGRESS 丢弃 serial=$serial≠$_loudnessSerial (已切歌)',
          );
          return;
        }

        var appliedGain = gainDb;
        final wallElapsedMs = _emaStartWallTime == null
            ? LoudnessService.earlyProgressWallMs + 1
            : DateTime.now().difference(_emaStartWallTime!).inMilliseconds;
        if (!isFinal && wallElapsedMs < LoudnessService.earlyProgressWallMs) {
          final prev = _emaGainDb;
          if (prev == null) {
            _emaGainDb = gainDb;
          } else {
            _emaGainDb =
                LoudnessService.emaAlpha * gainDb +
                (1 - LoudnessService.emaAlpha) * prev;
            appliedGain = _emaGainDb!;
            LoudnessService.log(
              'controller PROGRESS(mid,EMA) raw=${gainDb.toStringAsFixed(2)}dB smoothed=${appliedGain.toStringAsFixed(2)}dB wall=${wallElapsedMs}ms<${LoudnessService.earlyProgressWallMs}ms',
            );
          }
        }

        final currentGain = _pendingGainDb;
        final diff = currentGain == null
            ? double.infinity
            : (appliedGain - currentGain).abs();
        if (isFinal) {
          LoudnessService.log(
            'controller PROGRESS(final) gain=${appliedGain.toStringAsFixed(2)}dB diff=${diff == double.infinity ? "∞" : diff.toStringAsFixed(2)}dB → 应用(ramp)',
          );
        } else if (diff >= LoudnessService.progressGainThreshold) {
          LoudnessService.log(
            'controller PROGRESS(mid) gain=${appliedGain.toStringAsFixed(2)}dB diff=${diff.toStringAsFixed(2)}dB≥${LoudnessService.progressGainThreshold} → 应用(ramp)',
          );
        } else {
          LoudnessService.log(
            'controller PROGRESS(mid) gain=${appliedGain.toStringAsFixed(2)}dB diff=${diff.toStringAsFixed(2)}dB<${LoudnessService.progressGainThreshold} → 跳过(差异太小)',
          );
          return;
        }
        _pendingGainDb = appliedGain;

        unawaited(_applyLoudnessGain(instant: false));

        if (_disposed) return;
        notifyListeners();
      },
    );

    if (serial != _loudnessSerial) {
      LoudnessService.log(
        'controller analyze 最终结果丢弃 serial=$serial≠$_loudnessSerial (已切歌)',
      );
      return;
    }

    if (gain == null) {
      LoudnessService.log('controller analyze 返回 null (失败/取消/未启用)');
      if (_pendingGainDb != null) {
        _pendingGainDb = null;
        await _applyLoudnessGain(instant: false);
        if (_disposed) return;
        notifyListeners();
      }
      return;
    }

    if (gain != _pendingGainDb) {
      LoudnessService.log(
        'controller analyze 缓存命中补应用 gain=${gain.toStringAsFixed(2)}dB (instant)',
      );
      _pendingGainDb = gain;
      await _applyLoudnessGain(instant: true);
      if (_disposed) return;
      notifyListeners();
    } else {
      LoudnessService.log(
        'controller analyze 完成 gain=${gain.toStringAsFixed(2)}dB 已应用,无需补应用',
      );
    }
  }

  @override
  void _resetStaleLoudnessGain() {
    if (!_loudness.isEnabled || _pendingGainDb == null) return;
    LoudnessService.log(
      'controller 切歌缓存未命中 → 中性化旧增益 ${_pendingGainDb!.toStringAsFixed(2)}dB',
    );
    _pendingGainDb = null;
    unawaited(_applyLoudnessGain(instant: false));
  }

  @override
  Future<void> _applyLoudnessGain({bool instant = false}) async {
    await _loudness.applyGain(
      audioPlayer: audioPlayer,
      audioSessionId:
          _androidAudioSessionId ?? audioPlayer.androidAudioSessionId,
      gainDb: _pendingGainDb,
      userVolume: userVolume,
      instant: instant,
    );
  }

  Future<void> setLoudnessEnabled(bool enabled) async {
    await _loudness.setEnabled(
      enabled: enabled,
      audioPlayer: audioPlayer,
      audioSessionId:
          _androidAudioSessionId ?? audioPlayer.androidAudioSessionId,
      userVolume: userVolume,
    );
    if (enabled) {
      final song = currentSong;
      final url = _currentLoudnessUrl;
      if (song != null && url != null && url.isNotEmpty) {
        unawaited(_analyzeAndApplyLoudness(song: song, url: url));
      }
    } else {
      _pendingGainDb = null;
      _loudnessSerial++;
      unawaited(_loudness.cancelAnalysis());
    }
    notifyListeners();
  }

  int get loudnessCacheCount => _loudness.cacheCount;

  Future<void> clearLoudnessCache() async {
    _loudnessSerial++;
    unawaited(_loudness.cancelAnalysis());
    _pendingGainDb = null;
    await _loudness.clearCache();
    if (_loudness.isEnabled) {
      await _loudness.resetGain(
        audioPlayer: audioPlayer,
        audioSessionId:
            _androidAudioSessionId ?? audioPlayer.androidAudioSessionId,
        userVolume: userVolume,
      );
    }
    notifyListeners();
  }
}
