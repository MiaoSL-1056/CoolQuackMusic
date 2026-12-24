// 启动打开页面：CoolQuack 默认收藏，MD3 默认推荐；持久化并随重启恢复。
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shiyin_music/controllers/theme_controller.dart';
import 'package:shiyin_music/models/music_models.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('CoolQuack 默认收藏', () async {
    SharedPreferences.setMockInitialValues({});
    final theme = ThemeController();
    await theme.load();

    expect(theme.uiStyle, UiStyle.coolQuack);
    expect(theme.startupPage, StartupPage.favorite);
    expect(theme.startupPage.label, '收藏');
  });

  test('MD3 默认推荐', () async {
    SharedPreferences.setMockInitialValues({'theme.ui_style': 'material'});
    final theme = ThemeController();
    await theme.load();

    expect(theme.uiStyle, UiStyle.material);
    expect(theme.startupPage, StartupPage.recommended);
  });

  test('切到「我的」：状态与持久化同步，重新加载后保持', () async {
    SharedPreferences.setMockInitialValues({});
    final first = ThemeController();
    await first.load();

    await first.setStartupPage(StartupPage.mine);
    expect(first.startupPage, StartupPage.mine);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('theme.startup_page'), 'mine');

    // 新实例重新加载 = 模拟应用重启。
    final second = ThemeController();
    await second.load();
    expect(second.startupPage, StartupPage.mine);
  });

  test('非法持久化值回落本主题默认', () async {
    SharedPreferences.setMockInitialValues({'theme.startup_page': 'nope'});
    final theme = ThemeController();
    await theme.load();

    expect(theme.startupPage, StartupPage.favorite);
  });

  test('键被写成非字符串时不抛错，回落推荐且其余设置照常加载', () async {
    SharedPreferences.setMockInitialValues({
      'theme.startup_page': 123,
      'theme.font_scale': 1.2,
    });
    final theme = ThemeController();
    await theme.load();

    expect(theme.startupPage, StartupPage.favorite);
    expect(theme.fontScale, 1.2, reason: '单个脏键不能中断整段设置恢复');
  });

  for (final page in [StartupPage.mine, StartupPage.rank]) {
    test('MD3 显式选过 ${page.name} 后切到 CQ 默认收藏，切回 MD3 仍保留', () async {
      SharedPreferences.setMockInitialValues({'theme.ui_style': 'material'});
      final theme = ThemeController();
      await theme.load();
      expect(theme.startupPage, StartupPage.recommended);

      await theme.setStartupPage(page);
      await theme.setUiStyle(UiStyle.coolQuack);
      await pumpEventQueue();
      expect(
        theme.startupPage,
        StartupPage.favorite,
        reason: 'MD3 的选择不能带进从未改过启动页的 CQ',
      );

      await theme.setUiStyle(UiStyle.material);
      await pumpEventQueue();
      expect(theme.startupPage, page, reason: 'MD3 自己的选择不能被切换丢掉');
    });
  }

  for (final page in [StartupPage.download, StartupPage.mine]) {
    test('CQ 主动改成 ${page.name} 后切 MD3 再切回 CQ 仍保留，重启后也保留', () async {
      SharedPreferences.setMockInitialValues({});
      final theme = ThemeController();
      await theme.load();
      expect(theme.uiStyle, UiStyle.coolQuack);
      expect(theme.startupPage, StartupPage.favorite);

      await theme.setStartupPage(page);
      await theme.setUiStyle(UiStyle.material);
      await pumpEventQueue();
      expect(theme.uiStyle, UiStyle.material);
      expect(theme.startupPage, StartupPage.recommended);

      await theme.setUiStyle(UiStyle.coolQuack);
      await pumpEventQueue();
      expect(theme.startupPage, page);

      // 新实例重新加载 = 模拟应用重启。
      final restarted = ThemeController();
      await restarted.load();
      expect(restarted.uiStyle, UiStyle.coolQuack);
      expect(restarted.startupPage, page);
    });
  }

  test('旧数据：MD3 显式选的排行榜迁移后切 CQ 仍默认收藏，切回 MD3 保留', () async {
    SharedPreferences.setMockInitialValues({
      'theme.ui_style': 'material',
      'theme.startup_page': 'rank',
      'theme.startup_page_explicit': true,
    });
    final theme = ThemeController();
    await theme.load();
    expect(theme.startupPage, StartupPage.rank);

    await theme.setUiStyle(UiStyle.coolQuack);
    await pumpEventQueue();
    expect(theme.startupPage, StartupPage.favorite);

    await theme.setUiStyle(UiStyle.material);
    await pumpEventQueue();
    expect(theme.startupPage, StartupPage.rank);
  });

  test('旧数据：CQ 未显式选择过的推荐迁移为收藏', () async {
    SharedPreferences.setMockInitialValues({
      'theme.ui_style': 'cool_quack',
      'theme.startup_page': 'recommend',
    });
    final theme = ThemeController();
    await theme.load();

    expect(theme.startupPage, StartupPage.favorite);
  });

  test('主题专属键为非法值或坏类型时不抛错，回落该主题默认', () async {
    SharedPreferences.setMockInitialValues({
      'theme.ui_style': 'material',
      'theme.startup_page_material': 'rank',
      'theme.startup_page_material_explicit': true,
      'theme.startup_page_cool_quack': 123,
      'theme.startup_page_cool_quack_explicit': 'yes',
      'theme.startup_page': ['bad'],
      'theme.font_scale': 1.2,
    });
    final theme = ThemeController();
    await theme.load();
    expect(theme.startupPage, StartupPage.rank);

    await theme.setUiStyle(UiStyle.coolQuack);
    await pumpEventQueue();
    expect(theme.startupPage, StartupPage.favorite);
    expect(theme.fontScale, 1.2);
  });

  test('非法字符串持久化到主题专属键时回落该主题默认', () async {
    SharedPreferences.setMockInitialValues({
      'theme.ui_style': 'cool_quack',
      'theme.startup_page_cool_quack': 'nope',
    });
    final theme = ThemeController();
    await theme.load();

    expect(theme.startupPage, StartupPage.favorite);
  });

  test('页面到 shell 索引 / 桌面首页子 tab 的映射', () {
    expect(StartupPage.mine.shellIndex, 0);
    expect(StartupPage.recommended.shellIndex, 1);
    expect(StartupPage.rank.shellIndex, 2);
    expect(StartupPage.radio.shellIndex, 3);
    // CoolQuack 子页映射
    expect(StartupPage.favorite.coolTab, 0);
    expect(StartupPage.download.coolTab, 0);
    expect(StartupPage.download.coolDownload, isTrue);
    expect(StartupPage.recommended.coolTab, 2);
    expect(StartupPage.mine.coolTab, 1);

    expect(StartupPage.recommended.desktopHomeTab, 0);
    expect(StartupPage.rank.desktopHomeTab, 1);
    expect(StartupPage.radio.desktopHomeTab, 2);
    // 「我的」在桌面走 library 分区，不消费子 tab 值。
    expect(StartupPage.mine.desktopHomeTab, 0);
  });
}
