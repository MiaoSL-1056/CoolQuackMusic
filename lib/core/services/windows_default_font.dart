import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class WindowsDefaultFont {
  static const String family = 'WindowsSourceHanSansCNMedium';
  static String? _loadedFamily;
  static bool _attempted = false;

  static String? get loadedFamily => _loadedFamily;

  static Future<void> load({String? fontFilePath}) async {
    if (!Platform.isWindows || _attempted) return;
    _attempted = true;
    final separator = Platform.pathSeparator;
    final directory = File(Platform.resolvedExecutable).parent.path;
    final fontDirectory =
        '$directory${separator}data${separator}fonts$separator';
    final file = File(
      fontFilePath ?? '${fontDirectory}SOURCEHANSANSCN-MEDIUM.OTF',
    );
    try {
      final bytes = await file.readAsBytes();
      final loader = FontLoader(family)
        ..addFont(Future.value(ByteData.sublistView(bytes)));
      await loader.load();
      _loadedFamily = family;
    } catch (error) {
      debugPrint('[WindowsDefaultFont] 字体未加载: $error');
    }
  }
}
