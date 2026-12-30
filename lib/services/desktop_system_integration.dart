import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show Listenable, VoidCallback;
import 'package:launch_at_startup/launch_at_startup.dart';
import 'package:local_notifier/local_notifier.dart';
import 'package:window_manager/window_manager.dart';

import '../config/app_config.dart';
import '../ui/desktop/desktop_window.dart';

const String kDownloadNotificationTitle = '下载完成';

String formatDesktopWindowTitle({
  String? songTitle,
  String? artist,
  String appName = AppConfig.appName,
}) {
  final title = (songTitle ?? '').trim();
  final artistName = (artist ?? '').trim();
  if (title.isEmpty) return appName;
  if (artistName.isEmpty) return '$title - $appName';
  return '$title - $artistName - $appName';
}

String singleDownloadNotificationBody({
  required String songTitle,
  required String artist,
}) {
  final title = songTitle.trim();
  final artistName = artist.trim();
  if (title.isEmpty && artistName.isEmpty) return '歌曲已保存到下载目录';
  if (title.isEmpty) return artistName;
  if (artistName.isEmpty) return title;
  return '$title - $artistName';
}

String batchDownloadNotificationBody({
  required int succeeded,
  required int failed,
}) {
  if (succeeded > 0 && failed == 0) return '已成功下载 $succeeded 首歌曲';
  if (succeeded == 0) return '下载失败 $failed 首歌曲';
  return '成功下载 $succeeded 首，失败 $failed 首';
}

abstract class DesktopDownloadNotifier {
  void notifyDownloadCompleted({required String title, required String body});
}

class LocalNotifierDownloadNotifier implements DesktopDownloadNotifier {
  const LocalNotifierDownloadNotifier();

  @override
  void notifyDownloadCompleted({required String title, required String body}) {
    final notification = LocalNotification(
      title: title,
      body: body,

      silent: true,
    );
    notification.onClick = () => unawaited(_bringMainWindowToFront());
    unawaited(notification.show());
  }

  static Future<void> _bringMainWindowToFront() => DesktopWindow.showAndFocus();
}

class BatchDownloadTracker {
  BatchDownloadTracker({
    required void Function(int succeeded, int failed) onComplete,
  }) : _onComplete = onComplete;

  final void Function(int succeeded, int failed) _onComplete;

  int _pending = 0;
  int _succeeded = 0;
  int _failed = 0;

  void begin() {
    _pending = 0;
    _succeeded = 0;
    _failed = 0;
  }

  void trackStarted() => _pending++;

  void trackFinished({required bool succeeded}) {
    if (_pending <= 0) return;
    if (succeeded) {
      _succeeded++;
    } else {
      _failed++;
    }
    _pending--;
    if (_pending == 0) {
      final succeededCount = _succeeded;
      final failedCount = _failed;
      _succeeded = 0;
      _failed = 0;
      if (succeededCount > 0 || failedCount > 0) {
        _onComplete(succeededCount, failedCount);
      }
    }
  }
}

abstract class AutoStartManager {
  Future<bool> isEnabled();

  Future<void> setEnabled(bool enabled);
}

class LaunchAtStartupManager implements AutoStartManager {
  bool _setupDone = false;

  void _ensureSetup() {
    if (_setupDone) return;
    launchAtStartup.setup(
      appName: AppConfig.appName,

      appPath: Platform.isWindows
          ? '"${Platform.resolvedExecutable}"'
          : Platform.resolvedExecutable,
    );
    _setupDone = true;
  }

  @override
  Future<bool> isEnabled() {
    _ensureSetup();
    return launchAtStartup.isEnabled();
  }

  @override
  Future<void> setEnabled(bool enabled) async {
    _ensureSetup();
    if (enabled) {
      await launchAtStartup.enable();
    } else {
      await launchAtStartup.disable();
    }
  }
}

AutoStartManager autoStartManager = LaunchAtStartupManager();

class DesktopWindowTitleBinder {
  DesktopWindowTitleBinder({
    required this.titleOf,
    required this.artistOf,
    this.appName = AppConfig.appName,
    Future<void> Function(String title)? setTitle,
  }) : _setTitle = setTitle;

  final String? Function() titleOf;

  final String? Function() artistOf;

  final String appName;

  final Future<void> Function(String title)? _setTitle;

  Listenable? _listenable;
  VoidCallback? _listener;
  String? _lastTitle;

  void attach(Listenable listenable) {
    detach();
    _listenable = listenable;
    _listener = _update;
    listenable.addListener(_listener!);
    _update();
  }

  void detach() {
    final listenable = _listenable;
    final listener = _listener;
    if (listenable != null && listener != null) {
      listenable.removeListener(listener);
    }
    _listenable = null;
    _listener = null;
  }

  void _update() {
    final next = formatDesktopWindowTitle(
      songTitle: titleOf(),
      artist: artistOf(),
      appName: appName,
    );

    if (next == _lastTitle) return;
    _lastTitle = next;
    final setter = _setTitle ?? (String title) => windowManager.setTitle(title);
    unawaited(setter(next));
  }
}
