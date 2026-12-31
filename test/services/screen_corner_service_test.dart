import 'package:flutter_test/flutter_test.dart';
import 'package:coolquack_music/services/screen_corner_service.dart';

void main() {
  group('ScreenCornerService.sheetRadiusFor', () {
    test('大圆角机型跟随屏幕圆角并限制上限', () {
      expect(ScreenCornerService.sheetRadiusFor(24), 24);
      expect(ScreenCornerService.sheetRadiusFor(48), 32);
    });

    test('圆角很小的机型使用小圆角圆角矩形', () {
      expect(ScreenCornerService.sheetRadiusFor(6), 10);
      expect(ScreenCornerService.sheetRadiusFor(10), 10);
    });

    test('默认值为 28', () {
      expect(ScreenCornerService.instance.sheetRadius.value, 28);
    });
  });
}
