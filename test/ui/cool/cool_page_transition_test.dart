import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shiyin_music/ui/cool/cool_theme.dart';

void main() {
  testWidgets('CQ 页面推入时新页面从右向左滑入，旧页面保持不动', (tester) async {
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
    final oldBefore = tester.getTopLeft(find.text('Open'));
    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));

    // 旧页面不动。
    expect(tester.getTopLeft(find.text('Open')), oldBefore);
    // 新页面仍在左侧滑入途中。
    final newPage = find.text('Second Page', skipOffstage: false);
    expect(newPage, findsOneWidget);
    expect(tester.getTopLeft(newPage).dx, greaterThan(0));

    await tester.pumpAndSettle();
    expect(find.text('Second Page'), findsOneWidget);
    expect(tester.getTopLeft(find.text('Second Page')).dx, lessThan(400));

    // 退出时新页面滑出，旧页面依旧不动。
    final oldDx = tester.getTopLeft(find.text('Open', skipOffstage: false)).dx;
    Navigator.of(tester.element(find.text('Second Page'))).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(
      tester.getTopLeft(find.text('Open', skipOffstage: false)).dx,
      oldDx,
    );
    await tester.pumpAndSettle();
    expect(find.text('Second Page'), findsNothing);
  });
}
