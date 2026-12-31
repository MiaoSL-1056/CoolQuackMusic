import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

@immutable
class AndroidStorageAccessStatus {
  const AndroidStorageAccessStatus({
    required this.sdkInt,
    required this.granted,
    required this.canRequest,
  });

  static const AndroidStorageAccessStatus notAndroid =
      AndroidStorageAccessStatus(sdkInt: 0, granted: true, canRequest: false);

  static const AndroidStorageAccessStatus unavailable =
      AndroidStorageAccessStatus(sdkInt: 0, granted: false, canRequest: false);

  final int sdkInt;

  final bool granted;

  final bool canRequest;

  bool get supported => granted || canRequest;

  @override
  String toString() =>
      'AndroidStorageAccessStatus(sdkInt: $sdkInt, granted: $granted, '
      'canRequest: $canRequest)';
}

class AndroidStorageAccess {
  const AndroidStorageAccess._();

  static const MethodChannel channel = MethodChannel('coolquack_music/storage');

  @visibleForTesting
  static bool? debugForceAndroid;

  static bool get _isAndroid => debugForceAndroid ?? Platform.isAndroid;

  static Future<AndroidStorageAccessStatus> status() async {
    if (!_isAndroid) return AndroidStorageAccessStatus.notAndroid;
    try {
      final raw = await channel.invokeMapMethod<String, Object?>('getStatus');
      if (raw == null) return AndroidStorageAccessStatus.unavailable;
      return AndroidStorageAccessStatus(
        sdkInt: (raw['sdkInt'] as num?)?.toInt() ?? 0,
        granted: raw['granted'] == true,
        canRequest: raw['canRequest'] == true,
      );
    } on MissingPluginException {
      debugPrint('[AndroidStorageAccess] 原生存储通道未注册，按不可用处理');
    } on PlatformException catch (error) {
      debugPrint('[AndroidStorageAccess] 读取存储权限状态失败: $error');
    }
    return AndroidStorageAccessStatus.unavailable;
  }

  static Future<bool> hasSharedStorageAccess() async =>
      (await status()).granted;

  static Future<bool> requestAccess() async {
    if (!_isAndroid) return true;
    try {
      final granted = await channel.invokeMethod<bool>('requestAccess');
      return granted ?? false;
    } on MissingPluginException {
      debugPrint('[AndroidStorageAccess] 原生存储通道未注册，无法申请权限');
    } on PlatformException catch (error) {
      debugPrint('[AndroidStorageAccess] 申请存储权限失败: $error');
    }
    return false;
  }

  static Future<void> scanFile(String path) async {
    if (!_isAndroid || path.trim().isEmpty) return;
    try {
      await channel.invokeMethod<bool>('scanFile', {'path': path});
    } on MissingPluginException {
    } on PlatformException catch (error) {
      debugPrint('[AndroidStorageAccess] 媒体库扫描失败: $error');
    }
  }
}

bool isPathWithinDirectories(String path, Iterable<String> directories) {
  final normalizedPath = _normalizeDirectoryPath(path);
  if (normalizedPath.isEmpty) return false;
  for (final directory in directories) {
    final normalizedDir = _normalizeDirectoryPath(directory);
    if (normalizedDir.isEmpty) continue;
    if (normalizedPath == normalizedDir ||
        normalizedPath.startsWith('$normalizedDir/')) {
      return true;
    }
  }
  return false;
}

String _normalizeDirectoryPath(String path) {
  var normalized = path.trim().replaceAll('\\', '/');
  while (normalized.length > 1 && normalized.endsWith('/')) {
    normalized = normalized.substring(0, normalized.length - 1);
  }
  return normalized;
}
