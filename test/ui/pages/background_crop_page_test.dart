import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:coolquack_music/ui/background_crop.dart';
import 'package:coolquack_music/ui/pages/background_crop_page.dart';
import 'package:coolquack_music/ui/widgets/background_crop_view.dart';

class _StubImageProvider extends ImageProvider<_StubImageProvider> {
  _StubImageProvider(this.image);

  final ui.Image image;

  @override
  Future<_StubImageProvider> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<_StubImageProvider>(this);

  @override
  ImageStreamCompleter loadImage(
    _StubImageProvider key,
    ImageDecoderCallback decode,
  ) {
    return OneFrameImageStreamCompleter(
      SynchronousFuture<ImageInfo>(ImageInfo(image: image.clone())),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is _StubImageProvider && identical(other.image, image);

  @override
  int get hashCode => identityHashCode(image);
}

class _PendingImageProvider extends ImageProvider<_PendingImageProvider> {
  @override
  Future<_PendingImageProvider> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<_PendingImageProvider>(this);

  @override
  ImageStreamCompleter loadImage(
    _PendingImageProvider key,
    ImageDecoderCallback decode,
  ) {
    return OneFrameImageStreamCompleter(Completer<ImageInfo>().future);
  }

  @override
  bool operator ==(Object other) => other is _PendingImageProvider;

  @override
  int get hashCode => 0;
}

class _Harness {
  BackgroundCrop? result;
  bool completed = false;
}

class _HostPage extends StatelessWidget {
  const _HostPage({
    required this.image,
    required this.initialCrop,
    required this.onPopped,
    this.virtualScreenSize,
  });

  final ImageProvider image;
  final BackgroundCrop initialCrop;
  final ValueChanged<BackgroundCrop?> onPopped;

  final Size? virtualScreenSize;

  Future<void> _open(BuildContext context) async {
    final virtual = virtualScreenSize;
    final crop = await Navigator.of(context).push<BackgroundCrop>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (routeContext) {
          final page = BackgroundCropPage(
            image: image,
            initialCrop: initialCrop,
          );
          if (virtual == null) return page;
          return MediaQuery(
            data: MediaQuery.of(routeContext).copyWith(size: virtual),
            child: page,
          );
        },
      ),
    );
    onPopped(crop);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: ElevatedButton(
          onPressed: () => _open(context),
          child: const Text('打开裁剪页'),
        ),
      ),
    );
  }
}

Future<void> pumpUntilGone(
  WidgetTester tester,
  Finder finder, {
  Duration step = const Duration(milliseconds: 50),
  int maxSteps = 60,
}) async {
  for (var i = 0; i < maxSteps && finder.evaluate().isNotEmpty; i++) {
    await tester.pump(step);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ui.Image image;

  setUpAll(() async {
    image = await createTestImage(width: 4, height: 2);
  });

  tearDownAll(() {
    image.dispose();
  });

  Future<void> openPage(
    WidgetTester tester, {
    required _Harness harness,
    ImageProvider? provider,
    BackgroundCrop initialCrop = BackgroundCrop.center,
    Size? virtualScreenSize,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(useMaterial3: true),
        home: _HostPage(
          image: provider ?? _StubImageProvider(image),
          initialCrop: initialCrop,
          virtualScreenSize: virtualScreenSize,
          onPopped: (crop) {
            harness.result = crop;
            harness.completed = true;
          },
        ),
      ),
    );
    await tester.tap(find.text('打开裁剪页'));
    await tester.pumpAndSettle();
  }

  testWidgets('车机虚拟视口不改变裁剪框比例（按真实窗口取框）', (tester) async {
    final harness = _Harness();

    await openPage(
      tester,
      harness: harness,
      virtualScreenSize: const Size(600, 1000),
    );

    final rect = tester.getRect(find.byType(BackgroundCropView));
    expect(
      rect.width / rect.height,
      closeTo(tester.view.physicalSize.aspectRatio, 0.01),
    );
  });

  testWidgets('合法初始 crop 透传给预览，「完成」原样返回并出栈', (tester) async {
    final harness = _Harness();

    const initial = BackgroundCrop(focusX: .4, focusY: .4, zoom: 1.5);
    await openPage(tester, harness: harness, initialCrop: initial);

    expect(find.byType(BackgroundCropPage), findsOneWidget);
    final view = tester.widget<BackgroundCropView>(
      find.byType(BackgroundCropView),
    );
    expect(view.crop, initial);
    expect(find.text('150%'), findsOneWidget);

    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();

    expect(harness.completed, isTrue);
    expect(harness.result, initial);
    expect(find.byType(BackgroundCropPage), findsNothing);
  });

  testWidgets('可见范围之外的脏构图进页即夹紧，拖动不再有死区', (tester) async {
    final harness = _Harness();

    await openPage(
      tester,
      harness: harness,
      initialCrop: const BackgroundCrop(focusX: .05, focusY: .95, zoom: 2),
    );

    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();

    expect(harness.result!.focusX, closeTo(1 / 6, 1e-9));
    expect(harness.result!.focusY, closeTo(3 / 4, 1e-9));
    expect(harness.result!.zoom, 2);
  });

  testWidgets('拖动后聚焦点方向正确，缩放不变', (tester) async {
    final harness = _Harness();
    await openPage(tester, harness: harness);

    await tester.dragFrom(
      tester.getCenter(find.byType(BackgroundCropView)),
      const Offset(-80, 0),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();

    final crop = harness.result!;
    expect(crop.focusX, greaterThan(0.5));

    expect(crop.focusY, closeTo(0.5, 1e-9));
    expect(crop.zoom, 1);
  });

  testWidgets('点放大按钮 zoom 增加，倍率文本同步刷新', (tester) async {
    final harness = _Harness();
    await openPage(tester, harness: harness);
    expect(find.text('100%'), findsOneWidget);

    await tester.tap(find.byTooltip('放大背景'));
    await tester.pumpAndSettle();

    expect(find.text('125%'), findsOneWidget);

    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(harness.result!.zoom, closeTo(1.25, 1e-9));
  });

  testWidgets('点重置回到居中最小放大的默认构图', (tester) async {
    final harness = _Harness();
    await openPage(
      tester,
      harness: harness,
      initialCrop: const BackgroundCrop(focusX: .2, focusY: .3, zoom: 2),
    );
    expect(find.text('200%'), findsOneWidget);

    await tester.tap(find.text('重置'));
    await tester.pumpAndSettle();
    expect(find.text('100%'), findsOneWidget);

    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(harness.result, BackgroundCrop.center);
  });

  testWidgets('关闭按钮取消：返回 null，不覆盖已有构图', (tester) async {
    final harness = _Harness();
    await openPage(
      tester,
      harness: harness,
      initialCrop: const BackgroundCrop(focusX: .25, zoom: 2),
    );

    await tester.tap(find.byTooltip('取消'));
    await tester.pumpAndSettle();

    expect(harness.completed, isTrue);
    expect(harness.result, isNull);
    expect(find.byType(BackgroundCropPage), findsNothing);
  });

  testWidgets('尺寸未知时转圈且「完成」禁用，但仍能取消返回', (tester) async {
    final harness = _Harness();
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(useMaterial3: true),
        home: _HostPage(
          image: _PendingImageProvider(),
          initialCrop: BackgroundCrop.center,
          onPopped: (crop) {
            harness.result = crop;
            harness.completed = true;
          },
        ),
      ),
    );
    await tester.tap(find.text('打开裁剪页'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    final done = tester.widget<TextButton>(
      find.widgetWithText(TextButton, '完成'),
    );
    expect(done.onPressed, isNull);

    await tester.tap(find.byTooltip('取消'));
    await tester.pump();
    await pumpUntilGone(tester, find.byType(BackgroundCropPage));

    expect(harness.completed, isTrue);
    expect(harness.result, isNull);
    expect(find.byType(BackgroundCropPage), findsNothing);
  });

  testWidgets('双击重置回默认构图', (tester) async {
    final harness = _Harness();
    await openPage(
      tester,
      harness: harness,
      initialCrop: const BackgroundCrop(focusX: .25, focusY: .75, zoom: 2),
    );
    expect(find.text('200%'), findsOneWidget);

    final center = tester.getCenter(find.byType(BackgroundCropView));
    await tester.tapAt(center);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tapAt(center);
    await tester.pumpAndSettle();

    expect(find.text('100%'), findsOneWidget);

    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(harness.result, BackgroundCrop.center);
  });

  testWidgets('鼠标滚轮以指针为锚点缩放', (tester) async {
    final harness = _Harness();
    await openPage(tester, harness: harness);
    final rect = tester.getRect(find.byType(BackgroundCropView));

    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(pointer.hover(rect.center));
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, -120)));
    await tester.pumpAndSettle();

    expect(find.text('100%'), findsNothing);

    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(harness.result!.zoom, greaterThan(1));
  });

  testWidgets('双指捏合放大', (tester) async {
    final harness = _Harness();
    await openPage(tester, harness: harness);
    final rect = tester.getRect(find.byType(BackgroundCropView));
    final center = rect.center;
    final spread = rect.width * 0.2;

    final first = await tester.startGesture(center - Offset(spread, 0));
    final second = await tester.startGesture(center + Offset(spread, 0));
    await tester.pump();
    await first.moveBy(Offset(-spread, 0));
    await second.moveBy(Offset(spread, 0));
    await tester.pump();
    await first.up();
    await second.up();
    await tester.pumpAndSettle();

    expect(find.text('100%'), findsNothing);

    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(harness.result!.zoom, greaterThan(1));
  });

  testWidgets('缩放按钮保留读屏点击动作', (tester) async {
    final harness = _Harness();
    await openPage(tester, harness: harness);

    final handle = tester.ensureSemantics();
    await tester.pumpAndSettle();
    try {
      final data = tester
          .getSemantics(find.byIcon(Icons.add_rounded))
          .getSemanticsData();

      expect(data.hasAction(ui.SemanticsAction.tap), isTrue);

      expect(data.tooltip, '放大背景');
    } finally {
      handle.dispose();
    }
  });

  testWidgets('快速双击「完成」不会把下面的设置页一起弹掉', (tester) async {
    final harness = _Harness();
    await openPage(tester, harness: harness);

    await tester.tap(find.text('完成'));

    await tester.pump();
    await tester.tap(find.text('完成'), warnIfMissed: false);
    await tester.pumpAndSettle();

    expect(harness.completed, isTrue);
    expect(harness.result, BackgroundCrop.center);

    expect(find.text('打开裁剪页'), findsOneWidget);
  });

  testWidgets('窗口比例变化后重新夹紧焦点，拖动不再有死区', (tester) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final harness = _Harness();

    await openPage(
      tester,
      harness: harness,
      initialCrop: const BackgroundCrop(focusX: 0.2, focusY: 0.5, zoom: 2),
    );

    tester.view.physicalSize = const Size(1200, 600);
    await tester.pumpAndSettle();

    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(harness.result!.focusX, closeTo(0.25, 1e-9));
  });

  testWidgets('Esc 等同于取消', (tester) async {
    final harness = _Harness();
    await openPage(
      tester,
      harness: harness,
      initialCrop: const BackgroundCrop(focusX: 0.25, zoom: 2),
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    expect(harness.completed, isTrue);
    expect(harness.result, isNull);
    expect(find.byType(BackgroundCropPage), findsNothing);
  });
}
