import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:coolquack_music/ui/widgets/lazy_indexed_stack.dart';

class _CountedTab extends StatefulWidget {
  const _CountedTab(this.label, this.counters);

  final String label;
  final Map<String, int> counters;

  @override
  State<_CountedTab> createState() => _CountedTabState();
}

class _CountedTabState extends State<_CountedTab> {
  void _bump(String key) =>
      widget.counters[key] = (widget.counters[key] ?? 0) + 1;

  @override
  void initState() {
    super.initState();
    _bump('init');
  }

  @override
  void dispose() {
    _bump('dispose');
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _bump('build');
    return Center(child: Text(widget.label));
  }
}

Finder _visible(String label) => find.text(label);
Finder _built(String label) => find.text(label, skipOffstage: false);

Widget _host({required int index, required List<Map<String, int>> counters}) {
  return MaterialApp(
    home: Scaffold(
      body: LazyIndexedStack(
        index: index,
        children: [
          for (var i = 0; i < counters.length; i++)
            _CountedTab('tab$i', counters[i]),
        ],
      ),
    ),
  );
}

int _of(Map<String, int> counters, String key) => counters[key] ?? 0;

void main() {
  testWidgets('4 children 依次访问 0,1,2,3：最旧的 0 被淘汰', (tester) async {
    final counters = List.generate(4, (_) => <String, int>{});
    await tester.pumpWidget(_host(index: 0, counters: counters));
    await tester.pumpWidget(_host(index: 1, counters: counters));
    expect(_built('tab0'), findsOneWidget);
    await tester.pumpWidget(_host(index: 2, counters: counters));
    expect(_built('tab0'), findsOneWidget);
    await tester.pumpWidget(_host(index: 3, counters: counters));

    expect(_built('tab0'), findsNothing);
    expect(_visible('tab3'), findsOneWidget);
    expect(_of(counters[0], 'dispose'), 1);

    expect(_built('tab1'), findsOneWidget);
    expect(_built('tab2'), findsOneWidget);
    expect(_of(counters[1], 'dispose'), 0);
    expect(_of(counters[2], 'dispose'), 0);
  });

  testWidgets('回到被淘汰的 0：重新构建且成为当前可见', (tester) async {
    final counters = List.generate(4, (_) => <String, int>{});
    await tester.pumpWidget(_host(index: 0, counters: counters));
    await tester.pumpWidget(_host(index: 1, counters: counters));
    await tester.pumpWidget(_host(index: 2, counters: counters));
    await tester.pumpWidget(_host(index: 3, counters: counters));
    expect(_of(counters[0], 'init'), 1);

    await tester.pumpWidget(_host(index: 0, counters: counters));

    expect(_visible('tab0'), findsOneWidget);
    expect(_of(counters[0], 'init'), 2);

    expect(_built('tab1'), findsNothing);
    expect(_of(counters[1], 'dispose'), 1);

    final stack = tester.widget<IndexedStack>(find.byType(IndexedStack));
    expect(stack.index, 0);
  });

  testWidgets('反复切换时当前显示 index 永不淘汰', (tester) async {
    final counters = List.generate(4, (_) => <String, int>{});
    await tester.pumpWidget(_host(index: 0, counters: counters));
    const visits = [1, 2, 3, 0, 1, 2, 3, 0, 2];
    for (final next in visits) {
      final disposeBefore = [for (final c in counters) _of(c, 'dispose')];
      await tester.pumpWidget(_host(index: next, counters: counters));

      expect(_visible('tab$next'), findsOneWidget);

      for (var i = 0; i < counters.length; i++) {
        final evictedThisFrame = _of(counters[i], 'dispose') > disposeBefore[i];
        if (evictedThisFrame) {
          expect(
            i,
            isNot(next),
            reason: '当前显示 index 永不淘汰被违反：tab$i 在切到它的同一帧被淘汰',
          );
        }
      }
    }
  });

  testWidgets('2 children 形态永不触发淘汰', (tester) async {
    final counters = List.generate(2, (_) => <String, int>{});
    await tester.pumpWidget(_host(index: 0, counters: counters));
    await tester.pumpWidget(_host(index: 1, counters: counters));
    await tester.pumpWidget(_host(index: 0, counters: counters));
    await tester.pumpWidget(_host(index: 1, counters: counters));
    await tester.pumpWidget(_host(index: 0, counters: counters));

    for (final c in counters) {
      expect(_of(c, 'dispose'), 0);
      expect(_of(c, 'init'), 1);
    }
    expect(_visible('tab0'), findsOneWidget);
    expect(_built('tab1'), findsOneWidget);
  });

  testWidgets('父级重建（didUpdateWidget）不丢失已建记录与访问序', (tester) async {
    final counters = List.generate(4, (_) => <String, int>{});
    await tester.pumpWidget(_host(index: 0, counters: counters));
    await tester.pumpWidget(_host(index: 1, counters: counters));
    await tester.pumpWidget(_host(index: 2, counters: counters));
    final initBefore = [for (final c in counters) _of(c, 'init')];
    final buildBefore = [for (final c in counters) _of(c, 'build')];

    await tester.pumpWidget(_host(index: 2, counters: counters));

    for (var i = 0; i < 3; i++) {
      expect(
        _of(counters[i], 'init'),
        initBefore[i],
        reason: 'tab$i 已建且未超上限，父级重建不应重建其 State',
      );
      expect(_built('tab$i'), findsOneWidget);
    }

    expect(_of(counters[1], 'build'), greaterThan(buildBefore[1]));

    await tester.pumpWidget(_host(index: 3, counters: counters));
    expect(_built('tab0'), findsNothing);
    expect(_of(counters[0], 'dispose'), 1);
    expect(_built('tab1'), findsOneWidget);
    expect(_built('tab2'), findsOneWidget);
  });
}
