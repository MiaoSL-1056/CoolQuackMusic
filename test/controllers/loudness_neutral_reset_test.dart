import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:coolquack_music/controllers/player_controller.dart';
import 'package:coolquack_music/models/music_models.dart';
import 'package:coolquack_music/services/music_api.dart';
import 'package:coolquack_music/services/music_audio_handler.dart';
import 'package:coolquack_music/src/rust/api.dart' as rust;
import 'package:coolquack_music/src/rust/frb_generated.dart';

class _FakeAudioPlayer extends Fake implements AudioPlayer {
  final _positionController = StreamController<Duration>.broadcast();
  final _durationController = StreamController<Duration?>.broadcast();
  final _playerStateController = StreamController<PlayerState>.broadcast();
  final _processingStateController =
      StreamController<ProcessingState>.broadcast();
  final _errorController = StreamController<PlayerException>.broadcast();
  final _androidAudioSessionIdController = StreamController<int?>.broadcast();

  final volumes = <double>[];
  double _volume = 1.0;

  bool _playing = false;
  ProcessingState _processingState = ProcessingState.idle;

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
  double get volume => _volume;

  @override
  Future<void> setVolume(double volume) async {
    _volume = volume;
    volumes.add(volume);
  }

  @override
  Future<void> setSpeed(double speed) async {}

  @override
  Duration get position => Duration.zero;

  @override
  bool get playing => _playing;

  @override
  ProcessingState get processingState => _processingState;

  @override
  int? get androidAudioSessionId => null;

  void setProcessingState(ProcessingState state) {
    _processingState = state;
    _processingStateController.add(state);
  }

  void emitPlaying(bool playing) {
    _playing = playing;
    _playerStateController.add(PlayerState(playing, _processingState));
  }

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

  final _FakeAudioPlayer _audioPlayer;
  final List<String> callLogs = [];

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
  Future<void> seek(Duration position, [dynamic options]) async {
    callLogs.add('seek:${position.inSeconds}');
  }

  @override
  Future<void> loadSong({
    required Song song,
    required String url,
    required List<Song> queueSongs,
    required int queueIndex,
    Map<String, String>? headers,
  }) async {
    callLogs.add('loadSong:${song.hash}');
  }

  @override
  Future<void> play({bool userInitiated = true}) async {
    callLogs.add('play');
    _audioPlayer.emitPlaying(true);
  }

  @override
  Future<void> pause({bool userInitiated = true}) async {
    callLogs.add('pause');
    _audioPlayer.emitPlaying(false);
  }

  @override
  Future<void> stop() async {
    callLogs.add('stop');
    _audioPlayer.emitPlaying(false);
  }

  @override
  Future<void> close() async {}
}

class _MockMusicApi extends Fake implements MusicApi {
  @override
  Future<SongClimax?> songClimax(String hash) async => null;

  @override
  Future<PlayUrl> songUrl(
    Song song, {
    AudioQuality quality = AudioQuality.standard,
    bool hashOnly = false,
  }) async {
    return PlayUrl(url: song.id, hash: song.hash);
  }

  @override
  Future<List<LyricLine>> lyrics(Song song) async => const [];
}

class _HangingLoudnessRustApi extends Fake implements RustLibApi {
  final StreamController<rust.LoudnessEvent> _analysis =
      StreamController<rust.LoudnessEvent>();

  int analyzeCallCount = 0;

  @override
  Stream<rust.LoudnessEvent> crateApiAnalyzeLoudness({required String url}) {
    analyzeCallCount++;
    return _analysis.stream;
  }

  @override
  Future<void> crateApiCancelLoudnessAnalysis() async {}

  Future<void> resolveAsCancelled() => _analysis.close();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('切歌缓存未命中时旧增益不残留：静音旧音频→立即还原用户音量（分析在途）', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      final rustApi = _HangingLoudnessRustApi();
      RustLib.initMock(api: rustApi);

      final tmpDir = Directory.systemTemp.createTempSync('loudness_neutral');
      addTearDown(() {
        try {
          tmpDir.deleteSync(recursive: true);
        } catch (_) {}
      });
      final audioFile = File('${tmpDir.path}${Platform.pathSeparator}fake.mp3');
      audioFile.writeAsStringSync('not really audio');

      SharedPreferences.setMockInitialValues(<String, Object>{
        'loudness_enabled': true,
        'loudness_cache': '{"hashA": -8.0}',
      });

      final fakeAudioPlayer = _FakeAudioPlayer();
      final handler = _RecordingAudioHandler(fakeAudioPlayer);
      final api = _MockMusicApi();
      final controller = PlayerController(api, handler);

      controller.localFileExistsProbe = (_) async => true;

      for (var i = 0; i < 50 && !controller.loudnessEnabled; i++) {
        await tester.pump(const Duration(milliseconds: 10));
      }
      expect(controller.loudnessEnabled, isTrue, reason: '响度开关应已从持久化恢复');

      final songA = Song(
        id: audioFile.path,
        title: '歌曲A',
        artist: '歌手A',
        hash: 'hashA',
        source: SongSource.local,
      );
      final songB = Song(
        id: audioFile.path,
        title: '歌曲B',
        artist: '歌手B',
        hash: 'hashB',
        source: SongSource.local,
      );
      controller.queue = [songA, songB];

      await controller.playSong(songA);
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        fakeAudioPlayer.volumes.last,
        closeTo(0.5012, 0.01),
        reason: 'hashA 缓存命中(-6dB)应把引擎音量衰减到约 0.5',
      );
      expect(rustApi.analyzeCallCount, 0, reason: 'hashA 缓存命中不应触发原生分析');

      final volumeCountBeforeSwitch = fakeAudioPlayer.volumes.length;
      final pauseCountBeforeSwitch = handler.callLogs
          .where((log) => log == 'pause')
          .length;
      await controller.playSong(songB);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 50));

      expect(rustApi.analyzeCallCount, 1, reason: 'hashB 缓存未命中应触发原生分析');
      expect(
        fakeAudioPlayer.volumes.last,
        closeTo(1.0, 0.01),
        reason: '缓存未命中应还原用户音量 1.0（分析在途时不得残留 -6dB）',
      );
      expect(
        handler.callLogs.where((log) => log == 'pause').length,
        pauseCountBeforeSwitch,
        reason:
            'P0-2：切歌不得 pause（否则 audio_service 广播 playing=false，'
            '系统释放 WakeLock/撤销 AudioFocus）',
      );

      final switchVolumes = fakeAudioPlayer.volumes.sublist(
        volumeCountBeforeSwitch,
      );
      expect(switchVolumes, isNotEmpty, reason: '切歌应产生 setVolume 调用');
      expect(
        switchVolumes.first,
        closeTo(0.0, 0.01),
        reason: '切歌窗口必须先把旧音频静音到 0.0（替代 pause，保住焦点/WakeLock）',
      );
      expect(
        switchVolumes.last,
        closeTo(1.0, 0.01),
        reason: '加载完成后应立即还原用户音量（instant，不残留旧增益）',
      );
      expect(switchVolumes.last, greaterThan(switchVolumes.first));

      await rustApi.resolveAsCancelled();
      await tester.pump(const Duration(milliseconds: 50));

      controller.dispose();
      fakeAudioPlayer.disposeStreams();
      await tester.pump(const Duration(milliseconds: 50));
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
