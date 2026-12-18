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

/// 关于页布局回归：版本说明下方的仓库链接、卡片顺序（参考项目 → 免责声明 →
/// 更新日志）与历史版本收起后的紧凑标题栏高度。
void main() {
  testWidgets('关于页顺序 / GitHub 链接 / 历史版本折叠高度', (tester) async {
    tester.view.physicalSize = const Size(1080, 12000);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(home: AboutPage(api: MusicApi(_NoopClient()))),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('一个第三方酷狗概念版应用的 v${AppConfig.appVersion} 版本'),
      findsOneWidget,
    );
    expect(
      find.text(AppConfig.githubRepoUrl.replaceFirst('https://', '')),
      findsOneWidget,
    );

    final referenceY = tester.getTopLeft(find.text('参考项目')).dy;
    final disclaimerY = tester.getTopLeft(find.text('免责声明')).dy;
    final changelogY = tester.getTopLeft(find.text('更新日志')).dy;
    expect(referenceY, lessThan(disclaimerY));
    expect(disclaimerY, lessThan(changelogY));

    // 历史版本 v1.8 收起后的标题栏高度应为压低的 40。
    final tile = find
        .ancestor(of: find.text('v1.8'), matching: find.byType(ListTile))
        .first;
    expect(tester.getSize(tile).height, 40);
    // 最新版本默认展开（列表首项为当前版本）。
    final tiles = tester.widgetList<ExpansionTile>(find.byType(ExpansionTile));
    expect(tiles.first.initiallyExpanded, isTrue);
    expect(tiles.skip(1).every((t) => !t.initiallyExpanded), isTrue);
  });
}
