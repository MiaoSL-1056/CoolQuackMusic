import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiyin_music/config/app_config.dart';
import 'package:shiyin_music/core/api_client_interface.dart';
import 'package:shiyin_music/services/music_api.dart';
import 'package:shiyin_music/ui/cool/cool_theme.dart';
import 'package:shiyin_music/ui/pages/about_page.dart';

class _NoopClient implements ApiClientInterface {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}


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
    expect(find.text('CoolQuackMusic'), findsOneWidget);
    expect(find.text('CoolQuackMusic 仓库'), findsNothing);
    expect(
      find.text('作者 MiaoSL  v${AppConfig.appVersion}版本'),
      findsOneWidget,
    );
    expect(find.text('历史日志'), findsNothing);

    await tester.tap(find.text('更新日志'));
    await tester.pumpAndSettle();

    // 最新版本默认展开且突出，历史版本各自独立折叠。
    expect(find.byType(ExpansionTile), findsNothing);
    expect(find.text('历史日志'), findsOneWidget);
    expect(find.text('最新版本'), findsOneWidget);
    expect(find.text('v2.0'), findsOneWidget);
    expect(find.textContaining('以 v1.31 为基线'), findsOneWidget);
    expect(find.text('v1.31'), findsOneWidget);
    expect(find.text('v1.9'), findsOneWidget);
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
    expect(find.text(AppConfig.appName), findsWidgets);
    expect(find.text('v${AppConfig.appVersion}'), findsOneWidget);
    expect(find.textContaining('作者 MiaoSL'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('关于'), findsOneWidget);
  });
}
