import 'package:flutter_test/flutter_test.dart';
import 'package:coolquack_music/ui/form_factor.dart';

void main() {
  tearDown(() {
    debugDesktopFormFactorOverride = null;
  });

  test('默认跟随平台（测试宿主为 Windows 桌面）', () {
    debugDesktopFormFactorOverride = null;

    expect(isDesktopFormFactor, isTrue);
  });

  test('override 强制非桌面', () {
    debugDesktopFormFactorOverride = false;
    expect(isDesktopFormFactor, isFalse);
  });

  test('override 强制桌面', () {
    debugDesktopFormFactorOverride = true;
    expect(isDesktopFormFactor, isTrue);
  });

  test('isDesktopPlatform 真实反映宿主平台', () {
    expect(isDesktopPlatform, isTrue);
    debugDesktopFormFactorOverride = false;

    expect(isDesktopPlatform, isTrue);
  });
}
