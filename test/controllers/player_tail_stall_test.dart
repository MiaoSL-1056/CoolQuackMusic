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
    await settle();
    controller.dispose();
    await engine.dispose();
  });

  Future<void> startPlayingNearEnd(List<Song> songs) async {
    controller.queue = songs;
    controller.currentSong = songs.first;
    await controller.playSong(songs.first, queue: songs);
    await settle();
    engine.emitDuration(const Duration(seconds: 300));
    engine.emitPosition(const Duration(seconds: 1));
    await settle();
    expect(controller.isPlaying, isTrue, reason: '前置：第一首应在播放');

    engine.emitPosition(const Duration(seconds: 299, milliseconds: 600));
    await settle();
  }

  test('曲末位置冻结且引擎不来 completed → watchdog 强制按播完推进下一首', () async {
    final songs = [_song(1), _song(2)];
    await startPlayingNearEnd(songs);

    await Future<void>.delayed(const Duration(milliseconds: 5600));
    expect(
      controller.currentSong?.hash,
      songs[1].hash,
      reason: '位置冻结 + 仍在播 + completed 不来，watchdog 必须推进队列',
    );
    expect(handler.loadedHashes, contains(songs[1].hash));
  }, timeout: const Timeout(Duration(seconds: 30)));

  test('用户在曲末暂停：位置再怎么冻结也不得被误判为播完而切歌', () async {
    final songs = [_song(1), _song(2)];
    await startPlayingNearEnd(songs);

    await controller.togglePlay();
    await settle();
    expect(controller.isPlaying, isFalse, reason: '前置：用户已暂停');

    await Future<void>.delayed(const Duration(milliseconds: 6700));
    expect(
      controller.currentSong?.hash,
      songs[0].hash,
      reason: '暂停在曲尾不得被 watchdog 误判为播完',
    );
    expect(
      handler.loadedHashes,
      isNot(contains(songs[1].hash)),
      reason: '不得偷偷加载下一首',
    );
  }, timeout: const Timeout(Duration(seconds: 30)));

  test('停滞复检期间位置恢复前进 → watchdog 放弃，交给既有完成链', () async {
    final songs = [_song(1), _song(2)];
    await startPlayingNearEnd(songs);

    await Future<void>.delayed(const Duration(milliseconds: 700));
    engine.emitPosition(const Duration(seconds: 299, milliseconds: 900));
    await settle();
    engine.setState(ProcessingState.completed);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    await settle();

    expect(
      controller.currentSong?.hash,
      songs[1].hash,
      reason: '恢复前进后由正常完成链推进，watchdog 不得干扰',
    );
  }, timeout: const Timeout(Duration(seconds: 30)));

  test('通知键曲末重播（不经 togglePlay）后去重标记作废：再播完仍能跳下一首', () async {
    final songs = [_song(1), _song(2)];
    await startPlayingNearEnd(songs);

    controller.setSleepTimer(Duration.zero, finishCurrentSong: true);
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    engine.setState(ProcessingState.completed);
    await settle();
    expect(controller.currentSong?.hash, songs[0].hash, reason: '前置：本轮不推进');
    expect(controller.isPlaying, isFalse);

    await handler.pause();
    await handler.seek(Duration.zero);
    await handler.play();
    await settle();
    expect(engine.playing, isTrue, reason: '前置：通知键重播应真的起播');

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
  }, timeout: const Timeout(Duration(seconds: 30)));

  test('系统性坏尾：watchdog 强制推进计入曲末跳过预算，耗尽即停住并提示', () async {
    final songs = [_song(1), _song(2)];
    await startPlayingNearEnd(songs);

    Future<void> stallCurrent() async {
      engine.emitPosition(const Duration(seconds: 299, milliseconds: 600));
      await settle();
      await Future<void>.delayed(const Duration(milliseconds: 6500));
      await settle();
    }

    await stallCurrent();
    expect(controller.currentSong?.hash, songs[1].hash);

    await stallCurrent();
    expect(controller.currentSong?.hash, songs[0].hash);

    await stallCurrent();
    expect(
      controller.currentSong?.hash,
      songs[0].hash,
      reason: '预算耗尽必须停在当前首，不静默抽干',
    );
    expect(controller.isPlaying, isFalse, reason: '耗尽后应暂停在冻结处');
    expect(controller.errorMessage, contains('曲末'), reason: '耗尽后应有持久错误提示');
    expect(handler.loadedHashes, [
      'hash_1',
      'hash_2',
      'hash_1',
    ], reason: '耗尽后不得再触发任何加载');

    await handler.play();
    await settle();
    expect(controller.isPlaying, isTrue, reason: '媒体键起播应恢复播放态');
    expect(controller.errorMessage, isNull, reason: '重新出声必须清掉曲末耗尽错误横幅');
  }, timeout: const Timeout(Duration(seconds: 90)));
}
