import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shiyin_music/ui/cool/cool_theme.dart';

void main() {
  testWidgets('CQ 页面退出时短暂停顿后消失，不再反向滑走', (tester) async {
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
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Second Page'), findsOneWidget);

    final before = tester.getTopLeft(find.text('Second Page'));
    Navigator.of(tester.element(find.text('Second Page'))).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(find.text('Second Page'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Second Page')),
      before,
      reason: '退出停顿期间页面应留在原位置，而不是反向滑动',
    );
    await tester.pumpAndSettle();
    expect(find.text('Second Page'), findsNothing);
  });
}
