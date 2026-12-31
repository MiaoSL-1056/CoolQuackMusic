import 'dart:async';
import 'dart:convert';
import 'dart:ui' show PointerDeviceKind;

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MethodCall;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';

import '../../services/desktop_lyrics_service.dart';
import '../../services/windows_desktop_lyrics_bridge.dart';
import '../design_tokens.dart';
import 'lyrics_karaoke_line.dart';
import 'package:coolquack_music/ui/theme/squircle.dart';

WindowController? _overlayWindowController;

const Duration _kPersistDebounce = Duration(milliseconds: 500);

bool _overlayCloseInFlight = false;

Offset _overlayMenuNudge = Offset.zero;

Future<void> persistOverlayWindowPosition() async {
  try {
    final bounds = await windowManager.getBounds();

    final nudge = _overlayMenuNudge;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(
      WindowsDesktopLyricsBridge.windowBottomLeftPrefKey,
      bounds.left - nudge.dx,
    );
    await prefs.setDouble(
      WindowsDesktopLyricsBridge.windowBottomYPrefKey,
      bounds.bottom - nudge.dy,
    );
    await WindowsDesktopLyricsBridge.markOverlayPositionSemanticsCurrent(prefs);
  } on Exception {}
}

@visibleForTesting
void debugSetOverlayMenuNudge(Offset nudge) => _overlayMenuNudge = nudge;

bool isLyricsOverlayWindowArgs(List<String> args) {
  return args.length >= 2 && args.first == 'multi_window';
}

@pragma("vm:entry-point")
Future<void> runLyricsOverlayWindow(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();

  WindowController? windowController;
  try {
    if (args.length < 2) {
      return;
    }
    windowController = WindowController.fromWindowId(int.parse(args[1]));
  } catch (e) {
    debugPrint('[桌面歌词悬浮窗] 解析窗口ID失败: $e');
    return;
  }
  _overlayWindowController = windowController;
  final shownController = windowController;

  _overlayPassthroughScheduler = OverlayPassthroughScheduler(
    onApply: applyDesktopLyricsPassthrough,
  );

  var settings = const DesktopLyricsSettings();
  var current = '';
  var next = '';
  var isPlaying = false;
  var progress = 0.0;
  var activeOnBottom = false;

  var liked = false;
  var canLike = false;
  var likeSongHash = '';

  var visibleAreas = const <Rect>[];
  if (args.length > 2 && args[2].isNotEmpty) {
    try {
      final initialArgs = jsonDecode(args[2]) as Map<String, dynamic>;
      settings = DesktopLyricsSettings.fromMap(
        (initialArgs['settings'] as Map?)?.cast<String, dynamic>() ??
            const <String, dynamic>{},
      );
      current = initialArgs['current'] as String? ?? '';
      next = initialArgs['next'] as String? ?? '';
      isPlaying = initialArgs['isPlaying'] as bool? ?? false;
      progress = (initialArgs['progress'] as num?)?.toDouble() ?? 0.0;
      activeOnBottom = initialArgs['activeOnBottom'] as bool? ?? false;
      liked = initialArgs['liked'] as bool? ?? false;
      canLike = initialArgs['canLike'] as bool? ?? false;
      likeSongHash = initialArgs['songHash'] as String? ?? '';
      visibleAreas = WindowsDesktopLyricsBridge.decodeVisibleAreas(
        initialArgs['visibleAreas'],
      );
    } catch (e) {
      debugPrint('[桌面歌词悬浮窗] 解析初始参数失败，使用默认值: $e');
    }
  }

  try {
    await windowManager.ensureInitialized();
  } catch (e) {
    debugPrint('[桌面歌词悬浮窗] ensureInitialized 失败: $e');
  }
  try {
    await windowManager.setTitleBarStyle(TitleBarStyle.hidden);
  } catch (e) {
    debugPrint('[桌面歌词悬浮窗] setTitleBarStyle 失败: $e');
  }
  try {
    await windowManager.setAsFrameless();
  } catch (e) {
    debugPrint('[桌面歌词悬浮窗] setAsFrameless 失败: $e');
  }
  try {
    await windowManager.setHasShadow(false);
  } catch (e) {
    debugPrint('[桌面歌词悬浮窗] setHasShadow 失败: $e');
  }
  try {
    await windowManager.setBackgroundColor(Colors.transparent);
  } catch (e) {
    debugPrint('[桌面歌词悬浮窗] setBackgroundColor 失败: $e');
  }
  try {
    await windowManager.setAlwaysOnTop(true);
  } catch (e) {
    debugPrint('[桌面歌词悬浮窗] setAlwaysOnTop 失败: $e');
  }

  try {
    await windowManager.setPreventClose(true);
  } catch (e) {
    debugPrint('[桌面歌词悬浮窗] setPreventClose 失败: $e');
  }

  try {
    await windowManager.setSkipTaskbar(true);
  } catch (e) {
    debugPrint('[桌面歌词悬浮窗] setSkipTaskbar 失败: $e');
  }
  try {
    await windowManager.setTitle('桌面歌词');
  } catch (e) {
    debugPrint('[桌面歌词悬浮窗] setTitle 失败: $e');
  }
  try {
    await windowManager.setSize(
      const Size(
        WindowsDesktopLyricsBridge.overlayWidth,
        WindowsDesktopLyricsBridge.overlayFixedWindowHeight,
      ),
    );
  } catch (e) {
    debugPrint('[桌面歌词悬浮窗] setSize 失败: $e');
  }

  schedulePassthroughAfterShown(settings);

  try {
    final prefs = await SharedPreferences.getInstance();
    final left = prefs.getDouble(
      WindowsDesktopLyricsBridge.windowBottomLeftPrefKey,
    );
    final bottom = prefs.getDouble(
      WindowsDesktopLyricsBridge.windowBottomYPrefKey,
    );
    if (left != null && bottom != null) {
      await windowManager.setPosition(
        Offset(
          left,
          bottom - WindowsDesktopLyricsBridge.overlayFixedWindowHeight,
        ),
      );
    }
  } catch (e) {
    debugPrint('[桌面歌词悬浮窗] 恢复窗口位置失败: $e');
  }

  final model = _OverlayModel(
    settings: settings,
    current: current,
    next: next,
    isPlaying: isPlaying,
    progress: progress,
    activeOnBottom: activeOnBottom,
    liked: liked,
    canLike: canLike,
    likeSongHash: likeSongHash,
    visibleAreas: visibleAreas,
  );

  try {
    DesktopMultiWindow.setMethodHandler((
      MethodCall call,
      int fromWindowId,
    ) async {
      switch (call.method) {
        case 'updateLyric':
          final message = (call.arguments as Map?)?.cast<String, dynamic>();
          if (message != null) {
            model
              ..current = message['current'] as String? ?? model.current
              ..next = message['next'] as String? ?? model.next
              ..isPlaying = message['isPlaying'] as bool? ?? model.isPlaying
              ..activeOnBottom = message['activeOnBottom'] as bool? ?? false
              ..progress = 0.0;
          }
        case 'updatePlayState':
          final message = (call.arguments as Map?)?.cast<String, dynamic>();
          if (message != null) {
            model.isPlaying = message['isPlaying'] as bool? ?? model.isPlaying;
          }
        case 'updateProgress':
          final message = (call.arguments as Map?)?.cast<String, dynamic>();
          if (message != null) {
            model.progress = (message['progress'] as num?)?.toDouble() ?? 0.0;
            model.isPlaying = message['isPlaying'] as bool? ?? model.isPlaying;
          }
        case 'updateSettings':
          final message = (call.arguments as Map?)?.cast<String, dynamic>();
          if (message != null) {
            model.settings = DesktopLyricsSettings.fromMap(message);

            await schedulePassthroughAfterShown(model.settings);
          }
        case 'updateLikeState':
          final message = (call.arguments as Map?)?.cast<String, dynamic>();
          if (message != null) {
            model
              ..liked = message['liked'] as bool? ?? false
              ..canLike = message['canLike'] as bool? ?? false
              ..likeSongHash = message['songHash'] as String? ?? '';
          }
      }
      return null;
    });
  } catch (e) {
    debugPrint('[桌面歌词悬浮窗] 注册消息处理失败: $e');
  }

  try {
    await DesktopMultiWindow.invokeMethod(0, 'overlayReady');
  } catch (e) {
    debugPrint('[桌面歌词悬浮窗] overlayReady 上报失败: $e');
  }

  final flutterOnError = FlutterError.onError;
  FlutterError.onError = (details) {
    debugPrint(
      '[桌面歌词悬浮窗] FlutterError: ${details.exception}\n${details.stack}',
    );
    flutterOnError?.call(details);
  };
  WidgetsBinding.instance.platformDispatcher.onError = (error, stack) {
    debugPrint('[桌面歌词悬浮窗] 未捕获异步异常: $error\n$stack');
    return true;
  };
  runApp(_LyricsOverlayApp(model: model));

  WidgetsBinding.instance.addPostFrameCallback((_) async {
    try {
      await shownController.show();

      _overlayPassthroughScheduler?.markShown();
      await _overlayPassthroughScheduler?.flushPending();

      try {
        await windowManager.setSkipTaskbar(true);
      } catch (_) {}
    } catch (e) {
      debugPrint('[桌面歌词悬浮窗] show 失败: $e');
    }
  });
}

Future<void> applyDesktopLyricsPassthrough(
  DesktopLyricsSettings settings,
) async {
  if (!settings.locked) {
    return;
  }
  try {
    await windowManager.setIgnoreMouseEvents(true);
  } on Exception {}
}

class OverlayPassthroughScheduler {
  OverlayPassthroughScheduler({required this.onApply});

  final Future<void> Function(DesktopLyricsSettings settings) onApply;

  bool _shown = false;
  DesktopLyricsSettings? _pending;

  void markShown() {
    _shown = true;
  }

  Future<void> apply(DesktopLyricsSettings settings) async {
    if (!_shown) {
      _pending = settings;
      return;
    }
    _pending = null;
    await onApply(settings);
  }

  Future<void> flushPending() async {
    final pending = _pending;
    _pending = null;
    if (pending != null) {
      await onApply(pending);
    }
  }
}

OverlayPassthroughScheduler? _overlayPassthroughScheduler;

Future<void> schedulePassthroughAfterShown(
  DesktopLyricsSettings settings,
) async {
  await _overlayPassthroughScheduler?.apply(settings);
}

Future<void> closeLyricsOverlayWindow() async {
  if (_overlayCloseInFlight) return;
  _overlayCloseInFlight = true;

  await persistOverlayWindowPosition();
  try {
    await DesktopMultiWindow.invokeMethod(0, 'windowClosed');
  } on Exception {}

  try {
    await windowManager.setPreventClose(false);
  } on Exception {}
  final controller = _overlayWindowController;
  if (controller != null) {
    await controller.close();
  }
}

class _OverlayModel extends ChangeNotifier {
  _OverlayModel({
    required DesktopLyricsSettings settings,
    required String current,
    required String next,
    required bool isPlaying,
    double progress = 0.0,
    bool activeOnBottom = false,
    bool liked = false,
    bool canLike = false,
    String likeSongHash = '',
    List<Rect> visibleAreas = const <Rect>[],
  }) : _settings = settings,
       _current = current,
       _next = next,
       _isPlaying = isPlaying,
       _progress = progress,
       _activeOnBottom = activeOnBottom,
       _liked = liked,
       _canLike = canLike,
       _likeSongHash = likeSongHash,
       visibleAreas = List<Rect>.unmodifiable(visibleAreas);

  DesktopLyricsSettings _settings;
  String _current;
  String _next;
  bool _isPlaying;
  double _progress;
  bool _activeOnBottom;
  bool _liked;
  bool _canLike;
  String _likeSongHash;

  final List<Rect> visibleAreas;

  DesktopLyricsSettings get settings => _settings;
  String get current => _current;
  String get next => _next;
  bool get isPlaying => _isPlaying;
  double get progress => _progress;

  bool get activeOnBottom => _activeOnBottom;

  bool get liked => _liked;

  bool get canLike => _canLike;

  String get likeSongHash => _likeSongHash;

  set settings(DesktopLyricsSettings value) {
    if (_settings == value) return;
    _settings = value;
    notifyListeners();
  }

  set current(String value) {
    if (_current == value) return;
    _current = value;
    notifyListeners();
  }

  set next(String value) {
    if (_next == value) return;
    _next = value;
    notifyListeners();
  }

  set isPlaying(bool value) {
    if (_isPlaying == value) return;
    _isPlaying = value;
    notifyListeners();
  }

  set progress(double value) {
    if (_progress == value) return;
    _progress = value;
    notifyListeners();
  }

  set activeOnBottom(bool value) {
    if (_activeOnBottom == value) return;
    _activeOnBottom = value;
    notifyListeners();
  }

  set liked(bool value) {
    if (_liked == value) return;
    _liked = value;
    notifyListeners();
  }

  set canLike(bool value) {
    if (_canLike == value) return;
    _canLike = value;
    notifyListeners();
  }

  set likeSongHash(String value) {
    if (_likeSongHash == value) return;
    _likeSongHash = value;
    notifyListeners();
  }
}

class _LyricsOverlayApp extends StatelessWidget {
  const _LyricsOverlayApp({required this.model});

  final _OverlayModel model;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        home: _LyricsOverlayHome(model: model),
      ),
    );
  }
}

class _LyricsOverlayHome extends StatefulWidget {
  const _LyricsOverlayHome({required this.model});

  final _OverlayModel model;

  @override
  State<_LyricsOverlayHome> createState() => _LyricsOverlayHomeState();
}

class _LyricsOverlayHomeState extends State<_LyricsOverlayHome>
    with WindowListener {
  Timer? _persistDebounce;

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
  }

  @override
  void dispose() {
    _persistDebounce?.cancel();
    unawaited(persistOverlayWindowPosition());
    windowManager.removeListener(this);
    super.dispose();
  }

  @override
  void onWindowMoved() {
    _persistDebounce?.cancel();
    _persistDebounce = Timer(_kPersistDebounce, () {
      unawaited(persistOverlayWindowPosition());
    });
  }

  @override
  void onWindowClose() {
    unawaited(closeLyricsOverlayWindow());
  }

  Future<void> _controlPlayback(String action) async {
    try {
      await DesktopMultiWindow.invokeMethod(0, 'controlPlayback', action);
    } catch (e) {
      debugPrint('[桌面歌词悬浮窗] 发送播控指令 $action 失败: $e');
    }
  }

  Future<void> _setLocked(bool locked) async {
    try {
      await DesktopMultiWindow.invokeMethod(0, 'setLyricsLocked', locked);
    } catch (e) {
      debugPrint('[桌面歌词悬浮窗] 上报锁定状态 locked=$locked 失败: $e');
    }
  }

  Future<void> _updateSettings(DesktopLyricsSettings settings) async {
    widget.model.settings = settings;
    try {
      await DesktopMultiWindow.invokeMethod(
        0,
        'updateOverlaySettings',
        settings.toMap(),
      );
    } catch (e) {
      debugPrint('updateOverlaySettings failed: $e');
    }
  }

  Future<void> _openDetailedSettings() async {
    try {
      await DesktopMultiWindow.invokeMethod(0, 'openLyricsSettings');
    } catch (e) {
      debugPrint('openLyricsSettings failed: $e');
    }
  }

  Future<void> _toggleLike() async {
    final songHash = widget.model.likeSongHash;
    if (songHash.isEmpty) return;
    try {
      await DesktopMultiWindow.invokeMethod(0, 'toggleLike', songHash);
    } catch (e) {
      debugPrint('[桌面歌词悬浮窗] 发送收藏指令失败: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.model,
      builder: (context, _) {
        final model = widget.model;
        return DesktopLyricsOverlayContent(
          settings: model.settings,
          current: model.current,
          next: model.next,
          isPlaying: model.isPlaying,
          progress: model.progress,
          activeOnBottom: model.activeOnBottom,
          isLiked: model.liked,
          canLike: model.canLike,
          onToggleLike: () => unawaited(_toggleLike()),
          visibleAreas: model.visibleAreas,
          onControlPlayback: (action) => unawaited(_controlPlayback(action)),
          onToggleLock: (locked) => unawaited(_setLocked(locked)),
          onClose: () => unawaited(closeLyricsOverlayWindow()),
          onUpdateSettings: (settings) => unawaited(_updateSettings(settings)),
          onOpenDetailedSettings: () => unawaited(_openDetailedSettings()),
        );
      },
    );
  }
}

class DesktopLyricsOverlayContent extends StatelessWidget {
  const DesktopLyricsOverlayContent({
    super.key,
    required this.settings,
    required this.current,
    required this.next,
    required this.isPlaying,
    this.progress = 0.0,
    this.activeOnBottom = false,
    this.isLiked = false,
    this.canLike = false,
    this.onToggleLike,
    required this.onControlPlayback,
    required this.onToggleLock,
    required this.onClose,
    this.onUpdateSettings,
    this.onOpenDetailedSettings,
    this.visibleAreas = const <Rect>[],
    this.cursorPositionProvider,
    this.windowPositionProvider,
    this.windowPositionSetter,
    this.ignoreMouseEventsSetter,
    this.appFocusedProvider,
    this.mouseCapturedProvider,
  });

  final DesktopLyricsSettings settings;
  final String current;
  final String next;
  final bool isPlaying;
  final double progress;

  final bool activeOnBottom;

  final bool isLiked;

  final bool canLike;

  final VoidCallback? onToggleLike;

  final ValueChanged<String> onControlPlayback;

  final ValueChanged<bool> onToggleLock;
  final VoidCallback onClose;
  final ValueChanged<DesktopLyricsSettings>? onUpdateSettings;
  final VoidCallback? onOpenDetailedSettings;

  final List<Rect> visibleAreas;
  final Future<Offset?> Function()? cursorPositionProvider;
  final Future<Offset?> Function()? windowPositionProvider;

  final Future<void> Function(Offset position)? windowPositionSetter;
  final Future<void> Function(bool ignore)? ignoreMouseEventsSetter;
  final Future<bool> Function()? appFocusedProvider;

  final Future<bool> Function()? mouseCapturedProvider;

  @override
  Widget build(BuildContext context) {
    final Widget child = settings.locked
        ? _LockedLyricsBody(
            settings: settings,
            current: current,
            next: next,
            progress: progress,
            activeOnBottom: activeOnBottom,
            onToggleLock: onToggleLock,
            cursorPositionProvider: cursorPositionProvider,
            windowPositionProvider: windowPositionProvider,
            ignoreMouseEventsSetter: ignoreMouseEventsSetter,
          )
        : _HoverableOverlay(
            settings: settings,
            current: current,
            next: next,
            isPlaying: isPlaying,
            progress: progress,
            activeOnBottom: activeOnBottom,
            isLiked: isLiked,
            canLike: canLike,
            onToggleLike: onToggleLike,
            onControlPlayback: onControlPlayback,
            onToggleLock: onToggleLock,
            onClose: onClose,
            onUpdateSettings: onUpdateSettings,
            onOpenDetailedSettings: onOpenDetailedSettings,
            visibleAreas: visibleAreas,
            cursorPositionProvider: cursorPositionProvider,
            windowPositionProvider: windowPositionProvider,
            windowPositionSetter: windowPositionSetter,
            ignoreMouseEventsSetter: ignoreMouseEventsSetter,
            appFocusedProvider: appFocusedProvider,
            mouseCapturedProvider: mouseCapturedProvider,
          );
    return Material(type: MaterialType.transparency, child: child);
  }
}

@visibleForTesting
class LockedLyricsBody extends StatefulWidget {
  const LockedLyricsBody({
    super.key,
    required this.settings,
    required this.current,
    required this.next,
    this.progress = 0.0,
    this.activeOnBottom = false,
    required this.onToggleLock,
    this.cursorPositionProvider,
    this.windowPositionProvider,
    this.ignoreMouseEventsSetter,
  });

  final DesktopLyricsSettings settings;
  final String current;
  final String next;
  final double progress;
  final bool activeOnBottom;
  final ValueChanged<bool> onToggleLock;
  final Future<Offset?> Function()? cursorPositionProvider;
  final Future<Offset?> Function()? windowPositionProvider;
  final Future<void> Function(bool ignore)? ignoreMouseEventsSetter;

  @override
  State<LockedLyricsBody> createState() => _LockedLyricsBodyState();
}

typedef _LockedLyricsBody = LockedLyricsBody;

class _LockedLyricsBodyState extends State<LockedLyricsBody> {
  bool _isHoveringWindow = false;
  bool _isHoveringPill = false;
  bool _polling = false;
  Timer? _pollTimer;
  int _pollTickCount = 0;
  Offset? _cachedWindowPos;

  @override
  void initState() {
    super.initState();
    _pollTimer = Timer.periodic(const Duration(milliseconds: 80), (_) {
      _pollCursor();
    });
  }

  @override
  void didUpdateWidget(covariant LockedLyricsBody oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.settings != widget.settings) {
      _isHoveringWindow = false;
      _isHoveringPill = false;
      _cachedWindowPos = null;
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  Future<void> _setIgnoreMouseEvents(bool ignore) async {
    try {
      if (widget.ignoreMouseEventsSetter != null) {
        await widget.ignoreMouseEventsSetter!(ignore);
      } else {
        await windowManager.setIgnoreMouseEvents(ignore);
      }
    } catch (_) {}
  }

  Future<void> _pollCursor() async {
    if (_polling) return;
    _polling = true;
    try {
      Offset? cursorPos;
      try {
        cursorPos = widget.cursorPositionProvider != null
            ? await widget.cursorPositionProvider!()
            : await windowManager.getCursorScreenPoint();
      } catch (_) {}

      _pollTickCount++;
      if (_cachedWindowPos == null || _pollTickCount % 12 == 0) {
        try {
          _cachedWindowPos = widget.windowPositionProvider != null
              ? await widget.windowPositionProvider!()
              : await windowManager.getPosition();
        } catch (_) {}
      }
      final windowPos = _cachedWindowPos;

      if (!mounted || cursorPos == null || windowPos == null) return;

      final cardBandHeight = WindowsDesktopLyricsBridge.overlayHeightFor(
        widget.settings,
      );
      final cardBandTop =
          windowPos.dy +
          WindowsDesktopLyricsBridge.overlayFixedWindowHeight -
          cardBandHeight;
      final winRect = Rect.fromLTWH(
        windowPos.dx,
        cardBandTop,
        WindowsDesktopLyricsBridge.overlayWidth,
        cardBandHeight,
      );
      const pillWidth = 84.0;
      const pillHeight = 24.0;
      final pillLeft =
          windowPos.dx +
          (WindowsDesktopLyricsBridge.overlayWidth - pillWidth) / 2;
      final pillTop = cardBandTop + 2.0;
      final pillRect = Rect.fromLTWH(pillLeft, pillTop, pillWidth, pillHeight);

      if (winRect.contains(cursorPos)) {
        var stateChanged = false;
        if (!_isHoveringWindow) {
          _isHoveringWindow = true;
          stateChanged = true;
        }
        if (pillRect.contains(cursorPos)) {
          if (!_isHoveringPill) {
            _isHoveringPill = true;
            stateChanged = true;
            await _setIgnoreMouseEvents(false);
          }
        } else {
          if (_isHoveringPill) {
            _isHoveringPill = false;
            stateChanged = true;
            await _setIgnoreMouseEvents(true);
          }
        }
        if (!mounted) return;
        if (stateChanged) {
          setState(() {});
        }
      } else {
        if (_isHoveringWindow || _isHoveringPill) {
          _isHoveringWindow = false;
          _isHoveringPill = false;
          await _setIgnoreMouseEvents(true);
          if (!mounted) return;
          setState(() {});
        }
      }
    } finally {
      _polling = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = widget.settings;
    return SizedBox(
      width: WindowsDesktopLyricsBridge.overlayWidth,

      height: WindowsDesktopLyricsBridge.overlayFixedWindowHeight,
      child: Stack(
        children: [
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: WindowsDesktopLyricsBridge.overlayHeightFor(settings),
            child: buildOverlayLyricsBody(
              settings: settings,
              current: widget.current,
              next: widget.next,
              progress: widget.progress,
              activeOnBottom: widget.activeOnBottom,
            ),
          ),

          Positioned(
            left: 0,
            right: 0,
            bottom: WindowsDesktopLyricsBridge.overlayLyricsHeightFor(settings),
            height: WindowsDesktopLyricsBridge.lyricsTopInset,
            child: Align(
              alignment: Alignment.topCenter,
              child: Padding(
                padding: const EdgeInsets.only(top: 2.0),
                child: AnimatedOpacity(
                  opacity: _isHoveringWindow ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 180),
                  child: IgnorePointer(
                    ignoring: !_isHoveringWindow,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => widget.onToggleLock(false),
                      child: MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: Container(
                          width: 84.0,
                          height: 24.0,
                          decoration: CqSquircleDecoration(
                            color: const Color(0xCC333333),
                            borderRadius: BorderRadius.circular(12.0),
                            border: Border.all(
                              color: Colors.white.withValues(
                                alpha: _isHoveringPill ? 0.35 : 0.15,
                              ),
                              width: 0.5,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.lock_rounded,
                                size: 13.0,
                                color: Colors.white,
                              ),
                              SizedBox(width: 4.0),
                              Text(
                                '解锁',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 12.0,
                                  fontWeight: FontWeight.w500,
                                  decoration: TextDecoration.none,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

@visibleForTesting
typedef HoverableOverlay = _HoverableOverlay;

class _HoverableOverlay extends StatefulWidget {
  const _HoverableOverlay({
    required this.settings,
    required this.current,
    required this.next,
    required this.isPlaying,
    this.progress = 0.0,
    this.activeOnBottom = false,
    this.isLiked = false,
    this.canLike = false,
    this.onToggleLike,
    required this.onControlPlayback,
    required this.onToggleLock,
    required this.onClose,
    this.onUpdateSettings,
    this.onOpenDetailedSettings,
    this.visibleAreas = const <Rect>[],
    this.cursorPositionProvider,
    this.windowPositionProvider,
    this.windowPositionSetter,
    this.ignoreMouseEventsSetter,
    this.appFocusedProvider,
    this.mouseCapturedProvider,
  });

  final DesktopLyricsSettings settings;
  final String current;
  final String next;
  final bool isPlaying;
  final double progress;
  final bool activeOnBottom;

  final bool isLiked;

  final bool canLike;

  final VoidCallback? onToggleLike;

  final ValueChanged<String> onControlPlayback;
  final ValueChanged<bool> onToggleLock;
  final VoidCallback onClose;
  final ValueChanged<DesktopLyricsSettings>? onUpdateSettings;
  final VoidCallback? onOpenDetailedSettings;

  final List<Rect> visibleAreas;

  final Future<Offset?> Function()? cursorPositionProvider;

  final Future<Offset?> Function()? windowPositionProvider;

  final Future<void> Function(Offset position)? windowPositionSetter;

  final Future<void> Function(bool ignore)? ignoreMouseEventsSetter;

  final Future<bool> Function()? appFocusedProvider;

  final Future<bool> Function()? mouseCapturedProvider;

  @override
  State<_HoverableOverlay> createState() => _HoverableOverlayState();
}

class _HoverableOverlayState extends State<_HoverableOverlay>
    with WindowListener {
  bool _hovering = false;

  bool _showSettingsMenu = false;

  bool _windowInteractive = false;

  bool _polling = false;
  Timer? _pollTimer;

  bool _menuSawFocus = false;
  Timer? _menuFocusTimer;
  Timer? _mouseOutCloseTimer;

  static const Duration _kPollInterval = Duration(milliseconds: 80);

  static const Duration _kMenuMouseOutCloseDelay = Duration(milliseconds: 800);

  static const Duration _kMenuTransition = Duration(milliseconds: 160);

  bool _dragArmed = false;

  bool _dragging = false;

  PointerDeviceKind? _dragPointerKind;

  Timer? _dragCaptureTimer;

  bool _dragCaptureSeenHeld = false;

  static const Duration _kDragCaptureCheckInterval = Duration(
    milliseconds: 400,
  );

  Offset? _dragGrabOffset;

  Future<void>? _lastDragWrite;

  bool _dragTickInFlight = false;
  bool _dragTickPending = false;

  double? _dragDevicePixelRatio;

  int _menuNudgeGeneration = 0;

  Future<void> _menuNudgeQueue = Future.value();

  Future<void> _enqueueMenuAction(Future<void> Function() action) {
    final next = _menuNudgeQueue
        .then((_) => action())
        .catchError((Object _) {});
    _menuNudgeQueue = next;
    return next;
  }

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);

    _pollTimer = Timer.periodic(_kPollInterval, (_) {
      unawaited(_pollCursor());
    });
  }

  @override
  void onWindowBlur() {
    _handleDragEnd();
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    _stopMenuDismissWatch();
    _pollTimer?.cancel();
    _stopDragCaptureGuard();
    _releaseMenuNudgeOnDispose();
    super.dispose();
  }

  void _releaseMenuNudgeOnDispose() {
    final nudge = _overlayMenuNudge;
    if (nudge == Offset.zero) return;
    _overlayMenuNudge = Offset.zero;
    unawaited(_restoreWindowAfterNudge(nudge));
  }

  Future<void> _restoreWindowAfterNudge(Offset nudge) async {
    final position = await _getWindowPosition();
    if (position == null) return;
    await _setWindowPosition(position - nudge);
  }

  Future<Offset?> _getCursorPosition() async {
    try {
      final provider = widget.cursorPositionProvider;
      if (provider != null) return await provider();
      return await windowManager.getCursorScreenPoint();
    } on Exception {
      return null;
    }
  }

  Future<Offset?> _getWindowPosition() async {
    try {
      final provider = widget.windowPositionProvider;
      if (provider != null) return await provider();
      return await windowManager.getPosition();
    } on Exception {
      return null;
    }
  }

  Future<void> _setWindowPosition(Offset position) async {
    try {
      final setter = widget.windowPositionSetter;
      if (setter != null) {
        await setter(position);
      } else {
        await windowManager.setPosition(position);
      }
    } on Exception {}
  }

  void _handleDragStart(DragStartDetails details) {
    final nudge = _overlayMenuNudge;
    if (_showSettingsMenu) {
      _setSettingsMenuVisible(false);
    }

    _dragging = false;
    _dragArmed = true;
    _dragPointerKind = details.kind;

    _dragGrabOffset = details.globalPosition + nudge;
  }

  Future<void> _beginDrag() async {
    await _menuNudgeQueue;
    final position = await _getWindowPosition();
    if (!mounted || !_dragging) return;
    if (position == null || _dragGrabOffset == null) {
      _stopDragCaptureGuard();
      setState(() {
        _dragging = false;
        _dragArmed = false;
      });
      return;
    }
    unawaited(_dragToCursor());
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    if (_dragging) {
      unawaited(_dragToCursor());
      return;
    }
    if (!_dragArmed) return;

    _dragArmed = false;
    setState(() => _dragging = true);
    _startDragCaptureGuard();
    unawaited(_beginDrag());
  }

  Future<void> _dragToCursor() async {
    if (_dragTickInFlight) {
      _dragTickPending = true;
      return;
    }
    _dragTickInFlight = true;
    try {
      do {
        _dragTickPending = false;
        final grabOffset = _dragGrabOffset;
        if (grabOffset == null) return;
        final cursor = await _getCursorPosition();
        if (!mounted || !_dragging) return;
        if (cursor == null) continue;
        const windowHeight =
            WindowsDesktopLyricsBridge.overlayFixedWindowHeight;
        final desiredTopLeft = cursor - grabOffset;
        final desiredOrigin = desiredTopLeft + const Offset(0, windowHeight);
        final clampedOrigin = WindowsDesktopLyricsBridge.clampOverlayDragOrigin(
          desiredOrigin,
          widget.visibleAreas,
          cardBandHeight: WindowsDesktopLyricsBridge.overlayHeightFor(
            widget.settings,
          ),
        );
        final targetTopLeft = clampedOrigin - const Offset(0, windowHeight);
        if (clampedOrigin != desiredOrigin) {
          _dragGrabOffset = cursor - targetTopLeft;
        }
        final write = _setWindowPosition(targetTopLeft);
        _lastDragWrite = write;
        await write;
      } while (_dragTickPending && mounted && _dragging);
    } finally {
      _dragTickInFlight = false;
    }
  }

  void _handleDragEnd() {
    final wasDragging = _dragging;
    _dragArmed = false;
    _stopDragCaptureGuard();
    if (!wasDragging) return;
    setState(() => _dragging = false);
    _dragGrabOffset = null;
    unawaited(_persistAfterDrag());

    unawaited(_pollCursor());
  }

  void _startDragCaptureGuard() {
    _stopDragCaptureGuard();

    if (_dragPointerKind != PointerDeviceKind.mouse) return;
    _dragCaptureSeenHeld = false;

    unawaited(_checkDragCapture());
    _dragCaptureTimer = Timer.periodic(_kDragCaptureCheckInterval, (_) {
      unawaited(_checkDragCapture());
    });
  }

  void _stopDragCaptureGuard() {
    _dragCaptureTimer?.cancel();
    _dragCaptureTimer = null;
  }

  Future<void> _checkDragCapture() async {
    if (!mounted || !_dragging) {
      _stopDragCaptureGuard();
      return;
    }
    bool captured;
    try {
      captured = await _mouseCaptured();
    } catch (e) {
      debugPrint('[桌面歌词悬浮窗] 鼠标捕获状态查询失败，本次拖动不启用捕获兜底: $e');
      _stopDragCaptureGuard();
      return;
    }
    if (!mounted || !_dragging) return;
    if (captured) {
      _dragCaptureSeenHeld = true;
      return;
    }

    if (!_dragCaptureSeenHeld) return;
    debugPrint('[桌面歌词悬浮窗] 拖动中丢失鼠标捕获，结束拖动');
    _handleDragEnd();
  }

  Future<bool> _mouseCaptured() async {
    final provider = widget.mouseCapturedProvider;
    if (provider != null) return await provider();
    return await windowManager.isMouseCaptured();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    final dpr = MediaQuery.devicePixelRatioOf(context);
    final previous = _dragDevicePixelRatio;
    _dragDevicePixelRatio = dpr;
    if (previous == null || previous == dpr || previous <= 0 || dpr <= 0) {
      return;
    }
    final grabOffset = _dragGrabOffset;
    if ((_dragging || _dragArmed) && grabOffset != null) {
      _dragGrabOffset = grabOffset * (previous / dpr);
    }
  }

  Future<void> _persistAfterDrag() async {
    final write = _lastDragWrite;
    _lastDragWrite = null;
    if (write != null) await write;
    await persistOverlayWindowPosition();
  }

  Future<void> _nudgeForMenu() async {
    if (_dragging) return;
    final generation = ++_menuNudgeGeneration;
    if (widget.visibleAreas.isEmpty || _overlayMenuNudge != Offset.zero) {
      return;
    }
    final position = await _getWindowPosition();
    if (!mounted || _dragging || generation != _menuNudgeGeneration) return;
    if (position == null) return;
    final nudge = WindowsDesktopLyricsBridge.menuNudgeForMenuVisibility(
      origin: Offset(
        position.dx,
        position.dy + WindowsDesktopLyricsBridge.overlayFixedWindowHeight,
      ),
      visibleAreas: widget.visibleAreas,
      cardBandHeight: WindowsDesktopLyricsBridge.overlayHeightFor(
        widget.settings,
      ),
    );
    if (nudge <= 0) return;
    _overlayMenuNudge = Offset(0, nudge);
    await _setWindowPosition(position + Offset(0, nudge));
  }

  Future<void> _clearMenuNudge() async {
    final generation = ++_menuNudgeGeneration;
    final nudge = _overlayMenuNudge;
    if (nudge == Offset.zero) return;
    _overlayMenuNudge = Offset.zero;
    final position = await _getWindowPosition();
    if (!mounted || generation != _menuNudgeGeneration) return;
    if (position == null) return;
    await _setWindowPosition(position - nudge);
  }

  Future<void> _setIgnoreMouseEvents(bool ignore) async {
    try {
      final setter = widget.ignoreMouseEventsSetter;
      if (setter != null) {
        await setter(ignore);
      } else {
        await windowManager.setIgnoreMouseEvents(ignore);
      }
    } on Exception {}
  }

  Future<void> _pollCursor() async {
    if (_polling) return;

    if (_dragging) return;
    _polling = true;
    try {
      final cursorPos = await _getCursorPosition();
      final windowPos = await _getWindowPosition();
      if (!mounted || cursorPos == null || windowPos == null) return;

      const windowHeight = WindowsDesktopLyricsBridge.overlayFixedWindowHeight;
      final cardBandHeight = WindowsDesktopLyricsBridge.overlayHeightFor(
        widget.settings,
      );
      final cardBandTop = windowPos.dy + windowHeight - cardBandHeight;
      final inCard =
          cursorPos.dy >= cardBandTop &&
          cursorPos.dy <= windowPos.dy + windowHeight &&
          cursorPos.dx >= windowPos.dx &&
          cursorPos.dx <=
              windowPos.dx + WindowsDesktopLyricsBridge.overlayWidth;
      final inWindow =
          cursorPos.dy >= windowPos.dy &&
          cursorPos.dy <= windowPos.dy + windowHeight &&
          cursorPos.dx >= windowPos.dx &&
          cursorPos.dx <=
              windowPos.dx + WindowsDesktopLyricsBridge.overlayWidth;

      final wantInteractive = inCard || (_showSettingsMenu && inWindow);
      if (wantInteractive != _windowInteractive) {
        _windowInteractive = wantInteractive;
        await _setIgnoreMouseEvents(!wantInteractive);
        if (!mounted) return;
      }

      if (inCard != _hovering) {
        setState(() => _hovering = inCard);
      }

      if (_showSettingsMenu && !inWindow) {
        _mouseOutCloseTimer ??= Timer(_kMenuMouseOutCloseDelay, () {
          _mouseOutCloseTimer = null;
          if (!mounted || _hovering || !_showSettingsMenu) return;
          _setSettingsMenuVisible(false);
        });
      } else {
        _mouseOutCloseTimer?.cancel();
        _mouseOutCloseTimer = null;
      }
    } finally {
      _polling = false;
    }
  }

  void _setSettingsMenuVisible(bool visible) {
    if (_showSettingsMenu == visible) return;
    setState(() => _showSettingsMenu = visible);
    if (visible) {
      _startMenuDismissWatch();

      unawaited(_enqueueMenuAction(_nudgeForMenu));
    } else {
      _stopMenuDismissWatch();

      unawaited(_enqueueMenuAction(_clearMenuNudge));
    }

    unawaited(_pollCursor());
  }

  void _startMenuDismissWatch() {
    _menuSawFocus = false;
    _menuFocusTimer?.cancel();
    _menuFocusTimer = Timer.periodic(const Duration(milliseconds: 250), (_) {
      unawaited(_checkMenuFocus());
    });
  }

  void _stopMenuDismissWatch() {
    _menuFocusTimer?.cancel();
    _menuFocusTimer = null;
    _mouseOutCloseTimer?.cancel();
    _mouseOutCloseTimer = null;
    _menuSawFocus = false;
  }

  Future<void> _checkMenuFocus() async {
    if (!_showSettingsMenu) {
      _stopMenuDismissWatch();
      return;
    }
    final focused = await _isAppFocused();
    if (!mounted || !_showSettingsMenu) return;
    if (focused) {
      _menuSawFocus = true;
      return;
    }
    if (_menuSawFocus) {
      _setSettingsMenuVisible(false);
    }
  }

  Future<bool> _isAppFocused() async {
    try {
      final provider = widget.appFocusedProvider;
      if (provider != null) return await provider();
      return await windowManager.isFocused();
    } catch (e) {
      debugPrint('[桌面歌词悬浮窗] 前台状态查询失败: $e');
      return true;
    }
  }

  void _updateSettings(DesktopLyricsSettings newSettings) {
    widget.onUpdateSettings?.call(newSettings);
  }

  @override
  Widget build(BuildContext context) {
    final settings = widget.settings;

    final cardColor = _hovering
        ? const Color(0xCC141823)
        : (settings.opacity > 0
              ? Color(
                  settings.backgroundColor,
                ).withValues(alpha: settings.opacity.clamp(0.0, 1.0))
              : Colors.transparent);

    final cardBorder = _hovering
        ? Border.all(color: Colors.white.withValues(alpha: 0.12), width: 1.0)
        : null;

    final cardShadows = _hovering
        ? [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.35),
              blurRadius: 16,
              offset: const Offset(0, 4),
            ),
          ]
        : null;

    final showToolbar = _hovering || _showSettingsMenu;

    return SizedBox(
      width: WindowsDesktopLyricsBridge.overlayWidth,
      height: WindowsDesktopLyricsBridge.overlayFixedWindowHeight,
      child: Material(
        type: MaterialType.transparency,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height:
                  WindowsDesktopLyricsBridge.overlayFixedWindowHeight -
                  WindowsDesktopLyricsBridge.overlayHeightFor(settings),
              child: IgnorePointer(
                ignoring: !_showSettingsMenu,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _setSettingsMenuVisible(false),
                  child: AnimatedOpacity(
                    opacity: _showSettingsMenu ? 1.0 : 0.0,
                    duration: _kMenuTransition,
                    child: AnimatedSlide(
                      offset: _showSettingsMenu
                          ? Offset.zero
                          : const Offset(0, -0.15),
                      duration: _kMenuTransition,
                      curve: Curves.easeOutCubic,
                      child: Align(
                        alignment: Alignment.bottomRight,
                        child: Padding(
                          padding: const EdgeInsets.only(
                            bottom:
                                WindowsDesktopLyricsBridge.overlayMenuPanelGap,
                            right: 8,
                          ),
                          child: _OverlayQuickSettingsMenu(
                            settings: settings,
                            onControlPlayback: widget.onControlPlayback,
                            onUpdateSettings: (newSettings) {
                              _updateSettings(newSettings);
                            },
                            onOpenDetailedSettings: () {
                              widget.onOpenDetailedSettings?.call();
                              _setSettingsMenuVisible(false);
                            },
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),

            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: WindowsDesktopLyricsBridge.overlayHeightFor(settings),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeInOut,
                decoration: CqSquircleDecoration(
                  color: cardColor,
                  borderRadius: BorderRadius.circular(16),
                  border: cardBorder,
                  boxShadow: cardShadows,
                ),
                child: CqClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: _buildDragSurface(
                    Container(
                      color: Colors.transparent,
                      child: buildOverlayLyricsBody(
                        settings: settings,
                        current: widget.current,
                        next: widget.next,
                        progress: widget.progress,
                        activeOnBottom: widget.activeOnBottom,
                      ),
                    ),
                  ),
                ),
              ),
            ),

            Positioned(
              left: 0,
              right: 0,
              bottom: WindowsDesktopLyricsBridge.overlayLyricsHeightFor(
                settings,
              ),
              height: WindowsDesktopLyricsBridge.lyricsTopInset,
              child: AnimatedOpacity(
                opacity: showToolbar ? 1.0 : 0.0,
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeInOut,
                child: IgnorePointer(
                  ignoring: !showToolbar,
                  child: Align(
                    alignment: Alignment.bottomRight,
                    child: Padding(
                      padding: const EdgeInsets.only(right: 8, bottom: 2),
                      child: _buildOverlayToolbar(context),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDragSurface(Widget child) {
    if (widget.visibleAreas.isEmpty) {
      return DragToMoveArea(child: child);
    }
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanStart: _handleDragStart,
      onPanUpdate: _handleDragUpdate,
      onPanEnd: (_) => _handleDragEnd(),
      onPanCancel: _handleDragEnd,
      child: MouseRegion(cursor: SystemMouseCursors.move, child: child),
    );
  }

  Widget _buildOverlayToolbar(BuildContext context) {
    final settings = widget.settings;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _ToolbarButton(
            icon: Icons.skip_previous_rounded,
            tooltip: '上一曲',
            iconSize: 20,
            onPressed: () => widget.onControlPlayback('previous'),
          ),
          const SizedBox(width: 2),
          _ToolbarButton(
            icon: widget.isPlaying
                ? Icons.pause_rounded
                : Icons.play_arrow_rounded,
            tooltip: widget.isPlaying ? '暂停' : '播放',
            iconSize: 20,
            onPressed: () => widget.onControlPlayback('togglePlay'),
          ),
          const SizedBox(width: 2),
          _ToolbarButton(
            icon: Icons.skip_next_rounded,
            tooltip: '下一曲',
            iconSize: 20,
            onPressed: () => widget.onControlPlayback('next'),
          ),
          Container(
            width: 1,
            height: 14,
            margin: const EdgeInsets.symmetric(horizontal: 4),
            color: Colors.white.withValues(alpha: 0.18),
          ),

          if (widget.canLike && widget.onToggleLike != null) ...[
            _ToolbarButton(
              icon: widget.isLiked
                  ? Icons.favorite_rounded
                  : Icons.favorite_border_rounded,
              tooltip: widget.isLiked ? '取消喜欢' : '喜欢',
              iconSize: 20,
              iconColor: widget.isLiked ? const Color(0xFFFF5C8A) : null,
              onPressed: widget.onToggleLike!,
            ),
            const SizedBox(width: 2),
          ],
          _ToolbarButton(
            icon: settings.locked
                ? Icons.lock_rounded
                : Icons.lock_open_rounded,
            tooltip: settings.locked ? '解锁歌词' : '锁定歌词',
            iconSize: 20,
            onPressed: () => widget.onToggleLock(!settings.locked),
          ),
          const SizedBox(width: 2),
          _ToolbarButton(
            icon: Icons.settings_rounded,
            tooltip: '桌面歌词设置',
            iconSize: 20,
            isActive: _showSettingsMenu,
            onPressed: () => _setSettingsMenuVisible(!_showSettingsMenu),
          ),
          const SizedBox(width: 2),
          _ToolbarButton(
            icon: Icons.close_rounded,
            tooltip: '关闭桌面歌词',
            iconSize: 20,
            onPressed: widget.onClose,
          ),
        ],
      ),
    );
  }
}

Widget buildOverlayLyricsBody({
  required DesktopLyricsSettings settings,
  required String current,
  required String next,
  double progress = 0.0,
  bool activeOnBottom = false,
}) {
  final playedColor = Color(settings.playedTextColor);
  final unplayedColor = Color(settings.unplayedTextColor);
  final isSplit = DesktopLyricsAlignment.isSplit(settings.alignment);

  final singleLineAlign = switch (settings.alignment) {
    DesktopLyricsAlignment.left => TextAlign.left,
    DesktopLyricsAlignment.right => TextAlign.right,
    _ => TextAlign.center,
  };

  final sharedAlign = switch (settings.alignment) {
    DesktopLyricsAlignment.left => Alignment.centerLeft,
    DesktopLyricsAlignment.right => Alignment.centerRight,
    _ => Alignment.center,
  };
  final sharedTextAlign = switch (settings.alignment) {
    DesktopLyricsAlignment.left => TextAlign.left,
    DesktopLyricsAlignment.right => TextAlign.right,
    _ => TextAlign.center,
  };

  const horizontalPadding = 24.0;
  final contentWidth =
      WindowsDesktopLyricsBridge.overlayWidth - (horizontalPadding * 2);

  final Widget body;
  if (settings.singleLine) {
    body = LyricsKaraokeLine(
      text: current.isEmpty ? '暂无歌词' : current,
      fontSize: settings.fontSize,
      playedColor: playedColor,
      unplayedColor: unplayedColor,
      progress: progress,
      availableWidth: contentWidth,
      alignment: singleLineAlign,
      textOpacity: settings.textOpacity,
      fontWeight: FontWeight.bold,
    );
  } else {
    final dualLineWidth = contentWidth - 60.0;
    final topFontSize = settings.fontSize;
    final bottomFontSize =
        settings.fontSize * WindowsDesktopLyricsBridge.dualLineStaggerFactor;
    final activeText = current.isEmpty ? '暂无歌词' : current;

    Widget dualLine({
      required String text,
      required double fontSize,
      required bool active,
      required Alignment align,
      required TextAlign textAlign,
    }) {
      return Align(
        alignment: align,
        child: LyricsKaraokeLine(
          text: text,
          fontSize: fontSize,
          playedColor: playedColor,
          unplayedColor: active
              ? unplayedColor
              : unplayedColor.withValues(alpha: 0.85),
          progress: active ? progress : 0.0,
          availableWidth: dualLineWidth,
          alignment: textAlign,
          textOpacity: settings.textOpacity,
          fontWeight: FontWeight.bold,
        ),
      );
    }

    body = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        dualLine(
          text: activeOnBottom ? next : activeText,
          fontSize: topFontSize,
          active: !activeOnBottom,
          align: isSplit ? Alignment.centerLeft : sharedAlign,
          textAlign: isSplit ? TextAlign.left : sharedTextAlign,
        ),
        const SizedBox(height: 4),
        dualLine(
          text: activeOnBottom ? activeText : next,
          fontSize: bottomFontSize,
          active: activeOnBottom,
          align: isSplit ? Alignment.centerRight : sharedAlign,
          textAlign: isSplit ? TextAlign.right : sharedTextAlign,
        ),
      ],
    );
  }

  return RepaintBoundary(
    child: SizedBox(
      width: WindowsDesktopLyricsBridge.overlayWidth,

      height: WindowsDesktopLyricsBridge.overlayHeightFor(settings),
      child: Padding(
        padding: const EdgeInsets.only(
          top: WindowsDesktopLyricsBridge.lyricsTopInset,
          bottom: 2.0,
          left: horizontalPadding,
          right: horizontalPadding,
        ),
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: SizedBox(width: contentWidth, child: body),
          ),
        ),
      ),
    ),
  );
}

class _ToolbarButton extends StatefulWidget {
  const _ToolbarButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.iconSize = 20,
    this.isActive = false,
    this.iconColor,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final double iconSize;
  final bool isActive;

  final Color? iconColor;

  @override
  State<_ToolbarButton> createState() => _ToolbarButtonState();
}

class _ToolbarButtonState extends State<_ToolbarButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: widget.tooltip,
      waitDuration: AppDesktopTheme.tooltipWaitDuration,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onPressed,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            width: 30,
            height: 30,
            decoration: CqSquircleDecoration(
              color: (widget.isActive || _hovered)
                  ? Colors.white.withValues(
                      alpha: widget.isActive ? 0.28 : 0.18,
                    )
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(6),
            ),
            alignment: Alignment.center,
            child: Icon(
              widget.icon,
              size: widget.iconSize,
              color:
                  widget.iconColor ??
                  ((widget.isActive || _hovered)
                      ? Colors.white
                      : Colors.white.withValues(alpha: 0.88)),
            ),
          ),
        ),
      ),
    );
  }
}

@visibleForTesting
typedef OverlayQuickSettingsMenu = _OverlayQuickSettingsMenu;

class _OverlayQuickSettingsMenu extends StatelessWidget {
  const _OverlayQuickSettingsMenu({
    required this.settings,
    required this.onControlPlayback,
    required this.onUpdateSettings,
    required this.onOpenDetailedSettings,
  });

  final DesktopLyricsSettings settings;

  final ValueChanged<String> onControlPlayback;
  final ValueChanged<DesktopLyricsSettings> onUpdateSettings;
  final VoidCallback onOpenDetailedSettings;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 240,
      padding: const EdgeInsets.all(12),
      decoration: CqSquircleDecoration(
        color: const Color(0xEE1A1E2C),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.15),
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.45),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Text(
                '字体大小',
                style: TextStyle(color: Colors.white70, fontSize: 12),
              ),
              const Spacer(),
              _buildStepButton(
                icon: Icons.remove,
                onTap: () {
                  final newSize = (settings.fontSize - 2).clamp(
                    DesktopLyricsSettings.fontSizeMin,
                    DesktopLyricsSettings.fontSizeMax,
                  );
                  onUpdateSettings(settings.copyWith(fontSize: newSize));
                },
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                  '${settings.fontSize.round()}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              _buildStepButton(
                icon: Icons.add,
                onTap: () {
                  final newSize = (settings.fontSize + 2).clamp(
                    DesktopLyricsSettings.fontSizeMin,
                    DesktopLyricsSettings.fontSizeMax,
                  );
                  onUpdateSettings(settings.copyWith(fontSize: newSize));
                },
              ),
            ],
          ),
          Divider(
            height: 12,
            thickness: 0.5,
            color: Colors.white.withValues(alpha: 0.10),
          ),

          Row(
            children: [
              const Text(
                '歌词进度',
                style: TextStyle(color: Colors.white70, fontSize: 12),
              ),
              const Spacer(),
              _buildStepButton(
                icon: Icons.keyboard_double_arrow_left_rounded,
                tooltip: '歌词延后 0.5 秒',
                onTap: () => onControlPlayback('lyricOffsetLater'),
              ),
              const SizedBox(width: 6),
              _buildStepButton(
                icon: Icons.restart_alt_rounded,
                tooltip: '恢复歌词原始进度',
                onTap: () => onControlPlayback('lyricOffsetReset'),
              ),
              const SizedBox(width: 6),
              _buildStepButton(
                icon: Icons.keyboard_double_arrow_right_rounded,
                tooltip: '歌词提前 0.5 秒',
                onTap: () => onControlPlayback('lyricOffsetEarlier'),
              ),
            ],
          ),
          Divider(
            height: 12,
            thickness: 0.5,
            color: Colors.white.withValues(alpha: 0.10),
          ),

          Row(
            children: [
              const Text(
                '歌词配色',
                style: TextStyle(color: Colors.white70, fontSize: 12),
              ),
              const Spacer(),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final scheme in DesktopLyricsColorScheme.presets) ...[
                    _buildSchemeChip(scheme),
                    if (scheme != DesktopLyricsColorScheme.presets.last)
                      const SizedBox(width: 6),
                  ],
                ],
              ),
            ],
          ),
          Divider(
            height: 12,
            thickness: 0.5,
            color: Colors.white.withValues(alpha: 0.10),
          ),

          InkWell(
            onTap: () {
              onUpdateSettings(
                settings.copyWith(singleLine: !settings.singleLine),
              );
            },
            borderRadius: BorderRadius.circular(6),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
              child: Row(
                children: [
                  Icon(
                    settings.singleLine
                        ? Icons.view_headline_rounded
                        : Icons.view_agenda_rounded,
                    size: 16,
                    color: Colors.white70,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    settings.singleLine ? '切换双行' : '切换单行',
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                  ),
                ],
              ),
            ),
          ),
          Divider(
            height: 12,
            thickness: 0.5,
            color: Colors.white.withValues(alpha: 0.10),
          ),

          InkWell(
            onTap: onOpenDetailedSettings,
            borderRadius: BorderRadius.circular(6),
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 4, horizontal: 2),
              child: Row(
                children: [
                  Icon(Icons.tune_rounded, size: 16, color: Colors.white70),
                  SizedBox(width: 8),
                  Text(
                    '更多设置',
                    style: TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                  Spacer(),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 16,
                    color: Colors.white38,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStepButton({
    required IconData icon,
    required VoidCallback onTap,
    String? tooltip,
  }) {
    final button = InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      child: Container(
        width: 22,
        height: 22,
        decoration: CqSquircleDecoration(
          color: Colors.white.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(4),
        ),
        alignment: Alignment.center,
        child: Icon(icon, size: 14, color: Colors.white),
      ),
    );
    if (tooltip == null) return button;
    return Tooltip(message: tooltip, child: button);
  }

  Widget _buildSchemeChip(DesktopLyricsColorScheme scheme) {
    final isSelected =
        settings.unplayedTextColor == scheme.unplayedTextColor &&
        settings.playedTextColor == scheme.playedTextColor;
    return Tooltip(
      message: scheme.name,
      child: InkWell(
        key: ValueKey('scheme_${scheme.name}'),
        onTap: () {
          onUpdateSettings(
            settings.copyWith(
              unplayedTextColor: scheme.unplayedTextColor,
              textColor: scheme.unplayedTextColor,
              playedTextColor: scheme.playedTextColor,
            ),
          );
        },
        borderRadius: BorderRadius.circular(9),
        child: Container(
          width: 18,
          height: 18,
          decoration: CqSquircleDecoration(
            gradient: LinearGradient(
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              colors: [
                Color(scheme.unplayedTextColor),
                Color(scheme.playedTextColor),
              ],
              stops: const [0.5, 0.5],
            ),
            shape: BoxShape.circle,
            border: Border.all(
              color: isSelected
                  ? Colors.white
                  : Colors.white.withValues(alpha: 0.3),
              width: isSelected ? 2 : 1,
            ),
            boxShadow: isSelected
                ? [
                    BoxShadow(
                      color: Color(
                        scheme.playedTextColor,
                      ).withValues(alpha: 0.6),
                      blurRadius: 4,
                    ),
                  ]
                : null,
          ),
        ),
      ),
    );
  }
}
