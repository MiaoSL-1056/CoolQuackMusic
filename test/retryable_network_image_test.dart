import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:coolquack_music/services/image_disk_cache.dart';
import 'package:coolquack_music/services/network_monitor.dart';
import 'package:coolquack_music/ui/form_factor.dart';
import 'package:coolquack_music/ui/widgets/artwork.dart';

final Uint8List _pngBytes = Uint8List.fromList(<int>[
  0x89,
  0x50,
  0x4E,
  0x47,
  0x0D,
  0x0A,
  0x1A,
  0x0A,
  0x00,
  0x00,
  0x00,
  0x0D,
  0x49,
  0x48,
  0x44,
  0x52,
  0x00,
  0x00,
  0x00,
  0x01,
  0x00,
  0x00,
  0x00,
  0x01,
  0x08,
  0x06,
  0x00,
  0x00,
  0x00,
  0x1F,
  0x15,
  0xC4,
  0x89,
  0x00,
  0x00,
  0x00,
  0x0A,
  0x49,
  0x44,
  0x41,
  0x54,
  0x78,
  0x9C,
  0x63,
  0x00,
  0x01,
  0x00,
  0x00,
  0x05,
  0x00,
  0x01,
  0x0D,
  0x0A,
  0x2D,
  0xB4,
  0x00,
  0x00,
  0x00,
  0x00,
  0x49,
  0x45,
  0x4E,
  0x44,
  0xAE,
  0x42,
  0x60,
  0x82,
]);

Future<void> _settleFrames(WidgetTester tester, [int frames = 4]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump();
  }
}

Widget _host(String url) => MaterialApp(
  home: Center(
    child: RetryableNetworkImage(
      url: url,
      errorBuilder: (_, _, _) => const SizedBox.shrink(),
    ),
  ),
);

void main() {
  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('coolquack_retry_image_test');
    ImageDiskCache.instance.debugReset();
    ImageDiskCache.instance.configure(1024 * 1024);
    ImageDiskCache.instance.debugOverrideDirectory(root);
  });

  tearDown(() {
    ImageDiskCache.instance.debugReset();
    if (root.existsSync()) {
      root.deleteSync(recursive: true);
    }
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
  });

  testWidgets('未进入失败态的封面：网络恢复不换代（消除全量重新解析）', (tester) async {
    const url = 'http://example.com/ok.jpg';

    File('${root.path}/${ImageDiskCache.fileNameFor(url)}')
      ..createSync(recursive: true)
      ..writeAsBytesSync(_pngBytes);

    await tester.pumpWidget(_host(url));
    await _settleFrames(tester);
    expect(find.byKey(const ValueKey('retry-0')), findsOneWidget);

    NetworkMonitor.instance.debugSimulateRestored();
    await _settleFrames(tester);

    expect(find.byKey(const ValueKey('retry-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('retry-1')), findsNothing);
  });

  testWidgets('加载失败的封面：网络恢复后换代重试（原有能力保留）', (tester) async {
    ImageDiskCache.instance.debugReset();

    await tester.pumpWidget(_host('http://[bad'));
    await _settleFrames(tester);
    expect(find.byKey(const ValueKey('retry-0')), findsOneWidget);

    NetworkMonitor.instance.debugSimulateRestored();
    await _settleFrames(tester);

    expect(find.byKey(const ValueKey('retry-0')), findsNothing);
    expect(find.byKey(const ValueKey('retry-1')), findsOneWidget);
  });

  testWidgets('Artwork 网络封面走 RetryableNetworkImage（断网失败后可自动重试）', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Center(child: Artwork(url: 'http://example.com/a.jpg', size: 64)),
      ),
    );
    expect(find.byType(RetryableNetworkImage), findsOneWidget);
  });

  group('解码尺寸量化', () {
    setUp(() {
      debugDesktopFormFactorOverride = false;
    });
    tearDown(() {
      debugDesktopFormFactorOverride = null;
    });

    test('吸附到固定档位，封顶 600，非法尺寸回落到 600', () {
      expect(decodeSizeFor(44), 96);
      expect(decodeSizeFor(48), 96);
      expect(decodeSizeFor(63), 128);
      expect(decodeSizeFor(100), 200);
      expect(decodeSizeFor(139), 320);
      expect(decodeSizeFor(231), 480);

      expect(decodeSizeFor(500), 600);
      expect(decodeSizeFor(double.infinity), 600);
      expect(decodeSizeFor(double.nan), 600);

      expect(decodeSizeFor(1), 64);
    });
  });
}
