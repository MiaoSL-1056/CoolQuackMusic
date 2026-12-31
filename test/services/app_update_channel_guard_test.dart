import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:coolquack_music/services/app_update_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final channel = AppUpdateService.updateChannel;

  void mockPackageName(String? name) {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'getPackageName');
      return name;
    });
  }

  void mockChannelError(Object error) {
    messenger.setMockMethodCallHandler(channel, (call) async => throw error);
  }

  setUp(AppUpdateService.resetOfficialPackageCacheForTest);

  tearDown(() {
    AppUpdateService.resetOfficialPackageCacheForTest();
    messenger.setMockMethodCallHandler(channel, null);
  });

  group('isOfficialPackage', () {
    test('官方包名 → true', () async {
      mockPackageName(AppUpdateService.officialPackageName);

      expect(await AppUpdateService.isOfficialPackage(), isTrue);
    });

    test('渠道自定义包名 → false', () async {
      mockPackageName('com.coolquack.channelexample');

      expect(await AppUpdateService.isOfficialPackage(), isFalse);
    });

    test('MissingPluginException（桌面/无原生实现）→ true', () async {
      mockChannelError(MissingPluginException('no implementation'));

      expect(await AppUpdateService.isOfficialPackage(), isTrue);
    });

    test('PlatformException → true', () async {
      mockChannelError(PlatformException(code: 'boom', message: '原生异常'));

      expect(await AppUpdateService.isOfficialPackage(), isTrue);
    });

    test('原生返回非字符串等意外错误 → true（兜底不拦截更新）', () async {
      messenger.setMockMethodCallHandler(channel, (call) async => 123);

      expect(await AppUpdateService.isOfficialPackage(), isTrue);
    });

    test('结果缓存：进程内只查询原生一次', () async {
      var calls = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls++;
        return AppUpdateService.officialPackageName;
      });

      expect(await AppUpdateService.isOfficialPackage(), isTrue);
      expect(await AppUpdateService.isOfficialPackage(), isTrue);
      expect(calls, 1);
    });
  });

  group('isOfficialPackageName（纯函数）', () {
    test('null / 空白 → true（拿不到包名按官方处理）', () {
      expect(AppUpdateService.isOfficialPackageName(null), isTrue);
      expect(AppUpdateService.isOfficialPackageName(''), isTrue);
      expect(AppUpdateService.isOfficialPackageName('   '), isTrue);
    });

    test('官方包名（含首尾空白）→ true', () {
      expect(
        AppUpdateService.isOfficialPackageName(
          AppUpdateService.officialPackageName,
        ),
        isTrue,
      );
      expect(
        AppUpdateService.isOfficialPackageName(' coolquack.miaosl.cxy '),
        isTrue,
      );
    });

    test('自定义包名 → false', () {
      expect(
        AppUpdateService.isOfficialPackageName('com.coolquack.channelexample'),
        isFalse,
      );
      expect(
        AppUpdateService.isOfficialPackageName('com.example.coolquack'),
        isFalse,
      );
    });
  });

  group('checkForUpdate 渠道包守卫', () {
    test('非官方包名：手动检查快速返回 null，不发起网络请求', () async {
      mockPackageName('com.coolquack.channelexample');

      final version = await AppUpdateService()
          .checkForUpdate(manual: true)
          .timeout(const Duration(seconds: 2));

      expect(version, isNull);
    });

    test('非官方包名：自动检查同样返回 null（守卫先于节流与联网）', () async {
      mockPackageName('com.coolquack.channelexample');

      final version = await AppUpdateService().checkForUpdate().timeout(
        const Duration(seconds: 2),
      );

      expect(version, isNull);
    });
  });
}
