import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:coolquack_music/controllers/player_controller.dart';
import 'package:coolquack_music/models/music_models.dart';
import 'package:coolquack_music/services/music_api.dart';
import 'package:coolquack_music/services/music_audio_handler.dart';
import 'package:coolquack_music/services/vip_background_task.dart';
import 'package:coolquack_music/ui/widgets/toast.dart';

class _FakeAudioPlayer extends Fake implements AudioPlayer {
  final _positionController = StreamController<Duration>.broadcast();
  final _durationController = StreamController<Duration?>.broadcast();
  final _playerStateController = StreamController<PlayerState>.broadcast();
  final _processingStateController =
      StreamController<ProcessingState>.broadcast();
  final _errorController = StreamController<PlayerException>.broadcast();
  final _androidAudioSessionIdController = StreamController<int?>.broadcast();

  bool _playing = false;
  final ProcessingState _processingState = ProcessingState.idle;

  final volumeCalls = <double>[];

  void Function(double volume)? onVolume;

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
  Future<void> setVolume(double volume) async {
    volumeCalls.add(volume);
    onVolume?.call(volume);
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
  int pauseCallCount = 0;
  int playCallCount = 0;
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
    final error = loadError;
    if (error != null) throw error;
  }

  @override
  Future<void> play({bool userInitiated = true}) async {
    playCallCount++;
    callLogs.add('play');
    _audioPlayer.emitPlaying(true);
  }

  @override
  Future<void> pause({bool userInitiated = true}) async {
    pauseCallCount++;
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

class _FakeVipClaim extends Fake implements VipBackgroundTask {
  VipClaimResult result = const VipClaimResult(
    VipClaimStatus.alreadyClaimed,
    '今日已领取',
  );
  int claimCalls = 0;

  @override
  Future<VipClaimResult> claimNow(LoginSession? session) async {
    claimCalls++;
    return result;
  }
}

class _MockMusicApi extends Fake implements MusicApi {
  Object? songUrlError;
  bool returnEmptyUrl = false;

  final emptyUrlHashes = <String>{};

  final errorUrlHashes = <String, Object>{};

  final vipThenEmptyHashes = <String>{};

  final vipAlwaysHashes = <String>{};

  final songUrlCallsByHash = <String, int>{};

  @override
  Future<PlayUrl> songUrl(
    Song song, {
    AudioQuality quality = AudioQuality.standard,
    bool hashOnly = false,
  }) async {
    final calls = songUrlCallsByHash.update(
      song.hash,
      (value) => value + 1,
      ifAbsent: () => 1,
    );
    if (vipAlwaysHashes.contains(song.hash)) {
      throw const VipRequiredException();
    }
    if (vipThenEmptyHashes.contains(song.hash)) {
      if (calls == 1) throw const VipRequiredException();
      return PlayUrl(url: '', hash: song.hash);
    }
    final perSongError = errorUrlHashes[song.hash];
    if (perSongError != null) throw perSongError;
    if (songUrlError != null) throw songUrlError!;
    if (returnEmptyUrl || emptyUrlHashes.contains(song.hash)) {
      return PlayUrl(url: '', hash: song.hash);
    }
    return PlayUrl(
      url: 'https://example.com/${song.hash}.mp3',
      hash: song.hash,
    );
  }

  @override
  Future<List<LyricLine>> lyrics(Song song) async => const [];
}

Song _song(int index, {Duration? duration}) => Song(
  id: 'song_$index',
  title: '歌曲$index',
  artist: '歌手$index',
  hash: 'hash_$index',
  duration: duration ?? Duration(seconds: 180 + index * 10),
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
  });

  Future<void> pumpToastHost(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: Toast.navigatorKey,
        home: const Scaffold(body: SizedBox()),
      ),
    );
    await tester.pump();
  }

  Future<void> cleanUpToastAndSettle(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  }

  group('切歌与播放失败状态同步', () {
    testWidgets('切换新歌只静音旧音频不 pause（保住 AudioFocus/WakeLock），且静音早于 loadSong', (
      tester,
    ) async {
      await pumpToastHost(tester);

      final song1 = _song(1);
      final song2 = _song(2);
      final song2Hash = song2.hash;
      controller.queue = [song1, song2];

      await controller.playSong(song1);
      await tester.pump();
      expect(controller.isPlaying, isTrue);
      expect(handler.playCallCount, 1);

      handler.callLogs.clear();
      handler.pauseCallCount = 0;
      fakeAudioPlayer.volumeCalls.clear();
      fakeAudioPlayer.onVolume = (volume) =>
          handler.callLogs.add('volume:$volume');

      await controller.playSong(song2);
      await tester.pump();

      expect(
        handler.pauseCallCount,
        0,
        reason: 'P0-2：切歌不得调用 pause，否则会丢 AudioFocus/WakeLock',
      );
      expect(
        fakeAudioPlayer.volumeCalls.first,
        0.0,
        reason: '切歌窗口必须先把旧音频静音到 0.0',
      );
      expect(
        fakeAudioPlayer.volumeCalls.last,
        closeTo(1.0, 0.01),
        reason: '新音源加载完成后必须还原用户音量',
      );
      final muteIndex = handler.callLogs.indexOf('volume:0.0');
      final loadIndex = handler.callLogs.indexOf('loadSong:$song2Hash');
      expect(muteIndex, greaterThanOrEqualTo(0), reason: '切歌应发生静音调用');
      expect(
        loadIndex,
        greaterThan(muteIndex),
        reason: '应先静音旧音频，再 loadSong 新音频',
      );

      controller.dispose();
      fakeAudioPlayer.disposeStreams();
      await cleanUpToastAndSettle(tester);
    });

    testWidgets('地址解析失败时重置进度、停止播放、显示 Toast.error 且不遗留播放', (tester) async {
      await pumpToastHost(tester);

      final song1 = _song(1, duration: const Duration(seconds: 200));
      final song2 = _song(2, duration: const Duration(seconds: 240));
      controller.queue = [song1, song2];

      await controller.playSong(song1);
      await tester.pump();
      controller.position = const Duration(seconds: 50);
      expect(controller.isPlaying, isTrue);
      expect(controller.position, const Duration(seconds: 50));

      handler.pauseCallCount = 0;

      api.songUrlError = Exception('网络异常无法获取音源');

      await controller.playSong(song2, isRetry: true);
      await tester.pump();

      expect(handler.pauseCallCount, greaterThanOrEqualTo(1));
      expect(controller.isPlaying, isFalse);
      expect(controller.position, Duration.zero);
      expect(controller.duration, song2.duration);
      expect(controller.errorMessage, contains('网络异常无法获取音源'));
      expect(find.text('《${song2.title}》暂无可播放音源'), findsOneWidget);

      controller.dispose();
      fakeAudioPlayer.disposeStreams();
      await cleanUpToastAndSettle(tester);
    });

    testWidgets('地址解析返回空 URL 时重置进度、停止播放、显示 Toast.error', (tester) async {
      await pumpToastHost(tester);

      final song = _song(1, duration: const Duration(seconds: 190));
      controller.queue = [song];

      await controller.playSong(song);
      await tester.pump();
      controller.position = const Duration(seconds: 30);
      expect(controller.isPlaying, isTrue);

      handler.pauseCallCount = 0;
      api.returnEmptyUrl = true;

      await controller.playSong(song, isRetry: true);
      await tester.pump();

      expect(handler.pauseCallCount, greaterThanOrEqualTo(1));
      expect(controller.isPlaying, isFalse);
      expect(controller.position, Duration.zero);
      expect(controller.duration, song.duration);
      expect(controller.errorMessage, isNotNull);
      expect(find.text('《${song.title}》暂无可播放音源'), findsOneWidget);

      controller.dispose();
      fakeAudioPlayer.disposeStreams();
      await cleanUpToastAndSettle(tester);
    });

    testWidgets('音频引擎加载失败 (loadSong 异常) 时重置进度、停止播放、显示 Toast.error', (
      tester,
    ) async {
      await pumpToastHost(tester);

      final song = _song(1, duration: const Duration(seconds: 210));
      controller.queue = [song];

      await controller.playSong(song);
      await tester.pump();
      controller.position = const Duration(seconds: 60);
      expect(controller.isPlaying, isTrue);

      handler.pauseCallCount = 0;
      handler.loadError = Exception('Bad audio codec');

      await controller.playSong(song, isRetry: true);
      await tester.pump();

      expect(handler.pauseCallCount, greaterThanOrEqualTo(1));
      expect(controller.isPlaying, isFalse);
      expect(controller.position, Duration.zero);
      expect(controller.duration, song.duration);
      expect(controller.errorMessage, contains('Bad audio codec'));
      expect(find.text('《${song.title}》暂无可播放音源'), findsOneWidget);

      controller.dispose();
      fakeAudioPlayer.disposeStreams();
      await cleanUpToastAndSettle(tester);
    });

    testWidgets('单曲队列播放失败时显示暂无可播放音源 Toast.error', (tester) async {
      await pumpToastHost(tester);

      final song = _song(1);
      controller.queue = [song];
      handler.loadError = Exception('Single song failed');

      await controller.playSong(song, isRetry: true);
      await tester.pump();
      await controller.playSong(song, isRetry: true);
      await tester.pump();
      await controller.playSong(song, isRetry: true);
      await tester.pump();

      expect(find.text('《${song.title}》暂无可播放音源'), findsOneWidget);

      expect(controller.lastPlaybackFailureToast, contains('暂无可播放音源'));

      controller.dispose();
      fakeAudioPlayer.disposeStreams();
      await cleanUpToastAndSettle(tester);
    });

    testWidgets('连续多次失败达上限后显示停止播放 Toast.error', (tester) async {
      await pumpToastHost(tester);

      final songs = [_song(1), _song(2)];
      controller.queue = songs;
      handler.loadError = Exception('Source failure');

      await controller.playSong(songs[0], isRetry: true);
      await tester.pump();
      await controller.playSong(songs[0], isRetry: true);
      await tester.pump();
      await controller.playSong(songs[0], isRetry: true);
      await tester.pump();

      for (var i = 0; i < 15; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(find.text('连续多首歌曲播放失败，已停止播放'), findsOneWidget);
      expect(controller.lastPlaybackFailureToast, '连续多首歌曲播放失败，已停止播放');

      controller.dispose();
      fakeAudioPlayer.disposeStreams();
      await cleanUpToastAndSettle(tester);
    });

    testWidgets('成功起播后清空上一轮的友好失败提示记录', (tester) async {
      await pumpToastHost(tester);

      final song = _song(1);
      controller.queue = [song];
      handler.loadError = Exception('Single song failed');

      await controller.playSong(song, isRetry: true);
      await tester.pump();
      expect(controller.errorMessage, isNotNull);
      expect(controller.lastPlaybackFailureToast, contains('暂无可播放音源'));

      handler.loadError = null;
      await controller.playSong(song);
      await tester.pump();

      expect(controller.errorMessage, isNull);
      expect(controller.lastPlaybackFailureToast, isNull);

      controller.dispose();
      fakeAudioPlayer.disposeStreams();
      await cleanUpToastAndSettle(tester);
    });

    testWidgets('歌单中间的无音源歌曲自动跳到下一首（issue #25）', (tester) async {
      await pumpToastHost(tester);

      final songs = [_song(1), _song(2), _song(3)];
      controller.queue = songs;

      await controller.playSong(songs[0]);
      await tester.pump();
      expect(controller.isPlaying, isTrue);

      api.emptyUrlHashes.add(songs[1].hash);
      api.songUrlCallsByHash.clear();

      await controller.playSong(songs[1]);
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 20));
      }

      expect(
        controller.currentSong?.hash,
        songs[2].hash,
        reason: '确定性无音源应一次即跳过，不要求连续失败 3 次',
      );
      expect(controller.isPlaying, isTrue);
      expect(
        api.songUrlCallsByHash[songs[1].hash],
        1,
        reason: '服务端已明确回答没有地址，不该再等 2s 重发重试',
      );
      expect(
        find.textContaining('暂无音源，已跳过'),
        findsOneWidget,
        reason: '跳过后给一次轻提示，说明歌曲被跳过而不是自己换了',
      );

      controller.dispose();
      fakeAudioPlayer.disposeStreams();
      await cleanUpToastAndSettle(tester);
    });

    testWidgets('已下线来源的旧缓存歌曲一次即跳，且不打酷狗 songUrl', (tester) async {
      await pumpToastHost(tester);

      final normal = _song(1);
      final removed = Song(
        id: '123456',
        title: '晴天',
        artist: '周杰伦',
        hash: 'ne_123456',
        source: SongSource.removed,
      );
      final next = _song(3);
      controller.queue = [normal, removed, next];

      await controller.playSong(normal);
      await tester.pump();
      expect(controller.isPlaying, isTrue);

      api.songUrlCallsByHash.clear();
      await controller.playSong(removed);
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 20));
      }

      expect(
        api.songUrlCallsByHash[removed.hash],
        isNull,
        reason: 'removed 歌的 ne_ 假 hash 绝不能拿去打酷狗 API',
      );
      expect(
        controller.currentSong?.hash,
        next.hash,
        reason: '确定性无音源应一次即跳到下一首',
      );
      expect(controller.isPlaying, isTrue);

      controller.dispose();
      fakeAudioPlayer.disposeStreams();
      await cleanUpToastAndSettle(tester);
    });

    testWidgets('整单都无音源时按队列长度封顶停下，不无限循环（issue #25）', (tester) async {
      await pumpToastHost(tester);

      final songs = [_song(1), _song(2), _song(3)];
      controller.queue = songs;
      for (final song in songs) {
        api.emptyUrlHashes.add(song.hash);
      }

      await controller.playSong(songs[0]);
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 20));
      }

      expect(
        find.text('连续多首歌曲无音源，已停止自动跳过'),
        findsOneWidget,
        reason: '跳过上限 = 队列长度，整单无效时必须停住并报错',
      );
      expect(controller.isPlaying, isFalse);

      controller.dispose();
      fakeAudioPlayer.disposeStreams();
      await cleanUpToastAndSettle(tester);
    });

    testWidgets('无音源跳过不给网络失败白送计数（两类预算互不污染）', (tester) async {
      await pumpToastHost(tester);

      final songs = [_song(1), _song(2), _song(3), _song(4)];
      controller.queue = songs;

      api.emptyUrlHashes.addAll([songs[0].hash, songs[1].hash]);

      api.errorUrlHashes[songs[2].hash] = Exception('连接超时');

      await controller.playSong(songs[0]);

      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(milliseconds: 50));

      expect(
        controller.currentSong?.hash,
        songs[2].hash,
        reason: '只失败过一次的网络异常不应被跳过（阈值仍是连续 3 次）',
      );
      expect(controller.isPlaying, isFalse);
      expect(
        api.songUrlCallsByHash[songs[3].hash],
        isNull,
        reason: '第四首不该被拉起来',
      );

      controller.dispose();
      fakeAudioPlayer.disposeStreams();
      await cleanUpToastAndSettle(tester);
    });

    testWidgets('VIP 已领取但仍无地址时按无音源自动跳过（issue #25）', (tester) async {
      await pumpToastHost(tester);

      final songs = [_song(1), _song(2)];
      controller.queue = songs;

      api.vipThenEmptyHashes.add(songs[0].hash);
      final claim = _FakeVipClaim();
      controller.vipClaim = claim;

      await controller.playSong(songs[0]);
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 20));
      }

      expect(claim.claimCalls, 1, reason: '每首歌只领取一次，不递归');
      expect(
        controller.currentSong?.hash,
        songs[1].hash,
        reason: '领了 VIP 仍无地址 = 确定不可播，应直接跳到下一首',
      );
      expect(controller.isPlaying, isTrue);

      controller.dispose();
      fakeAudioPlayer.disposeStreams();
      await cleanUpToastAndSettle(tester);
    });

    testWidgets('今日已领 VIP 仍被拒时按无音源自动跳过（issue #25）', (tester) async {
      await pumpToastHost(tester);

      final songs = [_song(1), _song(2)];
      controller.queue = songs;
      api.vipAlwaysHashes.add(songs[0].hash);
      final claim = _FakeVipClaim();
      controller.vipClaim = claim;

      await controller.playSong(songs[0]);
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 20));
      }

      expect(claim.claimCalls, 1);
      expect(
        controller.currentSong?.hash,
        songs[1].hash,
        reason: '今天早领过 VIP 仍说需要 VIP，是这个账号今天播不了，应跳过',
      );
      expect(controller.isPlaying, isTrue);

      controller.dispose();
      fakeAudioPlayer.disposeStreams();
      await cleanUpToastAndSettle(tester);
    });

    testWidgets('刚领到 VIP 仍被拒不跳过（可能还没生效）', (tester) async {
      await pumpToastHost(tester);

      final songs = [_song(1), _song(2)];
      controller.queue = songs;
      api.vipAlwaysHashes.add(songs[0].hash);
      final claim = _FakeVipClaim()
        ..result = const VipClaimResult(VipClaimStatus.success, '今日已领取');
      controller.vipClaim = claim;

      await controller.playSong(songs[0]);
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 20));
      }

      expect(claim.claimCalls, 1);
      expect(
        controller.currentSong?.hash,
        songs[0].hash,
        reason: '刚领取可能还在生效中，留在原曲让用户重试，不擅自跳歌',
      );
      expect(controller.isPlaying, isFalse);

      controller.dispose();
      fakeAudioPlayer.disposeStreams();
      await cleanUpToastAndSettle(tester);
    });

    testWidgets('VIP 领取失败不自动跳过（可能是暂时问题）', (tester) async {
      await pumpToastHost(tester);

      final songs = [_song(1), _song(2)];
      controller.queue = songs;
      api.errorUrlHashes[songs[0].hash] = const VipRequiredException();
      final claim = _FakeVipClaim()
        ..result = const VipClaimResult(VipClaimStatus.failed, '领取失败');
      controller.vipClaim = claim;

      await controller.playSong(songs[0]);
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 20));
      }

      expect(claim.claimCalls, 1);
      expect(
        controller.currentSong?.hash,
        songs[0].hash,
        reason: '领取本身失败（未登录/配额/网络）不算确定性无音源，不该跳歌',
      );
      expect(controller.isPlaying, isFalse);

      controller.dispose();
      fakeAudioPlayer.disposeStreams();
      await cleanUpToastAndSettle(tester);
    });

    testWidgets('恢复播放遇到无音源只前进一首（自动跳过不与恢复链叠跳）', (tester) async {
      await pumpToastHost(tester);

      final songs = [_song(1), _song(2), _song(3)];
      controller.queue = songs;
      controller.currentSong = songs[0];
      api.emptyUrlHashes.add(songs[0].hash);

      final resumed = await controller.resumePlayback();

      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 20));
      }

      expect(resumed, isTrue);
      expect(
        controller.currentSong?.hash,
        songs[1].hash,
        reason: '只应前进到第二首，第三首不得被跳过',
      );
      expect(controller.isPlaying, isTrue);

      controller.dispose();
      fakeAudioPlayer.disposeStreams();
      await cleanUpToastAndSettle(tester);
    });
  });
}
