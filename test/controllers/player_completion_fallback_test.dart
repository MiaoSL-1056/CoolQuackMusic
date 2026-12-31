import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:coolquack_music/controllers/player_controller.dart';
import 'package:coolquack_music/models/music_models.dart';
import 'package:coolquack_music/services/music_api.dart';
import 'package:coolquack_music/services/music_audio_handler.dart';

class _Engine {
  bool playing = false;
  ProcessingState state = ProcessingState.idle;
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

  void emitPosition(Duration p) => positionCtrl.add(p);
  void emitDuration(Duration? d) => durationCtrl.add(d);
  void emitError(PlayerException e) => errorCtrl.add(e);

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
  Duration get position => Duration.zero;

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

  final Set<String> blockedHashes = {};
  final List<Completer<void>> _blockers = [];

  bool hangPlayUntilCompleted = false;
  final List<Completer<void>> _playBlockers = [];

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
    if (blockedHashes.contains(song.hash)) {
      final blocker = Completer<void>();
      _blockers.add(blocker);
      await blocker.future;
      return;
    }
    engine.setState(ProcessingState.ready);
  }

  void releaseAllBlocked() {
    for (final blocker in _blockers) {
      if (!blocker.isCompleted) blocker.complete();
    }
    for (final blocker in _playBlockers) {
      if (!blocker.isCompleted) blocker.complete();
    }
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
    if (hangPlayUntilCompleted) {
      final blocker = Completer<void>();
      _playBlockers.add(blocker);
      await blocker.future;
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
  @override
  Future<PlayUrl> songUrl(
    Song song, {
    AudioQuality quality = AudioQuality.standard,
    bool hashOnly = false,
  }) async {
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _Engine engine;
  late _FakeAudioPlayer player;
  late _EngineAudioHandler handler;
  late PlayerController controller;

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    engine = _Engine();
    player = _FakeAudioPlayer(engine);
    handler = _EngineAudioHandler(engine, player);
    controller = PlayerController(_MockMusicApi(), handler);
  });

  tearDown(() async {
    handler.releaseAllBlocked();
    await settle();
    controller.dispose();
    await engine.dispose();
  });

  Future<void> startPlaying(List<Song> songs) async {
    controller.queue = songs;
    controller.currentSong = songs.first;
    await controller.playSong(songs.first, queue: songs);
    await settle();
    engine.emitDuration(const Duration(seconds: 300));
    engine.emitPosition(const Duration(seconds: 1));
    await settle();
    expect(controller.isPlaying, isTrue, reason: '前置：第一首应在播放');
    expect(engine.playing, isTrue, reason: '前置：引擎 playing 应为 true');
  }

  test('曲末 completed 被在途换源挡掉时，兜底仍应推进下一首', () async {
    final songs = [_song(1), _song(2)];
    await startPlaying(songs);

    engine.emitPosition(const Duration(seconds: 299, milliseconds: 600));
    await settle();

    handler.blockedHashes.add(songs[0].hash);
    unawaited(
      controller.setAudioQuality(AudioQuality.lossless, reloadCurrent: true),
    );
    await settle();
    expect(
      controller.currentSong?.hash,
      songs[0].hash,
      reason: '前置：在途换源期间当前曲不变',
    );

    engine.setState(ProcessingState.completed);
    await settle();
    expect(controller.isPlaying, isFalse, reason: 'completed 后 isPlaying 应收敛');

    await Future<void>.delayed(const Duration(milliseconds: 700));
    handler.blockedHashes.clear();
    handler.releaseAllBlocked();
    await settle();

    expect(
      controller.currentSong?.hash,
      songs[1].hash,
      reason: '曲末兜底必须推进到下一首，而不是永久停在曲尾',
    );
    expect(handler.loadedHashes, contains(songs[1].hash));
  });

  test('Android：play 确认挂到曲末时，completed 主分支仍能推进下一首', () async {
    final songs = [_song(1), _song(2)];

    handler.hangPlayUntilCompleted = true;
    await startPlaying(songs);
    engine.emitDuration(const Duration(seconds: 300));
    engine.emitPosition(const Duration(seconds: 5));
    await settle();

    engine.setState(ProcessingState.completed);
    await settle();

    expect(
      controller.currentSong?.hash,
      songs[1].hash,
      reason: '起播确认不得把换源深度钉到曲末，否则 completed 主分支永远被挡',
    );
    expect(handler.loadedHashes, contains(songs[1].hash));
  });

  test('Android：play 确认挂到曲末时，播放中途错误不得被静默吞掉', () async {
    final songs = [_song(1), _song(2)];
    handler.hangPlayUntilCompleted = true;
    await startPlaying(songs);
    engine.emitDuration(const Duration(seconds: 300));
    engine.emitPosition(const Duration(seconds: 10));
    await settle();

    engine.emitError(PlayerException(1, 'Error decoding audio.', 0));
    await settle();

    expect(
      controller.errorMessage,
      '播放中断，请稍后重试',
      reason: '起播确认不得把换源深度钉到曲末，否则中途错误全被忽略',
    );
  });

  test('同曲重播（曲末点播放）播完后仍应自动跳下一首', () async {
    final songs = [_song(1), _song(2)];
    await startPlaying(songs);
    engine.emitPosition(const Duration(seconds: 299));
    await settle();

    controller.setSleepTimer(Duration.zero, finishCurrentSong: true);
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    engine.setState(ProcessingState.completed);
    await settle();
    expect(controller.currentSong?.hash, songs[0].hash, reason: '前置：本轮不推进');
    expect(controller.isPlaying, isFalse);

    await controller.togglePlay();
    await settle();
    expect(engine.playing, isTrue, reason: '前置：重播应真的起播');

    engine.emitPosition(const Duration(seconds: 299, milliseconds: 900));
    await settle();
    engine.setState(ProcessingState.completed);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    await settle();

    expect(
      controller.currentSong?.hash,
      songs[1].hash,
      reason: '同曲重播播完必须仍能自动切歌（去重标记不得跨轮残留）',
    );
    expect(handler.loadedHashes, contains(songs[1].hash));
  });
}
