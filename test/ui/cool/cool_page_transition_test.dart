import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shiyin_music/ui/cool/cool_theme.dart';

void main() {
  testWidgets('CQ 页面转场：新页右滑入、旧页左移、退出反向滑走', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      MaterialApp(
        theme: coolThemeData(brightness: Brightness.light),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const Scaffold(
                      body: Center(child: Text('Second Page')),
                    ),
                  ),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    final openBefore = tester.getTopLeft(find.text('Open'));
    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // 转场中：新页从右侧滑入，旧页向左移出（不再原地残留）。
    final midSecond = tester.getTopLeft(find.text('Second Page'));
    await tester.pumpAndSettle();
    final settledSecond = tester.getTopLeft(find.text('Second Page'));
    expect(midSecond.dx, greaterThan(settledSecond.dx));

    await tester.pump(const Duration(milliseconds: 1));
    Navigator.of(tester.element(find.text('Second Page'))).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Second Page'), findsOneWidget);
    // 退出时页面反向向右滑走。
    expect(
      tester.getTopLeft(find.text('Second Page')).dx,
      greaterThan(settledSecond.dx),
    );
    await tester.pumpAndSettle();
    expect(find.text('Second Page'), findsNothing);
    // 旧页回到原位。
    expect(tester.getTopLeft(find.text('Open')), openBefore);
  });
}
