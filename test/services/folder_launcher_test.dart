import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:coolquack_music/services/folder_launcher.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('coolquack_music/folder');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  const musicDir = '/storage/emulated/0/Download/音乐';

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
  });

  group('FolderLauncher.openDirectory', () {
    const cases = <String, FolderOpenOutcome>{
      'opened': FolderOpenOutcome.opened,
      'picker': FolderOpenOutcome.picker,
      'appPrivate': FolderOpenOutcome.appPrivate,
      'unsupported': FolderOpenOutcome.unsupported,
      'unavailable': FolderOpenOutcome.unavailable,
    };

    for (final entry in cases.entries) {
      test('原生返回 ${entry.key} → ${entry.value.name}', () async {
        messenger.setMockMethodCallHandler(channel, (call) async {
          expect(call.method, 'openDirectory');
          expect(call.arguments, <String, Object?>{'path': musicDir});
          return entry.key;
        });

        expect(await FolderLauncher.openDirectory(musicDir), entry.value);
      });
    }

    test('未知结果码按 failed：没打开就不能当成已打开', () async {
      messenger.setMockMethodCallHandler(channel, (call) async => 'opened?');
      expect(
        await FolderLauncher.openDirectory(musicDir),
        FolderOpenOutcome.failed,
      );
    });

    test('原生返回 null 按 failed', () async {
      messenger.setMockMethodCallHandler(channel, (call) async => null);
      expect(
        await FolderLauncher.openDirectory(musicDir),
        FolderOpenOutcome.failed,
      );
    });

    test('通道未注册（桌面宿主/旧版原生）→ failed，不抛异常', () async {
      expect(
        await FolderLauncher.openDirectory(musicDir),
        FolderOpenOutcome.failed,
      );
    });

    test('原生抛 PlatformException → failed，不抛异常', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(code: 'boom', message: 'startActivity failed');
      });
      expect(
        await FolderLauncher.openDirectory(musicDir),
        FolderOpenOutcome.failed,
      );
    });
  });

  group('FolderLauncher.fromCode', () {
    test('覆盖全部原生结果码', () {
      expect(FolderLauncher.fromCode('opened'), FolderOpenOutcome.opened);
      expect(FolderLauncher.fromCode('picker'), FolderOpenOutcome.picker);
      expect(
        FolderLauncher.fromCode('appPrivate'),
        FolderOpenOutcome.appPrivate,
      );
      expect(
        FolderLauncher.fromCode('unsupported'),
        FolderOpenOutcome.unsupported,
      );
      expect(
        FolderLauncher.fromCode('unavailable'),
        FolderOpenOutcome.unavailable,
      );
    });

    test('空/未知码兜底为 failed', () {
      expect(FolderLauncher.fromCode(null), FolderOpenOutcome.failed);
      expect(FolderLauncher.fromCode(''), FolderOpenOutcome.failed);
      expect(FolderLauncher.fromCode('OPENED'), FolderOpenOutcome.failed);
    });
  });
}
