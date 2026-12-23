import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shiyin_music/controllers/theme_controller.dart';
import 'package:shiyin_music/models/music_models.dart';

/// 界面主题：默认 CoolQuack；MD3 可改配色/模式，切回 CoolQuack 保留当前深浅模式。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('默认 CoolQuack；MD3 可改色/模式，切回 CoolQuack 恢复原值', () async {
    SharedPreferences.setMockInitialValues({});
    final theme = ThemeController();
    await theme.load();
    expect(theme.uiStyle, UiStyle.coolQuack);
    expect(theme.startupPage, StartupPage.favorite);

    await theme.setUiStyle(UiStyle.material);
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
    // CQ 也允许切换深浅模式：切入时保留原模式，不再强制日间。
    expect(theme.themeMode, ThemeMode.dark);
    expect(theme.googlePalette, isFalse);
    await theme.setSeedColor(const Color(0xFF00C853));
    await theme.setThemeMode(ThemeMode.system);
    await theme.setGooglePalette(true);
    expect(theme.seedColor, ThemeController.defaultSeedColor);
    expect(theme.themeMode, ThemeMode.system);
    expect(theme.googlePalette, isTrue);

    final restarted = ThemeController();
    await restarted.load();
    expect(restarted.uiStyle, UiStyle.coolQuack);
    expect(restarted.seedColor, ThemeController.defaultSeedColor);
    expect(restarted.themeMode, ThemeMode.system);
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
