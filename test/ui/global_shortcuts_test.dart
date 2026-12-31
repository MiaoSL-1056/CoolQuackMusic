import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:coolquack_music/ui/global_shortcuts.dart';
import 'package:coolquack_music/ui/keyboard_shortcuts.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    GlobalShortcutController.instance.debugReset();
  });

  group('GlobalShortcutController（issue #31 全局热键改键）', () {
    test('默认表：QQ 音乐式 Ctrl+Alt 系低冲突组合，覆盖五个动作', () {
      final controller = GlobalShortcutController.instance;
      expect(controller.bindingsOf(GlobalShortcutAction.playPause), const [
        KeyBinding(LogicalKeyboardKey.keyP, control: true, alt: true),
      ]);
      expect(controller.bindingsOf(GlobalShortcutAction.previousTrack), const [
        KeyBinding(LogicalKeyboardKey.arrowLeft, control: true, alt: true),
      ]);
      expect(controller.bindingsOf(GlobalShortcutAction.nextTrack), const [
        KeyBinding(LogicalKeyboardKey.arrowRight, control: true, alt: true),
      ]);
      expect(controller.bindingsOf(GlobalShortcutAction.volumeUp), const [
        KeyBinding(LogicalKeyboardKey.arrowUp, control: true, alt: true),
      ]);
      expect(controller.bindingsOf(GlobalShortcutAction.volumeDown), const [
        KeyBinding(LogicalKeyboardKey.arrowDown, control: true, alt: true),
      ]);

      final seen = <String>{};
      for (final action in GlobalShortcutAction.values) {
        for (final binding in controller.bindingsOf(action)) {
          expect(
            seen.add(binding.encode()),
            isTrue,
            reason: '${action.label} 的 ${binding.label} 重复',
          );
        }
      }
    });

    test('总开关默认开启；切换后持久化，重启保持', () async {
      final controller = GlobalShortcutController.instance;
      expect(controller.enabled, isTrue, reason: 'QQ 音乐式默认开启');

      await controller.setEnabled(false);
      expect(controller.enabled, isFalse);

      controller.debugReset();
      await controller.load();
      expect(controller.enabled, isFalse);
    });

    test('改键成功并写盘', () async {
      final controller = GlobalShortcutController.instance;
      const binding = KeyBinding(LogicalKeyboardKey.f9, control: true);
      expect(
        await controller.setBinding(GlobalShortcutAction.playPause, binding),
        isTrue,
      );
      expect(controller.bindingsOf(GlobalShortcutAction.playPause), [binding]);
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getString(GlobalShortcutController.bindingsPrefsKey),
        contains(binding.encode()),
      );
    });

    test('保留规则：Ctrl/Alt 都不参与的一律拒绝（拦系统打字/被系统占用）', () async {
      final controller = GlobalShortcutController.instance;

      expect(
        globalReservedBindingReason(const KeyBinding(LogicalKeyboardKey.keyP)),
        isNotNull,
      );

      expect(
        globalReservedBindingReason(
          const KeyBinding(LogicalKeyboardKey.keyP, shift: true),
        ),
        isNotNull,
      );

      expect(
        globalReservedBindingReason(
          const KeyBinding(LogicalKeyboardKey.keyP, meta: true),
        ),
        isNotNull,
      );
      expect(
        globalReservedBindingReason(
          const KeyBinding(LogicalKeyboardKey.keyP, shift: true, meta: true),
        ),
        isNotNull,
      );

      expect(
        globalReservedBindingReason(
          const KeyBinding(LogicalKeyboardKey.keyP, control: true),
        ),
        isNull,
      );
      expect(
        globalReservedBindingReason(
          const KeyBinding(LogicalKeyboardKey.keyP, alt: true),
        ),
        isNull,
      );
      expect(
        globalReservedBindingReason(
          const KeyBinding(LogicalKeyboardKey.f8, shift: true, control: true),
        ),
        isNull,
      );

      expect(
        await controller.setBinding(
          GlobalShortcutAction.playPause,
          const KeyBinding(LogicalKeyboardKey.keyP),
        ),
        isFalse,
      );
      expect(
        controller.bindingsOf(GlobalShortcutAction.playPause),
        defaultGlobalBindingsFor(GlobalShortcutAction.playPause),
      );
    });

    test('抢占同一组合：被抢动作置「未设置」，不回落默认键', () async {
      final controller = GlobalShortcutController.instance;

      const binding = KeyBinding(
        LogicalKeyboardKey.arrowUp,
        control: true,
        alt: true,
      );
      expect(
        await controller.setBinding(GlobalShortcutAction.playPause, binding),
        isTrue,
      );
      expect(
        controller.bindingsOf(GlobalShortcutAction.volumeUp),
        isEmpty,
        reason: '被抢后不能回落默认键，否则两条记录共用一键',
      );
    });

    test('「未设置」持久化：重启读取后不会被默认键补回来', () async {
      final controller = GlobalShortcutController.instance;

      await controller.setBinding(
        GlobalShortcutAction.playPause,
        const KeyBinding(LogicalKeyboardKey.arrowUp, control: true, alt: true),
      );
      expect(controller.bindingsOf(GlobalShortcutAction.volumeUp), isEmpty);

      controller.debugReset();
      await controller.load();
      expect(controller.bindingsOf(GlobalShortcutAction.volumeUp), isEmpty);
      expect(controller.bindingsOf(GlobalShortcutAction.playPause), const [
        KeyBinding(LogicalKeyboardKey.arrowUp, control: true, alt: true),
      ]);
    });

    test('load() 并发调用共享在途 Future：晚到者必须等首次读盘完成', () async {
      const binding = KeyBinding(LogicalKeyboardKey.f8, control: true);
      SharedPreferences.setMockInitialValues({
        GlobalShortcutController.bindingsPrefsKey: jsonEncode({
          'playPause': [binding.encode()],
        }),
        GlobalShortcutController.enabledPrefsKey: false,
      });
      final controller = GlobalShortcutController.instance;

      final first = controller.load();
      final second = controller.load();
      expect(identical(first, second), isTrue, reason: '在途 load 必须复用同一 Future');
      await second;

      expect(controller.bindingsOf(GlobalShortcutAction.playPause), [binding]);
      expect(controller.enabled, isFalse);
    });

    test('load() 期间监听者抛错：异常不会逃出 load 毒化缓存的 Future', () async {
      final controller = GlobalShortcutController.instance;
      void badListener() => throw StateError('listener boom');
      controller.addListener(badListener);

      await controller.load();
      controller.removeListener(badListener);

      controller.debugReset();
      await controller.load();
      expect(controller.loaded, isTrue);
    });

    test('整串配置是坏 JSON/非对象时回退默认表且开关保持默认', () async {
      for (final raw in ['{oops', '[1,2]', '"配置"', 'null']) {
        SharedPreferences.setMockInitialValues({
          GlobalShortcutController.bindingsPrefsKey: raw,
        });
        GlobalShortcutController.instance.debugReset();
        await GlobalShortcutController.instance.load();

        for (final action in GlobalShortcutAction.values) {
          expect(
            GlobalShortcutController.instance.bindingsOf(action),
            defaultGlobalBindingsFor(action),
            reason: '$action ← prefs = $raw',
          );
        }
        expect(
          GlobalShortcutController.instance.enabled,
          isTrue,
          reason: 'bindings 脏数据不影响开关 ← $raw',
        );
      }
    });

    test('单条记录脏数据跳过；同一组合多处出现先到先得', () async {
      const stolen = KeyBinding(
        LogicalKeyboardKey.keyP,
        control: true,
        alt: true,
      );
      SharedPreferences.setMockInitialValues({
        GlobalShortcutController.bindingsPrefsKey: jsonEncode({
          'playPause': ['nope', stolen.encode()],
          'nextTrack': [stolen.encode()],
        }),
      });
      final controller = GlobalShortcutController.instance;
      controller.debugReset();
      await controller.load();

      expect(controller.bindingsOf(GlobalShortcutAction.playPause), const [
        KeyBinding(LogicalKeyboardKey.keyP, control: true, alt: true),
      ]);
      expect(controller.bindingsOf(GlobalShortcutAction.nextTrack), isEmpty);
    });

    test('恢复全部默认', () async {
      final controller = GlobalShortcutController.instance;
      await controller.setBinding(
        GlobalShortcutAction.playPause,
        const KeyBinding(LogicalKeyboardKey.f9, control: true),
      );
      await controller.setEnabled(false);
      await controller.resetAll();
      expect(
        controller.bindingsOf(GlobalShortcutAction.playPause),
        defaultGlobalBindingsFor(GlobalShortcutAction.playPause),
      );

      expect(controller.enabled, isFalse);
    });
  });
}
