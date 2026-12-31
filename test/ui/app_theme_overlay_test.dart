import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:coolquack_music/ui/app_theme.dart';

void main() {
  group('AppBarTheme.systemOverlayStyle', () {
    test('亮色/暗色主题的 Android 前景亮度与 iOS 背景亮度互为镜像', () {
      final light = AppTheme.light().appBarTheme.systemOverlayStyle;
      final dark = AppTheme.dark().appBarTheme.systemOverlayStyle;

      expect(light, isNotNull);
      expect(dark, isNotNull);

      expect(light!.statusBarBrightness, Brightness.light);
      expect(light.statusBarIconBrightness, Brightness.dark);

      expect(dark!.statusBarBrightness, Brightness.dark);
      expect(dark.statusBarIconBrightness, Brightness.light);

      expect(light.statusBarBrightness, isNot(light.statusBarIconBrightness));
      expect(dark.statusBarBrightness, isNot(dark.statusBarIconBrightness));
    });

    test('AppBar 透明背景 + 导航栏颜色跟随主题 surface', () {
      for (final theme in [AppTheme.light(), AppTheme.dark()]) {
        final style = theme.appBarTheme.systemOverlayStyle!;
        expect(style.statusBarColor, Colors.transparent);
        expect(style.systemNavigationBarColor, theme.colorScheme.surface);
        expect(
          style.systemNavigationBarIconBrightness,
          theme.colorScheme.brightness == Brightness.dark
              ? Brightness.light
              : Brightness.dark,
        );
      }
    });
  });
}
