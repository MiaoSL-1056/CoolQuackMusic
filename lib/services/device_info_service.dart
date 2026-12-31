import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class DeviceInfoService {
  const DeviceInfoService();

  static const MethodChannel _channel = MethodChannel('coolquack_music/device');

  static bool get isSupportedPlatform {
    return !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  }

  Future<bool?> isAutomotive({
    Duration timeout = const Duration(milliseconds: 800),
  }) async {
    if (!isSupportedPlatform) return false;
    try {
      return await _channel.invokeMethod<bool>('isAutomotive').timeout(timeout);
    } on TimeoutException {
      return null;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    } catch (_) {
      return null;
    }
  }
}
