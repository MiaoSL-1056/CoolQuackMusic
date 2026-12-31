import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:coolquack_music/ui/widgets/app_dialog.dart';

void main() {
  const physicalSize = Size(1200, 2670);
  const pixelRatio = 3.0;
  const keyboardBottom = 1100.0;

  Future<void> pumpDialog(WidgetTester tester) async {
    tester.view.physicalSize = physicalSize;
    tester.view.devicePixelRatio = pixelRatio;

    tester.view.viewInsets = const FakeViewPadding(bottom: keyboardBottom);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) {
              return TextButton(
                onPressed: () {
                  showDialog<String>(
                    context: context,
                    barrierDismissible: false,
                    barrierColor: AppDialogStyle.barrierColor(),

                    builder: (_) => AppDialogShell(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const AppDialogTitle('创建歌单'),
                          const SizedBox(height: 16),
                          const SizedBox(height: 48),
                          const SizedBox(height: 20),
                          AppDialogPillActions(
                            confirmText: '创建',
                            confirmEnabled: false,
                            onCancel: () {},
                            onConfirm: () {},
                          ),
                        ],
                      ),
                    ),
                  );
                },
                child: const Text('open'),
              );
            },
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Finder cardFinder() =>
      find.ancestor(of: find.text('创建歌单'), matching: find.byType(Material));

  testWidgets('键盘弹起时卡片贴着键盘上方剩余空间居中，不过度浮空', (tester) async {
    await pumpDialog(tester);

    final cardRect = tester.getRect(cardFinder().first);
    final keyboardTop = (physicalSize.height - keyboardBottom) / pixelRatio;

    expect(cardRect.bottom, greaterThan(keyboardTop - 250));

    expect(cardRect.bottom, lessThanOrEqualTo(keyboardTop - 20));
  });

  testWidgets('键盘弹起时双药丸按钮仍在卡片内、无 Column 溢出', (tester) async {
    await pumpDialog(tester);

    final cardRect = tester.getRect(cardFinder().first);
    final cancelRect = tester.getRect(find.text('取消'));
    final confirmRect = tester.getRect(find.text('创建'));

    expect(cancelRect.top, greaterThanOrEqualTo(cardRect.top));
    expect(cancelRect.bottom, lessThanOrEqualTo(cardRect.bottom));
    expect(confirmRect.top, greaterThanOrEqualTo(cardRect.top));
    expect(confirmRect.bottom, lessThanOrEqualTo(cardRect.bottom));
  });
}
