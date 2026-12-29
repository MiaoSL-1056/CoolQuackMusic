import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiyin_music/ui/widgets/marquee_text.dart';

void main() {
  group('MarqueeText Widget', () {
    testWidgets(
      'When text width <= constraint maxWidth, renders static Text.rich without animation',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 300,
                child: MarqueeText(
                  textSpan: TextSpan(text: 'Short'),
                  pauseDuration: Duration(seconds: 1),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        final marquee = find.byType(MarqueeText);
        final innerClipRect = find.descendant(
          of: marquee,
          matching: find.byType(ClipRect),
        );
        final innerTransform = find.descendant(
          of: marquee,
          matching: find.byType(Transform),
        );

        // Renders static Text without ClipRect or animated Transform
        expect(find.byType(Text), findsOneWidget);
        expect(innerClipRect, findsNothing);
        expect(innerTransform, findsNothing);

        // Advancing time should not trigger any animation or add ClipRect/Transform
        await tester.pump(const Duration(seconds: 2));
        expect(innerClipRect, findsNothing);
        expect(innerTransform, findsNothing);
      },
    );

    testWidgets(
      'When text width > constraint maxWidth, scrolls seamlessly with clipping',
      (tester) async {
        const longText =
            'This is a very long text span that will definitely overflow the maxWidth constraint';
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 100,
                child: MarqueeText(
                  textSpan: TextSpan(text: longText),
                  velocity: 50.0,
                  pauseDuration: Duration(seconds: 2),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        final marquee = find.byType(MarqueeText);
        expect(
          find.descendant(of: marquee, matching: find.byType(ClipRect)),
          findsOneWidget,
        );
        final innerTransform = find.descendant(
          of: marquee,
          matching: find.byType(Transform),
        );
        expect(innerTransform, findsOneWidget);

        // 无缝循环实现：动画一启动就向左匀速滚动（没有起始停顿，
        // pauseDuration 仅保留参数兼容），偏移持续朝负方向推进。
        var transform = tester.widget<Transform>(innerTransform);
        final startX = transform.transform.getTranslation().x;
        expect(startX, lessThanOrEqualTo(0.0));

        await tester.pump(const Duration(milliseconds: 100));
        transform = tester.widget<Transform>(innerTransform);
        final movedX = transform.transform.getTranslation().x;
        expect(movedX, lessThan(0.0));
        expect(movedX, lessThanOrEqualTo(startX));

        await tester.pump(const Duration(milliseconds: 100));
        transform = tester.widget<Transform>(innerTransform);
        expect(transform.transform.getTranslation().x, lessThan(movedX));
      },
    );

    testWidgets('Loops seamlessly within one cycle instead of ping-ponging', (
      tester,
    ) async {
      const longText =
          'This is a very long text span that will definitely overflow the maxWidth constraint';
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 100,
              child: MarqueeText(
                textSpan: TextSpan(text: longText),
                velocity: 100.0,
                pauseDuration: Duration(seconds: 2),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final marquee = find.byType(MarqueeText);
      final innerTransform = find.descendant(
        of: marquee,
        matching: find.byType(Transform),
      );

      // 周期 = (文本宽 + 56 间隔) / velocity，clamp 到 [2s, 20s]；
      // 偏移始终在 [-cycle, 0] 内，走完一圈后回绕到 0 重新开始。
      final offsets = <double>[];
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 500));
        final t = tester.widget<Transform>(innerTransform);
        offsets.add(t.transform.getTranslation().x);
      }
      expect(offsets.every((x) => x <= 0.0), isTrue);
      expect(offsets.any((x) => x < 0.0), isTrue);
      var wrapped = false;
      for (var i = 1; i < offsets.length; i++) {
        if (offsets[i] > offsets[i - 1]) {
          wrapped = true;
          break;
        }
      }
      expect(wrapped, isTrue, reason: '一个周期后应回绕到 0 重新开始（无缝循环）');
    });

    testWidgets('Accepts rich InlineSpan hierarchy', (tester) async {
      const span = TextSpan(
        children: [
          TextSpan(
            text: 'Title Song',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          TextSpan(
            text: ' - Artist Name',
            style: TextStyle(color: Colors.grey),
          ),
        ],
      );

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 500,
              child: MarqueeText(
                textSpan: span,
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final textWidget = tester.widget<Text>(find.byType(Text));
      expect(textWidget.textSpan, equals(span));
    });

    testWidgets(
      'Stops animation when text changes from overflowing to fitting',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 80,
                child: MarqueeText(
                  textSpan: TextSpan(
                    text:
                        'Very long text that will overflow 80 width constraint',
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        final marquee = find.byType(MarqueeText);
        final innerClipRect = find.descendant(
          of: marquee,
          matching: find.byType(ClipRect),
        );

        expect(innerClipRect, findsOneWidget);

        // Update with short text
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 80,
                child: MarqueeText(
                  textSpan: TextSpan(text: 'OK'),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        // Should transition to static rendering
        expect(innerClipRect, findsNothing);
        expect(find.byType(Text), findsOneWidget);
      },
    );

    testWidgets('MarqueeText.text factory constructor works', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 300,
              child: MarqueeText.text('Simple String'),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Simple String'), findsOneWidget);
    });

    testWidgets(
      '父级无关重建（新的 TextSpan 实例、文本不变）不打断滚动进度',
      (tester) async {
        Widget build() => const MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 80,
              child: MarqueeText(
                // 每次调用 build() 都会 new 一个 TextSpan，模拟播放栏
                // 因音量调节等无关状态重建。
                textSpan: TextSpan(
                  text: 'Very long text that will overflow the 80px constraint',
                ),
                pauseDuration: Duration.zero,
              ),
            ),
          ),
        );
      await tester.pumpWidget(build());
      // 滚入前进段（默认 30px/s）：先推进一小段时间让零时长暂停 Timer
      // 触发并启动滚动，1.2s 后偏移约 -36px。
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 1200));

        Offset translateOffset() {
          final transform = find
              .descendant(
                of: find.byType(MarqueeText),
                matching: find.byType(Transform),
              )
              .evaluate()
              .single
              .widget as Transform;
          final t = transform.transform.getTranslation();
          return Offset(t.x, t.y);
        }

        final before = translateOffset();
        expect(before.dx, lessThan(-30), reason: '应已滚动到中途而非停在起点');

        // 无关重建：滚动应从当前位置继续，而不是 reset 到 0。
        await tester.pumpWidget(build());
        await tester.pump(const Duration(milliseconds: 16));
        final after = translateOffset();
        expect(
          after.dx,
          closeTo(before.dx - 30.0 * 0.016, 0.5),
          reason: '重建后滚动进度应连续，不得回跳到起点',
        );
      },
    );

    testWidgets(
      '无界高度父级（Column min）+ 溢出文本时布局不崩溃',
      (tester) async {
        // 复现桌面播放栏左区：Column(mainAxisSize.min) 给子项无界高度，
        // 溢出文本走 OverflowBox。旧实现 fit:max 会把 size 设成
        // Size(availableWidth, Infinity)，debug 下直接断言失败。
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 172,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      MarqueeText(
                        textSpan: TextSpan(
                          text: '很长的歌曲标题 - 歌手名',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        final size = tester.getSize(find.byType(MarqueeText));
        expect(size.width, 172.0);
        expect(size.height.isFinite, isTrue);
        expect(size.height, greaterThan(0));
      },
    );

    testWidgets(
      'Renders static text without error when width is unbounded',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: UnconstrainedBox(
                child: MarqueeText.text('Unbounded text'),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.text('Unbounded text'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(MarqueeText),
            matching: find.byType(ClipRect),
          ),
          findsNothing,
        );
      },
    );

    testWidgets('Handles zero pause duration seamlessly', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 80,
              child: MarqueeText.text(
                'Very long text that immediately scrolls with zero pause duration',
                velocity: 100.0,
                pauseDuration: Duration.zero,
              ),
            ),
          ),
        ),
      );
      // 零时长暂停 Timer 需一次时间推进才会触发并启动滚动。
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 100));

      final marquee = find.byType(MarqueeText);
      final innerTransform = find.descendant(
        of: marquee,
        matching: find.byType(Transform),
      );
      final transform = tester.widget<Transform>(innerTransform);
      expect(transform.transform.getTranslation().x, lessThan(0.0));
    });

    testWidgets('Disposes ticker cleanly when removed from tree', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 80,
              child: MarqueeText.text(
                'Very long text that is actively animating',
                velocity: 50.0,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));

      // Remove from tree
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SizedBox(),
          ),
        ),
      );
      await tester.pump();

      expect(find.byType(MarqueeText), findsNothing);
    });
  });
}
