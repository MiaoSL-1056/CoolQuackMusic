import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:coolquack_music/controllers/player_controller.dart';
import 'package:coolquack_music/models/music_models.dart';
import 'package:coolquack_music/services/music_api.dart';
import 'package:coolquack_music/services/music_audio_handler.dart';
import 'package:coolquack_music/ui/form_factor.dart';

const _playbackStateKey = 'playback_state';
const _positionKey = 'playback.current_position';

class _GatedPrefsStore extends SharedPreferencesStorePlatform {
  _GatedPrefsStore(this._gate, Map<String, Object> values)
    : _values = Map<String, Object>.of(values);

  final Completer<void> _gate;
  final Map<String, Object> _values;
  bool _released = false;

  Future<void> _maybeWait() async {
    if (_released) return;
    _released = true;
    await _gate.future;
  }

  @override
  Future<bool> clear() async {
    _values.clear();
    return true;
  }

  @override
  Future<Map<String, Object>> getAll() async {
    await _maybeWait();
    return Map<String, Object>.of(_values);
  }

  @override
  Future<bool> remove(String key) async {
    _values.remove(key);
    return true;
  }

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    _values[key] = value;
    return true;
  }

  static void install(Completer<void> gate, Map<String, Object> values) {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefixed = <String, Object>{
      for (final entry in values.entries) 'flutter.${entry.key}': entry.value,
    };
    SharedPreferencesStorePlatform.instance = _GatedPrefsStore(gate, prefixed);
  }
}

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

class _FakeAudioHandler extends Fake implements MusicAudioHandler {
  _FakeAudioHandler(this._audioPlayer, {this.loadedHashes});

  final AudioPlayer _audioPlayer;

  final List<String>? loadedHashes;

  Completer<void>? loadGate;

  int playCalls = 0;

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
  Future<void> loadSong({
    required Song song,
    required String url,
    required List<Song> queueSongs,
    required int queueIndex,
    Map<String, String>? headers,
  }) async {
    loadedHashes?.add(song.hash);
    final gate = loadGate;
    if (gate != null) await gate.future;
  }

  @override
  Future<void> setSongQueue({
    required List<Song> queueSongs,
    required int queueIndex,
    Song? currentSong,
  }) async {}
  @override
  Future<void> seek(Duration position, [dynamic options]) async {}
  @override
  Future<void> play({bool userInitiated = true}) async {
    playCalls++;
  }

  @override
  Future<void> pause({bool userInitiated = true}) async {}
  @override
  Future<void> stop() async {}
  @override
  Future<void> close() async {}
}

class _MockMusicApi extends Fake implements MusicApi {
  List<Song> fmBatch = const [];

  @override
  Future<List<Song>> personalFm({
    String? hash,
    String? songId,
    int? playtime,
    bool isOverplay = false,
  }) async => fmBatch;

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

  @override
  Future<SongClimax?> songClimax(String hash) async => null;
}

Song _song(int i) => Song(
  id: '$i',
  title: '歌曲$i',
  artist: '歌手',
  hash: 'hash$i',
  duration: const Duration(seconds: 100),
);

Map<String, Object> _snapshot(
  List<Song> queue, {
  int index = 2,
  String mode = 'shuffle',
  String? positionHash,
  int? positionMs,
}) {
  return <String, Object>{
    _playbackStateKey: jsonEncode(<String, Object>{
      'queue': queue.map((song) => song.toCache()).toList(),
      'currentIndex': index,
      'playbackMode': mode,
    }),
    if (positionHash != null)
      _positionKey: jsonEncode(<String, Object>{
        'hash': positionHash,
        'ms': positionMs ?? 0,
      }),
  };
}

Future<void> settle([int rounds = 24]) async {
  for (var i = 0; i < rounds; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeAudioPlayer fakeAudioPlayer;
  late _FakeAudioHandler handler;
  late List<String> loadedHashes;

  PlayerController buildController({MusicApi? api}) {
    final controller = PlayerController(api ?? _MockMusicApi(), handler);
    addTearDown(controller.dispose);
    return controller;
  }

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    debugDesktopFormFactorOverride = false;
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    loadedHashes = <String>[];
    fakeAudioPlayer = _FakeAudioPlayer();
    handler = _FakeAudioHandler(fakeAudioPlayer, loadedHashes: loadedHashes);
  });

  tearDown(() {
    fakeAudioPlayer.disposeStreams();
    debugDefaultTargetPlatformOverride = null;
    debugDesktopFormFactorOverride = null;
  });

  test('基线：无在播会话时按快照恢复队列、当前歌与进度', () async {
    final oldQueue = List<Song>.generate(5, _song);
    SharedPreferences.setMockInitialValues(
      _snapshot(oldQueue, index: 2, positionHash: 'hash2', positionMs: 42000),
    );

    final controller = buildController();

    await controller.startupRestored.timeout(const Duration(seconds: 5));

    expect(controller.queue.length, 5);
    expect(controller.currentSong?.hash, 'hash2');
    expect(controller.currentIndex, 2);
    expect(controller.playbackMode, PlaybackMode.shuffle);
    expect(controller.position, const Duration(seconds: 42));
    expect(controller.hasRestoredPlaybackState, isTrue);
  });

  test('场景A：恢复晚于首曲起播，不覆盖在播会话', () async {
    final gate = Completer<void>();
    final oldQueue = List<Song>.generate(5, _song);
    _GatedPrefsStore.install(gate, _snapshot(oldQueue, index: 2));

    final controller = buildController();

    final daily = List<Song>.generate(6, (i) => _song(100 + i));
    await controller.playSong(daily.first, queue: daily);
    expect(
      controller.currentSong?.hash,
      daily.first.hash,
      reason: '前置：首曲已起播（恢复尚未落地）',
    );
    expect(loadedHashes, contains(daily.first.hash), reason: '前置：首曲已装载');

    gate.complete();
    await controller.startupRestored.timeout(const Duration(seconds: 5));
    await settle();

    expect(
      controller.currentSong?.hash,
      daily.first.hash,
      reason: '恢复不得把当前歌换回上次会话的那首',
    );
    expect(controller.queue, same(daily), reason: '恢复不得整队覆盖推荐队列');
    expect(controller.hasRestoredPlaybackState, isTrue);
    expect(
      controller.playbackMode,
      PlaybackMode.shuffle,
      reason: '播放模式偏好仍应恢复（洗牌按在播队列原位重建）',
    );
  });

  test('场景B：恢复落在曲末切歌在途，不覆盖在播会话', () async {
    final gate = Completer<void>();
    final oldQueue = List<Song>.generate(5, _song);
    _GatedPrefsStore.install(gate, _snapshot(oldQueue, index: 2));

    final controller = buildController();

    final daily = List<Song>.generate(6, (i) => _song(200 + i));
    controller.queue = daily;
    controller.currentSong = daily[3];

    gate.complete();
    await controller.startupRestored.timeout(const Duration(seconds: 5));
    await settle();

    expect(
      controller.currentSong?.hash,
      daily[3].hash,
      reason: '在途切歌的当前歌不得被上次会话覆盖',
    );
    expect(controller.queue, same(daily), reason: '在途队列不得被整队覆盖');
    expect(controller.currentIndex, 3, reason: '洗牌重建后当前歌仍在原位');
    expect(controller.hasRestoredPlaybackState, isTrue);
    expect(controller.playbackMode, PlaybackMode.shuffle);
  });

  test('场景C：无持久化状态时 startupRestored 仍完成', () async {
    final controller = buildController();
    await controller.startupRestored.timeout(const Duration(seconds: 5));

    expect(controller.currentSong, isNull);
    expect(controller.queue, isEmpty);

    expect(controller.hasRestoredPlaybackState, isFalse);
  });

  test('dispose 后 startupRestored 不会永久挂起', () async {
    final gate = Completer<void>();
    final oldQueue = List<Song>.generate(5, _song);
    _GatedPrefsStore.install(gate, _snapshot(oldQueue, index: 2));

    final controller = PlayerController(_MockMusicApi(), handler);
    controller.dispose();

    await controller.startupRestored.timeout(const Duration(seconds: 5));
  });

  test('startupRestored 支持 void 的 onTimeout（首页自启调用形态）', () async {
    final controller = buildController();

    await expectLater(
      controller.startupRestored.timeout(
        const Duration(seconds: 5),
        onTimeout: () {},
      ),
      completes,
    );

    expect(
      controller.startupRestored.runtimeType.toString(),
      isNot(contains('List<void>')),
      reason:
          'startupRestored 的 reified 类型不得是 Future<List<void>>：void 是 '
          'top type 能静默赋给 Future<void>，但会让 void 的 onTimeout 在运行期抛 '
          'TypeError（issue #41 开机自启失效）',
    );
  });

  test('自启决策序列：await 恢复（含 3s 兜底）→ 无快照 → 每日推荐首曲起播', () async {
    final controller = buildController();

    await controller.startupRestored.timeout(
      const Duration(seconds: 3),
      onTimeout: () {},
    );

    expect(
      controller.hasRestoredPlaybackState,
      isFalse,
      reason: '空 prefs（首装/清数据）没有快照可恢复',
    );

    final daily = List<Song>.generate(6, (i) => _song(500 + i));
    await controller.playSong(
      daily.first,
      queue: List<Song>.of(daily),
      userInitiated: false,
    );

    expect(
      loadedHashes,
      contains(daily.first.hash),
      reason: '自启必须真的装载每日推荐首曲（否则等于没自启）',
    );
    expect(controller.currentSong?.hash, daily.first.hash);
    expect(controller.queue.length, 6, reason: '整队替换为每日推荐');
  });

  test('自启续播加载期间身份落地：不得把在途起播判成企图已过期', () async {
    final controller = buildController();
    final gate = Completer<void>();
    handler.loadGate = gate;
    final song = _song(7);

    final playing = controller.playSong(
      song,
      queue: [song, _song(8)],
      initialPosition: const Duration(seconds: 42),
      userInitiated: false,
    );

    for (var i = 0; i < 50; i++) {
      if (loadedHashes.contains(song.hash)) break;
      await Future<void>.delayed(Duration.zero);
    }
    expect(loadedHashes, contains(song.hash), reason: '前置：已进入音源装载');

    controller.resetPersonalFmForAccountSwitch();

    gate.complete();
    await playing;
    await settle();

    expect(
      handler.playCalls,
      greaterThan(0),
      reason: '与账号无关的续播不得被身份通知连坐：被拒绝的起播根本走不到 play()',
    );
    expect(controller.errorMessage, isNull);
    expect(controller.currentSong?.hash, song.hash);
    handler.loadGate = null;
  });

  test('私人 FM 会话在途时身份落地：在途起播仍须作废（保护不得放宽）', () async {
    final api = _MockMusicApi()..fmBatch = [_song(21), _song(22)];
    final controller = buildController(api: api);
    await controller.startPersonalFm();
    await settle();
    expect(controller.isPersonalFmActive, isTrue, reason: '前置：FM 会话已开始');
    final playCallsBefore = handler.playCalls;

    final gate = Completer<void>();
    handler.loadGate = gate;
    final song = _song(23);
    final playing = controller.playSong(
      song,
      queue: [song],
      userInitiated: false,

      preservePersonalFmSession: true,
    );
    for (var i = 0; i < 50; i++) {
      if (loadedHashes.contains(song.hash)) break;
      await Future<void>.delayed(Duration.zero);
    }
    expect(loadedHashes, contains(song.hash), reason: '前置：已进入音源装载');
    expect(controller.isPersonalFmActive, isTrue, reason: '前置：会话仍在');

    controller.resetPersonalFmForAccountSwitch();
    gate.complete();
    await playing;
    await settle();

    expect(
      handler.playCalls,
      playCallsBefore,
      reason: 'FM 会话在途时切号必须照样作废这次起播（否则旧账号的 FM 会在新身份下出声）',
    );
    handler.loadGate = null;
  });

  test('启动恢复卡住：兜底放行后按「未恢复」分支继续起播', () async {
    final gate = Completer<void>();
    final oldQueue = List<Song>.generate(3, _song);
    _GatedPrefsStore.install(gate, _snapshot(oldQueue, index: 1));

    final controller = buildController();
    final sw = Stopwatch()..start();
    await controller.startupRestored.timeout(
      const Duration(milliseconds: 30),
      onTimeout: () {},
    );
    sw.stop();

    expect(
      controller.hasRestoredPlaybackState,
      isFalse,
      reason: '恢复仍卡在 prefs 上，应按「未完成」处理',
    );
    expect(
      sw.elapsedMilliseconds,
      lessThan(2000),
      reason: '兜底必须放行等待方，不能陪着 prefs 一起挂住',
    );

    gate.complete();
    await settle();
  });
}
