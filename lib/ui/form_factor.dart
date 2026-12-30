import 'os_detect_web.dart' if (dart.library.io) 'os_detect_io.dart';

bool? debugDesktopFormFactorOverride;

const bool _forceMobile = bool.fromEnvironment('FORCE_MOBILE');

final bool _osIsDesktop = hostIsDesktop;

bool get isDesktopPlatform => _osIsDesktop;

bool get isDesktopFormFactor {
  if (debugDesktopFormFactorOverride != null) {
    return debugDesktopFormFactorOverride!;
  }
  if (_forceMobile) {
    return false;
  }
  return _osIsDesktop;
}
