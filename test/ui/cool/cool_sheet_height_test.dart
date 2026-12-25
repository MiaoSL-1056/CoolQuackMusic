import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shiyin_music/controllers/theme_controller.dart';
import 'package:shiyin_music/ui/cool/cool_sheet.dart';
import 'package:shiyin_music/ui/cool/cool_theme.dart';
import 'package:shiyin_music/ui/cool/cool_widgets.dart';

void main() {
  testWidgets('CQ 底部弹层最高高度已抬高', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await ThemeController.instance.setUiStyle(UiStyle.coolQuack);
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: coolThemeData(brightness: Brightness.light),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => showCoolBottomSheet<void>(
                  context: context,
                  builder: (_) => const SizedBox(height: 700),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    final height = tester.getSize(find.byType(CoolGlassSheet)).height;
    expect(height, greaterThan(500), reason: '默认 9/16（约 450）不再限制高度');
    expect(height, lessThanOrEqualTo(800 * .9));
  });
}
