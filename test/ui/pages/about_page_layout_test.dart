import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:coolquack_music/config/app_config.dart';
import 'package:coolquack_music/core/api_client_interface.dart';
import 'package:coolquack_music/services/music_api.dart';
import 'package:coolquack_music/ui/pages/about_page.dart';

class _NoopClient implements ApiClientInterface {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('关于页结构与更新日志二级页', (tester) async {
    tester.view.physicalSize = const Size(1080, 12000);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(home: AboutPage(api: MusicApi(_NoopClient()))),
    );
    await tester.pumpAndSettle();

    expect(find.text('CoolQuackMusic'), findsOneWidget);
    expect(find.text('检查更新'), findsOneWidget);
    expect(find.text('更新日志'), findsOneWidget);
    expect(find.text('开放源代码许可'), findsOneWidget);

    expect(find.text(AppConfig.appVersion), findsOneWidget);
    expect(find.text('历史日志'), findsNothing);

    expect(find.text('sdrmzf@163.com'), findsOneWidget);
    expect(find.text('感谢以下项目的作者与贡献者'), findsOneWidget);
    expect(find.text('参考项目'), findsNothing);
    expect(find.text('致谢与上游关系'), findsNothing);
    expect(find.text('免责声明'), findsNothing);

    await tester.tap(find.text('更新日志'));
    await tester.pumpAndSettle();
    expect(find.text('历史日志'), findsOneWidget);
    expect(find.text('参考项目'), findsNothing);
  });
}
