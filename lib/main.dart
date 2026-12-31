import 'dart:async';
import 'dart:io';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:just_audio_media_kit/just_audio_media_kit.dart';
import 'package:local_notifier/local_notifier.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'config/app_config.dart';
import 'controllers/auth_controller.dart';
import 'controllers/download_controller.dart';
import 'controllers/player_controller.dart';
import 'controllers/local_music_controller.dart';
import 'controllers/theme_controller.dart';
import 'core/api_client_interface.dart';
import 'core/rust_api_client.dart';
import 'services/screen_corner_service.dart';
import 'services/app_log_service.dart';
import 'services/cache_service.dart';
import 'services/deep_link_service.dart';
import 'services/desktop_system_integration.dart';
import 'services/desktop_system_media.dart';
import 'services/device_info_service.dart';
import 'services/download_service.dart';
import 'services/global_hotkey_service.dart';
import 'services/image_disk_cache.dart';
import 'services/legacy_migration.dart';
import 'services/lyric_cache_service.dart';
import 'services/music_audio_handler.dart';
import 'services/music_api.dart';
import 'services/network_monitor.dart';
import 'services/notification_button_slots.dart';
import 'services/voice_search_service.dart';
import 'models/music_models.dart';
import 'ui/adaptive_layout.dart';
import 'ui/car_display_viewport.dart';
import 'ui/desktop/desktop_tray.dart';
import 'ui/desktop/desktop_window.dart';
import 'ui/desktop/lyrics_overlay_window.dart';
import 'ui/app_theme.dart';
import 'ui/m3/interaction.dart';
import 'ui/m3/m3_theme.dart';
import 'ui/cool/cool_theme.dart';
import 'ui/cool/cool_backdrop.dart';
import 'ui/cool/cool_glass_scope.dart';
import 'ui/theme/salt_tokens.dart';
import 'audio_source/manager/source_manager.dart';
import 'ui/m3/monet_scheme_controller.dart';
import 'ui/form_factor.dart';
import 'ui/global_shortcuts.dart';
import 'ui/keyboard_shortcuts.dart';
import 'ui/pages/app_shell.dart';
import 'ui/pages/login_page.dart';
import 'ui/widgets/app_background_image.dart';
import 'ui/widgets/song_action_sheets.dart' show likeFailureMessage;
import 'licenses/font_licenses.dart';
import 'ui/widgets/toast.dart';

Future<void> _migrateLegacyPrefs() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    const legacyTag =
        'shi'
        'yin';
    final oldKeys = prefs
        .getKeys()
        .where(
          (k) =>
              k.contains(legacyTag) ||
              k.contains(
                'Shi'
                'yin',
              ),
        )
        .toList();
    for (final key in oldKeys) {
      final next = key
          .replaceAll(legacyTag, 'coolquack')
          .replaceAll(
            'Shi'
                'yin',
            'CoolQuack',
          )
          .replaceAll(
            'SHI'
                'YIN',
            'COOLQUACK',
          );
      if (next == key || prefs.containsKey(next)) continue;
      final value = prefs.get(key);
      if (value is String) {
        await prefs.setString(next, value);
      } else if (value is bool) {
        await prefs.setBool(next, value);
      } else if (value is int) {
        await prefs.setInt(next, value);
      } else if (value is double) {
        await prefs.setDouble(next, value);
      } else if (value is List<String>) {
        await prefs.setStringList(next, value);
      }
    }
  } catch (_) {}
}

Future<void> main(List<String> args) async {
  if (isLyricsOverlayWindowArgs(args)) {
    await runLyricsOverlayWindow(args);
    return;
  }
  WidgetsFlutterBinding.ensureInitialized();
  await _migrateLegacyPrefs();
  registerFontLicenses();
  try {
    await LiquidGlassWidgets.initialize();
  } catch (_) {}

  final startupWatch = Stopwatch()..start();
  void logStartup(String stage) {
    debugPrint('[startup] $stage +${startupWatch.elapsedMilliseconds}ms');
  }

  unawaited(
    AppLogService.install().then((_) => AppLogService.instance.flush()),
  );

  PlatformDispatcher.instance.onError = (error, stack) {
    debugPrint('[KGGM][fatal] 未捕获异步异常: $error\n$stack');
    return true;
  };

  final cache = PaintingBinding.instance.imageCache;
  if (isDesktopFormFactor) {
    cache.maximumSize = AppConfig.desktopImageMemoryCacheMaxCount;
    cache.maximumSizeBytes = AppConfig.desktopImageMemoryCacheMaxBytes;
  } else {
    cache.maximumSize = AppConfig.imageMemoryCacheMaxCount;
    cache.maximumSizeBytes = AppConfig.imageMemoryCacheMaxBytes;
  }

  ImageDiskCache.instance.configure(
    isDesktopFormFactor
        ? AppConfig.desktopImageDiskCacheMaxBytes
        : AppConfig.imageDiskCacheMaxBytes,
  );

  LyricCacheService.instance.configure(AppConfig.lyricCacheMaxBytes);

  try {
    await LegacyMigration.run();
    logStartup('旧数据迁移');
    final client = await RustApiClient.getInstance();
    final api = MusicApi(client);
    logStartup('Rust 引擎');

    await DesktopWindow.ensureInitialized();
    final themeController = ThemeController();
    final detectWatch = Stopwatch()..start();
    await themeController.detectAutomotive(const DeviceInfoService());
    logStartup('车机检测 +${detectWatch.elapsedMilliseconds}ms');
    final themeWatch = Stopwatch()..start();
    await themeController.load();
    logStartup('主题读盘 +${themeWatch.elapsedMilliseconds}ms');

    unawaited(ShortcutController.instance.load());
    unawaited(GlobalShortcutController.instance.load());

    final channelConfig = resolvePlaybackNotificationChannel(
      isCarMode: themeController.carModeEnabled,
      isAutomotiveDevice: themeController.isAutomotiveDevice,
    );
    debugPrint(
      '[SYNOTIF] 通知渠道定向：channelId=${channelConfig.channelId} '
      'carModeEnabled=${themeController.carModeEnabled} '
      'isAutomotiveDevice=${themeController.isAutomotiveDevice}',
    );

    debugPrint(
      '[CAR] 车机模式启动判定：carMode=${themeController.carModeEnabled} '
      'explicit=${themeController.hasExplicitCarModeChoice} '
      'auto=${themeController.resolvedCarMode} '
      'automotive=${themeController.isAutomotiveDevice} '
      'pending=${themeController.automotiveDetectionPending}',
    );

    if (!kIsWeb && Platform.isWindows) {
      JustAudioMediaKit.bufferSize = 8 * 1024 * 1024;
    }

    if (!kIsWeb && (Platform.isLinux || Platform.isWindows)) {
      if (Platform.isWindows) JustAudioMediaKit.title = AppConfig.appName;
      JustAudioMediaKit.ensureInitialized();
    }

    registerDesktopSystemMediaPlatform();

    final audioWatch = Stopwatch()..start();
    final audioHandler = await AudioService.init(
      builder: () => MusicAudioHandler(
        enableNotificationActions:
            !(themeController.carModeEnabled ||
                themeController.isAutomotiveDevice),
      ),
      config: AudioServiceConfig(
        androidNotificationChannelId: channelConfig.channelId,
        androidNotificationChannelName: channelConfig.channelName,
        androidStopForegroundOnPause: false,

        artDownscaleWidth: 512,
        artDownscaleHeight: 512,
      ),
    );
    logStartup('音频服务 +${audioWatch.elapsedMilliseconds}ms');

    runApp(
      LiquidGlassWidgets.wrap(
        theme: coolGlassThemeData(),
        brightnessResolver: Theme.maybeBrightnessOf,
        respectSystemAccessibility: true,
        child: CoolQuackApp(
          client: client,
          api: api,
          audioHandler: audioHandler,
          themeController: themeController,
        ),
      ),
    );
    logStartup('主界面已提交');
    WidgetsBinding.instance.addPostFrameCallback((_) {
      logStartup('主界面首帧');
    });

    DesktopWindow.revealAfterFirstFrame();

    unawaited(themeController.recheckAutomotiveIfPending());
  } catch (error, stack) {
    logStartup('初始化失败');
    debugPrint('[KGGM][fatal] 启动初始化失败: $error\n$stack');

    await DesktopWindow.disableCloseInterception();
    _runStartupFailureApp(error);
  }
}

void _runStartupFailureApp(Object error) {
  runApp(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData.light(useMaterial3: true),
      darkTheme: ThemeData.dark(useMaterial3: true),
      home: Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.error_outline, size: 48),
                const SizedBox(height: 16),
                Text(
                  '${AppConfig.appName} 启动失败',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  '音频引擎初始化失败。可能是杀毒软件隔离了程序组件，'
                  '或安装文件不完整。请尝试重新安装；若反复出现，'
                  '请在杀毒软件中恢复并信任本程序的文件。',
                ),
                const SizedBox(height: 12),
                SelectableText(
                  error.toString(),
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  DesktopWindow.revealAfterFirstFrame();
}

/// import PlayerController（控制器反过来依赖 handler，双向 import 只会让

extension on PlaybackMode {
  NotificationPlayMode get forNotification => switch (this) {
    PlaybackMode.playlistLoop => NotificationPlayMode.playlistLoop,
    PlaybackMode.shuffle => NotificationPlayMode.shuffle,
    PlaybackMode.singleLoop => NotificationPlayMode.singleLoop,
  };
}

class CoolQuackApp extends StatefulWidget {
  const CoolQuackApp({
    super.key,
    required this.client,
    required this.api,
    required this.audioHandler,
    required this.themeController,
  });

  final ApiClientInterface client;
  final MusicApi api;
  final MusicAudioHandler audioHandler;
  final ThemeController themeController;

  @override
  State<CoolQuackApp> createState() => _CoolQuackAppState();
}

class _CoolQuackAppState extends State<CoolQuackApp>
    with WidgetsBindingObserver {
  late final ApiClientInterface _client;
  late final MusicApi _api;
  late final CacheService _cacheService;
  late final DownloadService _downloadService;
  late final DownloadController _downloads;
  late final AuthController _auth;
  late final PlayerController _player;
  late final ThemeController _theme;
  late final LocalMusicController _localMusic;

  bool _guestMode = false;

  final MonetSchemeController _monet = MonetSchemeController.instance;

  final InputModeController _inputMode = InputModeController();

  DeepLinkService? _deepLink;

  DesktopWindowTitleBinder? _windowTitleBinder;

  bool _lastNotifiedDesktopLyricsEnabled = false;

  String? _lastNotifiedSongHash;

  PlaybackMode? _lastNotifiedPlaybackMode;

  bool _loggedThemeBuild = false;

  void _onNotificationSlotsChanged() {
    final slots = NotificationButtonSlots.current.value;
    debugPrint(
      '[SYNOTIF] 通知栏按钮槽位变化，重广播播放状态：'
      'left=${slots.left.name} right=${slots.right.name}',
    );
    widget.audioHandler.refreshPlaybackControls();
  }

  ({String hash, bool liked, bool canLike})? _lastDesktopLyricsLikeState;

  void _syncDesktopLyricsLikeState() {
    if (_auth.isLoading) return;
    final song = _player.currentSong;
    final canLike =
        song != null &&
        song.hash.isNotEmpty &&
        _auth.isLoggedIn &&
        _auth.likedPlaylist != null &&
        song.source == SongSource.kugou;
    final liked = song != null && _auth.isLiked(song);
    final state = (hash: song?.hash ?? '', liked: liked, canLike: canLike);
    if (_lastDesktopLyricsLikeState == state) return;
    _lastDesktopLyricsLikeState = state;
    unawaited(
      _player.syncDesktopLyricsLikeState(
        liked: liked,
        canLike: canLike,
        songHash: state.hash,
      ),
    );
  }

  void _refreshNotificationButtons() {
    _syncDesktopLyricsLikeState();

    if (_auth.isLoading) return;
    final song = _player.currentSong;
    debugPrint(
      '[SYNOTIF] 收到 AuthController 变化，重广播播放状态：'
      'isLoggedIn=${_auth.isLoggedIn} hasSong=${song != null} '
      'canLike=${_auth.isLoggedIn && song != null} '
      'isLiked=${song != null && _auth.isLiked(song)}',
    );
    widget.audioHandler.refreshPlaybackControls();
  }

  String? _lastAccountUid;

  void _handleAuthIdentityChanged() {
    if (_guestMode && _auth.isLoggedIn) {
      _guestMode = false;
      if (mounted) setState(() {});
    }
    final uid = _auth.currentUserId;
    if (uid == _lastAccountUid) return;
    _lastAccountUid = uid;
    debugPrint('[KGGM][auth] 账号身份变化 → 退出私人 FM 会话：uid=$uid');
    _player.resetPersonalFmForAccountSwitch();
  }

  void _onPlayerChangedForNotificationButtons() {
    _syncDesktopLyricsLikeState();
    final enabled = _player.desktopLyricsEnabled;
    final songHash = _player.currentSong?.hash;
    final mode = _player.playbackMode;
    final lyricsFlipped = enabled != _lastNotifiedDesktopLyricsEnabled;
    final songChanged = songHash != _lastNotifiedSongHash;
    final modeChanged = mode != _lastNotifiedPlaybackMode;
    if (!lyricsFlipped && !songChanged && !modeChanged) return;
    _lastNotifiedDesktopLyricsEnabled = enabled;
    _lastNotifiedSongHash = songHash;
    _lastNotifiedPlaybackMode = mode;
    final song = _player.currentSong;
    debugPrint(
      '[SYNOTIF] 通知按钮刷新：lyricsFlipped=$lyricsFlipped '
      'songChanged=$songChanged modeChanged=$modeChanged mode=${mode.name} '
      'song=${song?.title} '
      'isLiked=${song != null && _auth.isLiked(song)} lyricsOn=$enabled',
    );
    widget.audioHandler.refreshPlaybackControls();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _client = widget.client;
    _api = widget.api;
    _cacheService = CacheService();
    _downloadService = DownloadService();
    _downloads = DownloadController(_downloadService, _api);
    _auth = AuthController(_api, _cacheService);
    _localMusic = LocalMusicController();
    _player = PlayerController(_api, widget.audioHandler)
      ..downloadController = _downloads
      ..cacheService = _cacheService
      ..localMusic = _localMusic
      ..vipClaim = _auth.vipClaim
      ..onDesktopLyricsToggleLike = (song) async {
        try {
          await _auth.toggleLike(song);
        } catch (e) {
          Toast.error(likeFailureMessage(e));
        }
      };

    if (!kIsWeb && Platform.isAndroid) {
      VoiceSearchService.instance.init(
        onQuery: (query) => unawaited(_player.voiceSearchPlay(query)),
      );
    }

    _downloads.playingPathProvider = () {
      final cur = _player.currentSong;
      if (cur == null) return null;
      return _downloads.localPathForAnyQuality(cur);
    };

    widget.audioHandler.attachNotificationActions(
      NotificationActionBridge(
        canToggleLike: () {
          final song = _player.currentSong;
          return _auth.isLoggedIn &&
              song != null &&
              song.source == SongSource.kugou &&
              _auth.likedPlaylist != null;
        },
        isCurrentSongLiked: () {
          final song = _player.currentSong;
          return song != null && _auth.isLiked(song);
        },
        onToggleLike: () async {
          final song = _player.currentSong;
          debugPrint(
            '[SYNOTIF] 通知红心被点：song=${song?.title} '
            'beforeLiked=${song != null && _auth.isLiked(song)}',
          );
          if (song != null) {
            try {
              await _auth.toggleLike(song);
            } catch (e) {
              debugPrint('[SYNOTIF] 通知红心失败（已回滚）: $e');
              Toast.error(likeFailureMessage(e));
            }
          }
          debugPrint(
            '[SYNOTIF] 通知红心处理结束：'
            'afterLiked=${song != null && _auth.isLiked(song)}',
          );
        },
        desktopLyricsEnabled: () => _player.desktopLyricsEnabled,
        onToggleDesktopLyrics: _player.toggleDesktopLyricsFromNotification,

        leftAction: () => NotificationButtonSlots.current.value.left,
        rightAction: () => NotificationButtonSlots.current.value.right,
        playbackMode: () => _player.playbackMode.forNotification,

        onCyclePlaybackMode: () async => _player.cyclePlaybackMode(),
      ),
    );
    _lastNotifiedDesktopLyricsEnabled = _player.desktopLyricsEnabled;
    _lastNotifiedSongHash = _player.currentSong?.hash;
    _lastNotifiedPlaybackMode = _player.playbackMode;
    _auth.addListener(_refreshNotificationButtons);

    _lastAccountUid = _auth.currentUserId;
    _auth.addListener(_handleAuthIdentityChanged);
    _player.addListener(_onPlayerChangedForNotificationButtons);
    NotificationButtonSlots.current.addListener(_onNotificationSlotsChanged);

    unawaited(NotificationButtonSlots.load());
    debugPrint(
      '[SYNOTIF] 通知按钮桥接已注入：auth.isLoggedIn='
      '${_auth.isLoggedIn} currentSong=${_player.currentSong?.title} '
      'desktopLyricsEnabled=${_player.desktopLyricsEnabled}',
    );
    unawaited(NetworkMonitor.instance.start());
    _theme = widget.themeController;

    unawaited(_monet.load());

    unawaited(SourceManager.instance.bootstrap());

    _theme.addListener(_syncManualSeedToMonet);
    _syncManualSeedToMonet();

    _theme.addListener(_syncWindowEraseBackground);
    _auth.restore();

    if (!kIsWeb && Platform.isAndroid) {
      final deepLink = DeepLinkService(onCommand: _handleDeepLinkCommand);
      _deepLink = deepLink;
      unawaited(deepLink.start());
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _downloads.initialize();
      unawaited(ScreenCornerService.instance.refresh());

      unawaited(ImageDiskCache.instance.prune());

      unawaited(LyricCacheService.instance.prune());
    });

    if (isDesktopFormFactor) {
      DesktopWindow.registerPreQuitFlusher(_player.flushPlaybackState);

      DesktopWindow.registerPreQuitFlusher(AppLogService.instance.flush);

      GlobalHotkeyService.instance = GlobalHotkeyService(
        controller: GlobalShortcutController.instance,
        registrar: const HotkeyManagerRegistrar(),
        onAction: _handleGlobalShortcutAction,
      );
      unawaited(() async {
        await GlobalShortcutController.instance.load();
        await GlobalHotkeyService.instance?.start();
      }());
      unawaited(DesktopTray.init(player: _player));

      unawaited(_initDesktopNotifications());
      _windowTitleBinder = DesktopWindowTitleBinder(
        titleOf: () => _player.currentSong?.title,
        artistOf: () => _player.currentSong?.artist,
      )..attach(_player);
    }
  }

  Future<void> _handleDeepLinkCommand(DeepLinkCommand command) async {
    switch (command) {
      case DeepLinkPlayCommand(:final query):
        final songs = await _api.searchSongs(query, pageSize: 10);
        if (songs.isEmpty) {
          debugPrint('[DeepLink] 搜索无结果，忽略：$query');
          return;
        }

        return _player.playSong(songs.first, queue: songs);
      case DeepLinkControlCommand(:final action):
        switch (action) {
          case DeepLinkControlAction.next:
            return _player.next();
          case DeepLinkControlAction.previous:
            return _player.previous();
          case DeepLinkControlAction.toggle:
            return _player.togglePlay();
          case DeepLinkControlAction.play:
            if (_player.isPlaying) return;
            return _player.togglePlay();
          case DeepLinkControlAction.pause:
            if (!_player.isPlaying) return;
            return _player.togglePlay();
        }
    }
  }

  Future<void> _initDesktopNotifications() async {
    try {
      await localNotifier.setup(appName: AppConfig.appName);
      _downloads.desktopNotifier = const LocalNotifierDownloadNotifier();
    } catch (error) {
      debugPrint('CoolQuackApp: local_notifier 初始化失败，下载通知降级: $error');
    }
  }

  void _handleGlobalShortcutAction(GlobalShortcutAction action) {
    switch (action) {
      case GlobalShortcutAction.playPause:
        unawaited(_player.togglePlay());
      case GlobalShortcutAction.previousTrack:
        unawaited(_player.previous());
      case GlobalShortcutAction.nextTrack:
        unawaited(_player.next());
      case GlobalShortcutAction.volumeUp:
        _player.setVolume((_player.volume + 0.05).clamp(0.0, 1.0));
      case GlobalShortcutAction.volumeDown:
        _player.setVolume((_player.volume - 0.05).clamp(0.0, 1.0));
    }
  }

  @override
  void dispose() {
    unawaited(GlobalHotkeyService.instance?.stop());

    unawaited(DesktopTray.dispose());

    _windowTitleBinder?.detach();

    widget.audioHandler.detachNotificationActions();

    VoiceSearchService.instance.dispose();

    _deepLink?.dispose();
    _auth.removeListener(_refreshNotificationButtons);
    _auth.removeListener(_handleAuthIdentityChanged);
    _player.removeListener(_onPlayerChangedForNotificationButtons);
    NotificationButtonSlots.current.removeListener(_onNotificationSlotsChanged);
    _theme.removeListener(_syncWindowEraseBackground);
    _theme.removeListener(_syncManualSeedToMonet);
    WidgetsBinding.instance.removeObserver(this);
    unawaited(NetworkMonitor.instance.stop());

    _auth.dispose();
    _player.dispose();
    _downloads.dispose();
    _localMusic.dispose();
    _downloadService.dispose();
    _client.close();
    super.dispose();
  }

  @override
  void didChangePlatformBrightness() {
    _syncWindowEraseBackground();
  }

  void _syncManualSeedToMonet() {
    _monet.setManualSeed(_theme.seedColor);
  }

  void _syncWindowEraseBackground() {
    final dark = switch (_theme.themeMode) {
      ThemeMode.dark => true,
      ThemeMode.light => false,
      ThemeMode.system =>
        WidgetsBinding.instance.platformDispatcher.platformBrightness ==
            Brightness.dark,
    };
    unawaited(
      DesktopWindow.syncEraseBackground(
        dark ? const Color(0xFF06070A) : Colors.white,
      ),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    switch (state) {
      case AppLifecycleState.resumed:
        _player.setAppForeground(true);

        final deepLink = _deepLink;
        if (deepLink != null) {
          unawaited(deepLink.requestInitialLink());
        }

        if (!kIsWeb && Platform.isAndroid) {
          unawaited(VoiceSearchService.instance.takePending());
        }

        unawaited(_theme.recheckAutomotiveIfPending());

      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
        break;
      case AppLifecycleState.paused:
        _player.setAppForeground(false);

        unawaited(_player.flushPlaybackState());

        if (PaintingBinding.instance.imageCache.currentSizeBytes > 24 << 20) {
          PaintingBinding.instance.imageCache.clear();
        }
      case AppLifecycleState.detached:
        if (_player.desktopLyricsEnabled) _player.setAppForeground(false);

        unawaited(AppLogService.instance.flush());
    }
  }

  @override
  Widget build(BuildContext context) {
    _theme.applyOrientations(AdaptiveLayout.isTablet(context));

    _syncWindowEraseBackground();
    return AnimatedBuilder(
      animation: Listenable.merge([_theme, _monet, _inputMode]),
      builder: (context, _) {
        final themeWatch = Stopwatch()..start();

        final google = _theme.googlePalette;
        final seed = _theme.seedColor;
        var lightScheme = google
            ? _monet.light
            : _vividScheme(seed, Brightness.light);
        var darkScheme = google
            ? _monet.dark
            : _vividScheme(seed, Brightness.dark);
        if (_theme.isCoolQuack) {
          if (!google) {
            lightScheme = _saltScheme(Brightness.light);
            darkScheme = _saltScheme(Brightness.dark);
          } else {
            lightScheme = _coolGlassScheme(lightScheme);
            darkScheme = _coolGlassScheme(darkScheme);
          }
        }

        final appFont = switch (_theme.appFont) {
          'system' => null,
          'hanyi' => const (
            family: 'HanyiWenHei85W',
            fallback: <String>['MiSans'],
          ),
          _ => const (family: 'Poppins', fallback: <String>['MiSans']),
        };

        final coolLight = coolThemeData(
          brightness: Brightness.light,
          fontFamily: appFont?.family,
          fontFamilyFallback: appFont?.fallback,
        );
        final coolDark = coolThemeData(
          brightness: Brightness.dark,
          fontFamily: appFont?.family,
          fontFamilyFallback: appFont?.fallback,
        );
        var lightTheme = _theme.isCoolQuack
            ? coolLight
            : M3Theme.build(
                lightScheme,
                desktop: isDesktopFormFactor,
                fontFamily: appFont?.family,
                fontFamilyFallback: appFont?.fallback,
              );
        var darkTheme = _theme.isCoolQuack
            ? coolDark
            : M3Theme.build(
                darkScheme,
                desktop: isDesktopFormFactor,
                fontFamily: appFont?.family,
                fontFamilyFallback: appFont?.fallback,
              );

        if (!_theme.isCoolQuack &&
            _theme.backgroundEnabled &&
            _theme.backgroundImagePath != null) {
          lightTheme = lightTheme.copyWith(
            scaffoldBackgroundColor: Colors.transparent,
            pageTransitionsTheme: appBackgroundPageTransitionsTheme,
          );
          darkTheme = darkTheme.copyWith(
            scaffoldBackgroundColor: Colors.transparent,
            pageTransitionsTheme: appBackgroundPageTransitionsTheme,
          );
        }
        if (!_loggedThemeBuild) {
          _loggedThemeBuild = true;
          debugPrint(
            '[startup] ThemeData 构建 +${themeWatch.elapsedMilliseconds}ms',
          );
        }
        return MaterialApp(
          scrollBehavior: const AppScrollBehavior(),
          title: AppConfig.appName,
          debugShowCheckedModeBanner: false,
          navigatorKey: Toast.navigatorKey,
          themeMode: _theme.themeMode,
          theme: lightTheme,
          darkTheme: darkTheme,
          builder: (context, child) {
            final routeChild = child!;
            child = InputModeTracker(
              controller: _inputMode,
              child: InputModeScope(notifier: _inputMode, child: routeChild),
            );
            if (_theme.isCoolQuack) {
              child = CoolBackdrop(child: child);
            } else if (_theme.backgroundEnabled &&
                _theme.backgroundImagePath != null) {
              child = AppBackgroundImage(child: child);
            }
            child = CqGlassScope(controller: _theme, child: child);

            final baseScale = MediaQuery.textScalerOf(context).scale(1.0);
            final textScaler = TextScaler.linear(baseScale * _theme.fontScale);

            Widget result = MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: textScaler),
              child: CarDisplayViewport.maybe(
                enabled: _theme.carModeEnabled,
                scale: _theme.carDisplayScale,
                marginTop: _theme.carMarginTop,
                marginBottom: _theme.carMarginBottom,
                child: _SystemUiOverlay(
                  child: AppShortcutScope(player: _player, child: child),
                ),
              ),
            );

            if (Platform.isWindows) {
              result = ExcludeSemantics(child: result);
            }
            return result;
          },
          home: AnimatedBuilder(
            animation: Listenable.merge([_auth, _theme]),
            builder: (context, _) {
              if (!_auth.isRestoring && !_auth.isLoggedIn) {
                if (_guestMode && _theme.isCoolQuack) {
                  return AppShell(
                    api: _api,
                    auth: _auth,
                    player: _player,
                    cache: _cacheService,
                    downloads: _downloads,
                    theme: _theme,
                    localMusic: _localMusic,
                    startupPage: _theme.startupPage,
                    guestMode: true,
                    onRequestLogin: () {
                      if (mounted) setState(() => _guestMode = false);
                    },
                  );
                }
                return LoginPage(
                  auth: _auth,
                  api: _api,
                  onSkipLogin: () {
                    if (mounted) setState(() => _guestMode = true);
                  },
                );
              }

              return AppShell(
                api: _api,
                auth: _auth,
                player: _player,
                cache: _cacheService,
                downloads: _downloads,
                theme: _theme,
                localMusic: _localMusic,
                startupPage: _theme.startupPage,
              );
            },
          ),
        );
      },
    );
  }
}

class _SystemUiOverlay extends StatelessWidget {
  const _SystemUiOverlay({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colorScheme = Theme.of(context).colorScheme;
    final overlayStyle = SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,

      statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
      systemNavigationBarColor: colorScheme.surface,
      systemNavigationBarIconBrightness: isDark
          ? Brightness.light
          : Brightness.dark,
      systemStatusBarContrastEnforced: false,
      systemNavigationBarContrastEnforced: false,
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayStyle,
      child: child,
    );
  }
}

ColorScheme _saltScheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final base = ColorScheme.fromSeed(
    seedColor: dark ? SaltTokens.darkHighlight : SaltTokens.lightHighlight,
    brightness: brightness,
  );
  return base.copyWith(
    primary: dark ? SaltTokens.darkHighlight : SaltTokens.lightHighlight,
    onPrimary: Colors.white,
    surface: dark ? SaltTokens.darkBackground : SaltTokens.lightBackground,
    onSurface: dark ? SaltTokens.darkText : SaltTokens.lightText,
    onSurfaceVariant: dark ? SaltTokens.darkSubText : SaltTokens.lightSubText,
    outline: dark ? SaltTokens.darkSubText : SaltTokens.lightSubText,
    outlineVariant: (dark ? SaltTokens.darkSubText : SaltTokens.lightSubText)
        .withValues(alpha: .15),
    surfaceContainerLowest: dark
        ? const Color(0xFF000000)
        : const Color(0xFFFFFFFF),
    surfaceContainerLow: dark
        ? SaltTokens.darkSubBackground
        : SaltTokens.lightSubBackground,
    surfaceContainer: dark
        ? SaltTokens.darkSubBackground
        : SaltTokens.lightSubBackground,
    surfaceContainerHigh: dark
        ? const Color(0x24FFFFFF)
        : const Color(0xB3FFFFFF),
    surfaceContainerHighest: dark
        ? const Color(0x30FFFFFF)
        : const Color(0xCCFFFFFF),
    primaryContainer:
        (dark ? SaltTokens.darkHighlight : SaltTokens.lightHighlight)
            .withValues(alpha: .16),
    onPrimaryContainer: dark ? SaltTokens.darkText : SaltTokens.lightText,
    secondaryContainer:
        (dark ? SaltTokens.darkHighlight : SaltTokens.lightHighlight)
            .withValues(alpha: .14),
    onSecondaryContainer: dark ? SaltTokens.darkText : SaltTokens.lightText,
    surfaceTint: Colors.transparent,
  );
}

ColorScheme _coolGlassScheme(ColorScheme s) {
  final isDark = s.brightness == Brightness.dark;
  final a = isDark ? .42 : .52;
  return s.copyWith(
    surfaceContainerLowest: s.surfaceContainerLowest.withValues(alpha: a + .10),
    surfaceContainerLow: s.surfaceContainerLow.withValues(alpha: a + .06),
    surfaceContainer: s.surfaceContainer.withValues(alpha: a),
    surfaceContainerHigh: s.surfaceContainerHigh.withValues(alpha: a - .04),
    surfaceContainerHighest: s.surfaceContainerHighest.withValues(
      alpha: a - .08,
    ),
    secondaryContainer: s.secondaryContainer.withValues(alpha: a + .02),
    tertiaryContainer: s.tertiaryContainer.withValues(alpha: a + .02),
  );
}

ColorScheme _vividScheme(Color seed, Brightness brightness) {
  final base = ColorScheme.fromSeed(seedColor: seed, brightness: brightness);
  final fg = brightness == Brightness.light ? Colors.white : Colors.black87;

  final primary = Color.lerp(seed, Colors.black, 0.16)!;
  return base.copyWith(
    primary: primary,
    onPrimary: fg,
    primaryContainer: Color.alphaBlend(
      primary.withValues(alpha: .18),
      base.surface,
    ),
    onPrimaryContainer: primary,
    secondary: primary,
    onSecondary: fg,
    tertiary: primary,
  );
}
