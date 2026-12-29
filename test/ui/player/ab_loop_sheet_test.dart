import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiyin_music/controllers/player_controller.dart';
import 'package:shiyin_music/ui/player/ab_loop_sheet.dart';

class _FakeAbPlayer extends ChangeNotifier implements PlayerController {
  Duration? abStart;
  Duration? abEnd;
  Duration _pos = Duration.zero;

  @override
  Duration get smoothPosition => _pos;

  @override
  Duration get position => _pos;

  @override
  final ValueNotifier<Duration> positionListenable =
      ValueNotifier<Duration>(Duration.zero);

  void setPos(Duration value) {
    _pos = value;
    positionListenable.value = value;
    notifyListeners();
  }

  @override
  Duration? get abLoopStart => abStart;

  @override
  Duration? get abLoopEnd => abEnd;

  @override
  bool get isAbLoopActive =>
      abStart != null && abEnd != null && abEnd! > abStart!;

  @override
  void setAbLoopStart(Duration position) {
    abStart = position;
    if (abEnd != null && abEnd! <= position) abEnd = null;
    notifyListeners();
  }

  @override
  void setAbLoopEnd(Duration position) {
    if (abStart == null || position <= abStart!) {
      abStart = position;
      abEnd = null;
    } else {
      abEnd = position;
    }
    notifyListeners();
  }

  @override
  void clearAbLoop() {
    abStart = null;
    abEnd = null;
    notifyListeners();
  }

  @override
  Future<void> seek(Duration position) async => setPos(position);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('A-B 复读弹层：打 A/B 点后进入复读，可清除', (tester) async {
    final player = _FakeAbPlayer();
    player.setPos(const Duration(seconds: 12));

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showAbLoopSheet(context: context, player: player),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('A-B 复读'), findsOneWidget);
    expect(find.text('设为当前'), findsNWidgets(2));

    // 打 A 点（当前 12s）
    await tester.tap(find.text('设为当前').first);
    await tester.pumpAndSettle();
    expect(player.abLoopStart, const Duration(seconds: 12));

    // 走到 40s 打 B 点
    player.setPos(const Duration(seconds: 40));
    await tester.tap(find.text('设为当前'));
    await tester.pumpAndSettle();
    expect(player.abLoopEnd, const Duration(seconds: 40));
    expect(player.isAbLoopActive, isTrue);
    expect(find.textContaining('复读中'), findsOneWidget);

    // 清除
    await tester.tap(find.text('清除复读'));
    await tester.pumpAndSettle();
    expect(player.isAbLoopActive, isFalse);
    expect(find.text('设为当前'), findsNWidgets(2));
  });

  testWidgets('B 点不晚于 A 点：当作重新打 A 点', (tester) async {
    final player = _FakeAbPlayer();
    player.setPos(const Duration(seconds: 30));
    player.setAbLoopStart(const Duration(seconds: 30));
    player.setPos(const Duration(seconds: 10));
    player.setAbLoopEnd(const Duration(seconds: 10));

    expect(player.abLoopEnd, isNull);
    expect(player.abLoopStart, const Duration(seconds: 10));
    expect(player.isAbLoopActive, isFalse);
  });
}
