import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:coolquack_music/ui/desktop/desktop_title_bar.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final TestDefaultBinaryMessenger messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() {
    messenger.setMockMethodCallHandler(const MethodChannel('window_manager'), (
      MethodCall call,
    ) async {
      switch (call.method) {
        case 'isMaximized':
        case 'isMaximizedValue':
        case 'isVisible':
        case 'isFullScreen':
          return false;
        default:
          return null;
      }
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(
      const MethodChannel('window_manager'),
      null,
    );
  });

  testWidgets('点击聚焦后 IME 组词文本进入 controller 且 composing 保留', (
    WidgetTester tester,
  ) async {
    final harness = await _pumpTitleBar(tester);

    await _focusSearchField(tester);
    expect(harness.focusNode.hasFocus, isTrue, reason: '点击后应聚焦搜索框');

    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'nihao',
        selection: TextSelection.collapsed(offset: 5),
        composing: TextRange(start: 0, end: 5),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull, reason: '组词不应抛异常');
    expect(harness.controller.text, 'nihao');
    expect(
      harness.controller.value.composing,
      const TextRange(start: 0, end: 5),
      reason: 'composing 区间必须保留，否则候选框会消失',
    );
    expect(harness.focusNode.hasFocus, isTrue, reason: '组词期间焦点不得丢失');

    expect(harness.controller.value.text, 'nihao');
  });

  testWidgets('逐键组词：每一步的 composing 都完整保留', (WidgetTester tester) async {
    final harness = await _pumpTitleBar(tester);
    await _focusSearchField(tester);

    const steps = <String>['n', 'ni', 'nih', 'niha', 'nihao'];
    for (var i = 0; i < steps.length; i++) {
      final String text = steps[i];
      tester.testTextInput.updateEditingValue(
        TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
          composing: TextRange(start: 0, end: text.length),
        ),
      );
      await tester.pump();

      expect(harness.controller.text, text, reason: '第 $i 步文本被改写');
      expect(
        harness.controller.value.composing,
        TextRange(start: 0, end: text.length),
        reason: '第 $i 步 composing 被清空（会打断 IME 组词）',
      );
      expect(harness.focusNode.hasFocus, isTrue, reason: '第 $i 步焦点丢失');
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('组词期间父级重建（悬停 setState）不会丢 composing', (
    WidgetTester tester,
  ) async {
    final harness = await _pumpTitleBar(tester);
    await _focusSearchField(tester);

    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'nihao',
        selection: TextSelection.collapsed(offset: 5),
        composing: TextRange(start: 0, end: 5),
      ),
    );
    await tester.pump();

    final TestGesture mouse = await tester.createGesture(
      kind: PointerDeviceKind.mouse,
    );
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await tester.pump();
    await mouse.moveTo(
      tester.getCenter(find.byKey(const ValueKey('desktop_title_bar_search'))),
    );
    await tester.pump();

    expect(harness.controller.text, 'nihao');
    expect(
      harness.controller.value.composing,
      const TextRange(start: 0, end: 5),
      reason: '重建不应改写 controller，否则重建即打断组词',
    );
    expect(harness.focusNode.hasFocus, isTrue);
  });

  testWidgets('组词上屏（commit）：中文进入 controller 且 composing 清空', (
    WidgetTester tester,
  ) async {
    final harness = await _pumpTitleBar(tester);
    await _focusSearchField(tester);

    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'nihao',
        selection: TextSelection.collapsed(offset: 5),
        composing: TextRange(start: 0, end: 5),
      ),
    );
    await tester.pump();

    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: '你好',
        selection: TextSelection.collapsed(offset: 2),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(harness.controller.text, '你好');
    expect(harness.controller.value.composing, TextRange.empty);
    expect(harness.focusNode.hasFocus, isTrue);
  });

  testWidgets('组词期间的中文上屏 + 已有前文（混合组词）', (WidgetTester tester) async {
    final harness = await _pumpTitleBar(tester);
    await _focusSearchField(tester);

    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: '周杰伦',
        selection: TextSelection.collapsed(offset: 3),
      ),
    );
    await tester.pump();
    expect(harness.controller.text, '周杰伦');

    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: '周杰伦qingtian',
        selection: TextSelection.collapsed(offset: 10),
        composing: TextRange(start: 3, end: 10),
      ),
    );
    await tester.pump();
    expect(harness.controller.text, '周杰伦qingtian');
    expect(
      harness.controller.value.composing,
      const TextRange(start: 3, end: 10),
    );

    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: '周杰伦晴天',
        selection: TextSelection.collapsed(offset: 5),
      ),
    );
    await tester.pump();
    expect(harness.controller.text, '周杰伦晴天');
    expect(harness.controller.value.composing, TextRange.empty);
  });

  testWidgets('传 onQueryChanged 时组词逐键回调（shell 实际没传，故不重建）', (
    WidgetTester tester,
  ) async {
    final harness = await _pumpTitleBar(tester, wiredQueryChanged: true);
    await _focusSearchField(tester);

    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'nihao',
        selection: TextSelection.collapsed(offset: 5),
        composing: TextRange(start: 0, end: 5),
      ),
    );
    await tester.pump();

    expect(harness.queries, <String>['nihao']);
    expect(harness.controller.text, 'nihao');
    expect(
      harness.controller.value.composing,
      const TextRange(start: 0, end: 5),
    );
  });

  testWidgets('组词期间 Enter：不提交拼音、composing 与焦点都保留', (WidgetTester tester) async {
    final harness = await _pumpTitleBar(tester);
    await _focusSearchField(tester);

    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'nihao',
        selection: TextSelection.collapsed(offset: 5),
        composing: TextRange(start: 0, end: 5),
      ),
    );
    await tester.pump();
    expect(harness.submitted, isEmpty, reason: 'Enter 前的组词不应已提交');

    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();

    expect(
      harness.submitted,
      isEmpty,
      reason: '组词中的回车不能把拼音当关键词提交（守卫在 onEditingComplete 取样）',
    );
    expect(
      harness.controller.value.composing,
      const TextRange(start: 0, end: 5),
      reason: '守卫必须保住 composing，否则候选框被打断',
    );
    expect(harness.focusNode.hasFocus, isTrue, reason: '组词中不得失焦：失焦会打断选字');
  });

  testWidgets('非组词 Enter：照常提交、清空 composing 并失焦（既有行为）', (
    WidgetTester tester,
  ) async {
    final harness = await _pumpTitleBar(tester);
    await _focusSearchField(tester);

    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: '周杰伦',
        selection: TextSelection.collapsed(offset: 3),
      ),
    );
    await tester.pump();

    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();

    expect(harness.submitted, <String>['周杰伦']);
    expect(harness.composingAtSubmit.single, isNull, reason: '非组词提交语义不变');
    expect(
      harness.focusNode.hasFocus,
      isFalse,
      reason: '自定义 onEditingComplete 会跳过 framework 默认失焦，需自行补回',
    );
  });

  testWidgets('组词上屏后再 Enter：提交的是中文而非拼音', (WidgetTester tester) async {
    final harness = await _pumpTitleBar(tester);
    await _focusSearchField(tester);

    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'nihao',
        selection: TextSelection.collapsed(offset: 5),
        composing: TextRange(start: 0, end: 5),
      ),
    );
    await tester.pump();

    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    expect(harness.submitted, isEmpty);

    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: '你好',
        selection: TextSelection.collapsed(offset: 2),
      ),
    );
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();

    expect(harness.submitted, <String>['你好']);
  });

  testWidgets(
    'onEditingComplete 取代 clearComposing：IME 守卫的可行挂点（framework 行为验证）',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(600, 400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final controller = TextEditingController();
      final focusNode = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(focusNode.dispose);

      final List<TextRange> composingAtEditingComplete = <TextRange>[];
      final List<TextRange> composingAtSubmitted = <TextRange>[];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TextField(
              key: const ValueKey('probe'),
              controller: controller,
              focusNode: focusNode,
              textInputAction: TextInputAction.search,

              onEditingComplete: () {
                composingAtEditingComplete.add(controller.value.composing);
              },
              onSubmitted: (_) {
                composingAtSubmitted.add(controller.value.composing);
              },
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('probe')));
      await tester.pump();

      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: 'nihao',
          selection: TextSelection.collapsed(offset: 5),
          composing: TextRange(start: 0, end: 5),
        ),
      );
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();

      expect(composingAtEditingComplete, <TextRange>[
        const TextRange(start: 0, end: 5),
      ]);

      expect(composingAtSubmitted, <TextRange>[
        const TextRange(start: 0, end: 5),
      ]);

      expect(
        focusNode.hasFocus,
        isTrue,
        reason: '自定义 onEditingComplete 时 framework 不再自动 unfocus',
      );
    },
  );

  testWidgets('Escape 在搜索框内被外层 Focus 消费（不冒泡到全局快捷键）', (
    WidgetTester tester,
  ) async {
    final harness = await _pumpTitleBar(tester);
    await _focusSearchField(tester);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();

    expect(harness.escapes, 1);

    expect(harness.controller.text, isEmpty);
    expect(harness.focusNode.hasFocus, isTrue);
  });
}

class _Harness {
  _Harness(this.controller, this.focusNode);

  final TextEditingController controller;
  final FocusNode focusNode;
  final List<String> submitted = <String>[];
  final List<String?> composingAtSubmit = <String?>[];
  final List<String> queries = <String>[];
  final List<bool> focusChanges = <bool>[];
  int escapes = 0;
}

Future<_Harness> _pumpTitleBar(
  WidgetTester tester, {
  bool wiredQueryChanged = false,
}) async {
  tester.view.physicalSize = const Size(1280, 720);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final controller = TextEditingController();
  final focusNode = FocusNode();
  final harness = _Harness(controller, focusNode);
  addTearDown(controller.dispose);
  addTearDown(focusNode.dispose);

  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: DesktopTitleBar(
          controller: controller,
          focusNode: focusNode,
          onSubmitted: (String value) {
            harness.submitted.add(value);
            harness.composingAtSubmit.add(
              controller.value.composing == TextRange.empty
                  ? null
                  : controller.value.composing.toString(),
            );
          },
          onQueryChanged: wiredQueryChanged
              ? (String value) => harness.queries.add(value)
              : null,
          onFocusChanged: (bool focused) => harness.focusChanges.add(focused),
          onEscape: () => harness.escapes++,
          onChromeTap: () {},
        ),
      ),
    ),
  );
  await tester.pump();
  return harness;
}

Future<void> _focusSearchField(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('desktop_title_bar_search')));
  await tester.pump();
}
