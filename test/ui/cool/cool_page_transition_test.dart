import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shiyin_music/ui/cool/cool_theme.dart';

void main() {
  testWidgets('CQ 页面退出时新旧页面沿同一水平轴同步滑动', (tester) async {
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

    final outgoingBefore = tester.getTopLeft(find.text('Second Page'));
    final incoming = find.text('Open', skipOffstage: false);
    final incomingBefore = tester.getTopLeft(incoming);
    Navigator.of(tester.element(find.text('Second Page'))).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(find.text('Second Page'), findsOneWidget);
    final outgoingAfter = tester.getTopLeft(find.text('Second Page'));
    final incomingAfter = tester.getTopLeft(incoming);
    expect(
      outgoingAfter.dx,
      greaterThan(outgoingBefore.dx),
      reason: '退场页应沿水平轴向右滑出',
    );
    expect(
      incomingAfter.dx,
      greaterThan(incomingBefore.dx),
      reason: '下层页面应从左侧同步滑回，避免透明页面出现叠影',
    );
    await tester.pumpAndSettle();
    expect(find.text('Second Page'), findsNothing);
  });
}
