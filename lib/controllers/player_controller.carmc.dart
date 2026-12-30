part of 'player_controller.dart';

mixin _PlayerCarMediaCenter on _PlayerControllerBase {
  final CarMediaCenterService _carMediaCenter = CarMediaCenterService();

  final CarMediaControlGate carControlGate = CarMediaControlGate();

  StreamSubscription<MediaItem?>? _carMcMediaItemSub;
  StreamSubscription<PlaybackState>? _carMcPlaybackStateSub;
  StreamSubscription<Duration>? _carMcPositionSub;

  bool _carMcLastPlaying = false;

  DateTime _carMcLastHeartbeatAt = DateTime.fromMillisecondsSinceEpoch(
    0,
    isUtc: true,
  );

  bool _carMcAttached = false;

  Future<void> carGated(
    String action,
    FutureOr<void> Function() action2,
  ) async {
    if (!carControlGate.shouldRun(action)) {
      return;
    }
    await action2();
  }

  void attachCarMediaCenter({
    required Future<void> Function() onNext,
    required Future<void> Function() onPrevious,
    required Future<void> Function() onPlay,
    required Future<void> Function() onPause,
  }) {
    if (!_carMediaCenter.isSupported) {
      return;
    }
    _carMediaCenter.attach(
      onNext: () => carGated('next', onNext),
      onPrevious: () => carGated('previous', onPrevious),
      onPlay: () => carGated('play', onPlay),
      onPause: () => carGated('pause', onPause),
      onLog: (line) => AppLogService.instance.log('[CarMC] $line'),
    );

    if (_carMcAttached) {
      return;
    }
    _carMcAttached = true;

    _carMcMediaItemSub = _audioHandler.mediaItem.listen((item) {
      _carMcLastItem = item;
      if (item == null) {
        return;
      }
      _carMcPushState();
    });

    _carMcPlaybackStateSub = _audioHandler.playbackState.listen((state) {
      final playing = state.playing;
      if (playing == _carMcLastPlaying) {
        return;
      }
      _carMcLastPlaying = playing;
      if (playing) {
        unawaited(_carMediaCenter.notifyPlayStarted());
      } else {
        unawaited(_carMediaCenter.notifyPaused());
      }
      _carMcPushState();
    });

    _carMcPositionSub = _audioHandler.audioPlayer.positionStream.listen((_) {
      final now = DateTime.now();
      if (now.difference(_carMcLastHeartbeatAt) < const Duration(seconds: 1)) {
        return;
      }
      _carMcLastHeartbeatAt = now;
      _carMcPushState();
    });
  }

  void disposeCarMediaCenter() {
    _carMcAttached = false;
    unawaited(_carMcPositionSub?.cancel());
    unawaited(_carMcPlaybackStateSub?.cancel());
    unawaited(_carMcMediaItemSub?.cancel());
    _carMcPositionSub = null;
    _carMcPlaybackStateSub = null;
    _carMcMediaItemSub = null;
    _carMediaCenter.detach();
  }

  String? _carMcLastLrcSignature;

  String _carMcLyricsSignature() {
    final lines = lyrics;
    if (lines.isEmpty) {
      return '';
    }
    return '${lines.length}:${lines.first.time}:${lines.last.time}:'
        '${identityHashCode(lines)}';
  }

  void _carMcPushState() {
    final lrcSignature = _carMcLyricsSignature();
    final lyricChanged = lrcSignature != _carMcLastLrcSignature;
    _carMcLastLrcSignature = lrcSignature;
    final song = currentSong;
    unawaited(
      _carMediaCenter.pushState(
        title: song?.title ?? '',
        artist: song?.artist ?? '',
        album: song?.albumName ?? '',
        artwork: _carMcArtwork(),
        durationMs: (song?.duration ?? duration).inMilliseconds,
        positionMs: position.inMilliseconds,
        playing: isPlaying,
        speed: _audioHandler.audioPlayer.speed,
        lyric: lyricChanged ? (LrcFormatter.buildFullLrc(lyrics) ?? '') : null,
        lyricLine: _carMcCurrentLyricLine(),
      ),
    );
  }

  MediaItem? _carMcLastItem;

  String? _carMcArtwork() {
    return _carMcLastItem?.artUri?.toString();
  }

  String? _carMcCurrentLyricLine() {
    if (lyrics.isEmpty) {
      return null;
    }
    final pos = position;
    String? current;
    for (final line in lyrics) {
      if (line.time > pos) {
        continue;
      }
      current = line.text;
    }
    return current;
  }
}
