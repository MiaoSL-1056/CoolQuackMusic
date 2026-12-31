import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:coolquack_music/controllers/player_controller.dart';
import 'package:coolquack_music/controllers/player_logic.dart';
import 'package:coolquack_music/models/music_models.dart';
import 'package:coolquack_music/services/music_api.dart';
import 'package:coolquack_music/services/music_audio_handler.dart';
import 'package:coolquack_music/services/network_monitor.dart';

class _Engine {
  bool playing = false;
  ProcessingState state = ProcessingState.idle;
  Duration position = Duration.zero;
  final stateCtrl = StreamController<PlayerState>.broadcast();
  final processingCtrl = StreamController<ProcessingState>.broadcast();
  final positionCtrl = StreamController<Duration>.broadcast();
  final durationCtrl = StreamController<Duration?>.broadcast();
  final errorCtrl = StreamController<PlayerException>.broadcast();

  void emit() {
    processingCtrl.add(state);
    stateCtrl.add(PlayerState(playing, state));
  }

  void setState(ProcessingState s) {
    state = s;
    emit();
  }

  void emitPosition(Duration p) {
    position = p;
    positionCtrl.add(p);
  }

  void emitDuration(Duration? d) => durationCtrl.add(d);

  void emitError(PlayerException error) => errorCtrl.add(error);

  Future<void> dispose() async {
    await stateCtrl.close();
    await processingCtrl.close();
    await positionCtrl.close();
    await durationCtrl.close();
    await errorCtrl.close();
  }
}

class _FakeAudioPlayer extends Fake implements AudioPlayer {
  _FakeAudioPlayer(this.engine);

  final _Engine engine;

  @override
  Stream<Duration> get positionStream => engine.positionCtrl.stream;

  @override
  Stream<Duration?> get durationStream => engine.durationCtrl.stream;

  @override
  Stream<PlayerState> get playerStateStream => engine.stateCtrl.stream;

  @override
  Stream<ProcessingState> get processingStateStream =>
      engine.processingCtrl.stream;

  @override
  Stream<PlayerException> get errorStream => engine.errorCtrl.stream;

  @override
  Stream<int?> get androidAudioSessionIdStream => const Stream.empty();

  @override
  double get volume => 1.0;

  @override
  Future<void> setVolume(double volume) async {}

  @override
  Future<void> setSpeed(double speed) async {}

  @override
  Duration get position => engine.position;

  @override
  bool get playing => engine.playing;

  @override
  ProcessingState get processingState => engine.state;

  @override
  int? get androidAudioSessionId => null;
}

class _EngineAudioHandler extends Fake implements MusicAudioHandler {
  _EngineAudioHandler(this.engine, this.player);

  final _Engine engine;
  final _FakeAudioPlayer player;

  final List<String> loadedHashes = [];

  final List<Duration> seekPositions = [];

  @override
  AudioPlayer get audioPlayer => player;

  @override
  void attachTransportControls({
    required Future<void> Function() onNext,
    required Future<void> Function() onPrevious,
    void Function()? onPlay,
    void Function()? onPause,
  }) {}

  @override
  void detachTransportControls() {}

  @override
  void attachVoiceSearch({
    required Future<void> Function(String query) onVoiceSearch,
  }) {}

  @override
  void detachVoiceSearch() {}

  @override
  Future<void> seek(Duration position, [dynamic options]) async {
    seekPositions.add(position);
    engine.emitPosition(position);
    if (engine.state != ProcessingState.ready) {
      engine.setState(ProcessingState.ready);
    }
  }

  @override
  Future<void> loadSong({
    required Song song,
    required String url,
    required List<Song> queueSongs,
    required int queueIndex,
    Map<String, String>? headers,
  }) async {
    loadedHashes.add(song.hash);
    engine.setState(ProcessingState.loading);
    engine.emitPosition(Duration.zero);
    engine.setState(ProcessingState.ready);
  }

  @override
  Future<void> play({bool userInitiated = true}) async {
    if (engine.playing) return;
    engine.playing = true;
    if (engine.state != ProcessingState.ready) {
      engine.setState(ProcessingState.ready);
    } else {
      engine.emit();
    }
  }

  @override
  Future<void> pause({bool userInitiated = true}) async {
    if (!engine.playing) return;
    engine.playing = false;
    engine.emit();
  }

  @override
  Future<void> stop() async {}

  @override
  Future<void> close() async {}
}

class _MockMusicApi extends Fake implements MusicApi {
  bool alwaysFail = false;

  int songUrlCalls = 0;

  @override
  Future<PlayUrl> songUrl(
    Song song, {
    AudioQuality quality = AudioQuality.standard,
    bool hashOnly = false,
  }) async {
    songUrlCalls++;
    if (alwaysFail) throw Exception('隧道断流：Address lookup failed');
    return PlayUrl(
      url: 'https://example.com/${song.hash}.mp3',
      hash: song.hash,
    );
  }

  @override
  Future<List<LyricLine>> lyrics(Song song) async => const [];
}

Song _song(int index) => Song(
  id: 'song_$index',
  title: '歌曲$index',
  artist: '歌手$index',
  hash: 'hash_$index',
  duration: const Duration(seconds: 300),
);

Future<void> settle([int rounds = 20]) async {
  for (var i = 0; i < rounds; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

Future<void> advance(int milliseconds) =>
    Future<void>.delayed(Duration(milliseconds: milliseconds));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('收手判定矩阵（PlayerNetworkRecoveryLogic.shouldGiveUp）', () {
    final start = DateTime(2026, 11, 28, 8);

    bool giveUp({
      bool disposed = false,
      bool playing = false,
      bool preparing = false,
      bool changingSource = false,
      bool tailSkipExhausted = false,
      bool hasError = true,
      bool sameSong = true,
      DateTime? since,
      DateTime? now,
      Duration budget = const Duration(minutes: 10),
      int attempts = 0,
      int maxAttempts = 4,
    }) {
      return PlayerNetworkRecoveryLogic.shouldGiveUp(
        disposed: disposed,
        playing: playing,
        preparing: preparing,
        changingSource: changingSource,
        tailSkipExhausted: tailSkipExhausted,
        hasError: hasError,
        sameSong: sameSong,
        since: since ?? start,
        now: now ?? start,
        budget: budget,
        attempts: attempts,
        maxAttempts: maxAttempts,
      );
    }

    test('基线：错误态未被接管 → 继续探测', () {
      expect(giveUp(), isFalse);
      expect(giveUp(attempts: 3), isFalse, reason: '还剩一次续播额度');
      expect(
        giveUp(
          now: start.add(
            const Duration(minutes: 10) - const Duration(seconds: 1),
          ),
        ),
        isFalse,
        reason: '预算未到点',
      );
    });

    test('控制器已释放 / 用户已接管 / 状态机换源中 → 收手', () {
      expect(giveUp(disposed: true), isTrue, reason: 'dispose 后必须停 timer');
      expect(giveUp(playing: true), isTrue, reason: '用户已手动起播');
      expect(giveUp(preparing: true), isTrue, reason: '新一次加载在途');
      expect(giveUp(changingSource: true), isTrue, reason: '换源在途');
    });

    test('错误态消失 / 曲末耗尽 / 换歌 → 收手', () {
      expect(giveUp(hasError: false), isTrue, reason: '错误横幅已被清（用户点了重试）');
      expect(giveUp(tailSkipExhausted: true), isTrue, reason: '曲末跳过耗尽态');
      expect(giveUp(sameSong: false), isTrue, reason: '当前歌已换人，旧断点不得套用');
    });

    test('次数用尽 / 超墙钟预算 → 收手（坏源防无限重播）', () {
      expect(giveUp(attempts: 4), isTrue, reason: '次数上限 4');
      expect(giveUp(attempts: 5), isTrue);
      expect(
        giveUp(now: start.add(const Duration(minutes: 10))),
        isTrue,
        reason: '墙钟预算到点即收手',
      );
    });

    test('没有预算起点（从未武装）时不按超预算处理', () {
      expect(
        PlayerNetworkRecoveryLogic.shouldGiveUp(
          disposed: false,
          playing: false,
          preparing: false,
          changingSource: false,
          tailSkipExhausted: false,
          hasError: true,
          sameSong: true,
          since: null,
          now: start.add(const Duration(hours: 3)),
          budget: const Duration(minutes: 10),
          attempts: 0,
          maxAttempts: 4,
        ),
        isFalse,
        reason: '起点缺失只说明本轮已收手，不能把任意时刻都判成超预算',
      );
    });
  });

  group('控制器侧 watchdog', () {
    late _Engine engine;
    late _FakeAudioPlayer player;
    late _EngineAudioHandler handler;
    late _MockMusicApi api;
    late PlayerController controller;
    var disposedOnce = false;

    void finish() {
      if (disposedOnce) return;
      disposedOnce = true;
      controller.dispose();
    }

    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      NetworkMonitor.instance.probeOverride = null;
      engine = _Engine();
      player = _FakeAudioPlayer(engine);
      handler = _EngineAudioHandler(engine, player);
      api = _MockMusicApi();
      controller = PlayerController(api, handler);
      disposedOnce = false;

      controller.networkRecoveryProbeInterval = const Duration(
        milliseconds: 20,
      );
    });

    tearDown(() async {
      await settle();
      NetworkMonitor.instance.probeOverride = null;
      finish();
      await engine.dispose();
    });

    Future<void> startPlayingAt(Song song, Duration at) async {
      controller.queue = [song];
      controller.currentSong = song;
      await controller.playSong(song);
      await settle();
      engine.emitDuration(const Duration(seconds: 300));
      engine.emitPosition(at);
      await settle();
      expect(controller.isPlaying, isTrue, reason: '前置：第一首应在播放');
      expect(controller.position, at);
      expect(handler.seekPositions, isEmpty, reason: '前置：首次起播不带定位');
    }

    Future<void> interruptByNetworkError() async {
      engine.emitError(
        PlayerException(1, 'ffmpeg: tcp: Connection timed out', 0),
      );
      await settle();
    }

    test('播放中断落错误态 → 探测可达后从断点续播（不回 0 秒）', () async {
      final song = _song(1);
      NetworkMonitor.instance.probeOverride = (_) async => true;

      await startPlayingAt(song, const Duration(seconds: 42));
      await interruptByNetworkError();

      expect(controller.errorMessage, '播放中断，请稍后重试');
      expect(controller.isPlaying, isFalse);
      expect(
        controller.isNetworkRecoveryArmed,
        isTrue,
        reason: '落错误态必须武装 watchdog（隧道里 connectivity 跃迁等不到）',
      );
      expect(
        controller.networkRecoveryPosition,
        const Duration(seconds: 42),
        reason: '断点必须取复位前的引擎位置',
      );
      expect(handler.loadedHashes, [song.hash], reason: '前置：武装阶段还没重播');

      await advance(120);
      await settle();

      expect(handler.loadedHashes, [song.hash, song.hash], reason: '应重新加载同一首歌');
      expect(handler.seekPositions, [
        const Duration(seconds: 42),
      ], reason: '续播必须带断点 initialPosition，而不是从 0 秒重播');
      expect(controller.isPlaying, isTrue, reason: '续播成功后应恢复出声');
      expect(controller.errorMessage, isNull);
      expect(
        controller.isNetworkRecoveryArmed,
        isFalse,
        reason: '成功续播后 watchdog 收手',
      );
      expect(
        controller.networkRecoveryAttempts,
        1,
        reason:
            '续播成功只收手、不清次数：预算要到「稳定播放 15s」才归零。'
            '在起播成功处就归零，会让「起播成功→几秒后再断流」这条隧道主路径'
            '永远撞不到 4 次上限（每轮都重新计数），变成无限续播。',
      );
      expect(controller.position, const Duration(seconds: 42));
    });

    test('仍在隧道（探测失败）不烧次数：出隧道后照样能续播', () async {
      final song = _song(1);
      NetworkMonitor.instance.probeOverride = (_) async => false;

      await startPlayingAt(song, const Duration(seconds: 90));
      await interruptByNetworkError();
      expect(controller.isNetworkRecoveryArmed, isTrue);

      await advance(120);
      await settle();

      expect(handler.loadedHashes, [
        song.hash,
      ], reason: '探测不可达时一次都不该重播（否则隧道里 4 个周期就把额度烧光）');
      expect(controller.networkRecoveryAttempts, 0, reason: '探测失败不累加 attempts');
      expect(
        controller.isNetworkRecoveryArmed,
        isTrue,
        reason: '仍在隧道：watchdog 必须继续探',
      );
      expect(controller.errorMessage, '播放中断，请稍后重试');

      NetworkMonitor.instance.probeOverride = (_) async => true;
      await advance(120);
      await settle();

      expect(handler.loadedHashes, [song.hash, song.hash]);
      expect(handler.seekPositions, [const Duration(seconds: 90)]);
      expect(controller.isPlaying, isTrue);
    });

    test('用户手动接管（点播放）→ watchdog 立即收手，不再自动续播', () async {
      final song = _song(1);
      NetworkMonitor.instance.probeOverride = (_) async => true;

      await startPlayingAt(song, const Duration(seconds: 30));
      await interruptByNetworkError();
      expect(controller.isNetworkRecoveryArmed, isTrue);

      await controller.togglePlay();
      expect(
        controller.isNetworkRecoveryArmed,
        isFalse,
        reason: '用户显式播放即「不用你替我续播」，必须立即停掉周期探测',
      );

      final loadsAfterTakeover = handler.loadedHashes.length;
      await advance(150);
      await settle();
      expect(handler.loadedHashes.length, loadsAfterTakeover);
      expect(controller.networkRecoveryAttempts, 0);
    });

    test('坏源：探测必然成功也不能无限重播，次数用尽即收手', () async {
      final song = _song(1);
      NetworkMonitor.instance.probeOverride = (_) async => true;
      api.alwaysFail = true;
      controller.queue = [song];
      controller.currentSong = song;

      controller.errorMessage = '播放中断，请稍后重试';
      controller.armNetworkRecoveryForTest(song, const Duration(seconds: 10));
      expect(controller.isNetworkRecoveryArmed, isTrue);

      await advance(400);
      await settle();

      expect(
        api.songUrlCalls,
        4,
        reason: '次数上限 4：探测成功≠能播，没有上限就是无限起播/无限弹 Toast',
      );
      expect(controller.isNetworkRecoveryArmed, isFalse, reason: '次数用尽后彻底收手');
      expect(controller.isPlaying, isFalse);

      await advance(200);
      await settle();
      expect(api.songUrlCalls, 4, reason: '收手后不得再有任何解析请求');
    });

    test('墙钟预算用尽 → 单步 tick 即收手，不再发起续播', () async {
      final song = _song(1);
      NetworkMonitor.instance.probeOverride = (_) async => true;

      final start = DateTime(2026, 11, 28, 8);
      var now = start;
      controller.networkRecoveryNow = () => now;

      controller.networkRecoveryProbeInterval = const Duration(seconds: 30);
      controller.queue = [song];
      controller.currentSong = song;
      controller.errorMessage = '播放中断，请稍后重试';
      controller.armNetworkRecoveryForTest(song, const Duration(seconds: 12));
      expect(controller.isNetworkRecoveryArmed, isTrue);

      now = start.add(const Duration(minutes: 11));
      await controller.probeNetworkRecoveryForTest();
      await settle();

      expect(handler.loadedHashes, isEmpty, reason: '超预算不得续播');
      expect(api.songUrlCalls, 0);
      expect(controller.isNetworkRecoveryArmed, isFalse);
    });

    test('本地音源失败不武装（与网络无关，探测成功也救不回来）', () async {
      final local = Song(
        id: '/music/album/track01.flac',
        title: '本地歌曲',
        artist: '歌手',
        hash: 'local_hash_1',
        source: SongSource.local,
      );
      controller.currentSong = local;
      controller.errorMessage = '本地文件已不存在，可能已被移动或删除';

      controller.armNetworkRecoveryForTest(local, Duration.zero);

      expect(controller.isNetworkRecoveryArmed, isFalse);
    });

    test('dispose 取消 watchdog：不留周期 timer', () async {
      final song = _song(1);
      controller.queue = [song];
      controller.currentSong = song;
      controller.errorMessage = '播放中断，请稍后重试';
      controller.armNetworkRecoveryForTest(song, const Duration(seconds: 5));
      expect(controller.isNetworkRecoveryArmed, isTrue);

      finish();
      expect(
        controller.isNetworkRecoveryArmed,
        isFalse,
        reason: 'dispose 必须取消周期 timer（否则测试挂死、实机泄漏）',
      );
    });
  });
}
