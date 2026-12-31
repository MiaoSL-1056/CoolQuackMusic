import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class ScreenCornerService {
  ScreenCornerService._();

  static final ScreenCornerService instance = ScreenCornerService._();

  static const MethodChannel _channel = MethodChannel('coolquack_music/screen');

  static const double _fallbackSheetRadius = 28;

  final ValueNotifier<double> sheetRadius = ValueNotifier<double>(
    _fallbackSheetRadius,
  );

  double _deviceRadius = 0;

  Future<void> refresh() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      final value = await _channel.invokeMethod<num>('getScreenCornerRadius');
      final radius = value?.toDouble() ?? 0;
      if (radius <= 0) return;
      _deviceRadius = radius;
      sheetRadius.value = _sheetRadiusFor(radius);
    } on PlatformException {
    } on MissingPluginException {}
  }

  static double _sheetRadiusFor(double deviceRadius) {
    if (deviceRadius <= 10) {
      return 10;
    }
    return deviceRadius.clamp(12, 32).toDouble();
  }

  @visibleForTesting
  double get deviceRadius => _deviceRadius;

  @visibleForTesting
  static double sheetRadiusFor(double deviceRadius) =>
      _sheetRadiusFor(deviceRadius);
}
