import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shiyin_music/controllers/theme_controller.dart';

/// 界面主题（默认 / CoolQuack）：固定默认色 + 日间模式，切回默认全部恢复。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('CoolQuack 固定默认色/日间，切回恢复原配色与原模式', () async {
    SharedPreferences.setMockInitialValues({});
    final theme = ThemeController();
    await theme.load();
    expect(theme.uiStyle, UiStyle.material);

    const oldRed = Color(0xFFFF1744);
    await theme.setSeedColor(oldRed);
    await theme.setThemeMode(ThemeMode.dark);
    await theme.setGooglePalette(false);
    expect(theme.seedColor, oldRed);
    expect(theme.themeMode, ThemeMode.dark);
    expect(theme.googlePalette, isFalse);

    await theme.setUiStyle(UiStyle.coolQuack);
    expect(theme.isCoolQuack, isTrue);
    expect(theme.seedColor, ThemeController.defaultSeedColor);
    expect(theme.themeMode, ThemeMode.light);
    expect(theme.googlePalette, isTrue);
    await theme.setSeedColor(const Color(0xFF00C853));
    await theme.setThemeMode(ThemeMode.system);
    await theme.setGooglePalette(false);
    expect(theme.seedColor, ThemeController.defaultSeedColor);
    expect(theme.themeMode, ThemeMode.light);
    expect(theme.googlePalette, isTrue);

    final restarted = ThemeController();
    await restarted.load();
    expect(restarted.uiStyle, UiStyle.coolQuack);
    expect(restarted.seedColor, ThemeController.defaultSeedColor);
    expect(restarted.themeMode, ThemeMode.light);
    expect(restarted.googlePalette, isTrue);

    await restarted.setUiStyle(UiStyle.material);
    expect(restarted.seedColor, oldRed);
    expect(restarted.themeMode, ThemeMode.dark);
    expect(restarted.googlePalette, isFalse);

    final after = ThemeController();
    await after.load();
    expect(after.uiStyle, UiStyle.material);
    expect(after.seedColor, oldRed);
    expect(after.themeMode, ThemeMode.dark);
    expect(after.googlePalette, isFalse);
  });
}
