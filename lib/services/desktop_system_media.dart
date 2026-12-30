import 'dart:async';
import 'dart:io';

import 'package:audio_service_platform_interface/audio_service_platform_interface.dart';
import 'package:audio_service_win/audio_service_win.dart';
import 'package:audio_service_mpris/audio_service_mpris.dart';
import 'package:flutter/foundation.dart';

void registerDesktopSystemMediaPlatform() {
  if (kIsWeb) return;
  if (Platform.isWindows) {
    AudioServicePlatform.instance = _SafeAudioServiceWin();
  } else if (Platform.isLinux) {
    AudioServicePlatform.instance = _SafeAudioServiceMpris();
  }
}

class _SafeAudioServiceWin extends AudioServiceWin {
  var _broken = false;

  @override
  Future<void> configure(ConfigureRequest request) async {
    try {
      await super.configure(request);
    } catch (error) {
      _broken = true;
      debugPrint('[SystemMedia] Windows SMTC 初始化失败，系统媒体控件降级: $error');
    }
  }

  @override
  Future<void> setMediaItem(SetMediaItemRequest request) async {
    if (_broken) return;
    try {
      await super.setMediaItem(request);
    } catch (error) {
      debugPrint('[SystemMedia] SMTC setMediaItem 失败: $error');
    }
  }

  @override
  Future<void> setState(SetStateRequest request) async {
    if (_broken) return;
    try {
      await super.setState(request);
    } catch (error) {
      debugPrint('[SystemMedia] SMTC setState 失败: $error');
    }
  }
}

class _SafeAudioServiceMpris extends AudioServiceMpris {
  var _broken = false;

  @override
  Future<void> configure(ConfigureRequest request) async {
    try {
      await super.configure(request);
    } catch (error) {
      _broken = true;
      debugPrint(
        '[SystemMedia] Linux MPRIS 初始化失败（无 D-Bus 会话？），系统媒体控件降级: $error',
      );
    }
  }

  @override
  Future<void> setMediaItem(SetMediaItemRequest request) async {
    if (_broken) return;
    try {
      await super.setMediaItem(request);
    } catch (error) {
      debugPrint('[SystemMedia] MPRIS setMediaItem 失败: $error');
    }
  }

  @override
  Future<void> setState(SetStateRequest request) async {
    if (_broken) return;
    try {
      await super.setState(request);
    } catch (error) {
      debugPrint('[SystemMedia] MPRIS setState 失败: $error');
    }
  }
}
