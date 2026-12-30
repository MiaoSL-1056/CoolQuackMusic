import 'dart:async';
import 'dart:convert';

import 'dart:math' as math;
import 'dart:ui' show Offset, Rect, Size;

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show MethodCall;
import 'package:screen_retriever/screen_retriever.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'desktop_lyrics_service.dart';

class WindowsDesktopLyricsBridge {
  WindowsDesktopLyricsBridge({
    DesktopLyricsVisibilityChanged? onVisibilityChanged,
    DesktopLyricsPlaybackAction? onPlaybackAction,
    DesktopLyricsLockChanged? onLockChanged,
    ValueChanged<DesktopLyricsSettings>? onSettingsChanged,
    VoidCallback? onOpenSettings,
    ValueChanged<String>? onToggleLike,
  }) : _onVisibilityChanged = onVisibilityChanged,
       _onPlaybackAction = onPlaybackAction,
       _onLockChanged = onLockChanged,
       _onSettingsChanged = onSettingsChanged,
       _onOpenSettings = onOpenSettings,
       _onToggleLike = onToggleLike;

  final DesktopLyricsVisibilityChanged? _onVisibilityChanged;
  final DesktopLyricsPlaybackAction? _onPlaybackAction;
  final DesktopLyricsLockChanged? _onLockChanged;
  final ValueChanged<DesktopLyricsSettings>? _onSettingsChanged;
  final VoidCallback? _onOpenSettings;

  final ValueChanged<String>? _onToggleLike;

  static const double overlayWidth = 780;
  static const double lyricsTopInset = 36;
  static const double overlayLyricsHeight = 88;
  static const double overlayHeight = lyricsTopInset + overlayLyricsHeight;

  static const double overlayMenuPanelHeight = 212;

  static const double overlayWindowHeight =
      overlayHeight + overlayMenuPanelHeight;

  static const double dualLineStaggerFactor = 0.9;
  static const double lyricsLineHeightFactor = 1.4;
  static const double maxOverlayLyricsHeight = 160;

  static double overlayLyricsHeightFor(DesktopLyricsSettings settings) {
    if (settings.singleLine) return overlayLyricsHeight;
    final h =
        settings.fontSize *
            lyricsLineHeightFactor *
            (1 + dualLineStaggerFactor) +
        8.0;
    return h.clamp(overlayLyricsHeight, maxOverlayLyricsHeight);
  }

  static double overlayHeightFor(DesktopLyricsSettings settings) =>
      lyricsTopInset + overlayLyricsHeightFor(settings);

  static const double overlayFixedWindowHeight =
      overlayMenuPanelHeight + lyricsTopInset + maxOverlayLyricsHeight;

  static const Offset overlayDegradedFallbackOrigin = Offset(
    100,
    100 + overlayFixedWindowHeight,
  );

  static const String windowLeftPrefKey = 'desktop_lyrics.window.left';
  static const String windowTopPrefKey = 'desktop_lyrics.window.top';

  static const String windowBottomLeftPrefKey =
      'desktop_lyrics.window.bottom.left';
  static const String windowBottomYPrefKey = 'desktop_lyrics.window.bottom.y';

  static const String windowInsetMigratedPrefKey =
      'desktop_lyrics.window.inset_migrated';

  static const String windowTallMigratedPrefKey =
      'desktop_lyrics.window.tall_migrated';

  static const String windowMenuProgressRowMigratedPrefKey =
      'desktop_lyrics.window.menu_progress_row_migrated';

  static const double overlayMenuPanelHeightBeforeProgressRow = 172;

  static const String windowBottomMigratedPrefKey =
      'desktop_lyrics.window.bottom_migrated';

  static const double _kMinVisibleEdge = 80;

  static const double overlayMenuPanelGap = 4;

  WindowController? _window;
  bool _handlerRegistered = false;
  bool _visible = false;

  List<Rect> _visibleAreas = const <Rect>[];

  bool _overlayReady = false;

  DesktopLyricsSettings _settings = const DesktopLyricsSettings();
  String _current = '';
  String _next = '';
  bool _isPlaying = false;
  double _progress = 0.0;
  bool _appForeground = true;

  bool _liked = false;
  bool _canLike = false;
  String _likeSongHash = '';

  DateTime _lastProgressSentAt = DateTime.fromMillisecondsSinceEpoch(0);
  double _lastSentProgress = -1.0;
  bool _lastSentIsPlaying = false;
  static const Duration _kProgressMinSendInterval = Duration(milliseconds: 33);
  static const double _kProgressSendEpsilon = 1 / 256;

  bool _activeOnBottom = false;

  bool get isVisible => _visible;

  bool get appForeground => _appForeground;

  Future<void> _serial = Future.value();

  Future<T> _enqueue<T>(Future<T> Function() task) {
    final next = _serial.then((_) => task());
    _serial = next.then((_) {}, onError: (_) {});
    return next;
  }

  Future<bool> show({required String title, required String artist}) =>
      _enqueue(() => _showInner(title: title, artist: artist));

  Future<void> hide() => _enqueue(_hideInner);

  Future<bool> _showInner({
    required String title,
    required String artist,
  }) async {
    if (_visible && _window != null) {
      await _pushLyric();
      return true;
    }
    try {
      _overlayReady = false;

      _ensureMethodHandler();

      final initialFrame = await _initialFrame();
      final window = await DesktopMultiWindow.createWindow(
        jsonEncode(<String, dynamic>{
          'settings': _settings.toMap(),
          'current': _current,
          'next': _next,
          'isPlaying': _isPlaying,
          'activeOnBottom': _activeOnBottom,
          'liked': _liked,
          'canLike': _canLike,
          'songHash': _likeSongHash,
          'title': title,
          'artist': artist,

          'visibleAreas': encodeVisibleAreas(_visibleAreas),
        }),
      );
      try {
        await window.setFrame(initialFrame);
      } on Exception catch (e) {
        debugPrint('[桌面歌词主窗] setFrame 失败: $e，关闭已创建窗口');

        try {
          await window.close();
        } on Exception {}
        rethrow;
      }
      _window = window;
      _visible = true;
      return true;
    } on Exception catch (e) {
      debugPrint('[桌面歌词主窗] show 失败: $e');
      _visible = false;
      _window = null;
      return false;
    }
  }

  Future<void> _hideInner() async {
    final window = _window;
    _visible = false;
    _window = null;

    _overlayReady = false;
    if (window == null) return;
    try {
      await window.close();
    } on Exception {}
  }

  Future<void> updateLyrics({
    required String current,
    required String next,
    required bool activeOnBottom,
  }) async {
    _current = current;
    _next = next;
    _activeOnBottom = activeOnBottom;
    if (!_visible) return;
    await _pushLyric();
  }

  Future<void> updatePlayState({required bool isPlaying}) async {
    _isPlaying = isPlaying;
    if (!_visible) return;

    if (!_overlayReady) return;
    try {
      await _invokeSub('updatePlayState', <String, dynamic>{
        'isPlaying': isPlaying,
      });
    } on Exception {}
  }

  Future<void> updateSettings(DesktopLyricsSettings settings) async {
    _settings = settings;

    if (!_visible || !_overlayReady) return;
    try {
      await _invokeSub('updateSettings', settings.toMap());
    } on Exception {}
  }

  Future<void> updateLikeState({
    required bool liked,
    required bool canLike,
    required String songHash,
  }) async {
    _liked = liked;
    _canLike = canLike;
    _likeSongHash = songHash;

    if (!_visible || !_overlayReady) return;
    await _pushLikeState();
  }

  Future<void> _pushLikeState() async {
    if (!_overlayReady) return;
    try {
      await _invokeSub('updateLikeState', <String, dynamic>{
        'liked': _liked,
        'canLike': _canLike,
        'songHash': _likeSongHash,
      });
    } on Exception catch (e) {
      debugPrint('[桌面歌词主窗] updateLikeState 未送达，已缓存待补发: $e');
    }
  }

  Future<void> updateKaraokeProgress({
    required double progress,
    required Duration? lineDuration,
    required bool isPlaying,
  }) async {
    _progress = progress;
    _isPlaying = isPlaying;
    if (!_visible || !_overlayReady) return;

    final now = DateTime.now();
    final progressDelta = (progress - _lastSentProgress).abs();
    final playStateFlipped = isPlaying != _lastSentIsPlaying;
    final isLineReset =
        _lastSentProgress > 0.5 && progress < 0.5 && !playStateFlipped;
    final intervalElapsed =
        now.difference(_lastProgressSentAt) >= _kProgressMinSendInterval;
    if (!playStateFlipped &&
        !isLineReset &&
        (!intervalElapsed || progressDelta < _kProgressSendEpsilon)) {
      return;
    }
    _lastProgressSentAt = now;
    _lastSentProgress = progress;
    _lastSentIsPlaying = isPlaying;
    try {
      await _invokeSub('updateProgress', <String, dynamic>{
        'progress': progress,
        'isPlaying': isPlaying,
      });
    } on Exception catch (e) {
      debugPrint('[桌面歌词主窗] updateProgress 推送失败: $e');
    }
  }

  Future<void> setAppForeground({required bool isForeground}) async {
    _appForeground = isForeground;
  }

  Future<void> _pushLyric() async {
    if (!_overlayReady) return;
    try {
      await _invokeSub('updateLyric', <String, dynamic>{
        'current': _current,
        'next': _next,
        'isPlaying': _isPlaying,
        'activeOnBottom': _activeOnBottom,
      });
    } on Exception catch (e) {
      debugPrint('[桌面歌词主窗] updateLyric 未送达，已缓存待补发: $e');
    }
  }

  Future<dynamic> _invokeSub(String method, dynamic arguments) async {
    final window = _window;
    if (window == null) return null;
    return DesktopMultiWindow.invokeMethod(window.windowId, method, arguments);
  }

  void _ensureMethodHandler() {
    if (_handlerRegistered) return;
    _handlerRegistered = true;
    DesktopMultiWindow.setMethodHandler((
      MethodCall call,
      int fromWindowId,
    ) async {
      if (_window == null || fromWindowId != _window!.windowId) {
        return null;
      }
      if (call.method == 'windowClosed') {
        if (!_visible) return null;

        _overlayReady = false;
        _visible = false;
        _window = null;
        _onVisibilityChanged?.call(visible: false, userClosed: true);
      } else if (call.method == 'overlayReady') {
        _overlayReady = true;
        await _pushLyric();
        try {
          await _invokeSub('updateSettings', _settings.toMap());
        } on Exception catch (e) {
          debugPrint('[桌面歌词主窗] updateSettings 补发失败: $e');
        }
        try {
          await _invokeSub('updateProgress', <String, dynamic>{
            'progress': _progress,
            'isPlaying': _isPlaying,
          });

          _lastProgressSentAt = DateTime.now();
          _lastSentProgress = _progress;
          _lastSentIsPlaying = _isPlaying;
        } on Exception catch (e) {
          debugPrint('[桌面歌词主窗] updateProgress 补发失败: $e');
        }

        await _pushLikeState();
      } else if (call.method == 'controlPlayback') {
        final action = call.arguments?.toString();
        if (action != null && action.isNotEmpty) {
          _onPlaybackAction?.call(action);
        }
      } else if (call.method == 'setLyricsLocked') {
        _onLockChanged?.call(call.arguments == true);
      } else if (call.method == 'toggleLike') {
        _onToggleLike?.call(call.arguments?.toString() ?? '');
      } else if (call.method == 'updateOverlaySettings') {
        final args = call.arguments;
        if (args is Map) {
          final newSettings = DesktopLyricsSettings.fromMap(
            args.cast<String, dynamic>(),
          );
          _onSettingsChanged?.call(newSettings);
        }
      } else if (call.method == 'openLyricsSettings') {
        _onOpenSettings?.call();
      }
      return null;
    });
  }

  static Future<void> markOverlayPositionSemanticsCurrent(
    SharedPreferences prefs,
  ) async {
    if (prefs.getBool(windowInsetMigratedPrefKey) != true) {
      await prefs.setBool(windowInsetMigratedPrefKey, true);
    }
    if (prefs.getBool(windowTallMigratedPrefKey) != true) {
      await prefs.setBool(windowTallMigratedPrefKey, true);
    }
    if (prefs.getBool(windowMenuProgressRowMigratedPrefKey) != true) {
      await prefs.setBool(windowMenuProgressRowMigratedPrefKey, true);
    }
    if (prefs.getBool(windowBottomMigratedPrefKey) != true) {
      await prefs.setBool(windowBottomMigratedPrefKey, true);
    }
  }

  @visibleForTesting
  static Future<Offset?> loadStoredOverlayOrigin({
    required List<Rect> visibleAreas,
    required Offset fallback,
    required double windowHeight,
    double? cardBandHeight,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final bottomLeft = prefs.getDouble(windowBottomLeftPrefKey);
      final bottomY = prefs.getDouble(windowBottomYPrefKey);
      if (bottomLeft != null && bottomY != null) {
        final clamped = clampOverlayOriginToVisibleAreas(
          Offset(bottomLeft, bottomY),
          visibleAreas,
          fallback: fallback,
          windowHeight: windowHeight,
          cardBandHeight: cardBandHeight,
        );
        if (clamped.dx != bottomLeft || clamped.dy != bottomY) {
          await prefs.setDouble(windowBottomLeftPrefKey, clamped.dx);
          await prefs.setDouble(windowBottomYPrefKey, clamped.dy);
        }
        await markOverlayPositionSemanticsCurrent(prefs);
        return clamped;
      }
      final storedLeft = prefs.getDouble(windowLeftPrefKey);
      final storedTop = prefs.getDouble(windowTopPrefKey);
      if (storedLeft == null || storedTop == null) {
        await markOverlayPositionSemanticsCurrent(prefs);
        return null;
      }

      var top = storedTop;
      if (!(prefs.getBool(windowInsetMigratedPrefKey) ?? false)) {
        top -= lyricsTopInset;
      }

      final tallMigratedBefore =
          prefs.getBool(windowTallMigratedPrefKey) ?? false;
      if (!tallMigratedBefore) {
        top -= overlayMenuPanelHeight;
      } else if (!(prefs.getBool(windowMenuProgressRowMigratedPrefKey) ??
          false)) {
        top -= overlayMenuPanelHeight - overlayMenuPanelHeightBeforeProgressRow;
      }

      final bottom = top + overlayWindowHeight;
      final clamped = clampOverlayOriginToVisibleAreas(
        Offset(storedLeft, bottom),
        visibleAreas,
        fallback: fallback,
        windowHeight: windowHeight,
        cardBandHeight: cardBandHeight,
      );
      await prefs.setDouble(windowBottomLeftPrefKey, clamped.dx);
      await prefs.setDouble(windowBottomYPrefKey, clamped.dy);
      await markOverlayPositionSemanticsCurrent(prefs);
      return clamped;
    } on Exception catch (e) {
      debugPrint('[桌面歌词主窗] 读取/钳制记忆位置失败，用默认位置: $e');
      return null;
    }
  }

  Future<Rect> _initialFrame() async {
    var origin = overlayDegradedFallbackOrigin;
    var scaleFactor = 1.0;
    var visibleAreas = const <Rect>[];

    var displayScales = const <({Rect area, double scale})>[];

    const windowHeight = overlayFixedWindowHeight;
    try {
      final primary = await screenRetriever.getPrimaryDisplay();
      final all = await screenRetriever.getAllDisplays();
      final primaryArea = _visibleAreaOf(primary);
      visibleAreas = [
        primaryArea,
        for (final display in all)
          if (display.id != primary.id) _visibleAreaOf(display),
      ];
      displayScales = [
        for (final display in all)
          (
            area: _visibleAreaOf(display),
            scale: (display.scaleFactor ?? 1.0).toDouble(),
          ),
      ];
      scaleFactor = (primary.scaleFactor ?? 1.0).toDouble();

      origin = Offset(
        primaryArea.left + (primaryArea.width - overlayWidth) / 2,
        primaryArea.top + primaryArea.height - 80,
      );
    } on Exception catch (e) {
      debugPrint('[桌面歌词主窗] 获取显示器信息失败，用固定位置: $e');
    }

    _visibleAreas = visibleAreas;
    final storedOrigin = await loadStoredOverlayOrigin(
      visibleAreas: visibleAreas,
      fallback: origin,
      windowHeight: windowHeight,

      cardBandHeight: overlayHeightFor(_settings),
    );
    if (storedOrigin != null) {
      origin = storedOrigin;
      scaleFactor = scaleForLogicalOrigin(displayScales, origin) ?? scaleFactor;
    }

    return overlayFrameForBottomOrigin(origin, scaleFactor: scaleFactor);
  }

  @visibleForTesting
  static double? scaleForLogicalOrigin(
    List<({Rect area, double scale})> displays,
    Offset origin,
  ) {
    if (displays.isEmpty) return null;
    for (final display in displays) {
      if (display.area.contains(origin)) return display.scale;
    }
    return null;
  }

  @visibleForTesting
  static Rect overlayFrameForBottomOrigin(
    Offset origin, {
    required double scaleFactor,
  }) {
    final top = origin.dy - overlayFixedWindowHeight;
    return Offset(origin.dx * scaleFactor, top * scaleFactor) &
        Size(
          overlayWidth * scaleFactor,
          overlayFixedWindowHeight * scaleFactor,
        );
  }

  static Rect _visibleAreaOf(Display display) {
    final position = display.visiblePosition ?? Offset.zero;
    final size = display.visibleSize ?? display.size;
    return Rect.fromLTWH(position.dx, position.dy, size.width, size.height);
  }

  @visibleForTesting
  static Offset clampOverlayOriginToVisibleAreas(
    Offset origin,
    List<Rect> visibleAreas, {
    required Offset fallback,
    required double windowHeight,
    double? cardBandHeight,
  }) {
    if (visibleAreas.isEmpty) return fallback;

    final windowRect = Rect.fromLTWH(
      origin.dx,
      origin.dy - windowHeight,
      overlayWidth,
      windowHeight,
    );
    final cardRect = cardBandHeight == null
        ? null
        : Rect.fromLTWH(
            origin.dx,
            origin.dy - cardBandHeight,
            overlayWidth,
            cardBandHeight,
          );
    for (final area in visibleAreas) {
      if (cardRect != null) {
        final intersection = area.intersect(cardRect);
        if (cardRect.top >= area.top &&
            cardRect.bottom <= area.bottom &&
            intersection.width >= _kMinVisibleEdge) {
          return origin;
        }
      } else {
        final intersection = area.intersect(windowRect);
        if (intersection.width >= _kMinVisibleEdge &&
            intersection.height >= _kMinVisibleEdge) {
          return origin;
        }
      }
    }
    final area = cardRect == null
        ? visibleAreas.first
        : _visibleAreaNearest(
            visibleAreas,
            Offset(
              origin.dx + overlayWidth / 2,
              origin.dy - cardBandHeight! / 2,
            ),
          );
    final clampedLeft = origin.dx
        .clamp(area.left, math.max(area.left, area.right - _kMinVisibleEdge))
        .toDouble();

    final minBottom = area.top + (cardBandHeight ?? _kMinVisibleEdge);
    final clampedBottom = origin.dy
        .clamp(minBottom, math.max(minBottom, area.bottom - _kMinVisibleEdge))
        .toDouble();
    return Offset(clampedLeft, clampedBottom);
  }

  static Offset clampOverlayDragOrigin(
    Offset origin,
    List<Rect> visibleAreas, {
    required double cardBandHeight,
  }) {
    if (visibleAreas.isEmpty) return origin;
    final cardRect = Rect.fromLTWH(
      origin.dx,
      origin.dy - cardBandHeight,
      overlayWidth,
      cardBandHeight,
    );
    final horizontal = [
      for (final area in visibleAreas)
        if (area.intersect(cardRect).width >= _kMinVisibleEdge) area,
    ];

    if (_verticalCoverageContains(horizontal, cardRect)) return origin;

    if (horizontal.isEmpty) {
      final area = _visibleAreaNearest(visibleAreas, cardRect.center);
      return Offset(
        origin.dx
            .clamp(
              area.left,
              math.max(area.left, area.right - _kMinVisibleEdge),
            )
            .toDouble(),
        _clampDragBottom(origin.dy, area, cardBandHeight),
      );
    }

    final area = _visibleAreaNearest(horizontal, cardRect.center);
    return Offset(origin.dx, _clampDragBottom(origin.dy, area, cardBandHeight));
  }

  static double _clampDragBottom(
    double bottom,
    Rect area,
    double cardBandHeight,
  ) {
    final minBottom = area.top + cardBandHeight;
    final maxBottom = math.max(minBottom, area.bottom);
    return bottom.clamp(minBottom, maxBottom).toDouble();
  }

  static bool _verticalCoverageContains(List<Rect> areas, Rect rect) {
    if (areas.isEmpty) return false;
    final spans = [
      for (final area in areas) (top: area.top, bottom: area.bottom),
    ]..sort((a, b) => a.top.compareTo(b.top));
    var coveredTop = spans.first.top;
    var coveredBottom = spans.first.bottom;
    for (final span in spans.skip(1)) {
      if (span.top > coveredBottom) {
        if (coveredTop <= rect.top && coveredBottom >= rect.bottom) return true;
        coveredTop = span.top;
        coveredBottom = span.bottom;
      } else if (span.bottom > coveredBottom) {
        coveredBottom = span.bottom;
      }
    }
    return coveredTop <= rect.top && coveredBottom >= rect.bottom;
  }

  static double menuNudgeForMenuVisibility({
    required Offset origin,
    required List<Rect> visibleAreas,
    required double cardBandHeight,
  }) {
    if (visibleAreas.isEmpty) return 0;
    final cardTop = origin.dy - cardBandHeight;
    final area = _visibleAreaNearest(
      visibleAreas,
      Offset(origin.dx + overlayWidth / 2, cardTop + cardBandHeight / 2),
    );
    final requiredCardTop =
        area.top + overlayMenuPanelHeight + overlayMenuPanelGap;
    final nudge = requiredCardTop - cardTop;
    return nudge > 0 ? nudge : 0;
  }

  @visibleForTesting
  static List<List<double>> encodeVisibleAreas(List<Rect> areas) => [
    for (final area in areas) [area.left, area.top, area.width, area.height],
  ];

  static List<Rect> decodeVisibleAreas(Object? raw) {
    if (raw is! List) return const <Rect>[];
    final areas = <Rect>[];
    for (final item in raw) {
      if (item is! List || item.length < 4) continue;
      final values = [
        for (final value in item.take(4))
          value is num ? value.toDouble() : double.nan,
      ];
      if (values.any((value) => value.isNaN || value.isInfinite)) continue;

      if (values[2] <= 0 || values[3] <= 0) continue;
      areas.add(Rect.fromLTWH(values[0], values[1], values[2], values[3]));
    }
    return areas;
  }

  static Rect _visibleAreaNearest(List<Rect> visibleAreas, Offset point) {
    Rect? nearest;
    var nearestDistance = double.infinity;
    for (final area in visibleAreas) {
      if (area.contains(point)) return area;
      final dx = point.dx < area.left
          ? area.left - point.dx
          : (point.dx > area.right ? point.dx - area.right : 0.0);
      final dy = point.dy < area.top
          ? area.top - point.dy
          : (point.dy > area.bottom ? point.dy - area.bottom : 0.0);
      final distance = dx * dx + dy * dy;
      if (distance < nearestDistance) {
        nearestDistance = distance;
        nearest = area;
      }
    }
    return nearest ?? visibleAreas.first;
  }
}
