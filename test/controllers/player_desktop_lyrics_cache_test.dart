import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:coolquack_music/controllers/player_controller.dart';
import 'package:coolquack_music/models/music_models.dart';
import 'package:coolquack_music/services/music_api.dart';
import 'package:coolquack_music/services/music_audio_handler.dart';
import 'package:coolquack_music/ui/form_factor.dart';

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
  ProcessingState get processingState => ProcessingState.ready;

  @override
  int? get androidAudioSessionId => null;

  void emitPosition(Duration value) => _positionController.add(value);

  void emitPlayerState({
    required bool playing,
    ProcessingState state = ProcessingState.ready,
  }) {
    _playerStateController.add(PlayerState(playing, state));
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

class _FakeAudioHandler extends Fake implements MusicAudioHandler {
  _FakeAudioHandler(this._audioPlayer);

  final AudioPlayer _audioPlayer;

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
  Future<void> play({bool userInitiated = true}) async {}

  @override
  Future<void> pause({bool userInitiated = true}) async {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> close() async {}

  @override
  void updateLyricMetadata({
    String? lyricText,
    String? translationText,
    String? romanizationText,
    String? fullLyricLrc,
    int? positionMs,
    int? durationMs,
    bool? playing,
  }) {}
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

Song _song() => Song(id: 'song_1', title: '歌曲', artist: '歌手', hash: 'hash_1');

List<LyricLine> _lyrics() => const [
  LyricLine(time: Duration.zero, text: '第一句'),
  LyricLine(time: Duration(seconds: 5), text: '第二句'),
  LyricLine(time: Duration(seconds: 10), text: '第三句'),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('coolquack_music/desktop_lyrics');

  late _FakeAudioPlayer fakeAudioPlayer;
  late _FakeAudioHandler handler;
  late PlayerController controller;
  late List<MethodCall> calls;

  Future<void> settle() async {
    for (var i = 0; i < 8; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  MethodCall lastCall(String method) {
    final matches = calls.where((c) => c.method == method).toList();
    expect(
      matches,
      isNotEmpty,
      reason: '未下发 $method 调用，实际=${calls.map((c) => c.method).toList()}',
    );
    return matches.last;
  }

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});

    debugDesktopFormFactorOverride = false;
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    calls = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (MethodCall call) async {
      calls.add(call);
      return null;
    });

    fakeAudioPlayer = _FakeAudioPlayer();
    handler = _FakeAudioHandler(fakeAudioPlayer);
    controller = PlayerController(_MockMusicApi(), handler);
    controller.desktopLyricsEnabled = true;
    controller.currentSong = _song();
    controller.lyrics = _lyrics();
    controller.duration = const Duration(seconds: 30);
  });

  tearDown(() {
    controller.dispose();
    fakeAudioPlayer.disposeStreams();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    debugDefaultTargetPlatformOverride = null;
    debugDesktopFormFactorOverride = null;
  });

  test('隐藏期间换句只更新主窗缓存：不发平台调用，但回桌面的 show 带上新句', () async {
    controller.setAppForeground(false);
    await settle();
    expect(lastCall('show').arguments['current'], '第一句');

    calls.clear();
    controller.setAppForeground(true);
    await settle();
    expect(lastCall('hide').arguments, {'transient': true});

    calls.clear();
    fakeAudioPlayer.emitPosition(const Duration(seconds: 12));
    await settle();
    expect(calls.map((c) => c.method).toList(), [
      'cacheLyrics',
    ], reason: '前台换句只能写缓存：updateLyrics/show 会把悬浮窗建到应用之上');
    expect(lastCall('cacheLyrics').arguments['current'], '第三句');

    controller.setAppForeground(false);
    await settle();
    expect(lastCall('show').arguments['current'], '第三句');
    expect(lastCall('show').arguments['lyricPayload'], true);
  });

  test('带翻译的歌：换句推送携带当前句翻译与「本歌带翻译」（issue #36）', () async {
    controller.lyrics = const [
      LyricLine(time: Duration.zero, text: '第一句', translation: '译一'),
      LyricLine(time: Duration(seconds: 5), text: '第二句'),
      LyricLine(time: Duration(seconds: 10), text: '第三句', translation: '译三'),
    ];

    controller.setAppForeground(false);
    await settle();
    final show = lastCall('show').arguments;
    expect(show['current'], '第一句');
    expect(show['currentTranslation'], '译一');
    expect(show['hasTranslation'], isTrue);

    calls.clear();
    fakeAudioPlayer.emitPosition(const Duration(seconds: 12));
    await settle();
    final update = lastCall('updateLyrics').arguments;
    expect(update['current'], '第三句');
    expect(update['currentTranslation'], '译三');
    expect(update['hasTranslation'], isTrue);

    fakeAudioPlayer.emitPosition(const Duration(seconds: 6));
    await settle();
    final untranslated = lastCall('updateLyrics').arguments;
    expect(untranslated['current'], '第二句');
    expect(untranslated['currentTranslation'], '');
    expect(untranslated['hasTranslation'], isTrue);
  });

  test('隐藏期间换句：翻译随歌词一起写进缓存，回桌面的 show 带上当前句翻译', () async {
    controller.lyrics = const [
      LyricLine(time: Duration.zero, text: '第一句'),
      LyricLine(time: Duration(seconds: 5), text: '第二句', translation: '译二'),
      LyricLine(time: Duration(seconds: 10), text: '第三句', translation: '译三'),
    ];

    controller.setAppForeground(false);
    await settle();
    expect(lastCall('show').arguments['hasTranslation'], isTrue);
    expect(lastCall('show').arguments['currentTranslation'], '');

    controller.setAppForeground(true);
    await settle();
    calls.clear();
    fakeAudioPlayer.emitPosition(const Duration(seconds: 12));
    await settle();
    expect(calls.map((c) => c.method).toList(), ['cacheLyrics']);
    final cached = lastCall('cacheLyrics').arguments;
    expect(cached['current'], '第三句');
    expect(cached['currentTranslation'], '译三');
    expect(cached['hasTranslation'], isTrue);

    controller.setAppForeground(false);
    await settle();
    final show = lastCall('show').arguments;
    expect(show['current'], '第三句');
    expect(show['currentTranslation'], '译三');
    expect(show['hasTranslation'], isTrue);
  });

  test('无翻译的歌：翻译字段按空下发，空串翻译不算「本歌带翻译」', () async {
    controller.lyrics = const [
      LyricLine(time: Duration.zero, text: '第一句'),
      LyricLine(time: Duration(seconds: 5), text: '第二句', translation: ''),
    ];

    controller.setAppForeground(false);
    await settle();
    final show = lastCall('show').arguments;
    expect(show['currentTranslation'], '');
    expect(show['hasTranslation'], isFalse);

    calls.clear();
    fakeAudioPlayer.emitPosition(const Duration(seconds: 6));
    await settle();
    final update = lastCall('updateLyrics').arguments;
    expect(update['current'], '第二句');
    expect(update['currentTranslation'], '');
    expect(update['hasTranslation'], isFalse);
  });

  test('前台切到无歌词的歌：隐藏期也要把原生缓存清空（否则回桌面画上一首的句子）', () async {
    controller.setAppForeground(false);
    await settle();
    expect(lastCall('show').arguments['current'], '第一句');

    controller.setAppForeground(true);
    await settle();
    calls.clear();
    final silent = Song(
      id: 'song_2',
      title: '纯音乐',
      artist: '歌手',
      hash: 'hash_2',
    );
    controller.currentSong = silent;
    await controller.loadLyrics(silent);
    await settle();

    expect(calls.map((c) => c.method).toList(), [
      'cacheLyrics',
    ], reason: '隐藏期只允许写缓存：updateLyrics/show 会把悬浮窗建到应用之上');
    expect(lastCall('cacheLyrics').arguments['current'], '');
    expect(lastCall('cacheLyrics').arguments['next'], '');

    controller.setAppForeground(false);
    await settle();
    final show = lastCall('show');
    expect(show.arguments['current'], '');
    expect(show.arguments['next'], '');
    expect(show.arguments['lyricPayload'], true);
  });

  test('移动端点关闭：只临时隐藏，不写死开关；回前台后恢复自启动', () async {
    controller.setAppForeground(false);
    await settle();
    calls.clear();

    const codec = StandardMethodCodec();
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
          channel.name,
          codec.encodeMethodCall(
            const MethodCall('onVisibilityChanged', {
              'visible': false,
              'userClosed': true,
            }),
          ),
          (ByteData? data) {},
        );
    await settle();

    expect(controller.desktopLyricsEnabled, isTrue);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('settings.desktop_lyrics_enabled'), isNull);
    expect(lastCall('hide').arguments, {
      'transient': false,
    }, reason: '临时隐藏也要显式 hide：清掉在途推送写回的缓存与"应展示"意图');

    controller.setAppForeground(true);
    await settle();
    calls.clear();
    controller.setAppForeground(false);
    await settle();
    expect(
      calls.map((c) => c.method),
      contains('show'),
      reason: '回前台后再次退后台，悬浮窗应自动恢复',
    );
  });

  test('临时隐藏期间换句不再推原生缓存，回前台再回桌面可恢复', () async {
    controller.setAppForeground(false);
    await settle();
    expect(lastCall('show').arguments['current'], '第一句');

    calls.clear();
    const codec = StandardMethodCodec();
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
          channel.name,
          codec.encodeMethodCall(
            const MethodCall('onVisibilityChanged', {
              'visible': false,
              'userClosed': true,
            }),
          ),
          (ByteData? data) {},
        );
    await settle();
    expect(controller.desktopLyricsEnabled, isTrue);
    expect(lastCall('hide').arguments, {'transient': false});

    calls.clear();
    fakeAudioPlayer.emitPosition(const Duration(seconds: 12));
    await settle();
    expect(calls, isEmpty, reason: '临时隐藏期间逐句推原生缓存会反复拉起歌词服务，纯属白耗电');

    controller.setAppForeground(true);
    await settle();
    calls.clear();
    controller.setAppForeground(false);
    await settle();
    expect(lastCall('show').arguments['current'], '第三句');
  });

  test('桌面形态点关闭：仍按既有语义关闭功能并写盘（PC 不受移动端改动影响）', () async {
    debugDesktopFormFactorOverride = true;
    controller.setAppForeground(false);
    await settle();
    calls.clear();

    const codec = StandardMethodCodec();
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
          channel.name,
          codec.encodeMethodCall(
            const MethodCall('onVisibilityChanged', {
              'visible': false,
              'userClosed': true,
            }),
          ),
          (ByteData? data) {},
        );
    await settle();

    expect(controller.desktopLyricsEnabled, isFalse);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('settings.desktop_lyrics_enabled'), isFalse);
  });

  group('暂停自动隐藏（issue #45）', () {
    test('开关打开：暂停收起（保留缓存），继续播放恢复', () async {
      await controller.updateDesktopLyricsSettings(
        controller.desktopLyricsSettings.copyWith(hideOnPause: true),
      );
      controller.setAppForeground(false);
      calls.clear();

      fakeAudioPlayer.emitPlayerState(playing: true);
      await settle();
      expect(calls.map((c) => c.method), contains('show'));

      calls.clear();
      fakeAudioPlayer.emitPlayerState(playing: false);
      await settle();
      expect(lastCall('hide').arguments, {'transient': true});

      calls.clear();
      fakeAudioPlayer.emitPlayerState(playing: true);
      await settle();
      expect(calls.map((c) => c.method), contains('show'));
    });

    test('开关默认关闭：暂停不收起悬浮窗', () async {
      expect(controller.desktopLyricsSettings.hideOnPause, isFalse);
      controller.setAppForeground(false);
      fakeAudioPlayer.emitPlayerState(playing: true);
      await settle();

      calls.clear();
      fakeAudioPlayer.emitPlayerState(playing: false);
      await settle();
      expect(
        calls.map((c) => c.method),
        isNot(contains('hide')),
        reason: '默认行为必须与升级前一致',
      );
    });
  });
}
