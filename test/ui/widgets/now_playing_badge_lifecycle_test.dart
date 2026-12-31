import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:coolquack_music/ui/widgets/now_playing_badge.dart';

double _progress(WidgetTester tester) {
  final painter =
      tester
              .widget<CustomPaint>(
                find.byWidgetPredicate(
                  (w) => w is CustomPaint && w.painter is NowPlayingPainter,
                ),
              )
              .painter
          as NowPlayingPainter;
  return painter.progress;
}

void main() {
  testWidgets('失焦但可见（inactive）保持跳动，不可见（hidden）冻结，恢复后续动', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: NowPlayingBadge(
            active: true,
            playing: true,
            color: Colors.black,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    final p1 = _progress(tester);
    expect(p1, greaterThan(0));

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump(const Duration(milliseconds: 200));
    final p2 = _progress(tester);
    expect(p2, isNot(p1));

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));
    final p3 = _progress(tester);
    expect(p3, p2);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    final p4 = _progress(tester);
    expect(p4, isNot(p3));

    expect(tester.takeException(), isNull);
  });
}
