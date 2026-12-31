import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:coolquack_music/services/voice_search_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('coolquack_music/voice_search');
  const codec = StandardMethodCodec();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  String? pending;

  setUp(() {
    pending = null;
    VoiceSearchService.instance.dispose();
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'takePending':
          final value = pending;
          pending = null;
          return value;
        case 'showToast':
          return null;
      }
      return null;
    });
  });

  tearDown(() {
    VoiceSearchService.instance.dispose();
    messenger.setMockMethodCallHandler(channel, null);
  });

  Future<void> pushFromPlatform(String query) async {
    await messenger.handlePlatformMessage(
      channel.name,
      codec.encodeMethodCall(
        MethodCall('onVoiceSearch', <String, dynamic>{'query': query}),
      ),
      (_) {},
    );
  }

  test('冷启动：takePending 取到就回调，且取走后不再重复', () async {
    final handled = <String>[];
    VoiceSearchService.instance.init(onQuery: handled.add);
    pending = '播放稻香';

    await VoiceSearchService.instance.takePending();
    expect(handled, ['播放稻香'], reason: 'init 已拉过一次，这里应吃到同一句');
    expect(pending, isNull, reason: '原生侧取走即清空');

    await VoiceSearchService.instance.takePending();
    expect(handled.length, 1, reason: 'pending 已空，不应再次回调');
  });

  test('推送 + 补拉同一句：去重窗口内只执行一次', () async {
    var now = DateTime(2026, 11, 28, 12, 0, 0);
    final service = VoiceSearchService.instance..clock = () => now;
    final handled = <String>[];
    service.init(onQuery: handled.add);

    pending = '下一首';
    await pushFromPlatform('下一首');
    await service.takePending();
    expect(handled, ['下一首'], reason: '同一句在 1.2s 窗口内只处理一次');

    await pushFromPlatform('下一首');
    expect(handled.length, 1);

    now = now.add(const Duration(seconds: 2));
    await pushFromPlatform('下一首');
    expect(handled.length, 2, reason: '窗口过后同一句应重新生效');
  });

  test('不同内容不受去重窗口影响', () async {
    final handled = <String>[];
    VoiceSearchService.instance.init(onQuery: handled.add);

    await pushFromPlatform('播放稻香');
    await pushFromPlatform('播放晴天');
    expect(handled, ['播放稻香', '播放晴天']);
  });

  test('dispose 之后不再回调', () async {
    final handled = <String>[];
    VoiceSearchService.instance.init(onQuery: handled.add);
    VoiceSearchService.instance.dispose();

    pending = '播放稻香';
    await pushFromPlatform('播放稻香');
    await VoiceSearchService.instance.takePending();
    expect(handled, isEmpty);
  });

  test('空格 / 空串 query 不进业务层', () async {
    final handled = <String>[];
    VoiceSearchService.instance.init(onQuery: handled.add);

    await pushFromPlatform('   ');
    expect(handled, isEmpty);
  });
}
