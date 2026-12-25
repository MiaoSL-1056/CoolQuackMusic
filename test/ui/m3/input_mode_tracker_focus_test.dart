import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiyin_music/ui/m3/interaction.dart';
import 'package:shiyin_music/ui/m3/m3_global_search_bar.dart';

void main() {
  Widget wrap(InputModeController controller, Widget child) {
    return MaterialApp(
      builder: (context, route) => InputModeTracker(
        controller: controller,
        child: route!,
      ),
      home: Scaffold(body: child),
    );
  }

  testWidgets('触摸输入框后焦点保留，一次点击即可输入', (tester) async {
    final controller = InputModeController();
    final focus = FocusNode();
    addTearDown(focus.dispose);
    await tester.pumpWidget(wrap(controller, TextField(focusNode: focus)));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(TextField));
    await tester.pump();
    await tester.pump();

    expect(focus.hasFocus, isTrue, reason: '触摸后不应被全局逻辑 unfocus');
    expect(tester.takeException(), isNull);
  });

  testWidgets('触摸普通按钮后仍清掉其焦点高亮', (tester) async {
    final controller = InputModeController();
    final focus = FocusNode();
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      wrap(
        controller,
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => focus.requestFocus(),
          child: Focus(
            focusNode: focus,
            child: const SizedBox(width: 80, height: 44, child: Text('按钮')),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('按钮'));
    await tester.pump();
    await tester.pump();

    expect(focus.hasFocus, isFalse, reason: '普通控件仍需清除触摸焦点');
  });

  testWidgets('搜索框一次触摸即可聚焦', (tester) async {
    final controller = InputModeController();
    final focus = FocusNode();
    final text = TextEditingController();
    addTearDown(focus.dispose);
    addTearDown(text.dispose);
    await tester.pumpWidget(
      wrap(
        controller,
        M3GlobalSearchBar.input(
          controller: text,
          focusNode: focus,
          padding: EdgeInsets.zero,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byType(TextField));
    await tester.pump();
    await tester.pump();

    expect(focus.hasFocus, isTrue);
    expect(tester.takeException(), isNull);
  });
}
