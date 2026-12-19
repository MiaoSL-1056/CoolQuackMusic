import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shiyin_music/controllers/theme_controller.dart';

/// 界面主题（默认 / CoolQuack）：切到 CoolQuack 强制默认主题色，
/// 切回默认 UI 恢复之前的配色；重启后保持。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('CoolQuack 主题固定默认色，切回默认 UI 恢复原配色', () async {
    SharedPreferences.setMockInitialValues({});
    final theme = ThemeController();
    await theme.load();
    expect(theme.uiStyle, UiStyle.material);

    const oldRed = Color(0xFFFF1744);
    await theme.setSeedColor(oldRed);
    expect(theme.seedColor, oldRed);

    await theme.setUiStyle(UiStyle.coolQuack);
    expect(theme.isCoolQuack, isTrue);
    expect(theme.seedColor, ThemeController.defaultSeedColor);
    // CoolQuack 期间改色应被忽略。
    await theme.setSeedColor(const Color(0xFF00C853));
    expect(theme.seedColor, ThemeController.defaultSeedColor);

    // 重启仍是 CoolQuack + 默认色。
    final restarted = ThemeController();
    await restarted.load();
    expect(restarted.uiStyle, UiStyle.coolQuack);
    expect(restarted.seedColor, ThemeController.defaultSeedColor);

    // 切回默认 UI：恢复之前保存的红色。
    await restarted.setUiStyle(UiStyle.material);
    expect(restarted.uiStyle, UiStyle.material);
    expect(restarted.seedColor, oldRed);

    final after = ThemeController();
    await after.load();
    expect(after.uiStyle, UiStyle.material);
    expect(after.seedColor, oldRed);
  });
}
