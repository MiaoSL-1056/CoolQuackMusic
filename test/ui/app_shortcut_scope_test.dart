import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:coolquack_music/controllers/player_controller.dart';
import 'package:coolquack_music/ui/form_factor.dart';
import 'package:coolquack_music/ui/keyboard_shortcuts.dart';
import 'package:coolquack_music/ui/pages/app_shell.dart';

class _FakePlayer extends ChangeNotifier implements PlayerController {
  int toggleCalls = 0;
  int nextCalls = 0;
  int previousCalls = 0;
  final List<Duration> seeks = [];
  @override
  double volume = 0.5;

  @override
  Duration get position => const Duration(seconds: 30);

  @override
  Duration get duration => const Duration(minutes: 3);

  @override
  Future<void> togglePlay() async => toggleCalls++;

  @override
  Future<void> next() async => nextCalls++;

  @override
  Future<void> previous() async => previousCalls++;

  @override
  Future<void> seek(Duration position) async => seeks.add(position);

  @override
  Future<void> setVolume(double value) async => volume = value;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ShortcutController.instance.debugReset();
    debugDesktopFormFactorOverride = true;
    addTearDown(() => debugDesktopFormFactorOverride = null);
  });

  Future<_FakePlayer> pumpScope(WidgetTester tester, {Widget? child}) async {
    final player = _FakePlayer();
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: AppShortcutScope(
          player: player,
          child: child ?? const Scaffold(body: SizedBox.expand()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return player;
  }

  group('AppShortcutScope 与 ShortcutController 接线', () {
    testWidgets('默认空格触发播放/暂停', (tester) async {
      final player = await pumpScope(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(player.toggleCalls, 1);
    });

    testWidgets('改键后立即生效：空格失效、Ctrl+K 生效', (tester) async {
      final player = await pumpScope(tester);

      await ShortcutController.instance.setBinding(
        AppShortcutAction.playPause,
        const KeyBinding(LogicalKeyboardKey.keyK, control: true),
      );
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(player.toggleCalls, 0, reason: '空格已不属于播放/暂停');

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(player.toggleCalls, 1);
    });

    testWidgets('键被抢走后原动作彻底不响应（不会悄悄沿用默认键）', (tester) async {
      final player = await pumpScope(tester);

      await ShortcutController.instance.setBinding(
        AppShortcutAction.seekForward,
        const KeyBinding(LogicalKeyboardKey.space),
      );
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();

      expect(player.toggleCalls, 0, reason: '播放/暂停不该还能被空格触发');
      expect(player.seeks, isNotEmpty, reason: '空格此时应执行快进');
    });

    testWidgets('暂停/切歌/音量仍按各自键位工作（改键不影响其它动作）', (tester) async {
      final player = await pumpScope(tester);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(player.volume, closeTo(0.55, 0.001));

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(player.nextCalls, 1);
    });

    testWidgets('改键到裸字母后，焦点在输入框内时让位（不触发动作）', (tester) async {
      final fieldController = TextEditingController();
      addTearDown(fieldController.dispose);
      final player = await pumpScope(
        tester,
        child: Scaffold(body: TextField(controller: fieldController)),
      );

      await ShortcutController.instance.setBinding(
        AppShortcutAction.playPause,
        const KeyBinding(LogicalKeyboardKey.keyK),
      );
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await tester.pump();
      expect(player.toggleCalls, 1);

      await tester.enterText(find.byType(TextField), 'shi');
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await tester.pump();
      expect(player.toggleCalls, 1, reason: '焦点在输入框内时改键不该触发');
      expect(fieldController.text, 'shi');
    });
  });
}
