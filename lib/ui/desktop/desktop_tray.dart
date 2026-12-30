import 'dart:async';
import 'dart:io' show File, Platform;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:system_tray/system_tray.dart';
import 'package:window_manager/window_manager.dart';

import '../../controllers/player_controller.dart';
import '../../services/desktop_lyrics_service.dart';
import '../form_factor.dart';
import 'desktop_window.dart';

class DesktopTray {
  DesktopTray._();

  static SystemTray? _tray;
  static Menu? _menu;
  static PlayerController? _player;

  static const _kUnlockDesktopLyricsItemName = 'unlock_desktop_lyrics';

  static const _kDesktopLyricsItemName = 'desktop_lyrics_toggle';

  static Future<void> init({required PlayerController player}) async {
    if (!isDesktopFormFactor) return;
    if (_tray != null) return;
    _player = player;
    try {
      await _initTray(player);
    } catch (error) {
      DesktopWindow.setCloseToTraySessionOverride(false);
      debugPrint('DesktopTray: 托盘初始化失败，本会话 X 直接退出: $error');
    }
  }

  static Future<void> _initTray(PlayerController player) async {
    final tray = SystemTray();
    final ok = await tray.initSystemTray(
      iconPath: _trayIconPath(),
      toolTip: DesktopWindow.kWindowTitle,
    );
    if (!ok) {
      throw StateError('initSystemTray returned false');
    }
    final menu = Menu();
    final lyricsSupported = DesktopLyricsService.isSupportedPlatform;
    await menu.buildFrom([
      MenuItemLabel(
        label: '显示主窗',
        onClicked: (_) => unawaited(DesktopWindow.showAndFocus()),
      ),
      MenuItemLabel(label: '隐藏主窗', onClicked: (_) => windowManager.hide()),
      MenuSeparator(),
      MenuItemLabel(
        label: '播放/暂停',
        onClicked: (_) => unawaited(player.togglePlay()),
      ),
      MenuItemLabel(
        label: '上一首',
        onClicked: (_) => unawaited(player.previous()),
      ),
      MenuItemLabel(label: '下一首', onClicked: (_) => unawaited(player.next())),

      if (lyricsSupported) ...[
        MenuSeparator(),
        MenuItemCheckbox(
          name: _kDesktopLyricsItemName,
          label: '桌面歌词',
          checked: _isDesktopLyricsEnabled(),
          onClicked: (_) => unawaited(_toggleDesktopLyrics()),
        ),
        MenuItemLabel(
          name: _kUnlockDesktopLyricsItemName,
          label: '解锁桌面歌词',
          enabled: _canUnlockDesktopLyrics(),
          onClicked: (_) => unawaited(_unlockDesktopLyrics()),
        ),
      ],
      MenuSeparator(),
      MenuItemLabel(label: '退出', onClicked: (_) => unawaited(_exit())),
    ]);
    await tray.setContextMenu(menu);
    _menu = menu;
    tray.registerSystemTrayEventHandler((eventName) {
      if (eventName == kSystemTrayEventClick) {
        unawaited(DesktopWindow.showAndFocus());
      } else if (eventName == kSystemTrayEventRightClick) {
        unawaited(_popUpContextMenu());
      }
    });
    _tray = tray;
  }

  static String _trayIconPath() {
    if (!Platform.isLinux) return 'lib/assets/app_icon.ico';
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    final candidates = [
      '$exeDir/data/flutter_assets/lib/assets/logo_light.png',

      '$exeDir/../../usr/share/flutter_assets/lib/assets/logo_light.png',
    ];
    for (final candidate in candidates) {
      if (File(candidate).existsSync()) return candidate;
    }
    return 'lib/assets/logo_light.png';
  }

  static bool _isDesktopLyricsEnabled() {
    final player = _player;
    if (player == null) return false;
    return player.desktopLyricsEnabled;
  }

  static Future<void> _toggleDesktopLyrics() async {
    final player = _player;
    if (player == null) return;
    await player.setDesktopLyricsEnabled(!player.desktopLyricsEnabled);
    await _refreshDesktopLyricsCheckState();
  }

  static Future<void> _refreshDesktopLyricsCheckState() async {
    final item = _menu?.findItemByName<MenuItemCheckbox>(
      _kDesktopLyricsItemName,
    );
    if (item == null) return;
    final checked = _isDesktopLyricsEnabled();
    if (item.checked != checked) {
      await item.setCheck(checked);
    }
  }

  static bool _canUnlockDesktopLyrics() {
    final player = _player;
    if (player == null) return false;
    return player.desktopLyricsEnabled && player.desktopLyricsSettings.locked;
  }

  static Future<void> _popUpContextMenu() async {
    final tray = _tray;
    if (tray == null) return;
    try {
      final item = _menu?.findItemByName<MenuItemLabel>(
        _kUnlockDesktopLyricsItemName,
      );
      final canUnlock = _canUnlockDesktopLyrics();
      if (item != null && item.enabled != canUnlock) {
        await item.setEnable(canUnlock);
      }
      await _refreshDesktopLyricsCheckState();
    } on Exception catch (e) {
      debugPrint('DesktopTray: 刷新桌面歌词菜单项失败: $e');
    }
    try {
      await tray.popUpContextMenu();
    } on Exception catch (e) {
      debugPrint('DesktopTray: 弹出托盘菜单失败: $e');
    }
  }

  static Future<void> _unlockDesktopLyrics() async {
    final player = _player;
    if (player == null || !_canUnlockDesktopLyrics()) return;
    await player.updateDesktopLyricsSettings(
      player.desktopLyricsSettings.copyWith(locked: false),
    );
  }

  static Future<void> dispose() async {
    final tray = _tray;
    _tray = null;
    _menu = null;
    _player = null;
    await tray?.destroy();
  }

  static Future<void> _exit() async {
    await DesktopWindow.quitGracefully();
  }
}
