import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:coolquack_music/controllers/player_controller.dart';
import 'package:coolquack_music/models/music_models.dart';
import 'package:coolquack_music/services/music_api.dart';
import 'package:coolquack_music/services/music_audio_handler.dart';

class _FakeAudioPlayer extends Fake implements AudioPlayer {
  final _positionController = StreamController<Duration>.broadcast();
  final _durationController = StreamController<Duration?>.broadcast();
  final _playerStateController = StreamController<PlayerState>.broadcast();
  final _processingStateController =
      StreamController<ProcessingState>.broadcast();
  final _errorController = StreamController<PlayerException>.broadcast();
  final _androidAudioSessionIdController = StreamController<int?>.broadcast();

  @override
  Stream<Duration> get positionStream => _positionController.stream;

  @override
  Stream<Duration?> get durationStream => _durationController.stream;

  @override
  Stream<PlayerState> get playerStateStream => _playerStateController.stream;

  @override
  Stream<ProcessingState> get processingStateStream =>
      _processingStateController.stream;

  @override
  Stream<int?> get androidAudioSessionIdStream =>
      _androidAudioSessionIdController.stream;

  @override
  Stream<PlayerException> get errorStream => _errorController.stream;

  @override
  double get volume => 1.0;

  @override
  Future<void> setVolume(double volume) async {}

  @override
  Future<void> setSpeed(double speed) async {}

  @override
  Duration get position => Duration.zero;

  @override
  bool get playing => false;

  @override
  ProcessingState get processingState => ProcessingState.idle;

  @override
  int? get androidAudioSessionId => null;

  void disposeStreams() {
    _positionController.close();
    _durationController.close();
    _playerStateController.close();
    _processingStateController.close();
    _androidAudioSessionIdController.close();
    _errorController.close();
  }
}

class _RecordingAudioHandler extends Fake implements MusicAudioHandler {
  _RecordingAudioHandler(this._audioPlayer);

  final AudioPlayer _audioPlayer;

  final List<String> loadedHashes = [];

  Object? loadError;

  @override
  AudioPlayer get audioPlayer => _audioPlayer;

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
  Future<void> seek(Duration position, [dynamic options]) async {}

  @override
  Future<void> loadSong({
    required Song song,
    required String url,
    required List<Song> queueSongs,
    required int queueIndex,
    Map<String, String>? headers,
  }) async {
    loadedHashes.add(song.hash);
    final error = loadError;
    if (error != null) throw error;
  }

  @override
  Future<void> play({bool userInitiated = true}) async {}

  @override
  Future<void> pause({bool userInitiated = true}) async {}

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
  artist: '歌手',
  hash: 'hash_$index',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeAudioPlayer fakeAudioPlayer;
  late _RecordingAudioHandler handler;
  late _MockMusicApi api;
  late PlayerController controller;

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    fakeAudioPlayer = _FakeAudioPlayer();
    handler = _RecordingAudioHandler(fakeAudioPlayer);
    api = _MockMusicApi();
    controller = PlayerController(api, handler);
    handler.loadError = Exception('bad source');
  });

  tearDown(() async {
    for (var i = 0; i < 12; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    controller.dispose();
    fakeAudioPlayer.disposeStreams();
  });

  Future<void> failOnce(Song song) =>
      controller.playSong(song, queue: controller.queue, isRetry: true);

  Future<void> settle() async {
    for (var i = 0; i < 12; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  test('阈值前不跳：连续两次失败仍停在同一首', () async {
    final songs = [_song(1), _song(2), _song(3)];
    controller.queue = songs;
    controller.currentSong = songs[0];

    await failOnce(songs[0]);
    await failOnce(songs[0]);
    await settle();

    expect(controller.currentSong?.hash, songs[0].hash);

    expect(handler.loadedHashes.every((h) => h == songs[0].hash), isTrue);
  });

  test('达阈值自动跳到下一首（不再卡在错误态）', () async {
    final songs = [_song(1), _song(2), _song(3)];
    controller.queue = songs;
    controller.currentSong = songs[0];

    await failOnce(songs[0]);
    await failOnce(songs[0]);
    await failOnce(songs[0]);
    await settle();

    expect(
      handler.loadedHashes.take(3).every((h) => h == songs[0].hash),
      isTrue,
      reason: '前两次失败不应跳转',
    );

    expect(
      handler.loadedHashes,
      contains(songs[1].hash),
      reason: '连续失败达阈值后应尝试下一首',
    );
    expect(handler.loadedHashes, contains(songs[2].hash));
  });

  test('单曲队列不跳（无处可去，保持错误态）', () async {
    final songs = [_song(1)];
    controller.queue = songs;
    controller.currentSong = songs[0];

    for (var i = 0; i < 6; i++) {
      await failOnce(songs[0]);
      await settle();
    }

    expect(controller.currentSong?.hash, songs[0].hash);
    expect(controller.errorMessage, isNotNull);
  });

  test('跳过次数有上限：持续失败不会无限扫队列', () async {
    final songs = [_song(1), _song(2)];
    controller.queue = songs;
    controller.currentSong = songs[0];

    var changes = 0;
    String? last = controller.currentSong?.hash;
    controller.addListener(() {
      final current = controller.currentSong?.hash;
      if (current != last) {
        changes++;
        last = current;
      }
    });

    await failOnce(songs[0]);
    await failOnce(songs[0]);
    await failOnce(songs[0]);
    await settle();
    for (var i = 0; i < 10; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 30));
      await settle();
    }

    expect(changes, lessThanOrEqualTo(2));
    expect(controller.errorMessage, isNotNull);
  });
}
