import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:coolquack_music/controllers/player_controller.dart';
import 'package:coolquack_music/controllers/theme_controller.dart';
import 'package:coolquack_music/models/music_models.dart';
import 'package:coolquack_music/ui/settings/car_display_settings_section.dart';
import 'package:coolquack_music/ui/settings/settings_widgets.dart';

class _FakePlayerController extends ChangeNotifier implements PlayerController {
  @override
  CarPlayerLayout carPlayerLayout = CarPlayerLayout.immersive;

  final List<CarPlayerLayout> applied = <CarPlayerLayout>[];

  @override
  Future<void> setCarPlayerLayout(CarPlayerLayout layout) async {
    applied.add(layout);
    carPlayerLayout = layout;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget _host(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  late _FakePlayerController player;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'theme.ui_style': 'material',
    });
    ThemeController();
    player = _FakePlayerController();
  });

  testWidgets('渲染「播放页版式」行，副标题带当前档位', (tester) async {
    await tester.pumpWidget(
      _host(
        SingleChildScrollView(
          child: CarDisplaySettingsSection(
            theme: ThemeController.instance,
            player: player,
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('播放页版式'), findsOneWidget);
    expect(find.text('沉浸  大封面 + 全屏歌词，顶栏极简（md3Music 风）'), findsOneWidget);
  });

  testWidgets('点开可选沉浸/分栏，选中分栏后写回控制器', (tester) async {
    await tester.pumpWidget(
      _host(
        SingleChildScrollView(
          child: CarDisplaySettingsSection(
            theme: ThemeController.instance,
            player: player,
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.text('播放页版式'));
    await tester.pumpAndSettle();

    expect(find.text('分栏'), findsOneWidget);
    expect(find.text('沉浸'), findsWidgets);

    await tester.tap(find.text('分栏'));
    await tester.pumpAndSettle();

    expect(player.applied, <CarPlayerLayout>[CarPlayerLayout.split]);
  });

  testWidgets('选中分栏后，瓦片副标题立即刷新（不等重开页面）', (tester) async {
    await tester.pumpWidget(
      _host(
        SingleChildScrollView(
          child: CarDisplaySettingsSection(
            theme: ThemeController.instance,
            player: player,
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.text('播放页版式'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('分栏'));
    await tester.pumpAndSettle();

    expect(find.text('分栏  左封面右歌词，歌名压在歌词上方'), findsOneWidget);
  });

  testWidgets('分隔线不重复，且版式行与顶部留白行之间有分隔', (tester) async {
    await tester.pumpWidget(
      _host(
        SingleChildScrollView(
          child: CarDisplaySettingsSection(
            theme: ThemeController.instance,
            player: player,
          ),
        ),
      ),
    );
    await tester.pump();

    double topOf(String text) => tester.getTopLeft(find.text(text)).dy;
    double bottomOf(String text) => tester.getBottomLeft(find.text(text)).dy;
    final dividerYs = <double>[
      for (
        var i = 0;
        i <
            tester
                .widgetList<SettingsDivider>(find.byType(SettingsDivider))
                .length;
        i++
      )
        tester.getTopLeft(find.byType(SettingsDivider).at(i)).dy,
    ];

    expect(
      dividerYs.where((y) => y > bottomOf('界面缩放') && y < topOf('播放页版式')).length,
      1,
    );

    expect(
      dividerYs
          .where((y) => y > bottomOf('播放页版式') && y < topOf('顶部安全留白'))
          .length,
      1,
    );
  });

  testWidgets('没传 player 时不渲染该行（老调用点/测试不受影响）', (tester) async {
    await tester.pumpWidget(
      _host(
        SingleChildScrollView(
          child: CarDisplaySettingsSection(theme: ThemeController.instance),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('播放页版式'), findsNothing);
    expect(find.text('界面缩放'), findsOneWidget);
  });
}
