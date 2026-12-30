part of 'player_controller.dart';

const Duration _kNetworkRecoveryProbeInterval = Duration(seconds: 5);

const Duration _kNetworkRecoveryBudget = Duration(minutes: 10);

const int _kNetworkRecoveryMaxAttempts = 4;

mixin _PlayerNetworkRecovery on _PlayerControllerBase {
  Timer? _networkRecoveryTimer;

  String? _networkRecoveryHash;

  Song? _networkRecoverySong;

  bool _networkRecoveryProbeInFlight = false;

  Timer? _networkRecoveryStableTimer;

  Duration _networkRecoveryPosition = Duration.zero;

  DateTime? _networkRecoverySince;

  int _networkRecoveryAttempts = 0;

  @visibleForTesting
  Duration networkRecoveryProbeInterval = _kNetworkRecoveryProbeInterval;

  @visibleForTesting
  DateTime Function() networkRecoveryNow = DateTime.now;

  @override
  void _armNetworkRecovery(Song song, Duration at) {
    _networkRecoveryTimer?.cancel();
    _networkRecoveryTimer = null;

    if (_disposed) return;

    if (song.source == SongSource.local) return;

    if (_networkRecoveryHash != song.hash) {
      _networkRecoveryAttempts = 0;
      _networkRecoverySince = null;
    }
    _networkRecoveryHash = song.hash;
    _networkRecoverySong = song;
    _networkRecoveryPosition = at;

    _networkRecoverySince ??= networkRecoveryNow();
    _networkRecoveryTimer?.cancel();
    _networkRecoveryTimer = Timer.periodic(
      networkRecoveryProbeInterval,
      (_) => unawaited(_probeNetworkRecovery()),
    );
    debugPrint(
      '[KGGM][player] 断网恢复 watchdog 武装: ${song.title} '
      'pos=${at.inMilliseconds}ms',
    );
  }

  Future<void> _probeNetworkRecovery() async {
    if (_networkRecoveryProbeInFlight) return;
    if (_shouldGiveUpNetworkRecovery()) {
      _cancelNetworkRecovery();
      return;
    }
    _networkRecoveryProbeInFlight = true;
    try {
      final reachable = await NetworkMonitor.instance.probeInternet();

      if (_disposed || !reachable) return;

      if (_shouldGiveUpNetworkRecovery()) {
        _cancelNetworkRecovery();
        return;
      }
      final song = _networkRecoverySong;
      if (song == null || !_isSameSongIdentity(currentSong, song)) {
        _cancelNetworkRecovery();
        return;
      }
      _networkRecoveryAttempts++;

      _networkRecoveryTimer?.cancel();
      _networkRecoveryTimer = null;
      final resumeAt = _resumableRecoveryPosition(song);
      debugPrint(
        '[KGGM][player] 外网可达，从断点自动续播: ${song.title} '
        'pos=${resumeAt?.inMilliseconds ?? 0}ms '
        '(第 $_networkRecoveryAttempts/$_kNetworkRecoveryMaxAttempts 次)',
      );

      await _playAutomaticRecovery(song, initialPosition: resumeAt);
      if (_disposed) return;

      if (!isPlaying && !isPreparing && errorMessage == null) {
        debugPrint('[KGGM][player] 断网续播被状态机拦下，重新武装: ${song.title}');
        errorMessage = '播放中断，请稍后重试';
        notifyListeners();
        _armNetworkRecovery(song, _networkRecoveryPosition);
      }
    } finally {
      _networkRecoveryProbeInFlight = false;
    }
  }

  Duration? _resumableRecoveryPosition(Song song) {
    final at = _networkRecoveryPosition;
    if (at <= Duration.zero) return null;
    final total = song.duration;
    if (total != null && total > Duration.zero) {
      if (total - at <= const Duration(seconds: 3)) return null;
    }
    return at;
  }

  @override
  void _cancelNetworkRecovery() {
    _networkRecoveryTimer?.cancel();
    _networkRecoveryTimer = null;
    _networkRecoveryStableTimer?.cancel();
    _networkRecoveryStableTimer = null;

    _networkRecoverySince = null;

    _networkRecoverySong = null;
    _networkRecoveryHash = null;
    _networkRecoveryPosition = Duration.zero;
  }

  @override
  void _noteStablePlaybackStarted(Song song) {
    _networkRecoveryStableTimer?.cancel();
    _networkRecoveryStableTimer = Timer(const Duration(seconds: 15), () {
      if (_disposed || !isPlaying) return;
      if (!_isSameSongIdentity(currentSong, song)) return;
      _cancelNetworkRecovery();
      _networkRecoveryAttempts = 0;
    });
  }

  bool _shouldGiveUpNetworkRecovery() {
    return PlayerNetworkRecoveryLogic.shouldGiveUp(
      disposed: _disposed,
      playing: isPlaying,
      preparing: isPreparing,
      changingSource: _isChangingSource,
      tailSkipExhausted: _tailSkipExhausted,
      hasError: errorMessage != null,

      sameSong: _isSameSongIdentity(currentSong, _networkRecoverySong),
      since: _networkRecoverySince,
      now: networkRecoveryNow(),
      budget: _kNetworkRecoveryBudget,
      attempts: _networkRecoveryAttempts,
      maxAttempts: _kNetworkRecoveryMaxAttempts,
    );
  }

  @visibleForTesting
  void armNetworkRecoveryForTest(Song song, Duration at) =>
      _armNetworkRecovery(song, at);

  @visibleForTesting
  Future<void> probeNetworkRecoveryForTest() => _probeNetworkRecovery();

  @visibleForTesting
  bool get isNetworkRecoveryArmed => _networkRecoveryTimer?.isActive ?? false;

  @visibleForTesting
  int get networkRecoveryAttempts => _networkRecoveryAttempts;

  @visibleForTesting
  Duration get networkRecoveryPosition => _networkRecoveryPosition;
}
