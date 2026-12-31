import 'dart:async';

import 'package:flutter/foundation.dart';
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
  }

  @override
  Future<void> pause({bool userInitiated = true}) async {
    callLogs.add('pause');
  }

  @override
  Future<void> stop() async {
    callLogs.add('stop');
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('applyAudioEffectProfile 一次性落 EQ/低音/环绕并置自定义前预设名', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() {
      debugDefaultTargetPlatformOverride = null;
    });
    SharedPreferences.setMockInitialValues(<String, Object>{});

    final fakeAudioPlayer = _FakeAudioPlayer();
    final handler = _RecordingAudioHandler(fakeAudioPlayer);
    final api = _MockMusicApi();
    final controller = PlayerController(api, handler);
    addTearDown(() {
      controller.dispose();
      fakeAudioPlayer.disposeStreams();
    });

    for (var i = 0; i < 50; i++) {
      await Future<void>.delayed(Duration.zero);
    }

    final profile = PlayerController.audioEffectProfiles.firstWhere(
      (p) => p.name == '全景环绕',
    );
    await controller.applyAudioEffectProfile(profile);

    expect(controller.equalizerEnabled, isTrue);
    expect(controller.equalizerPresetName, '全景环绕');

    expect(controller.equalizerLevels, profile.eqLevels);
    expect(controller.bassBoostEnabled, isTrue);
    expect(controller.bassBoostStrength, closeTo(0.3, 0.001));
    expect(controller.surroundEnabled, isTrue);

    expect(controller.surroundStrength, closeTo(0.85, 0.001));

    final prefs = await SharedPreferences.getInstance();
    await prefs.clear();
  });

  test('档案清零强度后开启开关回退字段默认强度，非零强度不被改动', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() {
      debugDefaultTargetPlatformOverride = null;
    });
    SharedPreferences.setMockInitialValues(<String, Object>{});

    final fakeAudioPlayer = _FakeAudioPlayer();
    final handler = _RecordingAudioHandler(fakeAudioPlayer);
    final api = _MockMusicApi();
    final controller = PlayerController(api, handler);
    addTearDown(() {
      controller.dispose();
      fakeAudioPlayer.disposeStreams();
    });

    for (var i = 0; i < 50; i++) {
      await Future<void>.delayed(Duration.zero);
    }

    final profile = PlayerController.audioEffectProfiles.firstWhere(
      (p) => p.name == '纯净人声',
    );
    await controller.applyAudioEffectProfile(profile);
    expect(controller.bassBoostEnabled, isFalse);
    expect(controller.bassBoostStrength, closeTo(0, 0.001));
    expect(controller.surroundEnabled, isFalse);
    expect(controller.surroundStrength, closeTo(0, 0.001));

    await controller.setSurroundEnabled(true);
    await controller.setBassBoostEnabled(true);
    expect(controller.surroundStrength, closeTo(0.6, 0.001));
    expect(controller.bassBoostStrength, closeTo(0.45, 0.001));

    final surroundProfile = PlayerController.audioEffectProfiles.firstWhere(
      (p) => p.name == '全景环绕',
    );
    await controller.applyAudioEffectProfile(surroundProfile);
    await controller.setSurroundEnabled(false);
    await controller.setSurroundEnabled(true);
    expect(controller.surroundStrength, closeTo(0.85, 0.001));

    final prefs = await SharedPreferences.getInstance();
    await prefs.clear();
  });
}
