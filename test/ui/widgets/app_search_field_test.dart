import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:coolquack_music/ui/widgets/app_search_field.dart';
import 'package:coolquack_music/ui/widgets/marquee_text.dart';

void main() {
  const fieldWidth = 300.0;

  const longText = '经理翻案上来饭啦空阔洁陵奥赛微这是一条特别特别长的搜索关键词用来触发跑马灯';

  Future<FocusNode> pumpField(
    WidgetTester tester,
    TextEditingController controller, {
    FocusNode? focusNode,
    String hintText = '搜索歌曲、歌手、专辑',
  }) async {
    final node = focusNode ?? FocusNode();
    addTearDown(node.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: fieldWidth,
              child: AppSearchField(
                controller: controller,
                focusNode: node,
                hintText: hintText,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    return node;
  }

  group('AppSearchField 失焦跑马灯覆盖层', () {
    testWidgets('跑马灯可见窗口不进入清除按钮区域（回归：文字曾画到 X 上）', (tester) async {
      final controller = TextEditingController(text: longText);
      addTearDown(controller.dispose);
      await pumpField(tester, controller);

      final marquee = find.byType(MarqueeText);
      expect(marquee, findsOneWidget);
      expect(
        find.descendant(of: marquee, matching: find.byType(ClipRect)),
        findsOneWidget,
        reason: '文本溢出时应该走滚动分支而不是静态渲染',
      );

      expect(
        find.descendant(of: marquee, matching: find.text(longText)),
        findsWidgets,
      );

      final clearIcon = find.byIcon(Icons.close_rounded);
      expect(clearIcon, findsOneWidget);

      final marqueeRect = tester.getRect(marquee);
      final clearRect = tester.getRect(clearIcon);
      final fieldRect = tester.getRect(find.byType(TextField));

      expect(
        marqueeRect.right,
        lessThanOrEqualTo(clearRect.left),
        reason: '跑马灯不得绘制到后缀槽（清除按钮）上',
      );

      expect(marqueeRect.right, lessThan(fieldRect.right));

      expect(marqueeRect.left, greaterThanOrEqualTo(fieldRect.left));
    });

    testWidgets('聚焦时由 TextField 自己显示文本，不叠跑马灯', (tester) async {
      final controller = TextEditingController(text: longText);
      addTearDown(controller.dispose);
      final node = await pumpField(tester, controller);
      expect(find.byType(MarqueeText), findsOneWidget);

      node.requestFocus();

      await tester.pump();
      await tester.pump();

      expect(node.hasFocus, isTrue);
      expect(find.byType(MarqueeText), findsNothing);

      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.style?.color, isNot(Colors.transparent));
    });

    testWidgets('文本放得下时渲染静态文本，不产生滚动', (tester) async {
      final controller = TextEditingController(text: '晴天');
      addTearDown(controller.dispose);
      await pumpField(tester, controller);

      final marquee = find.byType(MarqueeText);
      expect(marquee, findsOneWidget);
      expect(
        find.descendant(of: marquee, matching: find.byType(ClipRect)),
        findsNothing,
        reason: '放得下时 MarqueeText 应零开销退化为静态 Text.rich',
      );

      expect(
        find.descendant(of: marquee, matching: find.text('晴天')),
        findsOneWidget,
      );
    });

    testWidgets('空输入显示 hint，不出现跑马灯', (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      await pumpField(tester, controller);

      expect(find.text('搜索歌曲、歌手、专辑'), findsOneWidget);
      expect(find.byType(MarqueeText), findsNothing);
      expect(find.byIcon(Icons.close_rounded), findsNothing);
    });

    testWidgets('点跑马灯区域能重新聚焦输入框（覆盖层不吞点击）', (tester) async {
      final controller = TextEditingController(text: longText);
      addTearDown(controller.dispose);
      final node = await pumpField(tester, controller);
      expect(node.hasFocus, isFalse);

      await tester.tapAt(tester.getCenter(find.byType(MarqueeText)));
      await tester.pump();

      expect(node.hasFocus, isTrue);
    });

    testWidgets('清除按钮仍可点：清空后回到 hint 态', (tester) async {
      final controller = TextEditingController(text: longText);
      addTearDown(controller.dispose);
      await pumpField(tester, controller);
      expect(find.byType(MarqueeText), findsOneWidget);

      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pump();

      expect(controller.text, isEmpty);
      expect(find.byType(MarqueeText), findsNothing);
      expect(find.text('搜索歌曲、歌手、专辑'), findsOneWidget);
    });
  });
}
