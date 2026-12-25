import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiyin_music/config/app_config.dart';
import 'package:shiyin_music/core/api_client_interface.dart';
import 'package:shiyin_music/services/music_api.dart';
import 'package:shiyin_music/ui/pages/about_page.dart';

class _NoopClient implements ApiClientInterface {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// 关于页新结构：头部品牌、白卡双入口、底部邮箱与相关项目。
void main() {
  testWidgets('关于页结构与更新日志二级页', (tester) async {
    tester.view.physicalSize = const Size(1080, 12000);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(home: AboutPage(api: MusicApi(_NoopClient()))),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('https://github.com/MiaoSL-1056/CoolQuackMusic'),
      findsOneWidget,
    );
    expect(find.text('作者MiaoSL  v${AppConfig.appVersion}版本'), findsOneWidget);
    expect(find.text('更新日志'), findsOneWidget);
    expect(find.text('开放源代码许可'), findsOneWidget);
    // 列表不再展示前置图标，关于页直接进入二级页查看日志详情。
    expect(find.text('v${AppConfig.appVersion}'), findsNothing);
    expect(find.text('历史日志'), findsNothing);
    // 底部无容器区域显示邮箱与相关项目。
    expect(find.text('sdrmzf@163.com'), findsOneWidget);
    expect(find.text('相关项目'), findsOneWidget);
    expect(find.text('参考项目'), findsNothing);
    expect(find.text('致谢与上游关系'), findsNothing);
    expect(find.text('免责声明'), findsNothing);
    // 版本/作者行只在标题下方展示，页脚不再重复。
    expect(
      find.textContaining('CoolQuack v${AppConfig.appVersion}'),
      findsNothing,
    );

    await tester.tap(find.text('更新日志'));
    await tester.pumpAndSettle();
    expect(find.text('历史日志'), findsOneWidget);
    expect(find.text('参考项目'), findsNothing);
  });
}
