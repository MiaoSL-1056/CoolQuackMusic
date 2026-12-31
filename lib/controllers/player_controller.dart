import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audio_service/audio_service.dart' show MediaItem, PlaybackState;
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/scheduler.dart';
import 'package:just_audio/just_audio.dart';

import 'package:just_audio_media_kit/mediakit_player.dart' show MediaKitPlayer;
import 'package:shared_preferences/shared_preferences.dart';

// part 分片引用类型，export 维持既有消费方「经 player_controller.dart

import '../models/audio_effect_presets.dart';
import '../models/music_models.dart';
import '../services/audio_effects_service.dart';
import '../services/cache_service.dart';
import '../services/app_log_service.dart';
import '../services/bluetooth_lyrics_service.dart';
import '../services/car_media_center_service.dart';
import '../services/desktop_audio_filters.dart';
import '../services/desktop_lyrics_service.dart';
import '../services/loudness_service.dart';
import '../services/local_audio_formats.dart';
import '../services/local_artwork_service.dart';
import '../services/local_lyrics_service.dart';
import '../services/lrc_formatter.dart';
import '../services/lyric_cache_service.dart';
import '../services/media_key_service.dart';
import '../services/music_api.dart';
import '../services/music_audio_handler.dart';
import '../services/network_monitor.dart';
import '../services/playback_history_service.dart';
import '../services/playback_stats_service.dart';
import '../services/status_bar_lyrics_service.dart';
import '../services/super_lyric_service.dart';
import '../services/vip_background_task.dart';
import '../services/voice_search_service.dart';
import '../ui/form_factor.dart';
import '../ui/widgets/toast.dart';
import 'download_controller.dart';
import 'local_music_controller.dart';
import 'player_logic.dart';
import 'player_voice_search_logic.dart';
import 'shuffle_queue.dart';

export '../models/audio_effect_presets.dart'
    show AudioEffectPreset, AudioEffectProfile;

import '../audio_source/lyrics/external_lyrics.dart';
import '../audio_source/manager/source_manager.dart';
import '../audio_source/models.dart';

part 'player_controller.playback.dart';
part 'player_controller.network_recovery.dart';
part 'player_controller.queue.dart';
part 'player_controller.personalfm.dart';
part 'player_controller.lyrics.dart';
part 'player_controller.effects.dart';
part 'player_controller.desktop.dart';
part 'player_controller.settings.dart';
part 'player_controller.carmc.dart';
part 'player_controller.voice_search.dart';

enum PlaybackMode { playlistLoop, shuffle, singleLoop }

const int _kAutoSkipFailureThreshold = 3;

const int _kMaxAutoSkipsPerStreak = 5;

const int _kMaxNoSourceSkipsPerStreak = 30;

const Duration _kAutoSkipWallClockBudget = Duration(seconds: 60);

const Duration _kNearEndDecodeErrorThreshold = Duration(milliseconds: 1500);

const int _kTailStallMaxChecks = 3;
const Duration _kTailStallRecheckInterval = Duration(milliseconds: 1500);

enum PlayConfirm { confirmed, timeoutPlaying, timeoutSilent, blocked }

enum VipRetryOutcome { resumed, noSource, failed }

const _listenTimeSettingKey = 'settings.add_listening_time_enabled';

const _pendingListenTimeMsKey = 'settings.pending_listen_time_ms';
const _audioQualitySettingKey = 'settings.audio_quality';
const _equalizerEnabledSettingKey = 'settings.equalizer_enabled';
const _equalizerLevelsSettingKey = 'settings.equalizer_levels';
const _equalizerPresetSettingKey = 'settings.equalizer_preset';
const _bassBoostEnabledSettingKey = 'settings.bass_boost_enabled';
const _bassBoostStrengthSettingKey = 'settings.bass_boost_strength';

const _surroundEnabledSettingKey = 'settings.surround_enabled';
const _surroundStrengthSettingKey = 'settings.surround_strength';
const _audioInterruptionEnabledSettingKey =
    'settings.audio_interruption_enabled';
const _autoResumeAfterInterruptionSettingKey =
    'settings.auto_resume_after_interruption';
const _autoPauseOnDeviceDisconnectSettingKey =
    'settings.auto_pause_on_device_disconnect';
const _playbackSpeedSettingKey = 'settings.playback_speed';
const _userVolumeSettingKey = 'settings.user_volume';
const _desktopLyricsEnabledSettingKey = 'settings.desktop_lyrics_enabled';
const _desktopLyricsSettingsKey = 'settings.desktop_lyrics_settings';

const _desktopLyricsSettingsVersionKey =
    'settings.desktop_lyrics_settings_version';
const _desktopLyricsSettingsVersion = 2;

const _desktopLyricsAlignmentMigratedKey =
    'settings.desktop_lyrics_alignment_migrated';
const _smartQualitySettingKey = 'settings.smart_quality_enabled';
const _allowCellularPrecacheSettingKey = 'settings.allow_cellular_precache';
const _autoPlayOnStartupSettingKey = 'settings.auto_play_on_startup';

const _voiceSearchModeSettingKey = 'settings.voice_search_mode';
const _autoPlayOnDeviceConnectedSettingKey =
    'settings.auto_play_on_device_connected';
const _bluetoothLyricsEnabledSettingKey = 'settings.bluetooth_lyrics_enabled';

const _statusBarLyricsSettingsKey = 'settings.status_bar_lyrics_settings';

const _bluetoothLyricsTitleSyncSettingKey =
    'settings.bluetooth_lyrics_title_sync_enabled';

const _kBluetoothLyricHeartbeat = Duration(seconds: 1);

const _lyricOffsetsSettingKey = 'settings.lyric_offset_per_song';
const _keepScreenOnSettingKey = 'settings.keep_screen_on';

const _lyricPageSkipButtonsSettingKey = 'settings.lyric_page_skip_buttons';

const _lyricMotionStyleSettingKey = 'settings.lyric_motion_style';

const _lyricAppearanceSettingKey = 'settings.lyric_appearance';

const _carPlayerLayoutSettingKey = 'settings.car_player_layout';

const _startupPlaySelectionKey = 'settings.startup_play_selection';

const _searchPlayReplaceQueueSettingKey = 'settings.search_play_replace_queue';

const _showUnavailableSongsSettingKey = 'settings.show_unavailable_songs';
const _playbackStateKey = 'playback_state';
const _playbackStateMaxQueueSize = 200;

const _currentPositionKey = 'playback.current_position';

const _positionSaveIntervalMobile = Duration(seconds: 5);

const _listenTimeReportInterval = Duration(minutes: 5);
const _listenTimeCheckInterval = Duration(seconds: 15);

const _statsListenFlushInterval = Duration(seconds: 60);

const _statsListenFlushIntervalDesktop = Duration(minutes: 5);

const _listenTimeStallThreshold = Duration(minutes: 2);
const _defaultEqualizerLevels = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0];

const Duration kLyricOffsetStep = Duration(milliseconds: 500);

const Duration kLyricOffsetLimit = Duration(seconds: 20);

const int kLyricOffsetStoreLimit = 200;

const Duration _kLyricOffsetPersistWindow = Duration(milliseconds: 500);

Duration? parseSavedPosition(Object? raw, String? songHash) {
  if (songHash == null || songHash.isEmpty) return null;
  if (raw is int) {
    return raw > 0 ? Duration(milliseconds: raw) : null;
  }
  if (raw is! String || raw.isEmpty) return null;
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return null;
    final hash = decoded['hash'];
    final ms = decoded['ms'];
    if (ms is! int || ms <= 0) return null;
    if (hash != songHash) {
      return null;
    }
    return Duration(milliseconds: ms);
  } catch (_) {
    return null;
  }
}

class PlayerController extends _PlayerControllerBase
    with
        _PlayerPlayback,
        _PlayerNetworkRecovery,
        _PlayerQueue,
        _PlayerPersonalFm,
        _PlayerLyrics,
        _PlayerEffects,
        _PlayerDesktop,
        _PlayerSettings,
        _PlayerCarMediaCenter,
        _PlayerVoiceSearch {
  static const equalizerPresets = kEqualizerPresets;
  static const audioEffectProfiles = kAudioEffectProfiles;

  final MediaKeyService _mediaKeyService = MediaKeyService();

  PlayerController(
    super.api,
    super.audioHandler, {
    super.audioSessionProvider,
  }) {
    unawaited(
      _restoreSettings()
          .whenComplete(() {
            if (!_settingsRestored.isCompleted) _settingsRestored.complete();
          })
          .catchError((Object error) {
            debugPrint('[KGGM][player] 设置恢复失败（忽略）: $error');
          }),
    );
    unawaited(
      _restorePlaybackState()
          .whenComplete(() {
            if (!_playbackStateRestored.isCompleted) {
              _playbackStateRestored.complete();
            }
          })
          .catchError((Object error) {
            debugPrint('[KGGM][player] 播放状态恢复失败（忽略）: $error');
          }),
    );

    _networkRestoredSub = NetworkMonitor.instance.onConnectivityRestored.listen(
      (_) {
        if (isPreparing || errorMessage == null || _tailSkipExhausted) return;
        final song = currentSong;
        if (song == null) return;

        final resumeAt = _isSameSongIdentity(currentSong, _networkRecoverySong)
            ? _networkRecoveryPosition
            : Duration.zero;

        _cancelNetworkRecovery();
        debugPrint('[KGGM][player] 网络已恢复，自动重播: ${song.title}');

        unawaited(
          _playAutomaticRecovery(
            song,

            initialPosition: resumeAt > Duration.zero ? resumeAt : null,
          ),
        );
      },
    );

    _audioHandler.attachTransportControls(
      onNext: next,
      onPrevious: previous,

      onPlay: _handleManualPlay,
      onPause: _cancelAutomaticResume,
    );

    _audioHandler.attachVoiceSearch(onVoiceSearch: voiceSearchPlay);

    _mediaKeyService.attach(
      onTogglePlay: () => carGated(isPlaying ? 'pause' : 'play', togglePlay),
      onPlay: () => carGated('play', () async {
        if (!isPlaying) await togglePlay();
      }),
      onPause: () => carGated('pause', () async {
        if (isPlaying) await togglePlay();
      }),
      onNext: () => carGated('next', next),
      onPrevious: () => carGated('previous', previous),
      onStop: () => carGated('stop', () async {
        if (isPlaying) await togglePlay();
      }),
    );

    attachCarMediaCenter(
      onNext: next,
      onPrevious: previous,
      onPlay: () async {
        if (!isPlaying) await togglePlay();
      },
      onPause: () async {
        if (isPlaying) await togglePlay();
      },
    );
    _setupDesktopLyricsListeners();
    _positionSub = audioPlayer.positionStream.listen((value) {
      if (_pendingInitialPosition != null) {
        return;
      }
      if (!_isSeeking && _shouldAdoptEnginePosition()) {
        _setPositionBase(value, playing: isPlaying);
      }
      _maybeCompleteFromPosition(value);
      _maybeStopClimaxPreview(value);
      _maybePrecacheNext(value);
      _maybeSyncDesktopLyricFromPosition();
      _syncSuperLyricFromPosition();
      _syncBluetoothLyricsFromPosition();
      _syncStatusBarLyricsFromPosition();

      _emitPosition();
    });

    SchedulerBinding.instance.addPersistentFrameCallback((_) {
      if (_disposed) return;
      if (_shouldShowDesktopLyrics &&
          isPlaying &&
          lyrics.isNotEmpty &&
          !_isScrubbing) {
        _syncDesktopKaraokeProgress();
      }
    });
    _durationSub = audioPlayer.durationStream.listen((value) {
      if (value == null) return;
      duration = value;
      _emitPosition();
      notifyListeners();
    });
    _stateSub = audioPlayer.playerStateStream.listen((value) {
      isPlaying =
          value.playing && value.processingState != ProcessingState.completed;

      if (isPlaying && !_isPlayingForDesktopFilters) {
        unawaited(_applyDesktopAudioFilters());
      }
      _isPlayingForDesktopFilters = isPlaying;

      final invalidatesCompletionLatch =
          _completedSongHash != null && _completedSongHash == currentSong?.hash;
      final clearsTailSkipExhaustion =
          _tailSkipExhausted && errorMessage != null && currentSong != null;
      if (value.playing &&
          value.processingState != ProcessingState.completed &&
          (invalidatesCompletionLatch || clearsTailSkipExhaustion)) {
        _resetCompletionLatchForReplay();
        _nextLog('重新出声 → 作废上一轮完成去重/耗尽态: ${currentSong?.title}');
      }

      final stateTrace = '${value.playing}/${value.processingState.name}';
      if (stateTrace != _lastStateTrace) {
        _lastStateTrace = stateTrace;
        _nextLog(
          '引擎状态 playing=${value.playing} '
          'processing=${value.processingState.name} → ctrlPlaying=$isPlaying',
        );
      }
      isBuffering =
          value.processingState == ProcessingState.loading ||
          value.processingState == ProcessingState.buffering;

      if (!_isSeeking &&
          _pendingInitialPosition == null &&
          _shouldAdoptEnginePosition()) {
        _setPositionBase(audioPlayer.position, playing: isPlaying);
      }
      _syncListeningTimeTracker();
      _syncDesktopPlayState();
      _syncSuperLyricFromPosition();
      _syncBluetoothLyricsFromPosition();
      _syncStatusBarLyricsFromPosition();
      _emitPosition();
      notifyListeners();
    });
    _processingStateSub = audioPlayer.processingStateStream.distinct().listen((
      state,
    ) {
      if (state == ProcessingState.completed) {
        final song = currentSong;
        final willHandle = song != null && _willHandleCompletion(song);
        if (song == null || _isChangingSource || !willHandle) {
          _nextLog(
            'completed 到达但未推进 ← 守卫拦截: song=${song?.title ?? '-'} '
            'changingSource=$_isChangingSource(depth=$_changingSourceDepth) '
            'willHandleCompletion=$willHandle '
            'completedHash=$_completedSongHash '
            'handling=$_isHandlingCompletion handlingHash=$_handlingCompletedHash '
            '| ${_nextSnapshot()}',
          );
        } else {
          _nextLog(
            'completed 到达 → 进入完成处理: song=${song.title} | ${_nextSnapshot()}',
          );
        }
        if (song != null && !_isChangingSource && willHandle) {
          _consecutiveNearEndSkips = 0;
          _nearEndSkipStreakSince = null;
          _tailSkipExhausted = false;
          unawaited(_handleCompleted());
        }
      }
    });

    _errorSub = audioPlayer.errorStream.listen(_handleMidPlaybackError);
    _androidAudioSessionSub = audioPlayer.androidAudioSessionIdStream.listen((
      sessionId,
    ) {
      _androidAudioSessionId = sessionId;
      unawaited(_refreshEqualizerConfig());
      unawaited(_applyEqualizer());
      unawaited(_applyBassBoost());
      unawaited(_applySurround());
      unawaited(_applyLoudnessGain());
    });
    unawaited(_setupAudioSessionListeners());
    unawaited(_loudness.init());
    unawaited(_superLyric.registerPublisher());
  }

  Duration? get climaxEndTime => _climaxEndTime;

  bool get isBluetoothLyricsSupported =>
      BluetoothLyricsService.isSupportedPlatform;

  bool get isScrubbing => _isScrubbing;

  bool get isPersonalFmActive => _isPersonalFmActive;

  bool get isLoadingPersonalFm => _isLoadingPersonalFm;

  void resetPersonalFmForAccountSwitch() {
    _personalFmRequestSerial++;
    final wasActive = _isPersonalFmActive;
    final wasLoading = _isLoadingPersonalFm;
    _isPersonalFmActive = false;
    _isLoadingPersonalFm = false;

    _pendingPlaybackIntent = null;
    _completedSongHash = null;

    if (wasActive || wasLoading) {
      _playbackIntentSerial++;
    }

    if (wasActive || wasLoading) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;

    if (!_settingsRestored.isCompleted) _settingsRestored.complete();
    if (!_playbackStateRestored.isCompleted) _playbackStateRestored.complete();

    _loudnessSerial++;
    _pauseListeningTimeTracker();
    _flushPendingVolumePersist();
    _flushPendingLyricOffsetPersist();
    _networkRestoredSub?.cancel();

    _cancelNetworkRecovery();

    _cancelAutomaticResume();
    _stopPositionSaving();
    _sleepTimer?.cancel();
    _playCacheTimer?.cancel();
    _positionSub.cancel();
    _durationSub.cancel();
    _stateSub.cancel();
    _processingStateSub.cancel();
    _errorSub.cancel();
    _androidAudioSessionSub.cancel();
    _interruptionSub?.cancel();
    _becomingNoisySub?.cancel();
    _devicesSub?.cancel();
    _completionFallbackTimer?.cancel();
    _nearEndStallRecheck?.cancel();
    _saveStateTimer?.cancel();
    _desktopLyrics.setVisibilityChangedHandler(null);
    _desktopLyrics.setPlaybackActionHandler(null);
    _desktopLyrics.setLockChangedHandler(null);
    _desktopLyrics.setSettingsChangedHandler(null);
    _desktopLyrics.setOpenSettingsHandler(null);
    _desktopLyrics.setLikeToggleHandler(null);
    positionListenable.dispose();
    openLyricsSettingsRequest.dispose();
    openSongDetailRequest.dispose();
    unawaited(
      _audioEffects.configureEqualizer(
        audioSessionId:
            _androidAudioSessionId ?? audioPlayer.androidAudioSessionId,
        enabled: false,
        levels: equalizerLevels,
      ),
    );
    unawaited(
      _audioEffects.configureBassBoost(
        audioSessionId:
            _androidAudioSessionId ?? audioPlayer.androidAudioSessionId,
        enabled: false,
        strength: bassBoostStrength,
      ),
    );

    unawaited(
      _audioEffects.configureVirtualizer(
        audioSessionId:
            _androidAudioSessionId ?? audioPlayer.androidAudioSessionId,
        enabled: false,
        strength: surroundStrength,
      ),
    );

    for (final player in MediaKitPlayer.activeInstances) {
      unawaited(player.setAudioEffectFilters(const []));
    }
    unawaited(_loudness.cancelAnalysis());
    unawaited(_loudness.releaseNative());
    unawaited(_superLyric.unregisterPublisher());
    _audioHandler.detachTransportControls();
    _audioHandler.detachVoiceSearch();
    _mediaKeyService.detach();
    disposeCarMediaCenter();
    unawaited(_audioHandler.close());
    unawaited(_desktopLyrics.hide());
    super.dispose();
  }
}

bool _isRemoteAudioUrl(String url) =>
    url.startsWith('http://') || url.startsWith('https://');

abstract class _PlayerControllerBase extends ChangeNotifier {
  _PlayerControllerBase(
    this._api,
    this._audioHandler, {
    Future<AudioSession> Function()? audioSessionProvider,
  }) : _audioSessionProvider =
           audioSessionProvider ?? (() => AudioSession.instance);

  final Future<AudioSession> Function() _audioSessionProvider;

  DownloadController? downloadController;

  Future<bool> Function()? biliCompletionHandler;

  CacheService? cacheService;

  LocalMusicController? localMusic;

  VipBackgroundTask? vipClaim;

  final MusicApi _api;
  final MusicAudioHandler _audioHandler;
  final AudioEffectsService _audioEffects = AudioEffectsService();
  final DesktopLyricsService _desktopLyrics = DesktopLyricsService();
  final PlaybackHistoryService _historyService = PlaybackHistoryService();
  final PlaybackStatsService _statsService = PlaybackStatsService();
  final LoudnessService _loudness = LoudnessService();
  final SuperLyricService _superLyric = SuperLyricService();
  final BluetoothLyricsService _bluetoothLyrics = BluetoothLyricsService();
  final StatusBarLyricsService _statusBarLyrics = StatusBarLyricsService();
  double? _pendingGainDb;

  int _loudnessSerial = 0;

  String? _currentLoudnessUrl;

  double? _emaGainDb;

  DateTime? _emaStartWallTime;

  late final StreamSubscription<Duration> _positionSub;
  late final StreamSubscription<Duration?> _durationSub;
  late final StreamSubscription<PlayerState> _stateSub;
  late final StreamSubscription<ProcessingState> _processingStateSub;
  late final StreamSubscription<PlayerException> _errorSub;
  late final StreamSubscription<int?> _androidAudioSessionSub;
  StreamSubscription<AudioInterruptionEvent>? _interruptionSub;
  StreamSubscription<void>? _becomingNoisySub;
  StreamSubscription<void>? _networkRestoredSub;
  StreamSubscription<Set<AudioDevice>>? _devicesSub;
  Set<AudioDevice>? _previousDevices;
  final Stopwatch _positionClock = Stopwatch();

  Duration _lastSmoothPosition = Duration.zero;
  final _shuffleQueue = ShuffleQueue();

  Duration? _climaxEndTime;

  SongClimax? climax;
  Timer? _completionFallbackTimer;

  Duration? _fallbackTimerBuiltAtPosition;

  int _nearEndStallChecks = 0;
  Timer? _nearEndStallRecheck;
  Timer? _listenTimeTimer;

  Timer? _playCacheTimer;
  DateTime? _listenTimeStartedAt;
  Duration _pendingListenTime = Duration.zero;

  DateTime? _statsListenAnchor;

  DateTime? _listenTimeHeartbeat;

  Duration? _listenTimeHeartbeatPosition;

  DateTime Function() _listenClock = DateTime.now;
  bool _isReportingListenTime = false;
  int _seekSerial = 0;
  bool _isSeeking = false;
  bool _isScrubbing = false;
  bool _isHandlingCompletion = false;
  String? _completedSongHash;

  bool _isPersonalFmActive = false;
  bool _isLoadingPersonalFm = false;
  int _personalFmRequestSerial = 0;

  bool _isPersonalFmQueue = false;

  String? _handlingCompletedHash;
  String? _precachedForSongHash;
  bool _isPrecaching = false;
  bool _isAppForeground = true;
  bool _desktopLyricsPreviewVisible = false;

  bool _desktopLyricsUserDismissed = false;
  Duration? _pendingIdlePosition;
  Duration? _pendingInitialPosition;
  bool _disposed = false;

  String? _lyricsFetchInFlightHash;

  Duration lyricOffset = Duration.zero;

  final Map<String, int> _lyricOffsets = <String, int>{};

  Song? currentSong;
  List<Song> queue = const [];
  List<LyricLine> lyrics = const [];
  PlaybackMode playbackMode = PlaybackMode.playlistLoop;
  Duration position = Duration.zero;
  Duration duration = Duration.zero;

  final ValueNotifier<Duration> positionListenable = ValueNotifier<Duration>(
    Duration.zero,
  );

  final ValueNotifier<bool> openLyricsSettingsRequest = ValueNotifier<bool>(
    false,
  );

  final ValueNotifier<({Song song, bool commentsTab})?> openSongDetailRequest =
      ValueNotifier(null);

  VoidCallback? onOpenDesktopLyricsSettings;

  Future<void> Function(Song song)? onDesktopLyricsToggleLike;

  bool isPlaying = false;
  bool isBuffering = false;
  bool isPreparing = false;

  bool _isPlayingForDesktopFilters = false;

  int _changingSourceDepth = 0;

  int _consecutivePlayFailures = 0;

  int _autoSkippedInStreak = 0;

  int _autoSkippedNoSourceInStreak = 0;

  bool _localRescanRequested = false;

  @visibleForTesting
  Future<bool> Function(String path) localFileExistsProbe = (path) =>
      File(path).exists();

  void _scheduleLocalRescanAfterMissing() {
    if (_localRescanRequested) return;
    final controller = localMusic;
    if (controller == null) return;
    _localRescanRequested = true;
    _nextLog('本地文件缺失，触发本地库重扫');
    unawaited(controller.scanLocalMusic());
  }

  Future<String> _resolveLocalSourceUrl(Song song, String path) async {
    final reason = unsupportedLocalAudioReason(path);
    if (reason != null) {
      _nextLog('本地音源格式不支持: ${song.title} → $reason');
      throw LocalAudioFormatException('《${song.title}》$reason');
    }
    if (await localFileExistsProbe(path)) return path;
    final fromEntry = song.localContentUri;
    if (fromEntry != null && fromEntry.isNotEmpty) {
      _nextLog('本地路径不可读，回退条目媒体库地址: ${song.title} → $fromEntry');
      return fromEntry;
    }
    final fromLibrary = localMusic?.contentUriForPath(path);
    if (fromLibrary != null && fromLibrary.isNotEmpty) {
      _nextLog('本地路径不可读，回退媒体库地址(库内查找): ${song.title} → $fromLibrary');

      _scheduleLocalRescanAfterMissing();
      return fromLibrary;
    }
    _nextLog('本地音源文件缺失: ${song.title} → $path');
    throw LocalAudioMissingException(path);
  }

  DateTime? _noSourceSkipStreakSince;

  int _consecutiveNearEndSkips = 0;

  DateTime? _nearEndSkipStreakSince;

  DateTime? _autoSkipStreakSince;
  bool addListeningTimeEnabled = true;

  bool keepScreenOnEnabled = true;

  bool lyricPageSkipButtonsEnabled = false;

  LyricMotionStyle lyricMotionStyle = LyricMotionStyle.standard;

  LyricAppearance lyricAppearance = LyricAppearance.defaults;

  CarPlayerLayout carPlayerLayout = CarPlayerLayout.immersive;

  StartupPlaySelection startupPlaySelection = const StartupPlaySelection();

  bool searchPlayReplaceQueue = false;

  String voiceSearchMode = 'all';

  bool showUnavailableSongs = false;
  AudioQuality audioQuality = AudioQuality.standard;

  bool smartQualityEnabled = false;

  bool allowCellularPrecache = false;

  bool get isAudioPrecacheAllowed =>
      allowCellularPrecache || !NetworkMonitor.instance.isCellular;
  bool autoPlayOnStartupEnabled = false;
  bool hasRestoredPlaybackState = false;
  double playbackSpeed = 1.0;
  bool equalizerEnabled = false;
  List<int> equalizerLevels = List<int>.of(_defaultEqualizerLevels);
  String equalizerPresetName = '平直';
  EqualizerConfig equalizerConfig = EqualizerConfig.fallback(
    _defaultEqualizerLevels,
  );
  bool bassBoostEnabled = false;
  double bassBoostStrength = 0.45;
  bool surroundEnabled = false;
  double surroundStrength = 0.6;
  bool audioInterruptionEnabled = true;
  bool autoResumeAfterInterruption = false;
  bool autoPlayOnDeviceConnected = false;

  bool autoPauseOnDeviceDisconnect = true;
  bool bluetoothLyricsEnabled = false;

  bool bluetoothLyricsTitleSyncEnabled = false;
  bool desktopLyricsEnabled = false;

  StatusBarLyricsSettings statusBarLyricsSettings =
      const StatusBarLyricsSettings();

  DesktopLyricsSettings desktopLyricsSettings =
      DesktopLyricsSettings.platformDefault(isDesktop: isDesktopFormFactor);

  double userVolume = 1.0;

  Timer? _volumePersistDebounce;
  double _persistedUserVolume = 1.0;

  Timer? _lyricOffsetPersistDebounce;
  bool _lyricOffsetPersistDirty = false;

  int _lastSuperLyricIndex = -1;
  bool _lastSuperLyricPlaying = false;
  int _lastBluetoothLyricIndex = -1;
  bool _lastBluetoothPlaying = false;

  DateTime? _lastBluetoothBroadcastAt;

  @visibleForTesting
  DateTime Function() bluetoothLyricNow = DateTime.now;

  int _lastDesktopLyricIndex = -1;

  bool _statusBarLyricsShown = false;
  String? _lastStatusBarLyricText;
  String? _lastStatusBarLyricSongIdentity;

  String? _mediaSessionLyricSongIdentity;

  int _mediaSessionLyricIndex = -1;

  bool _mediaSessionLyricPlaying = false;

  List<LyricLine>? _mediaSessionLyricLines;

  List<LyricLine>? _mediaSessionFullLrcSource;
  String? _mediaSessionFullLrcCache;

  bool _bluetoothLyricsTitleSyncApplied = false;

  Timer? _autoResumeTimer;

  bool _wasPlayingAtInterruption = false;

  bool _isAudioInterrupted = false;

  bool _interruptionRequiresPause = false;

  bool _resumeBlockedByDisconnect = false;

  int _autoResumeSerial = 0;

  int _playbackIntentSerial = 0;

  int? _pendingPlaybackIntent;

  Duration? _resumePosition;

  bool get hasPendingResumePosition => _resumePosition != null;

  bool _shouldAdoptEnginePosition() {
    if (audioPlayer.processingState != ProcessingState.idle) return true;
    if (_resumePosition != null) return false;
    return position <= Duration.zero;
  }

  String? _positionOwnerHash;

  Timer? _positionSaveTimer;

  Duration? sleepTimerRemaining;
  Timer? _sleepTimer;
  Timer? _saveStateTimer;
  DateTime? _sleepTimerEnd;
  bool _sleepFinishCurrentSong = false;
  bool _sleepFinishCurrentSongOption = false;
  String? errorMessage;

  String? lastPlaybackFailureToast;

  bool _tailSkipExhausted = false;
  int? _androidAudioSessionId;

  bool _currentPlaybackIsAutomatic = false;

  bool _nextPlaybackIsAutomatic = false;

  Future<void> _playAutomaticRecovery(
    Song song, {
    Duration? initialPosition,
  }) async {
    _nextPlaybackIsAutomatic = true;
    try {
      await playSong(
        song,
        isRetry: true,
        initialPosition: initialPosition,
        userInitiated: false,
      );
    } finally {
      _nextPlaybackIsAutomatic = false;
    }
  }

  String? _lastStateTrace;

  String? _endOfSongLoggedForHash;

  bool get _isChangingSource => _changingSourceDepth > 0;

  final Completer<void> _settingsRestored = Completer<void>();
  final Completer<void> _playbackStateRestored = Completer<void>();

  Future<void> get startupRestored async {
    await Future.wait<void>([
      _settingsRestored.future,
      _playbackStateRestored.future,
    ]);
  }

  void _nextLog(String message) {
    debugPrint('[coolquack][next] $message');
  }

  String _nextSnapshot() {
    return 'song=${currentSong?.title ?? '-'} '
        'enginePos=${audioPlayer.position.inMilliseconds}ms '
        'uiPos=${position.inMilliseconds}ms dur=${duration.inMilliseconds}ms '
        'ctrlPlaying=$isPlaying enginePlaying=${audioPlayer.playing} '
        'state=${audioPlayer.processingState.name} '
        'preparing=$isPreparing chgDepth=$_changingSourceDepth';
  }

  static const Duration _kPlayConfirmTimeout = Duration(seconds: 2);

  Future<PlayConfirm> _requestPlayback({
    int? expectedIntent,
    bool allowDuringInterruption = false,
  }) async {
    if (_resumeBlockedByDisconnect ||
        (expectedIntent != null && expectedIntent != _playbackIntentSerial) ||
        (_interruptionRequiresPause &&
            audioInterruptionEnabled &&
            !allowDuringInterruption)) {
      _nextLog(
        '起播被拒绝: '
        '${expectedIntent != null && expectedIntent != _playbackIntentSerial ? '企图已过期' : ''}'
        '${_resumeBlockedByDisconnect ? ' 断连保护' : ''}'
        '${_interruptionRequiresPause && !allowDuringInterruption ? ' 打断待恢复' : ''}',
      );
      return PlayConfirm.blocked;
    }
    try {
      await _audioHandler
          .play(userInitiated: false)
          .timeout(_kPlayConfirmTimeout);

      _startPositionSaving();
      return PlayConfirm.confirmed;
    } on TimeoutException {
      final enginePlaying = audioPlayer.playing;
      _nextLog(
        '起播确认 ${_kPlayConfirmTimeout.inSeconds}s 内未回执 → '
        'enginePlaying=$enginePlaying '
        '${enginePlaying ? '按已起播继续' : '引擎静默，不按成功记账'}'
        '（Android play(Result) 拖到曲末才回执，属已知平台行为，非错误）',
      );

      if (enginePlaying) _startPositionSaving();
      return enginePlaying
          ? PlayConfirm.timeoutPlaying
          : PlayConfirm.timeoutSilent;
    }
  }

  AudioPlayer get audioPlayer => _audioHandler.audioPlayer;

  void _cancelAutomaticResume() {
    _autoResumeTimer?.cancel();
    _autoResumeTimer = null;
    _autoResumeSerial++;
    _playbackIntentSerial++;
    _wasPlayingAtInterruption = false;
  }

  void _handleManualPlay() {
    _cancelAutomaticResume();

    _cancelNetworkRecovery();
    _resumeBlockedByDisconnect = false;
    _interruptionRequiresPause = false;
  }

  void _scheduleAutomaticResume(
    Duration delay, {
    bool allowDuringInterruption = false,
  }) {
    _autoResumeTimer?.cancel();
    final serial = ++_autoResumeSerial;
    final intentSerial = _playbackIntentSerial;
    _autoResumeTimer = Timer(delay, () async {
      if (serial != _autoResumeSerial ||
          _resumeBlockedByDisconnect ||
          (_isAudioInterrupted && !allowDuringInterruption) ||
          audioPlayer.playing ||
          isPreparing ||
          _isChangingSource ||
          currentSong == null) {
        return;
      }
      await _requestPlayback(
        expectedIntent: intentSerial,
        allowDuringInterruption: allowDuringInterruption,
      );
    });
  }

  Future<void> _saveCurrentPosition({bool allowWhilePreparing = false}) async {
    final song = currentSong;
    if (song == null || song.hash.isEmpty) return;
    if (_positionOwnerHash != song.hash) return;

    if (!allowWhilePreparing &&
        (isPreparing || _pendingInitialPosition != null)) {
      return;
    }
    final ms = audioPlayer.position.inMilliseconds;
    if (ms < 0) return;

    if (ms == 0 && audioPlayer.processingState == ProcessingState.idle) return;
    final payload = jsonEncode({'hash': song.hash, 'ms': ms});
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_currentPositionKey, payload);
    } catch (error) {
      debugPrint('[KGGM][player] 播放进度写盘失败（忽略）: $error');
    }
  }

  void _startPositionSaving() {
    final isMobile =
        defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
    if (!isMobile) return;
    _positionSaveTimer ??= Timer.periodic(_positionSaveIntervalMobile, (_) {
      if (!isPlaying) return;
      unawaited(_saveCurrentPosition());
    });
  }

  void _stopPositionSaving() {
    _positionSaveTimer?.cancel();
    _positionSaveTimer = null;
  }

  MusicApi get api => _api;

  String _songIdentity(Song song) {
    if (song.hash.isNotEmpty) {
      return 'hash:${song.hash}';
    }
    if (song.albumAudioId?.isNotEmpty == true) {
      return 'audio:${song.albumAudioId}';
    }
    return song.id.isEmpty ? '' : 'id:${song.id}';
  }

  bool _isSameSongIdentity(Song? a, Song? b) {
    if (a == null || b == null) return false;
    if (identical(a, b)) return true;
    return _songIdentity(a) == _songIdentity(b);
  }

  int get currentIndex {
    final song = currentSong;
    if (song == null) {
      return -1;
    }
    final identicalIndex = queue.indexWhere((item) => identical(item, song));
    if (identicalIndex >= 0) {
      return identicalIndex;
    }
    final identity = _songIdentity(song);
    if (identity.isNotEmpty) {
      final identityIndex = queue.indexWhere(
        (item) => _songIdentity(item) == identity,
      );
      if (identityIndex >= 0) {
        return identityIndex;
      }
    }
    if (song.hash.isNotEmpty) {
      final hashIndex = queue.indexWhere((item) => item.hash == song.hash);
      if (hashIndex >= 0) {
        return hashIndex;
      }
    }
    if (song.id.isNotEmpty) {
      final idIndex = queue.indexWhere((item) => item.id == song.id);
      if (idIndex >= 0) {
        return idIndex;
      }
    }
    return -1;
  }

  int get activeLyricIndex =>
      PlayerLyricLogic.activeIndex(lyrics, lyricPosition);

  Duration get lyricPosition {
    var value = smoothPosition + lyricOffset;
    if (value < Duration.zero) {
      value = Duration.zero;
    } else if (duration > Duration.zero && value > duration) {
      value = duration;
    }
    return value;
  }

  bool get hasLyricOffset => lyricOffset != Duration.zero;

  String get lyricOffsetLabel => PlayerLyricOffsetLogic.describe(lyricOffset);

  Duration? _estimatedLineDuration(int index) =>
      PlayerLyricLogic.estimatedLineDuration(lyrics, duration, index);

  Duration get smoothPosition {
    final raw = _isScrubbing
        ? position
        : (!isPlaying ? position : position + _positionClock.elapsed);
    var value = raw;
    if (value < Duration.zero) {
      value = Duration.zero;
    } else if (duration > Duration.zero && value > duration) {
      value = duration;
    }
    if (_isScrubbing) {
      _lastSmoothPosition = value;
      return value;
    }
    if (value < _lastSmoothPosition) {
      if (_lastSmoothPosition - value > const Duration(milliseconds: 250)) {
        _lastSmoothPosition = value;
      }
    } else {
      _lastSmoothPosition = value;
    }
    return _lastSmoothPosition;
  }

  void _setPositionBase(Duration value, {required bool playing}) {
    position = _clampPosition(value);
    _positionClock
      ..stop()
      ..reset();
    if (playing) {
      _positionClock.start();
    }
  }

  void _emitPosition() {
    final next = smoothPosition;
    if (positionListenable.value != next) {
      positionListenable.value = next;
    }
  }

  Duration _clampPosition(Duration value) =>
      PlayerPositionLogic.clamp(value, duration);

  Future<void> playSong(
    Song song, {
    List<Song>? queue,
    bool isRetry = false,
    Duration? initialPosition,
    bool preserveClimax = false,
    bool preservePersonalFmSession = false,
    bool userInitiated = true,
    int? expectedIntent,
  });

  Future<bool> startPersonalFm({List<Song>? initialSongs});

  Future<void> _loadNextPersonalFmBatch({required bool isOverplay});

  bool get _isAtQueueEnd;

  bool _isSameQueue(List<Song> a, List<Song> b);

  Future<void> togglePlay();

  Future<void> seek(Duration position);

  Future<void> next();

  Future<void> _advanceToNext();

  Future<void> previous();

  Song? _nextSong({bool peek = false}) {
    if (queue.isEmpty) {
      return currentSong;
    }

    final index = currentIndex;
    if (_isPersonalFmActive) {
      if (index >= 0 && index < queue.length - 1) {
        return queue[index + 1];
      }
      return null;
    }
    if (playbackMode == PlaybackMode.shuffle) {
      if (queue.length == 1) return queue.first;
      final nextIndex = peek
          ? _shuffleQueue.peekNext(queue.length)
          : _shuffleQueue.next(queue.length);
      if (nextIndex >= 0 && nextIndex < queue.length) {
        return queue[nextIndex];
      }
      return queue.first;
    }

    if (index >= 0 && index < queue.length - 1) {
      return queue[index + 1];
    }

    return queue.first;
  }

  Future<void> loadLyrics(Song song);

  Future<void> adjustLyricOffset(Duration delta);

  Future<void> setLyricOffset(Duration value);

  Future<void> resetLyricOffset();

  void _loadLyricOffsetForSong(Song? song);

  void _restoreLyricOffsets(SharedPreferences prefs);

  void _syncDesktopLyrics();

  void _syncDesktopKaraokeProgress();

  Future<void> _syncDesktopLyricsVisibility();

  void _scheduleSavePlaybackState();

  Future<PlayUrl> _resolvePlayUrl(Song song);

  void _armNetworkRecovery(Song song, Duration at);

  void _cancelNetworkRecovery();

  void _noteStablePlaybackStarted(Song song);

  Future<void> _loadClimax(Song song);

  void _schedulePlayCache(Song song, AudioQuality quality, String networkUrl);

  Future<VipRetryOutcome> _tryClaimVipAndRetry(
    Song song, {
    List<Song>? queue,
    Duration? initialPosition,
    bool preserveClimax,
    int? expectedIntent,
  });

  Future<void> _refreshEqualizerConfig();

  Future<void> _applyEqualizer();

  Future<void> _applyBassBoost();

  Future<void> _applySurround();

  Future<void> _analyzeAndApplyLoudness({
    required Song song,
    required String url,
  });

  Future<void> _applyLoudnessGain({bool instant = false});

  void _resetStaleLoudnessGain();
}
