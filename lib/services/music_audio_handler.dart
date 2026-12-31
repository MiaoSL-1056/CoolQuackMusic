import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import '../config/app_config.dart';
import '../controllers/player_logic.dart';
import '../models/music_models.dart';
import 'local_artwork_service.dart';
import 'lrc_formatter.dart';
import 'notification_button_slots.dart';
import 'system_media_art.dart';

const _kgUserAgent = AppConfig.kugouUserAgent;

const Duration _upstreamHeaderTimeout = Duration(seconds: 15);

const Duration _upstreamIdleTimeout = Duration(seconds: 20);

class _ProxyRoute {
  _ProxyRoute({this.url, this.localPath, this.headers})
    : assert((url != null) != (localPath != null), 'url 与 localPath 二选一');

  final String? url;
  final String? localPath;

  final Map<String, String>? headers;
}

({String channelId, String channelName}) resolvePlaybackNotificationChannel({
  required bool isCarMode,
  required bool isAutomotiveDevice,
}) {
  final isCar = isCarMode || isAutomotiveDevice;
  return (
    channelId: isCar
        ? 'coolquack_music.playback_car'
        : 'coolquack_music.playback_phone',
    channelName: isCar ? 'CoolQuack 车机播放控制' : 'CoolQuack 播放控制',
  );
}

enum NotificationPlayMode {
  playlistLoop('drawable/ic_notification_repeat', '播放模式：歌单循环，点按切换'),
  shuffle('drawable/ic_notification_shuffle', '播放模式：随机播放，点按切换'),
  singleLoop('drawable/ic_notification_repeat_one', '播放模式：单曲循环，点按切换');

  const NotificationPlayMode(this.androidIcon, this.label);

  final String androidIcon;

  final String label;
}

class NotificationActionBridge {
  NotificationActionBridge({
    required this.canToggleLike,
    required this.isCurrentSongLiked,
    required this.onToggleLike,
    required this.desktopLyricsEnabled,
    required this.onToggleDesktopLyrics,
    required this.playbackMode,
    required this.onCyclePlaybackMode,
    required this.leftAction,
    required this.rightAction,
  });

  final NotificationSlotAction Function() leftAction;

  final NotificationSlotAction Function() rightAction;

  final bool Function() canToggleLike;

  final bool Function() isCurrentSongLiked;

  final Future<void> Function() onToggleLike;

  final bool Function() desktopLyricsEnabled;

  final Future<void> Function() onToggleDesktopLyrics;

  final NotificationPlayMode Function() playbackMode;

  final Future<void> Function() onCyclePlaybackMode;
}

class MusicAudioHandler extends BaseAudioHandler
    with QueueHandler, SeekHandler {
  MusicAudioHandler({bool enableNotificationActions = true}) {
    _playbackEventsSubscription = audioPlayer.playbackEventStream.listen(
      _safeBroadcastPlaybackEvent,
      onError: (Object e) {
        debugPrint('[SYNOTIF][ERROR] 播放事件流异常: $e');
      },
    );

    _notificationActionsEnabled =
        enableNotificationActions && !kIsWeb && Platform.isAndroid;
    debugPrint(
      '[SYNOTIF] handler 创建：enableNotificationActions='
      '$enableNotificationActions kIsWeb=$kIsWeb '
      'Platform.android=${Platform.isAndroid} → '
      '_notificationActionsEnabled=$_notificationActionsEnabled',
    );
  }

  static const toggleLikeActionName = 'coolquack.toggle_like';
  static const toggleDesktopLyricsActionName = 'coolquack.toggle_desktop_lyrics';
  static const cyclePlaybackModeActionName = 'coolquack.cycle_playback_mode';

  final AudioPlayer audioPlayer = AudioPlayer(
    handleInterruptions: false,

    audioLoadConfiguration: const AudioLoadConfiguration(
      androidLoadControl: AndroidLoadControl(
        minBufferDuration: Duration(seconds: 15),
        maxBufferDuration: Duration(seconds: 30),
        bufferForPlaybackDuration: Duration(milliseconds: 1000),
        bufferForPlaybackAfterRebufferDuration: Duration(seconds: 3),
        backBufferDuration: Duration(seconds: 10),
      ),
      darwinLoadControl: DarwinLoadControl(
        automaticallyWaitsToMinimizeStalling: true,
        preferredForwardBufferDuration: Duration(seconds: 15),
      ),
    ),
  );

  bool _notificationActionsEnabled = false;
  NotificationActionBridge? _notificationActions;

  bool _hasLoadedMedia = false;

  @visibleForTesting
  static bool shouldRefreshPlaybackControls({required bool hasLoadedMedia}) =>
      hasLoadedMedia;

  StreamSubscription<PlaybackEvent>? _playbackEventsSubscription;

  Future<void> Function()? _onNext;
  Future<void> Function()? _onPrevious;

  void Function()? _onPlay;
  void Function()? _onPause;
  int _queueIndex = 0;

  Song? _currentSong;

  late final SystemMediaArtResolver _systemMediaArt = SystemMediaArtResolver(
    resolve: LocalArtworkService.systemArtUriFor,
    onReady: _pushCurrentMediaItem,
  );

  bool _bluetoothLyricsTitleSync = false;

  void setBluetoothLyricsTitleSync(bool enabled) {
    if (_bluetoothLyricsTitleSync == enabled) return;
    _bluetoothLyricsTitleSync = enabled;
    _pushCurrentMediaItem();
    debugPrint('[AudioHandler] 手环/AVRCP 歌词标题同步: $enabled');
  }

  String? _lastLyricText;
  String? _lastTranslationText;
  String? _lastRomanizationText;
  String? _lastFullLyricLrc;

  int? _lastPositionMs;
  int? _lastDurationMs;
  bool? _lastPlaying;

  HttpServer? _proxy;

  Future<HttpServer>? _binding;
  final Map<int, _ProxyRoute> _proxyRoutes = {};
  int _loadSeq = 0;

  void attachTransportControls({
    required Future<void> Function() onNext,
    required Future<void> Function() onPrevious,
    void Function()? onPlay,
    void Function()? onPause,
  }) {
    _onNext = onNext;
    _onPrevious = onPrevious;
    _onPlay = onPlay;
    _onPause = onPause;
  }

  void detachTransportControls() {
    _onNext = null;
    _onPrevious = null;
    _onPlay = null;
    _onPause = null;
  }

  Future<void> Function(String query)? _onVoiceSearch;

  void attachVoiceSearch({
    required Future<void> Function(String query) onVoiceSearch,
  }) {
    _onVoiceSearch = onVoiceSearch;
  }

  void detachVoiceSearch() {
    _onVoiceSearch = null;
  }

  @override
  Future<void> playFromSearch(
    String query, [
    Map<String, dynamic>? extras,
  ]) async {
    debugPrint('[AudioHandler][语音点歌] playFromSearch: "$query" extras=$extras');
    final handler = _onVoiceSearch;
    if (handler == null) {
      debugPrint('[AudioHandler][语音点歌] 未接线，忽略');
      return;
    }
    await handler(query);
  }

  void attachNotificationActions(NotificationActionBridge bridge) {
    _notificationActions = bridge;
    debugPrint('[SYNOTIF] 桥接已注入：enabled=$_notificationActionsEnabled');
  }

  void detachNotificationActions() {
    _notificationActions = null;
    debugPrint('[SYNOTIF] 桥接已摘除');
  }

  void refreshPlaybackControls() {
    if (!shouldRefreshPlaybackControls(hasLoadedMedia: _hasLoadedMedia)) {
      debugPrint('[SYNOTIF] refreshPlaybackControls 跳过：本进程尚未投递媒体');
      return;
    }
    debugPrint(
      '[SYNOTIF] refreshPlaybackControls：enabled='
      '$_notificationActionsEnabled bridge=${_notificationActions != null} '
      'playing=${audioPlayer.playing}',
    );
    _safeBroadcastPlaybackEvent(audioPlayer.playbackEvent);
  }

  void _safeBroadcastPlaybackEvent(PlaybackEvent event) {
    try {
      playbackState.add(_playbackStateForEvent(event));
    } catch (e) {
      debugPrint('[SYNOTIF][ERROR] playbackState 广播失败: $e');
    }
  }

  String _notificationSourceSnapshot() {
    final bridge = _notificationActions;
    if (bridge == null) return 'bridge=null';
    String canLike = 'unknown', liked = 'unknown', lyrics = 'unknown';
    String mode = 'unknown', left = 'unknown', right = 'unknown';
    try {
      canLike = '${bridge.canToggleLike()}';
    } catch (e) {
      canLike = 'error:$e';
    }
    try {
      liked = '${bridge.isCurrentSongLiked()}';
    } catch (e) {
      liked = 'error:$e';
    }
    try {
      lyrics = '${bridge.desktopLyricsEnabled()}';
    } catch (e) {
      lyrics = 'error:$e';
    }
    try {
      mode = bridge.playbackMode().name;
    } catch (e) {
      mode = 'error:$e';
    }
    try {
      left = bridge.leftAction().name;
      right = bridge.rightAction().name;
    } catch (e) {
      left = right = 'error:$e';
    }
    return 'canLike=$canLike liked=$liked lyricsOn=$lyrics '
        'mode=$mode slots=$left/$right';
  }

  @override
  Future<dynamic> customAction(
    String name, [
    Map<String, dynamic>? extras,
  ]) async {
    debugPrint(
      '[SYNOTIF] customAction 收到：name=$name '
      'bridge=${_notificationActions != null} before={${_notificationSourceSnapshot()}}',
    );
    final bridge = _notificationActions;
    if (bridge == null) return null;
    switch (name) {
      case toggleLikeActionName:
        try {
          await bridge.onToggleLike();
        } catch (e) {
          debugPrint('[SYNOTIF][ERROR] customAction 红心执行失败: $e');
        }
      case toggleDesktopLyricsActionName:
        try {
          await bridge.onToggleDesktopLyrics();
        } catch (e) {
          debugPrint('[SYNOTIF][ERROR] customAction 桌面歌词执行失败: $e');
        }
      case cyclePlaybackModeActionName:
        try {
          await bridge.onCyclePlaybackMode();
        } catch (e) {
          debugPrint('[SYNOTIF][ERROR] customAction 播放模式执行失败: $e');
        }
      default:
        debugPrint('[SYNOTIF] 未知 customAction：$name');
        return null;
    }
    debugPrint(
      '[SYNOTIF] customAction 执行完毕：name=$name '
      'after={${_notificationSourceSnapshot()}}，兜底重广播',
    );

    refreshPlaybackControls();
    return null;
  }

  static const _maxSystemQueueSize = 80;

  Future<void> loadSong({
    required Song song,
    required String url,
    required List<Song> queueSongs,
    required int queueIndex,
    Map<String, String>? headers,
  }) async {
    _hasLoadedMedia = true;

    final sameAsLoaded = _isSameSystemSong(_currentSong, song);
    _currentSong = song;
    if (!sameAsLoaded) {
      _resetLyricSnapshot();
    }

    _systemMediaArt.ensure(song);
    _queueIndex = queueIndex < 0 ? 0 : queueIndex;
    final items = _buildSystemQueue(queueSongs, _queueIndex);

    if (items.isNotEmpty) {
      queue.add(items);
    }
    if (sameAsLoaded) {
      _pushCurrentMediaItem();
    } else {
      mediaItem.add(_mediaItemFor(song, includeArt: true));
    }

    await _loadViaProxy(url, headers: headers);
  }

  Future<void> _ensureProxy() async {
    if (_proxy != null) return;

    final binding = _binding;
    if (binding != null) {
      await binding;
      return;
    }
    final future = HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _binding = future;
    try {
      final server = await future;
      server.listen(
        _onProxyRequest,
        onError: (Object e) {
          debugPrint('[AudioHandler] proxy error: $e');
        },
      );
      _proxy = server;
    } catch (e) {
      _binding = null;
      rethrow;
    }
  }

  void _onProxyRequest(HttpRequest req) async {
    final seq = proxySeqFromPath(req.uri.path);
    final route = seq == null ? null : _proxyRoutes[seq];
    if (route == null) {
      req.response.statusCode = HttpStatus.gone;
      await req.response.close();
      return;
    }
    final localFile = route.localPath;
    if (localFile != null) {
      await _serveLocalFile(req, localFile);
      return;
    }
    final target = route.url;
    if (target == null) {
      req.response.statusCode = HttpStatus.serviceUnavailable;
      await req.response.close();
      return;
    }
    final client = HttpClient();
    try {
      client.connectionTimeout = const Duration(seconds: 10);
      final targetUri = Uri.parse(target);
      final upstream = await client.openUrl(req.method, targetUri);
      upstream.headers.set(HttpHeaders.userAgentHeader, _kgUserAgent);

      route.headers?.forEach(upstream.headers.set);
      final range = req.headers.value(HttpHeaders.rangeHeader);
      if (range != null) {
        upstream.headers.set(HttpHeaders.rangeHeader, range);
      }
      final resp = await upstream.close().timeout(
        _upstreamHeaderTimeout,
        onTimeout: () => throw Exception('上游响应头超 $_upstreamHeaderTimeout 未返回'),
      );

      req.response.statusCode = resp.statusCode;
      String? upstreamContentType;
      resp.headers.forEach((name, values) {
        final lower = name.toLowerCase();
        if (lower == HttpHeaders.contentTypeHeader ||
            lower == HttpHeaders.transferEncodingHeader) {
          if (lower == HttpHeaders.contentTypeHeader && values.isNotEmpty) {
            upstreamContentType = values.first;
          }
          return;
        }
        req.response.headers.set(name, values);
      });
      final resolvedContentType = resolveProxyContentType(
        extension: audioExtensionOf(target),
        upstream: upstreamContentType,
      );

      final upstreamTrimmed = upstreamContentType?.trim();
      final upstreamBase = upstreamTrimmed
          ?.split(';')
          .first
          .trim()
          .toLowerCase();
      if (upstreamBase == null ||
          upstreamBase.isEmpty ||
          upstreamBase != resolvedContentType) {
        debugPrint(
          '[AudioHandler] 代理纠正 Content-Type: '
          '${upstreamTrimmed ?? '<none>'} → $resolvedContentType',
        );
      }
      req.response.headers.set(
        HttpHeaders.contentTypeHeader,
        resolvedContentType,
      );
      req.response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');

      final timedBody = resp.timeout(
        _upstreamIdleTimeout,
        onTimeout: (sink) {
          sink.addError(StateError('上游数据流停滞超 $_upstreamIdleTimeout'));
          sink.close();
        },
      );

      final requestedRange = parseByteRange(range);
      final totalLength = resp.headers.contentLength;
      final mustSlice =
          req.method == 'GET' &&
          range != null &&
          requestedRange != null &&
          resp.statusCode == HttpStatus.ok &&
          totalLength >= 0;
      if (mustSlice) {
        if (requestedRange.start >= totalLength) {
          req.response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
          req.response.headers.set(
            HttpHeaders.contentRangeHeader,
            'bytes */$totalLength',
          );
          req.response.headers.contentLength = 0;
          await req.response.close();
          return;
        }
        final end = requestedRange.end == null
            ? totalLength - 1
            : math.min(requestedRange.end!, totalLength - 1);
        final length = end - requestedRange.start + 1;
        req.response.statusCode = HttpStatus.partialContent;
        req.response.headers.set(
          HttpHeaders.contentRangeHeader,
          'bytes ${requestedRange.start}-$end/$totalLength',
        );
        req.response.headers.contentLength = length;
        debugPrint(
          '[AudioHandler] 上游忽略 Range（$range → 200），'
          '本地切片 206: bytes ${requestedRange.start}-$end/$totalLength',
        );
        await sliceByteStream(
          timedBody,
          skip: requestedRange.start,
          count: length,
        ).pipe(req.response);
        return;
      }
      if (range != null && resp.statusCode != HttpStatus.partialContent) {
        debugPrint(
          '[AudioHandler][WARN] 上游未按 Range 返回且无法本地切片: '
          'range=$range status=${resp.statusCode} len=$totalLength '
          'ct=$upstreamContentType',
        );
      }
      await timedBody.pipe(req.response);
    } catch (e) {
      try {
        req.response.statusCode = HttpStatus.badGateway;
        await req.response.close();
      } catch (_) {}
    } finally {
      client.close(force: true);
    }
  }

  @visibleForTesting
  static String proxyPathFor(int seq, String location) {
    final ext = audioExtensionOf(location);
    return ext == null ? '/play/$seq' : '/play/$seq.$ext';
  }

  @visibleForTesting
  static int? proxySeqFromPath(String path) {
    final last = path.split('/').last;
    final dot = last.indexOf('.');
    return int.tryParse(dot < 0 ? last : last.substring(0, dot));
  }

  static const Set<String> _audioExtensions = {
    'mp3',
    'flac',
    'm4a',
    'm4b',
    'mp4',
    'aac',
    'wav',
    'ogg',
    'oga',
    'opus',
    'ape',
    'wma',
    'caf',
    'aiff',
    'aif',
    'aifc',
    'wv',
    'tta',
    'mka',
    'dsf',
    'dff',
  };

  @visibleForTesting
  static String? audioExtensionOf(String location) {
    var path = location;
    if (location.contains('://')) {
      path = Uri.tryParse(location)?.path ?? '';
    }
    final name = path.split(RegExp(r'[/\\]')).last;
    final dot = name.lastIndexOf('.');
    if (dot <= 0 || dot == name.length - 1) return null;
    final ext = name.substring(dot + 1).toLowerCase();
    return _audioExtensions.contains(ext) ? ext : null;
  }

  @visibleForTesting
  static String? contentTypeForExtension(String? extension) {
    return switch (extension?.toLowerCase()) {
      'flac' => 'audio/flac',
      'mp3' => 'audio/mpeg',
      'm4a' || 'm4b' || 'mp4' || 'caf' => 'audio/mp4',
      'aac' => 'audio/aac',
      'wav' => 'audio/wav',
      'ogg' || 'oga' || 'opus' => 'audio/ogg',
      'ape' => 'audio/x-ape',
      'wma' => 'audio/x-ms-wma',
      'aiff' || 'aif' || 'aifc' => 'audio/aiff',
      'wv' => 'audio/x-wavpack',
      'tta' => 'audio/x-tta',
      'mka' => 'audio/x-matroska',
      'dsf' => 'audio/x-dsf',
      'dff' => 'audio/x-dff',
      _ => null,
    };
  }

  @visibleForTesting
  static String resolveProxyContentType({String? extension, String? upstream}) {
    final byExtension = contentTypeForExtension(extension);
    if (byExtension != null) return byExtension;
    final trimmed = upstream?.trim();
    if (trimmed != null && trimmed.isNotEmpty) return trimmed;
    return 'audio/mpeg';
  }

  @visibleForTesting
  static String contentTypeForPath(String path) {
    return contentTypeForExtension(audioExtensionOf(path)) ?? 'audio/mpeg';
  }

  static final RegExp _byteRangePattern = RegExp(r'^bytes=(\d+)-(\d*)$');

  @visibleForTesting
  static ({int start, int? end})? parseByteRange(String? header) {
    if (header == null) return null;
    final match = _byteRangePattern.firstMatch(header.trim());
    if (match == null) return null;
    final start = int.tryParse(match.group(1)!);
    if (start == null) return null;
    final endText = match.group(2) ?? '';
    if (endText.isEmpty) return (start: start, end: null);
    final end = int.tryParse(endText);
    if (end == null || end < start) return null;
    return (start: start, end: end);
  }

  @visibleForTesting
  static Stream<List<int>> sliceByteStream(
    Stream<List<int>> source, {
    required int skip,
    int? count,
  }) async* {
    var toSkip = skip;
    var remaining = count;
    await for (final chunk in source) {
      var data = chunk;
      if (toSkip > 0) {
        if (data.length <= toSkip) {
          toSkip -= data.length;
          continue;
        }
        data = data.sublist(toSkip);
        toSkip = 0;
      }
      if (remaining == null) {
        yield data;
        continue;
      }
      if (remaining <= 0) return;
      if (data.length >= remaining) {
        yield data.sublist(0, remaining);
        return;
      }
      remaining -= data.length;
      yield data;
    }
  }

  Future<void> _serveLocalFile(HttpRequest req, String path) async {
    try {
      final file = File(path);
      if (!file.existsSync()) {
        req.response.statusCode = HttpStatus.notFound;
        await req.response.close();
        return;
      }
      final fileSize = file.lengthSync();
      final range = req.headers.value(HttpHeaders.rangeHeader);
      req.response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
      req.response.headers.set(
        HttpHeaders.contentTypeHeader,
        contentTypeForPath(path),
      );

      if (range != null && range.startsWith('bytes=')) {
        final parts = range.substring(6).split('-');
        int? start;
        int? end;

        if (parts.length == 2 && parts[0].isNotEmpty) {
          start = int.tryParse(parts[0]);
          if (parts[1].isNotEmpty) end = int.tryParse(parts[1]);
        } else if (parts.length == 2 && parts[1].isNotEmpty) {
          final suffix = int.tryParse(parts[1]);
          if (suffix != null && suffix > 0) {
            start = math.max(0, fileSize - suffix);
            end = fileSize - 1;
          }
        }

        if (start == null ||
            start >= fileSize ||
            (end != null && end < start)) {
          req.response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
          req.response.headers.set(
            HttpHeaders.contentRangeHeader,
            'bytes */$fileSize',
          );
          await req.response.close();
          return;
        }

        final actualEnd = math.min(end ?? fileSize - 1, fileSize - 1);
        final length = actualEnd - start + 1;
        req.response.statusCode = HttpStatus.partialContent;
        req.response.headers.set(
          HttpHeaders.contentRangeHeader,
          'bytes $start-$actualEnd/$fileSize',
        );
        req.response.headers.contentLength = length;
        final stream = file.openRead(start, actualEnd + 1);
        await stream.pipe(req.response);
      } else {
        req.response.statusCode = HttpStatus.ok;
        req.response.headers.contentLength = fileSize;
        final stream = file.openRead();
        await stream.pipe(req.response);
      }
    } catch (e) {
      try {
        req.response.statusCode = HttpStatus.internalServerError;
        await req.response.close();
      } catch (_) {}
    }
  }

  Future<void> _loadViaProxy(String url, {Map<String, String>? headers}) async {
    if (url.startsWith('content://')) {
      final seq = ++_loadSeq;
      debugPrint('[AudioHandler] 直读媒体库地址 seq=$seq target=content');
      try {
        await _enqueueEngineLoad(seq, url);
      } on PlayerException catch (e) {
        debugPrint(
          '[AudioHandler] 引擎加载失败 code=${e.code} '
          'target=content message=${e.message}',
        );
        throw Exception('播放失败: ${e.message}');
      }
      return;
    }
    await _ensureProxy();
    final seq = ++_loadSeq;
    final isRemote = url.startsWith('http://') || url.startsWith('https://');
    _proxyRoutes[seq] = isRemote
        ? _ProxyRoute(url: url, headers: headers)
        : _ProxyRoute(localPath: url);

    while (_proxyRoutes.length > 3) {
      _proxyRoutes.remove(_proxyRoutes.keys.first);
    }

    final ext = audioExtensionOf(url);
    final proxyUrl =
        'http://127.0.0.1:${_proxy!.port}${proxyPathFor(seq, url)}';

    debugPrint(
      '[AudioHandler] 代理加载 seq=$seq ext=${ext ?? '<none>'} '
      'target=${isRemote ? 'remote' : 'local'}',
    );
    try {
      await _enqueueEngineLoad(seq, proxyUrl);
    } on PlayerException catch (e) {
      debugPrint(
        '[AudioHandler] 引擎加载失败 code=${e.code} '
        'message=${e.message} ext=${ext ?? '<none>'} '
        'target=${isRemote ? 'remote' : 'local'}',
      );
      throw Exception('播放失败: ${e.message}');
    }
  }

  Future<void> _engineLoadChain = Future<void>.value();

  Future<void> _enqueueEngineLoad(int seq, String proxyUrl) {
    final task = _engineLoadChain.then(
      (_) => _performEngineLoad(seq, proxyUrl),
    );

    _engineLoadChain = task.then((_) {}, onError: (_) {});
    return task;
  }

  Future<void> _performEngineLoad(int seq, String proxyUrl) async {
    if (seq != _loadSeq) return;
    await audioPlayer
        .setUrl(proxyUrl)
        .timeout(
          const Duration(seconds: 15),
          onTimeout: () {
            throw Exception('音频加载超时，请检查网络后重试');
          },
        );
  }

  @override
  Future<void> updateQueue(List<MediaItem> queue) async {
    this.queue.add(queue);
  }

  Future<void> setSongQueue({
    required List<Song> queueSongs,
    required int queueIndex,
    Song? currentSong,
  }) async {
    _hasLoadedMedia = true;
    _queueIndex = queueIndex < 0 ? 0 : queueIndex;
    queue.add(_buildSystemQueue(queueSongs, _queueIndex));
    if (currentSong != null) {
      final sameAsLoaded = _isSameSystemSong(_currentSong, currentSong);
      _currentSong = currentSong;
      if (sameAsLoaded) {
        _pushCurrentMediaItem();
      } else {
        _resetLyricSnapshot();
        _systemMediaArt.ensure(currentSong);
        mediaItem.add(_mediaItemFor(currentSong, includeArt: true));
      }
    }
  }

  static bool _isSameSystemSong(Song? a, Song? b) {
    if (a == null || b == null) return false;
    if (identical(a, b)) return true;
    if (a.hash.isNotEmpty || b.hash.isNotEmpty) return a.hash == b.hash;
    return a.id == b.id;
  }

  void _pushCurrentMediaItem() {
    final song = _currentSong;
    if (song == null) return;
    final item = buildLyricMediaItem(
      song: song,
      lyricText: _lastLyricText,
      translationText: _lastTranslationText,
      romanizationText: _lastRomanizationText,
      fullLyricLrc: _lastFullLyricLrc,
      bluetoothLyricsTitleSync: _bluetoothLyricsTitleSync,
      positionMs: _lastPositionMs,
      durationMs: _lastDurationMs,
      playing: _lastPlaying,
      artUri: _systemMediaArt.artUriFor(song.coverUrl),
    );
    mediaItem.add(item);
    _logPublishedLyricMeta(song, item.extras ?? const <String, dynamic>{});
  }

  String? _lastLyricMetaLogSignature;

  void _logPublishedLyricMeta(Song song, Map<String, dynamic> extras) {
    final fullLrc = extras['full_lrc'] as String?;
    final hasLrc = fullLrc != null && fullLrc.isNotEmpty;
    if (!hasLrc && extras['lyric'] == null) return;
    final signature = '${song.hash}|$hasLrc';
    if (signature == _lastLyricMetaLogSignature) return;
    _lastLyricMetaLogSignature = signature;
    final plainLen = (extras['lyrics'] as String?)?.length ?? 0;
    debugPrint(
      '[LyricMeta] 系统歌词元数据下发: song="${song.title}" '
      'fullLrcLen=${fullLrc?.length ?? 0} plainLen=$plainLen '
      'pos=${extras['position']}ms playing=${extras['playing']} '
      'keys=[${extras.keys.join(',')}]',
    );
  }

  void _resetLyricSnapshot() {
    _lastLyricText = null;
    _lastTranslationText = null;
    _lastRomanizationText = null;
    _lastFullLyricLrc = null;
    _lastPositionMs = null;
    _lastDurationMs = null;
    _lastPlaying = null;
  }

  void updateLyricMetadata({
    String? lyricText,
    String? translationText,
    String? romanizationText,
    String? fullLyricLrc,
    int? positionMs,
    int? durationMs,
    bool? playing,
  }) {
    final song = _currentSong;
    if (song == null) return;
    _lastLyricText = lyricText;
    _lastTranslationText = translationText;
    _lastRomanizationText = romanizationText;
    _lastFullLyricLrc = fullLyricLrc;
    _lastPositionMs = positionMs;
    _lastDurationMs = durationMs;
    _lastPlaying = playing;
    _pushCurrentMediaItem();
  }

  @visibleForTesting
  static MediaItem buildLyricMediaItem({
    required Song song,
    String? lyricText,
    String? translationText,
    String? romanizationText,
    String? fullLyricLrc,
    bool bluetoothLyricsTitleSync = false,
    int? positionMs,
    int? durationMs,
    bool? playing,
    Uri? artUri,
  }) {
    return MediaItem(
      id: song.hash.isEmpty ? song.id : song.hash,
      album: song.albumName,
      title: buildLyricMediaTitle(
        song: song,
        lyricText: lyricText,
        bluetoothLyricsTitleSync: bluetoothLyricsTitleSync,
      ),
      artist: song.artist,
      duration: song.duration,

      artUri: artUri ?? systemArtUriFallback(song),
      extras: buildLyricMediaExtras(
        song: song,
        lyricText: lyricText,
        translationText: translationText,
        romanizationText: romanizationText,
        fullLyricLrc: fullLyricLrc,
        positionMs: positionMs,
        durationMs: durationMs,
        playing: playing,
      ),
    );
  }

  @visibleForTesting
  static String buildLyricMediaTitle({
    required Song song,
    String? lyricText,
    bool bluetoothLyricsTitleSync = false,
  }) {
    if (bluetoothLyricsTitleSync && lyricText != null && lyricText.isNotEmpty) {
      return lyricText;
    }
    return song.title;
  }

  @visibleForTesting
  static Map<String, dynamic> buildLyricMediaExtras({
    required Song song,
    String? lyricText,
    String? translationText,
    String? romanizationText,
    String? fullLyricLrc,
    int? positionMs,
    int? durationMs,
    bool? playing,
  }) {
    final line = _nonEmptyOrNull(lyricText);
    final translation = _nonEmptyOrNull(translationText);
    final romanization = _nonEmptyOrNull(romanizationText);
    final fullLrc = _nonEmptyOrNull(fullLyricLrc);
    final plainLyrics = LrcFormatter.toPlainText(fullLrc);
    final lyricInfoJson = buildLyricInfoJson(
      song: song,
      lyricText: line,
      translationText: translation,
      romanizationText: romanization,
      fullLyricLrc: fullLrc,
    );
    return <String, dynamic>{
      'hash': song.hash,
      'songId': song.id,

      'lyric': ?line,
      'currentLyric': ?line,
      'translationLyric': ?translation,
      'romanLyric': ?romanization,
      'full_lrc': ?fullLrc,
      'lyrics': ?plainLyrics,
      'org.akanework.lyricinfo.FULL_LYRICS': ?fullLrc,
      'org.akanework.lyricinfo.CURRENT_LYRIC': ?line,
      'position': ?positionMs,
      'duration': ?durationMs,
      'playing': ?playing,
      'lyricInfo': ?lyricInfoJson,
    };
  }

  static String? _nonEmptyOrNull(String? value) =>
      value == null || value.isEmpty ? null : value;

  @visibleForTesting
  static String? buildLyricInfoJson({
    required Song song,
    String? lyricText,
    String? translationText,
    String? romanizationText,
    String? fullLyricLrc,
  }) {
    final hasCurrentLine = lyricText != null && lyricText.isNotEmpty;
    final hasFullLrc = fullLyricLrc != null && fullLyricLrc.isNotEmpty;
    if (!hasCurrentLine && !hasFullLrc) return null;
    final map = <String, dynamic>{
      'songName': song.title,
      'artist': song.artist,
      if (song.albumName != null && song.albumName!.isNotEmpty)
        'album': song.albumName,
      'songId': song.id.isNotEmpty ? song.id : song.hash,
      if (translationText != null && translationText.isNotEmpty)
        'translation': translationText,
      if (romanizationText != null && romanizationText.isNotEmpty)
        'roma': romanizationText,

      'lyric': hasFullLrc ? fullLyricLrc : lyricText,
    };
    return jsonEncode(map);
  }

  @override
  Future<void> play({bool userInitiated = true}) async {
    if (userInitiated) _onPlay?.call();

    final restart = PlayerPlaybackLogic.shouldRestartTrackOnPlay(
      completed: audioPlayer.processingState == ProcessingState.completed,
      duration: audioPlayer.duration,
      position: audioPlayer.position,
    );
    if (restart) {
      debugPrint('[AudioHandler] 曲末收到播放指令 → pause+seek(0) 后重播本曲');
      try {
        if (audioPlayer.playing) {
          await audioPlayer.pause();
        }
        await audioPlayer.seek(Duration.zero);
      } catch (e) {
        debugPrint('[AudioHandler][ERROR] 曲末重播复位失败: $e');
      }
    }

    if (!kIsWeb && Platform.isIOS) {
      try {
        final session = await AudioSession.instance;
        await session.setActive(true);
      } catch (e) {
        debugPrint('[AudioHandler] iOS 音频会话激活失败: $e');
      }
    }
    await audioPlayer.play();
  }

  @override
  Future<void> pause({bool userInitiated = true}) async {
    if (userInitiated) _onPause?.call();
    await audioPlayer.pause();
  }

  @override
  Future<void> seek(Duration position) async {
    await audioPlayer.seek(position);
  }

  @override
  Future<void> skipToNext() async {
    await _onNext?.call();
  }

  @override
  Future<void> skipToPrevious() async {
    await _onPrevious?.call();
  }

  @override
  Future<void> stop() async {
    _onPause?.call();
    await audioPlayer.stop();
  }

  Future<void> close() async {
    await _playbackEventsSubscription?.cancel();
    _playbackEventsSubscription = null;
    await _proxy?.close(force: true);
    _proxy = null;

    _binding = null;
    await audioPlayer.dispose();
  }

  List<MediaItem> _buildSystemQueue(List<Song> songs, int focusIndex) {
    if (songs.isEmpty) {
      return const [];
    }
    final safeFocus = focusIndex.clamp(0, songs.length - 1);
    if (songs.length <= _maxSystemQueueSize) {
      return [
        for (var i = 0; i < songs.length; i++)
          _mediaItemFor(songs[i], includeArt: i == safeFocus),
      ];
    }

    final half = _maxSystemQueueSize ~/ 2;
    var start = safeFocus - half;
    var end = start + _maxSystemQueueSize;
    if (start < 0) {
      start = 0;
      end = _maxSystemQueueSize;
    } else if (end > songs.length) {
      end = songs.length;
      start = end - _maxSystemQueueSize;
    }
    _queueIndex = safeFocus - start;
    return [
      for (var i = start; i < end; i++)
        _mediaItemFor(songs[i], includeArt: i == safeFocus),
    ];
  }

  MediaItem _mediaItemFor(Song song, {bool includeArt = false}) {
    return MediaItem(
      id: song.hash.isEmpty ? song.id : song.hash,
      album: song.albumName,
      title: song.title,
      artist: song.artist,
      duration: song.duration,

      artUri: includeArt ? _systemMediaArt.artUriFor(song.coverUrl) : null,
      extras: {'hash': song.hash, 'songId': song.id},
    );
  }

  @visibleForTesting
  static Uri? systemArtUriFallback(Song song) {
    final coverUrl = song.coverUrl;
    if (coverUrl == null || LocalArtworkService.isArtworkUrl(coverUrl)) {
      return null;
    }
    return Uri.tryParse(coverUrl);
  }

  @visibleForTesting
  static List<int> legacyCompactActionIndices(List<MediaControl> controls) {
    final indices = <int>[];
    for (var i = 0; i < controls.length; i++) {
      switch (controls[i].action) {
        case MediaAction.skipToPrevious:
        case MediaAction.play:
        case MediaAction.pause:
        case MediaAction.skipToNext:
          indices.add(i);
        default:
          break;
      }
    }
    return indices.length > 3 ? indices.sublist(0, 3) : indices;
  }

  @visibleForTesting
  static List<MediaControl> buildNotificationControls({
    required bool playing,
    required bool customButtonsEnabled,
    NotificationActionBridge? actions,
  }) {
    final controls = <MediaControl>[];
    var used = NotificationSlotAction.none;
    if (customButtonsEnabled && actions != null) {
      used = _addSlotControl(controls, actions.leftAction(), actions);
    }
    controls
      ..add(MediaControl.skipToPrevious)
      ..add(playing ? MediaControl.pause : MediaControl.play)
      ..add(MediaControl.skipToNext);
    if (customButtonsEnabled && actions != null) {
      final right = actions.rightAction();
      if (right != used) _addSlotControl(controls, right, actions);
    }
    return controls;
  }

  static NotificationSlotAction _addSlotControl(
    List<MediaControl> controls,
    NotificationSlotAction action,
    NotificationActionBridge actions,
  ) {
    switch (action) {
      case NotificationSlotAction.like:
        if (!actions.canToggleLike()) return NotificationSlotAction.none;
        final liked = actions.isCurrentSongLiked();
        controls.add(
          MediaControl.custom(
            androidIcon: liked
                ? 'drawable/ic_notification_heart_filled'
                : 'drawable/ic_notification_heart_outline',
            label: liked ? '取消收藏' : '收藏',
            name: toggleLikeActionName,
          ),
        );
      case NotificationSlotAction.desktopLyrics:
        final lyricsOn = actions.desktopLyricsEnabled();
        controls.add(
          MediaControl.custom(
            androidIcon: lyricsOn
                ? 'drawable/ic_notification_lyrics_on'
                : 'drawable/ic_notification_lyrics_off',
            label: lyricsOn ? '关闭桌面歌词' : '桌面歌词',
            name: toggleDesktopLyricsActionName,
          ),
        );
      case NotificationSlotAction.playbackMode:
        final mode = actions.playbackMode();
        controls.add(
          MediaControl.custom(
            androidIcon: mode.androidIcon,
            label: mode.label,
            name: cyclePlaybackModeActionName,
          ),
        );
      case NotificationSlotAction.none:
        break;
    }
    return action;
  }

  String? _lastLoggedControlsSignature;

  PlaybackState _playbackStateForEvent(PlaybackEvent event) {
    List<MediaControl> controls;
    try {
      controls = buildNotificationControls(
        playing: audioPlayer.playing,
        customButtonsEnabled: _notificationActionsEnabled,
        actions: _notificationActions,
      );
    } catch (e, st) {
      debugPrint('[SYNOTIF][ERROR] 构建通知按钮异常，回退标准三键: $e\n$st');
      controls = [
        MediaControl.skipToPrevious,
        if (audioPlayer.playing) MediaControl.pause else MediaControl.play,
        MediaControl.skipToNext,
      ];
    }
    final signature = controls
        .map(
          (c) =>
              '${c.action.name}:${c.customAction?.name ?? ''}:${c.androidIcon}',
        )
        .join(' | ');
    if (signature != _lastLoggedControlsSignature) {
      _lastLoggedControlsSignature = signature;
      debugPrint(
        '[SYNOTIF] 通知按钮组合(${controls.length}键, '
        'playing=${audioPlayer.playing}, src={${_notificationSourceSnapshot()}}): '
        '$signature',
      );
    }
    return PlaybackState(
      controls: controls,
      systemActions: const {
        MediaAction.seek,
        MediaAction.seekBackward,
        MediaAction.seekForward,
      },

      androidCompactActionIndices: legacyCompactActionIndices(controls),
      processingState: const {
        ProcessingState.idle: AudioProcessingState.idle,
        ProcessingState.loading: AudioProcessingState.loading,
        ProcessingState.buffering: AudioProcessingState.buffering,
        ProcessingState.ready: AudioProcessingState.ready,
        ProcessingState.completed: AudioProcessingState.completed,
      }[audioPlayer.processingState]!,
      playing: audioPlayer.playing,
      updatePosition: audioPlayer.position,
      bufferedPosition: audioPlayer.bufferedPosition,
      speed: audioPlayer.speed,
      queueIndex: _queueIndex,
    );
  }
}
