import 'dart:async';
import 'dart:ffi' as ffi;
import 'dart:io' show Platform, exit;
import 'dart:math' as math;

import 'dart:ui' show Color, Offset, Rect, Size;

import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:flutter/services.dart'
    show MethodChannel, MissingPluginException, PlatformException;
import 'package:screen_retriever/screen_retriever.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';

import '../form_factor.dart';
import '../../services/prefs_write.dart';

class DesktopWindow {
  DesktopWindow._();

  static const Size kMinSize = Size(960, 600);
  static const Size kDefaultSize = Size(1280, 800);
  static const String kWindowTitle = 'CoolQuack';

  static Future<void> ensureInitialized() async {
    if (_initialized) return;
    if (!isDesktopFormFactor) {
      if (isDesktopPlatform) {
        try {
          await windowManager.ensureInitialized();
          const options = WindowOptions(
            size: Size(420, 860),
            minimumSize: Size(360, 520),
            title: 'CoolQuack (移动端调试)',
            titleBarStyle: TitleBarStyle.normal,
          );
          await windowManager.waitUntilReadyToShow(options, () async {
            await windowManager.show();
            await windowManager.focus();
          });
        } catch (_) {}
      }
      _initialized = true;
      return;
    }
    await windowManager.ensureInitialized();
    final prefs = await SharedPreferences.getInstance();

    _maximizedPreferred = DesktopWindow.maximizedPreferred(prefs);

    final staleSaver = _saver;
    _saver = _WindowGeometrySaver(prefs);
    if (staleSaver != null) windowManager.removeListener(staleSaver);
    windowManager.addListener(_saver!);
    await windowManager.setPreventClose(true);
    final geometry = DesktopWindowGeometry.load(prefs);
    final options = WindowOptions(
      size: geometry?.size ?? kDefaultSize,
      minimumSize: kMinSize,
      title: kWindowTitle,
      titleBarStyle: TitleBarStyle.hidden,
    );

    await windowManager.waitUntilReadyToShow(options, null);

    if (geometry != null) {
      final clamped = await _clampToConnectedDisplays(geometry);
      await windowManager.setPosition(clamped.offset);
    }

    _initialized = true;
  }

  static void revealAfterFirstFrame({
    Duration fallback = const Duration(seconds: 2),
  }) {
    if (!isDesktopFormFactor) return;
    var revealed = false;
    void reveal() {
      if (revealed) return;
      revealed = true;
      unawaited(_reveal());
    }

    SchedulerBinding.instance.addPostFrameCallback((_) => reveal());
    Timer(fallback, reveal);
  }

  static Future<void> _reveal() async {
    try {
      await revealWithOps(
        maximized: _maximizedPreferred,
        isVisible: windowManager.isVisible,
        isMaximized: windowManager.isMaximized,
        show: windowManager.show,
        focus: windowManager.focus,
        maximize: windowManager.maximize,
      );
    } catch (error) {
      debugPrint('DesktopWindow: 首帧后显示窗口失败（忽略）: $error');
    }
  }

  @visibleForTesting
  static Future<void> revealWithOps({
    required bool maximized,
    required Future<bool> Function() isVisible,
    required Future<bool> Function() isMaximized,
    required Future<void> Function() show,
    required Future<void> Function() focus,
    required Future<void> Function() maximize,
    Duration poll = const Duration(milliseconds: 10),
    int maxPolls = 20,
  }) async {
    var visible = await _waitFor(isVisible, poll, maxPolls);
    if (!visible) {
      await show();
      visible = await _waitFor(isVisible, poll, maxPolls);
    }
    await focus();
    if (!maximized || !visible) return;
    await maximize();
    await _waitFor(isMaximized, poll, maxPolls);
  }

  static Future<bool> _waitFor(
    Future<bool> Function() probe,
    Duration poll,
    int maxPolls,
  ) async {
    for (var i = 0; i < maxPolls; i++) {
      if (await probe()) return true;
      await Future<void>.delayed(poll);
    }
    return false;
  }

  static bool _initialized = false;

  static bool _maximizedPreferred = false;

  static _WindowGeometrySaver? _saver;

  static Future<void> showAndFocus({
    Future<bool> Function()? isMinimized,
    Future<void> Function()? restore,
    Future<void> Function()? show,
    Future<void> Function()? focus,
  }) async {
    try {
      final isMin = await (isMinimized ?? windowManager.isMinimized)();
      if (isMin) {
        await (restore ?? windowManager.restore)();
      }
      await (show ?? windowManager.show)();
      await (focus ?? windowManager.focus)();
    } catch (error) {
      debugPrint('DesktopWindow: 恢复主窗失败（忽略）: $error');
    }
  }

  static Future<void> disableCloseInterception() async {
    try {
      await windowManager.setPreventClose(false);
    } catch (error) {
      debugPrint('DesktopWindow: 解除关闭拦截失败（忽略）: $error');
    }
  }

  static const String kCloseToTrayPrefKey = 'window.closeToTray';

  static const String kMaximizedPrefKey = 'window.maximized';

  static bool? _closeToTraySessionOverride;

  static Future<void> quitGracefully() async {
    try {
      await flushGeometry();
    } catch (error) {
      debugPrint('DesktopWindow: 退出时保存几何失败（不阻止退出）: $error');
    }

    await _runPreQuitFlushers();
    if (!Platform.isWindows) {
      try {
        await windowManager.destroy();
      } catch (error) {
        debugPrint('DesktopWindow: destroy 失败，降级 exit(0): $error');
        exit(0);
      }
      return;
    }
    _terminateNow();
  }

  static final List<Future<void> Function()> _preQuitFlushers = [];

  static void registerPreQuitFlusher(Future<void> Function() flusher) {
    if (!_preQuitFlushers.contains(flusher)) {
      _preQuitFlushers.add(flusher);
    }
  }

  static Future<void> _runPreQuitFlushers() async {
    for (final flusher in List.of(_preQuitFlushers)) {
      try {
        await flusher().timeout(const Duration(milliseconds: 800));
      } catch (error) {
        debugPrint('DesktopWindow: 退出前刷写状态失败（忽略）: $error');
      }
    }
  }

  static void _terminateNow() {
    final kernel32 = ffi.DynamicLibrary.open('kernel32.dll');
    final getCurrentProcess = kernel32
        .lookupFunction<ffi.IntPtr Function(), int Function()>(
          'GetCurrentProcess',
        );
    final getCurrentThread = kernel32
        .lookupFunction<ffi.IntPtr Function(), int Function()>(
          'GetCurrentThread',
        );
    final terminate = kernel32
        .lookupFunction<
          ffi.IntPtr Function(ffi.IntPtr, ffi.Uint32),
          int Function(int, int)
        >('TerminateProcess');
    terminate(getCurrentProcess(), 0);
    terminate(getCurrentThread(), 0);
  }

  static bool closeToTrayEnabled(SharedPreferences prefs) =>
      _closeToTraySessionOverride ??
      (prefs.getBool(kCloseToTrayPrefKey) ?? true);

  static void setCloseToTraySessionOverride(bool? value) {
    _closeToTraySessionOverride = value;
  }

  static Future<void> setCloseToTray(SharedPreferences prefs, bool value) =>
      prefs.setBool(kCloseToTrayPrefKey, value);

  static bool maximizedPreferred(SharedPreferences prefs) =>
      prefs.getBool(kMaximizedPrefKey) ?? false;

  static const MethodChannel _windowChannel = MethodChannel(
    'coolquack_music/window',
  );

  static int? _lastEraseBackground;

  static Future<void> syncEraseBackground(Color color) async {
    if (!isDesktopPlatform) return;
    final value = color.toARGB32() & 0xFFFFFF;
    if (_lastEraseBackground == value) return;
    _lastEraseBackground = value;
    try {
      await _windowChannel.invokeMethod<void>('setEraseBackground', value);
    } on MissingPluginException {
    } on PlatformException {}
  }

  static Future<void> flushGeometry() async => _saver?.flush();

  static Future<void> resetToDefault() async {
    final prefs = await SharedPreferences.getInstance();
    await DesktopWindowGeometry.reset(prefs);
    await prefs.remove(kMaximizedPrefKey);
    if (!isDesktopFormFactor) return;

    try {
      if (await windowManager.isMaximized()) {
        await windowManager.unmaximize();
      }
    } catch (error) {
      debugPrint('DesktopWindow: 重置前还原最大化失败（继续重置）: $error');
    }
    await windowManager.setBounds(
      Rect.fromLTWH(0, 0, kDefaultSize.width, kDefaultSize.height),
    );
    await windowManager.center();
  }

  static Future<DesktopWindowGeometry> _clampToConnectedDisplays(
    DesktopWindowGeometry geometry,
  ) async {
    final List<Display> displays;
    try {
      final primary = await screenRetriever.getPrimaryDisplay();
      final all = await screenRetriever.getAllDisplays();

      displays = [primary, ...all.where((display) => display.id != primary.id)];
    } catch (error) {
      debugPrint('DesktopWindow: 显示器查询失败，跳过钳制: $error');
      return geometry;
    }
    final visibleAreas = displays.map(_visibleAreaOf).toList();
    return DesktopWindowGeometry.clampToVisibleAreas(geometry, visibleAreas);
  }

  static Rect _visibleAreaOf(Display display) {
    final position = display.visiblePosition ?? Offset.zero;
    final size = display.visibleSize ?? display.size;
    return Rect.fromLTWH(position.dx, position.dy, size.width, size.height);
  }
}

class DesktopWindowGeometry {
  const DesktopWindowGeometry({
    required this.left,
    required this.top,
    required this.width,
    required this.height,
  });

  final double left;
  final double top;
  final double width;
  final double height;

  static const double kMinVisibleEdge = 80;

  Size get size => Size(width, height);
  Offset get offset => Offset(left, top);

  Rect get rect => Rect.fromLTWH(left, top, width, height);

  static DesktopWindowGeometry clampToVisibleAreas(
    DesktopWindowGeometry geometry,
    List<Rect> visibleAreas,
  ) {
    if (visibleAreas.isEmpty) return geometry;
    final windowRect = geometry.rect;

    var union = visibleAreas.first;
    for (final area in visibleAreas.skip(1)) {
      union = union.expandToInclude(area);
    }

    for (final area in visibleAreas) {
      final intersection = area.intersect(windowRect);
      if (intersection.width >= kMinVisibleEdge &&
          intersection.height >= kMinVisibleEdge) {
        return DesktopWindowGeometry(
          left: geometry.left,
          top: geometry.top,
          width: _clampExtent(
            geometry.width,
            DesktopWindow.kMinSize.width,
            union.width,
          ),
          height: _clampExtent(
            geometry.height,
            DesktopWindow.kMinSize.height,
            union.height,
          ),
        );
      }
    }

    final area = visibleAreas.first;
    final clampedLeft =
        area.left +
        math.max(0.0, area.width - kMinVisibleEdge - geometry.width);
    final clampedTop =
        area.top +
        math.max(0.0, area.height - kMinVisibleEdge - geometry.height);
    return DesktopWindowGeometry(
      left: clampedLeft,
      top: clampedTop,
      width: _clampExtent(
        geometry.width,
        DesktopWindow.kMinSize.width,
        union.width,
      ),
      height: _clampExtent(
        geometry.height,
        DesktopWindow.kMinSize.height,
        union.height,
      ),
    );
  }

  static double _clampExtent(
    double value,
    double minSize,
    double visibleExtent,
  ) {
    if (visibleExtent <= minSize) {
      return visibleExtent;
    }
    return math.min(math.max(value, minSize), visibleExtent);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DesktopWindowGeometry &&
          other.left == left &&
          other.top == top &&
          other.width == width &&
          other.height == height;

  @override
  int get hashCode => Object.hash(left, top, width, height);

  static const String _kLeft = 'window.geometry.left';
  static const String _kTop = 'window.geometry.top';
  static const String _kWidth = 'window.geometry.width';
  static const String _kHeight = 'window.geometry.height';

  static DesktopWindowGeometry? load(SharedPreferences prefs) {
    final left = prefs.getDouble(_kLeft);
    final top = prefs.getDouble(_kTop);
    final width = prefs.getDouble(_kWidth);
    final height = prefs.getDouble(_kHeight);
    if (left == null || top == null || width == null || height == null) {
      return null;
    }
    if (width < DesktopWindow.kMinSize.width ||
        height < DesktopWindow.kMinSize.height) {
      return null;
    }
    return DesktopWindowGeometry(
      left: left,
      top: top,
      width: width,
      height: height,
    );
  }

  Future<void> save(SharedPreferences prefs) async {
    await prefs.setDoubleIfChanged(_kLeft, left);
    await prefs.setDoubleIfChanged(_kTop, top);
    await prefs.setDoubleIfChanged(_kWidth, width);
    await prefs.setDoubleIfChanged(_kHeight, height);
  }

  static Future<void> reset(SharedPreferences prefs) async {
    await prefs.remove(_kLeft);
    await prefs.remove(_kTop);
    await prefs.remove(_kWidth);
    await prefs.remove(_kHeight);
  }
}

class _WindowGeometrySaver extends WindowListener {
  _WindowGeometrySaver(this._prefs);

  final SharedPreferences _prefs;
  Timer? _debounce;

  @override
  void onWindowMove() => _scheduleSave();

  @override
  void onWindowResize() => _scheduleSave();

  @override
  void onWindowMaximize() {
    unawaited(_prefs.setBoolIfChanged(DesktopWindow.kMaximizedPrefKey, true));
  }

  @override
  void onWindowUnmaximize() {
    unawaited(_prefs.setBoolIfChanged(DesktopWindow.kMaximizedPrefKey, false));
  }

  @override
  void onWindowClose() {
    unawaited(_handleWindowClose());
  }

  Future<void> _handleWindowClose() async {
    try {
      await flush();
    } catch (error) {
      debugPrint('DesktopWindow: 窗口关闭时保存几何失败（不阻止关闭）: $error');
    }
    try {
      if (DesktopWindow.closeToTrayEnabled(_prefs)) {
        await windowManager.hide();
      } else {
        await DesktopWindow.quitGracefully();
      }
    } catch (error) {
      debugPrint('DesktopWindow: 窗口关闭处理失败，降级强制销毁: $error');
      try {
        await windowManager.destroy();
      } catch (_) {}
    }
  }

  void _scheduleSave() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 600), () async {
      await _saveNow();
    });
  }

  Future<void> flush() async {
    _debounce?.cancel();
    _debounce = null;
    await _saveNow();
  }

  Future<void> _saveNow() async {
    try {
      if (await windowManager.isMaximized()) {
        return;
      }
      final bounds = await windowManager.getBounds();
      await DesktopWindowGeometry(
        left: bounds.left,
        top: bounds.top,
        width: bounds.width,
        height: bounds.height,
      ).save(_prefs);
    } catch (error) {
      debugPrint('DesktopWindow: 保存窗口几何失败: $error');
    }
  }
}
