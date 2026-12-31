import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

enum FolderOpenOutcome {
  opened,

  picker,

  appPrivate,

  unsupported,

  unavailable,

  failed,
}

class FolderLauncher {
  const FolderLauncher._();

  static const MethodChannel channel = MethodChannel('coolquack_music/folder');

  static Future<FolderOpenOutcome> openDirectory(String path) async {
    try {
      final code = await channel.invokeMethod<String>(
        'openDirectory',
        <String, Object?>{'path': path},
      );
      return fromCode(code);
    } on MissingPluginException {
      debugPrint('[FolderLauncher] 原生通道未注册，按不可用处理: $path');
    } on PlatformException catch (error) {
      debugPrint('[FolderLauncher] 打开目录失败: $error');
    }
    return FolderOpenOutcome.failed;
  }

  @visibleForTesting
  static FolderOpenOutcome fromCode(String? code) {
    return switch (code) {
      'opened' => FolderOpenOutcome.opened,
      'picker' => FolderOpenOutcome.picker,
      'appPrivate' => FolderOpenOutcome.appPrivate,
      'unsupported' => FolderOpenOutcome.unsupported,
      'unavailable' => FolderOpenOutcome.unavailable,
      _ => FolderOpenOutcome.failed,
    };
  }
}
