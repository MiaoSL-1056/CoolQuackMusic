import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:coolquack_music/ui/widgets/queue_locate.dart';

Widget _harness({
  required QueueLocateController locate,
  required GlobalKey activeKey,
}) {
  return MaterialApp(
    home: Scaffold(
      body: ListView.separated(
        controller: locate.controller,
        shrinkWrap: true,
        itemCount: 40,
        separatorBuilder: (_, _) => const SizedBox(height: 2),
        itemBuilder: (context, i) => KeyedSubtree(
          key: i == 19 ? activeKey : null,
          child: const SizedBox(height: 56, child: Text('row19')),
        ),
      ),
    ),
  );
}

Widget _mismatchHarness({
  required QueueLocateController locate,
  required GlobalKey activeKey,
  required double rowHeight,
  int itemCount = 40,
  int activeIndex = 19,
  double? viewportHeight,
}) {
  final list = ListView.builder(
    controller: locate.controller,
    itemCount: itemCount,
    itemBuilder: (context, i) => KeyedSubtree(
      key: i == activeIndex ? activeKey : null,
      child: SizedBox(height: rowHeight, child: Text('row$activeIndex')),
    ),
  );
  return MaterialApp(
    home: Scaffold(
      body: viewportHeight == null
          ? list
          : SizedBox(height: viewportHeight, child: list),
    ),
  );
}

void main() {
  test('初始偏移估算：目标行中心对准假定视口中心（默认 360）', () {
    final locate = QueueLocateController(rowStride: 58, initialIndex: 19);

    expect(locate.controller.initialScrollOffset, 951);
    locate.dispose();
  });

  testWidgets('无入场动画：correctWhenEntranceSettled 两段式精确居中', (tester) async {
    final locate = QueueLocateController(rowStride: 58, initialIndex: 19);
    final key = GlobalKey();
    await tester.pumpWidget(_harness(locate: locate, activeKey: key));

    final position = locate.controller.position;
    expect(position.pixels, 951);

    locate.correctWhenEntranceSettled(null, key, index: 19, itemCount: 40);
    await tester.pump();
    await tester.pump();

    final expected = (19 * 58 + 28 - position.viewportDimension / 2).clamp(
      0.0,
      position.maxScrollExtent,
    );
    expect(position.pixels, moreOrLessEquals(expected, epsilon: 0.1));
    locate.dispose();
  });

  testWidgets('入场动画播完后两段式校正；locate 瞬移+精修；行未挂载停在估算位', (tester) async {
    final locate = QueueLocateController(rowStride: 58, initialIndex: 19);
    final key = GlobalKey();
    await tester.pumpWidget(_harness(locate: locate, activeKey: key));

    final entrance = AnimationController(
      vsync: tester,
      duration: const Duration(milliseconds: 250),
    )..forward();
    await tester.pump(const Duration(milliseconds: 50));
    locate.correctWhenEntranceSettled(entrance, key, index: 19, itemCount: 40);
    await tester.pump();
    expect(locate.controller.position.pixels, 951);

    await tester.pumpAndSettle();
    final position = locate.controller.position;
    final expected = (19 * 58 + 28 - position.viewportDimension / 2).clamp(
      0.0,
      position.maxScrollExtent,
    );
    expect(position.pixels, moreOrLessEquals(expected, epsilon: 0.1));

    locate.controller.jumpTo(0);
    await tester.pump();
    expect(key.currentContext, isNull);
    final locating = locate.locate(19, key, itemCount: 40);

    final measured =
        (position.maxScrollExtent + position.viewportDimension) / 40;
    final estimate = ((19 + 0.5) * measured - position.viewportDimension / 2)
        .clamp(0.0, position.maxScrollExtent);
    expect(position.pixels, moreOrLessEquals(estimate, epsilon: 0.1));
    await tester.pumpAndSettle();
    await locating;
    expect(position.pixels, moreOrLessEquals(expected, epsilon: 0.1));

    final missLocating = locate.locate(0, GlobalKey(), itemCount: 40);
    await tester.pumpAndSettle();
    await missLocating;
    expect(position.pixels, 0.0);

    locate.correctWhenEntranceSettled(
      null,
      GlobalKey(),
      index: 19,
      itemCount: 40,
    );
    expect(locate.controller.hasClients, isTrue);
    entrance.dispose();
    locate.dispose();
  });

  testWidgets('行已挂载时跳过瞬移：直接平滑精修', (tester) async {
    final locate = QueueLocateController(rowStride: 58, initialIndex: 19);
    final key = GlobalKey();
    await tester.pumpWidget(_harness(locate: locate, activeKey: key));

    final first = locate.locate(19, key, itemCount: 40);
    await tester.pumpAndSettle();
    await first;
    final position = locate.controller.position;
    final before = position.pixels;
    expect(key.currentContext, isNotNull);

    final second = locate.locate(19, key, itemCount: 40);
    expect(position.pixels, before);
    await tester.pumpAndSettle();
    await second;
    expect(position.pixels, moreOrLessEquals(before, epsilon: 0.1));
    locate.dispose();
  });

  testWidgets('入场动画倒放（弹层关闭）：撤监听不校正', (tester) async {
    final locate = QueueLocateController(rowStride: 58, initialIndex: 19);
    final key = GlobalKey();
    await tester.pumpWidget(_harness(locate: locate, activeKey: key));

    final entrance = AnimationController(
      vsync: tester,
      duration: const Duration(milliseconds: 250),
    )..forward();
    await tester.pump(const Duration(milliseconds: 50));
    locate.correctWhenEntranceSettled(entrance, key, index: 19, itemCount: 40);
    entrance.reverse();
    await tester.pumpAndSettle();

    expect(locate.controller.position.pixels, 951);
    entrance.dispose();
    locate.dispose();
  });

  testWidgets('步长失配（行高 70 / 标称 58，App 字体 1.3 档）：locate 实测步长精确居中', (
    tester,
  ) async {
    final locate = QueueLocateController(rowStride: 58, initialIndex: 19);
    final key = GlobalKey();
    await tester.pumpWidget(
      _mismatchHarness(locate: locate, activeKey: key, rowHeight: 70),
    );

    final locating = locate.locate(19, key, itemCount: 40);
    await tester.pumpAndSettle();
    await locating;

    expect(key.currentContext, isNotNull);
    final position = locate.controller.position;
    expect(
      position.pixels,
      moreOrLessEquals(
        19 * 70 + 35 - position.viewportDimension / 2,
        epsilon: 0.1,
      ),
    );
    locate.dispose();
  });

  testWidgets('步长失配（行高 90 / 标称 74，车机档）：locate 实测步长精确居中', (tester) async {
    final locate = QueueLocateController(rowStride: 74, initialIndex: 19);
    final key = GlobalKey();
    await tester.pumpWidget(
      _mismatchHarness(locate: locate, activeKey: key, rowHeight: 90),
    );

    final locating = locate.locate(19, key, itemCount: 40);
    await tester.pumpAndSettle();
    await locating;

    expect(key.currentContext, isNotNull);
    final position = locate.controller.position;
    expect(
      position.pixels,
      moreOrLessEquals(
        19 * 90 + 45 - position.viewportDimension / 2,
        epsilon: 0.1,
      ),
    );
    locate.dispose();
  });

  testWidgets('步长失配 + 长队列小视口（终审探针：439 行第 300 行、视口 350）', (tester) async {
    final locate = QueueLocateController(rowStride: 52, initialIndex: 300);
    final key = GlobalKey();
    await tester.pumpWidget(
      _mismatchHarness(
        locate: locate,
        activeKey: key,
        rowHeight: 67,
        itemCount: 439,
        activeIndex: 300,
        viewportHeight: 350,
      ),
    );

    final locating = locate.locate(300, key, itemCount: 439);
    await tester.pumpAndSettle();
    await locating;

    expect(key.currentContext, isNotNull);
    final position = locate.controller.position;
    expect(
      position.pixels,
      moreOrLessEquals(
        300 * 67 + 33.5 - position.viewportDimension / 2,
        epsilon: 0.1,
      ),
    );
    locate.dispose();
  });

  testWidgets('步长失配下 correctWhenEntranceSettled：入场播完后精确居中', (tester) async {
    final locate = QueueLocateController(rowStride: 58, initialIndex: 19);
    final key = GlobalKey();
    await tester.pumpWidget(
      _mismatchHarness(locate: locate, activeKey: key, rowHeight: 70),
    );

    final entrance = AnimationController(
      vsync: tester,
      duration: const Duration(milliseconds: 250),
    )..forward();
    await tester.pump(const Duration(milliseconds: 50));
    locate.correctWhenEntranceSettled(entrance, key, index: 19, itemCount: 40);
    await tester.pumpAndSettle();

    expect(key.currentContext, isNotNull);
    final position = locate.controller.position;
    expect(
      position.pixels,
      moreOrLessEquals(
        19 * 70 + 35 - position.viewportDimension / 2,
        epsilon: 0.1,
      ),
    );
    entrance.dispose();
    locate.dispose();
  });
}
