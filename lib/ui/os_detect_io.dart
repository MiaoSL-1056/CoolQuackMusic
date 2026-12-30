import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;

bool get hostIsDesktop =>
    !kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux);
