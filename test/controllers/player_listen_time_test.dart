import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:coolquack_music/controllers/player_controller.dart';
import 'package:coolquack_music/models/music_models.dart';
import 'package:coolquack_music/services/music_api.dart';
import 'package:coolquack_music/services/music_audio_handler.dart';
import 'package:coolquack_music/services/playback_stats_service.dart';

const _pendingKey = 'settings.pending_listen_time_ms';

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
  Future<void> seek(Duration position, [dynamic options]) async {}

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
  int addListeningTimeCalls = 0;

  Object? addListeningTimeError;

  @override
  Future<void> addListeningTime() async {
    addListeningTimeCalls++;
    final error = addListeningTimeError;
    if (error != null) throw error;
  }

  @override
  Future<List<LyricLine>> lyrics(Song song) async => const [];
}

Song _song(int index) => Song(
  id: 'song_$index',
  title: '歌曲$index',
  artist: '歌手$index',
  hash: 'hash_listen_$index',
  duration: const Duration(seconds: 300),
);

Future<void> settle([int rounds = 40]) async {
  for (var i = 0; i < rounds; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  _Engine? engine;
  _MockMusicApi? api;
  PlayerController? controller;

  PlayerController create() {
    final e = _Engine();
    final player = _FakeAudioPlayer(e);
    final handler = _EngineAudioHandler(e, player);
    final a = _MockMusicApi();
    engine = e;
    api = a;
    final c = PlayerController(a, handler);
    controller = c;
    return c;
  }

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    engine = null;
    api = null;
    controller = null;
  });

  tearDown(() async {
    await settle();
    controller?.dispose();
    controller = null;
    await engine?.dispose();
    engine = null;
  });

  test('启动时读回未上报余量（跨会话累计）', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      _pendingKey: 123456,
    });
    final c = create();
    await settle();

    expect(
      c.pendingListenTimeForTest,
      const Duration(milliseconds: 123456),
      reason: '重启后必须接着上次的余量累计，而不是从 0 起算',
    );
  });

  test('播放中暂停：本段时长并入余量并落盘', () async {
    final c = create();
    await settle();

    c.currentSong = _song(1);
    engine!.playing = true;
    engine!.emit();
    await settle();

    expect(c.isPlaying, isTrue, reason: '引擎状态应已同步为播放中');
    expect(
      c.pendingListenTimeForTest,
      Duration.zero,
      reason: '播放中时长尚未结算，不应提前并入余量',
    );

    await Future<void>.delayed(const Duration(milliseconds: 80));
    engine!.playing = false;
    engine!.emit();
    await settle();

    final pending = c.pendingListenTimeForTest;
    expect(pending, greaterThan(Duration.zero), reason: '暂停时本段时长必须并入余量');

    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getInt(_pendingKey),
      pending.inMilliseconds,
      reason: '暂停后余量必须落盘，进程被杀也不丢',
    );
  });

  test('上报成功：同步 5min、剩余余量落盘（本地统计不再依赖上报）', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      _pendingKey: 10 * 60 * 1000,
    });
    final c = create();
    await settle();
    expect(c.pendingListenTimeForTest, const Duration(minutes: 10));

    await c.reportListeningTimeForTest();
    await settle();

    expect(api!.addListeningTimeCalls, 1, reason: '超过周期应上报一次');
    final stats = await PlaybackStatsService().getStats();
    expect(
      stats.totalListenTime,
      Duration.zero,
      reason: '本地统计只由真实播放时长累计，不再按上报次数补记',
    );

    final remainder = c.pendingListenTimeForTest;
    expect(
      remainder,
      greaterThanOrEqualTo(const Duration(minutes: 5)),
      reason: '10min 余量上报 5min 后应剩约 5min',
    );
    expect(
      remainder,
      lessThan(const Duration(minutes: 5, seconds: 2)),
      reason: '余量不应超过预置值减去一个周期',
    );

    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getInt(_pendingKey),
      remainder.inMilliseconds,
      reason: '上报成功后的余量必须落盘',
    );
  });

  test('关闭听歌时长开关（重置）清零并落盘', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      _pendingKey: 123456,
    });
    final c = create();
    await settle();
    expect(c.pendingListenTimeForTest, const Duration(milliseconds: 123456));

    await c.setAddListeningTimeEnabled(false);
    await settle();

    expect(c.pendingListenTimeForTest, Duration.zero);
    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getInt(_pendingKey),
      0,
      reason: '重置必须写 0；只清内存的话下次启动会读回旧余量继续上报',
    );
  });

  test('上报失败：余量不丢、不写脏数据、不崩溃', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      _pendingKey: 10 * 60 * 1000,
    });
    final c = create();
    await settle();
    api!.addListeningTimeError = Exception('network down');

    await c.reportListeningTimeForTest();
    await settle();

    expect(api!.addListeningTimeCalls, 1);
    expect(
      c.pendingListenTimeForTest,
      const Duration(minutes: 10),
      reason: '上报失败不得扣减/清零余量，等下次检查再重试',
    );
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getInt(_pendingKey), 10 * 60 * 1000, reason: '失败路径不应改写已落盘的余量');
  });

  test('余量不足一个上报周期：不发上报', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      _pendingKey: 4 * 60 * 1000,
    });
    final c = create();
    await settle();

    await c.reportListeningTimeForTest();
    await settle();

    expect(api!.addListeningTimeCalls, 0, reason: '未满 5min 不应触发上报');
    expect(c.pendingListenTimeForTest, const Duration(minutes: 4));
  });

  test('本地统计与上报解耦：上报失败时暂停仍累计真实播放时长', () async {
    final c = create();
    await settle();
    api!.addListeningTimeError = Exception('network down');

    c.currentSong = _song(1);
    engine!.playing = true;
    engine!.emit();
    await settle();
    expect(c.isPlaying, isTrue);

    await Future<void>.delayed(const Duration(milliseconds: 80));
    engine!.playing = false;
    engine!.emit();
    await settle();

    final stats = await PlaybackStatsService().getStats();
    expect(
      stats.totalListenTime,
      greaterThan(Duration.zero),
      reason: '未登录/上报失败时，本地统计也要按真实播放时长累计',
    );
    expect(
      stats.totalListenTime,
      lessThan(const Duration(minutes: 1)),
      reason: '只应累计这段真实播放时长，不能按整 5 分钟补记',
    );
  });

  test('暂停→继续→再暂停：统计只累加真实时长，不重复计算', () async {
    final c = create();
    await settle();
    c.currentSong = _song(1);

    Future<void> playFor80ms() async {
      engine!.playing = true;
      engine!.emit();
      await settle();
      await Future<void>.delayed(const Duration(milliseconds: 80));
      engine!.playing = false;
      engine!.emit();
      await settle();
    }

    await playFor80ms();
    final first = (await PlaybackStatsService().getStats()).totalListenTime;
    expect(first, greaterThan(Duration.zero));

    await playFor80ms();
    final second = (await PlaybackStatsService().getStats()).totalListenTime;
    expect(second, greaterThan(first), reason: '第二段播放应继续累加，而不是因锚点重置而停止');
    expect(
      second - first,
      lessThan(const Duration(minutes: 1)),
      reason: '每段只累计真实时长，不能把上一段重复计入',
    );
  });

  test('休眠 30 分钟：未观测空档不计入本地统计', () async {
    var now = DateTime(2026, 1, 1, 9);
    final c = create();
    c.setListenClockForTest(() => now);
    await settle();

    c.currentSong = _song(1);
    engine!.playing = true;
    engine!.emit();
    await settle();
    expect(c.isPlaying, isTrue);

    for (var i = 0; i < 2; i++) {
      now = now.add(const Duration(seconds: 15));
      c.tickListeningTimeForTest();
      await settle();
    }

    now = now.add(const Duration(minutes: 30));
    c.tickListeningTimeForTest();
    await settle();

    final stats = await PlaybackStatsService().getStats();
    expect(
      stats.totalListenTime,
      greaterThan(Duration.zero),
      reason: '休眠前的真实播放时长仍应结算',
    );
    expect(
      stats.totalListenTime,
      lessThanOrEqualTo(const Duration(seconds: 31)),
      reason: '休眠的 30 分钟不是听歌时长，一次结算不得整段计入',
    );
  });

  test('休眠后直接暂停（等不到下一个心跳）：同样不计入空档', () async {
    var now = DateTime(2026, 1, 1, 9);
    final c = create();
    c.setListenClockForTest(() => now);
    await settle();

    c.currentSong = _song(1);
    engine!.playing = true;
    engine!.emit();
    await settle();

    now = now.add(const Duration(seconds: 15));
    c.tickListeningTimeForTest();
    await settle();

    now = now.add(const Duration(minutes: 20));
    engine!.playing = false;
    engine!.emit();
    await settle();

    final stats = await PlaybackStatsService().getStats();
    expect(
      stats.totalListenTime,
      lessThanOrEqualTo(const Duration(seconds: 16)),
      reason: '暂停结清也要先吸收休眠空档',
    );
  });

  test('休眠后关闭听歌时长开关：结清不把空档算进统计', () async {
    var now = DateTime(2026, 1, 1, 9);
    final c = create();
    c.setListenClockForTest(() => now);
    await settle();

    c.currentSong = _song(1);
    engine!.playing = true;
    engine!.emit();
    await settle();

    now = now.add(const Duration(seconds: 15));
    c.tickListeningTimeForTest();
    await settle();

    now = now.add(const Duration(minutes: 30));
    await c.setAddListeningTimeEnabled(false);
    await settle();

    final stats = await PlaybackStatsService().getStats();
    expect(
      stats.totalListenTime,
      lessThanOrEqualTo(const Duration(seconds: 16)),
      reason: '关开关的 force 结清也要先吸收休眠空档',
    );
  });

  test('系统时钟回拨：统计不被冻结（负增量后仍能继续累计）', () async {
    var now = DateTime(2026, 1, 1, 9);
    final c = create();
    c.setListenClockForTest(() => now);
    await settle();

    c.currentSong = _song(1);
    engine!.playing = true;
    engine!.emit();
    await settle();

    now = now.add(const Duration(seconds: 15));
    c.tickListeningTimeForTest();
    await settle();
    now = now.add(const Duration(seconds: 15));
    c.tickListeningTimeForTest();
    await settle();

    now = now.subtract(const Duration(minutes: 10));
    c.tickListeningTimeForTest();
    await settle();

    now = now.add(const Duration(seconds: 15));
    engine!.playing = false;
    engine!.emit();
    await settle();

    final stats = await PlaybackStatsService().getStats();
    expect(
      stats.totalListenTime,
      lessThanOrEqualTo(const Duration(seconds: 46)),
      reason: '回拨前后的真实播放时长照常累计，不能把空档算进去',
    );
    expect(
      stats.totalListenTime,
      greaterThanOrEqualTo(const Duration(seconds: 15)),
      reason: '回拨后若锚点不纠正，负增量会让统计永久冻结',
    );
  });

  test('冻结期间音频继续播放（位置同步前进）：整段照常计入，不丢数', () async {
    var now = DateTime(2026, 1, 1, 9);
    final c = create();
    c.setListenClockForTest(() => now);
    await settle();

    c.currentSong = _song(1);
    engine!.playing = true;
    engine!.emit();
    await settle();

    now = now.add(const Duration(seconds: 15));
    engine!.position = const Duration(seconds: 15);
    c.tickListeningTimeForTest();
    await settle();

    now = now.add(const Duration(minutes: 10));
    engine!.position += const Duration(minutes: 10);
    c.tickListeningTimeForTest();
    await settle();

    engine!.playing = false;
    engine!.emit();
    await settle();

    final stats = await PlaybackStatsService().getStats();
    expect(
      stats.totalListenTime,
      greaterThanOrEqualTo(const Duration(minutes: 10)),
      reason: '位置坐实的空档是真实听歌时长，不能被当成休眠丢掉',
    );
  });

  test('休眠期间音频停住（位置几乎不动）：仍按空档吸收，不虚增', () async {
    var now = DateTime(2026, 1, 1, 9);
    final c = create();
    c.setListenClockForTest(() => now);
    await settle();

    c.currentSong = _song(1);
    engine!.playing = true;
    engine!.emit();
    await settle();

    now = now.add(const Duration(seconds: 15));
    engine!.position = const Duration(seconds: 15);
    c.tickListeningTimeForTest();
    await settle();

    now = now.add(const Duration(minutes: 30));
    engine!.position += const Duration(milliseconds: 80);
    c.tickListeningTimeForTest();
    await settle();

    engine!.playing = false;
    engine!.emit();
    await settle();

    final stats = await PlaybackStatsService().getStats();
    expect(
      stats.totalListenTime,
      lessThanOrEqualTo(const Duration(seconds: 31)),
      reason: '位置没动说明音频也停了，30 分钟休眠不得计入',
    );
    expect(stats.totalListenTime, greaterThan(Duration.zero));
  });
}
