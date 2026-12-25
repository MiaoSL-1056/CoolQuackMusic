import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shiyin_music/config/app_config.dart';
import 'package:shiyin_music/controllers/theme_controller.dart';
import 'package:shiyin_music/core/api_client_interface.dart';
import 'package:shiyin_music/services/music_api.dart';
import 'package:shiyin_music/ui/cool/cool_widgets.dart';
import 'package:shiyin_music/ui/cool/cool_theme.dart';
import 'package:shiyin_music/ui/pages/about_page.dart';

class _NoopClient implements ApiClientInterface {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _repoUrl = 'https://github.com/MiaoSL-1056/CoolQuackMusic';
const _repoDisplay = 'MiaoSL-1056/CoolQuackMusic';

Future<void> _pumpAbout(WidgetTester tester, {ThemeData? theme}) async {
  tester.view.physicalSize = const Size(1080, 14000);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    MaterialApp(
      theme: theme,
      home: AboutPage(api: MusicApi(_NoopClient())),
    ),
  );
  await tester.pumpAndSettle();
}

/// 关于页改版：仓库链接取代旧简介，更新日志按版本卡片展示。
void main() {
  testWidgets('关于页只显示仓库链接，并进入卡片式更新日志', (tester) async {
    await _pumpAbout(tester);

    expect(find.text('一个第三方音乐客户端 v${AppConfig.appVersion}'), findsNothing);
    expect(find.text(_repoDisplay), findsOneWidget);
    expect(find.text(_repoUrl), findsNothing);
    expect(find.text('CoolQuackMusic 仓库'), findsNothing);
    expect(find.text('作者MiaoSL'), findsNothing);
    expect(find.text('v${AppConfig.appVersion}'), findsOneWidget);
    expect(
      find.textContaining('CoolQuack v${AppConfig.appVersion}'),
      findsNothing,
    );
    expect(find.text('历史日志'), findsNothing);

    await tester.tap(find.text('更新日志'));
    await tester.pumpAndSettle();

    // 最新版本默认展开且突出，历史版本各自独立折叠。
    expect(find.byType(ExpansionTile), findsNothing);
    expect(find.text('历史日志'), findsOneWidget);
    expect(find.text('最新版本'), findsOneWidget);
    expect(find.text('v1.1.5(33)'), findsOneWidget);
    expect(find.textContaining('添加侧栏无框极简样式'), findsOneWidget);
    expect(find.textContaining('登录/音源反复返工'), findsNothing);
    expect(find.text('v1.33'), findsNothing);
    expect(find.text('v1.32'), findsNothing);
    expect(find.text('v1.31'), findsOneWidget);
    expect(find.text('v1.29'), findsOneWidget);
    expect(find.text('v1.28'), findsOneWidget);
    expect(find.textContaining('添加真实折射玻璃'), findsNothing);
    expect(find.text('v0.9'), findsNothing);

    await tester.tap(find.text('v1.28'));
    await tester.pumpAndSettle();

    expect(find.textContaining('添加真实折射玻璃'), findsOneWidget);
    expect(find.textContaining('添加常驻侧栏与播放框'), findsNothing);
  });

  testWidgets('CQ 更新日志二级页使用透明顶栏与玻璃卡片', (tester) async {
    SharedPreferences.setMockInitialValues({'theme.ui_style': 'cool_quack'});
    final controller = ThemeController();
    await controller.load();
    await _pumpAbout(tester, theme: coolThemeData(brightness: Brightness.dark));

    await tester.tap(find.text('更新日志'));
    await tester.pumpAndSettle();

    final appBar = tester.widget<AppBar>(find.byType(AppBar));
    expect(appBar.backgroundColor, Colors.transparent);
    expect(find.byType(CoolGlassPanel), findsAtLeastNWidgets(3));
    expect(find.text('v1.1.5(33)'), findsOneWidget);
  });

  testWidgets('许可页面在 CQ 主题下使用不透明表面，保留应用信息与返回键', (tester) async {
    await _pumpAbout(tester, theme: coolThemeData(brightness: Brightness.dark));

    await tester.tap(find.text('开放源代码许可'));
    await tester.pumpAndSettle();

    expect(find.byType(LicensePage), findsOneWidget);
    expect(find.text('开放源代码许可'), findsOneWidget);
    final pageContext = tester.element(find.byType(LicensePage));
    final localTheme = Theme.of(pageContext);
    expect(localTheme.scaffoldBackgroundColor, localTheme.colorScheme.surface);
    expect(localTheme.scaffoldBackgroundColor, isNot(Colors.transparent));
    expect(
      localTheme.appBarTheme.backgroundColor,
      localTheme.colorScheme.surface,
    );
    expect(find.text('CoolquackMusic'), findsOneWidget);
    expect(find.text('作者MiaoSL'), findsNothing);
    expect(find.text(AppConfig.appName), findsNothing);
    expect(find.text('v${AppConfig.appVersion}'), findsNothing);
    expect(find.textContaining('第三方音乐客户端'), findsNothing);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('关于'), findsOneWidget);
  });
}
