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

/// 关于页精简布局：仓库链接、当前版本展开、历史日志默认收起、点击后全部展开。
void main() {
  testWidgets('关于页精简 + 历史日志收纳框', (tester) async {
    tester.view.physicalSize = const Size(1080, 12000);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(home: AboutPage(api: MusicApi(_NoopClient()))),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('一个第三方音乐客户端 v${AppConfig.appVersion}'),
      findsOneWidget,
    );
    expect(
      find.text(AppConfig.githubRepoUrl.replaceFirst('https://', '')),
      findsOneWidget,
    );

    // 关于页不展示致谢/免责声明；参考项目框放在更新日志下方。
    expect(find.text('致谢与上游关系'), findsNothing);
    expect(find.text('免责声明'), findsNothing);
    expect(find.text('参考项目'), findsOneWidget);

    // 更新日志：当前版本默认展开，历史日志默认收起。
    expect(find.text('更新日志'), findsOneWidget);
    expect(find.text('v${AppConfig.appVersion}'), findsOneWidget);
    expect(find.text('历史日志'), findsOneWidget);
    expect(find.text('v1.8'), findsNothing);

    final tiles = tester.widgetList<ExpansionTile>(find.byType(ExpansionTile));
    expect(tiles.first.initiallyExpanded, isTrue);
    expect(tiles.last.initiallyExpanded, isFalse);

    // 点击历史日志收纳框，展开显示所有历史版本。
    await tester.tap(find.text('历史日志'));
    await tester.pumpAndSettle();
    expect(find.text('v1.8'), findsOneWidget);
    expect(find.text('v1.0'), findsOneWidget);
  });
}
