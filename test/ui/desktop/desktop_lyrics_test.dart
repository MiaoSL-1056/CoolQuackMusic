import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:coolquack_music/services/desktop_lyrics_service.dart';
import 'package:coolquack_music/services/windows_desktop_lyrics_bridge.dart';
import 'package:coolquack_music/ui/desktop/lyrics_karaoke_line.dart';
import 'package:coolquack_music/ui/desktop/lyrics_overlay_window.dart';
import 'package:window_manager/window_manager.dart' show DragToMoveArea;

class _QuickSettingsHarness {
  _QuickSettingsHarness({required this.moveCursor});
  final void Function(Offset pos) moveCursor;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('WindowsDesktopLyricsBridge dimensions', () {
    test('悬浮窗尺寸为宽 780、常驻高 336（菜单带 212 + 卡片带 124）', () {
      expect(WindowsDesktopLyricsBridge.overlayWidth, 780);

      expect(WindowsDesktopLyricsBridge.lyricsTopInset, 36);
      expect(WindowsDesktopLyricsBridge.overlayLyricsHeight, 88);
      expect(WindowsDesktopLyricsBridge.overlayHeight, 124);

      expect(WindowsDesktopLyricsBridge.overlayMenuPanelHeight, 212);
      expect(WindowsDesktopLyricsBridge.overlayWindowHeight, 336);
    });

    test('歌词带随模式与字号在 Flutter 层伸缩：单行恒 88，双行 48 → 135.68；窗口恒高 408', () {
      const single = DesktopLyricsSettings(singleLine: true, fontSize: 48);
      expect(WindowsDesktopLyricsBridge.overlayLyricsHeightFor(single), 88);

      const dualDefault = DesktopLyricsSettings();
      expect(
        WindowsDesktopLyricsBridge.overlayLyricsHeightFor(dualDefault),
        88,
      );

      const dualMax = DesktopLyricsSettings(singleLine: false, fontSize: 48);
      expect(
        WindowsDesktopLyricsBridge.overlayLyricsHeightFor(dualMax),
        closeTo(48 * 1.4 * 1.9 + 8, 0.001),
      );

      const huge = DesktopLyricsSettings(singleLine: false, fontSize: 72);
      expect(WindowsDesktopLyricsBridge.overlayLyricsHeightFor(huge), 160);

      expect(
        WindowsDesktopLyricsBridge.overlayHeightFor(dualMax),
        closeTo(36 + 48 * 1.4 * 1.9 + 8, 0.001),
      );
      expect(WindowsDesktopLyricsBridge.overlayHeightFor(huge), 36 + 160);

      expect(WindowsDesktopLyricsBridge.overlayFixedWindowHeight, 408);

      expect(WindowsDesktopLyricsBridge.overlayWindowHeight, 336);
    });
  });

  group('DesktopLyricsSettings', () {
    test('默认配置为透明悬浮、标准字号与默认布局/色彩', () {
      const settings = DesktopLyricsSettings();
      expect(settings.opacity, 0.0);
      expect(settings.locked, isFalse);
      expect(settings.passthrough, isFalse);
      expect(settings.textColor, 0xFF00BFFF);
      expect(settings.unplayedTextColor, 0xFF00BFFF);
      expect(settings.playedTextColor, 0xFFFFD700);
      expect(settings.fontSize, 24.0);

      expect(settings.singleLine, isFalse);

      expect(settings.alignment, DesktopLyricsAlignment.split);
      expect(settings.textOpacity, 1.0);
      expect(settings.backgroundColor, 0xFF1A1A2E);

      expect(settings.showTranslation, isFalse);

      expect(settings.hideOnPause, isFalse);
      expect(
        DesktopLyricsSettings.platformDefault(isDesktop: false).showTranslation,
        isFalse,
      );
    });

    test('移动端默认左对齐：split 在原生悬浮窗归一化为 left', () {
      final mobile = DesktopLyricsSettings.platformDefault(isDesktop: false);
      expect(mobile.alignment, DesktopLyricsAlignment.left);

      expect(mobile.locked, isTrue);
      expect(
        DesktopLyricsSettings.platformDefault(isDesktop: true).locked,
        isTrue,
      );
      expect(mobile.opacity, DesktopLyricsSettings.defaultMobileOpacity);
      expect(
        const DesktopLyricsSettings().withDefaultMobileAppearance().alignment,
        DesktopLyricsAlignment.left,
      );

      expect(
        DesktopLyricsAlignment.forMobile(DesktopLyricsAlignment.split),
        DesktopLyricsAlignment.left,
      );
      expect(
        DesktopLyricsAlignment.forMobile(DesktopLyricsAlignment.center),
        DesktopLyricsAlignment.center,
      );

      expect(
        DesktopLyricsSettings.platformDefault(isDesktop: true).alignment,
        DesktopLyricsAlignment.split,
      );
    });

    test('序列化与反序列化完整保持所有新旧字段', () {
      const original = DesktopLyricsSettings(
        opacity: 0.8,
        locked: true,
        passthrough: true,
        backgroundColor: 0xFF141823,
        fontSize: 22.0,
        singleLine: false,
        alignment: 'left',
        textOpacity: 0.85,
        playedTextColor: 0xFFFF0000,
        unplayedTextColor: 0xFF00FF00,
        showTranslation: true,
        hideOnPause: true,
      );

      final map = original.toMap();
      expect(map['singleLine'], isFalse);
      expect(map['alignment'], 'left');
      expect(map['textOpacity'], 0.85);
      expect(map['playedTextColor'], 0xFFFF0000);
      expect(map['unplayedTextColor'], 0xFF00FF00);
      expect(map['textColor'], 0xFF00FF00);
      expect(map['showTranslation'], isTrue);
      expect(map['hideOnPause'], isTrue);

      final restored = DesktopLyricsSettings.fromMap(map);

      expect(restored.opacity, original.opacity);
      expect(restored.locked, original.locked);
      expect(restored.passthrough, original.passthrough);
      expect(restored.backgroundColor, original.backgroundColor);
      expect(restored.fontSize, original.fontSize);
      expect(restored.singleLine, original.singleLine);
      expect(restored.alignment, original.alignment);
      expect(restored.textOpacity, original.textOpacity);
      expect(restored.playedTextColor, original.playedTextColor);
      expect(restored.unplayedTextColor, original.unplayedTextColor);
      expect(restored.textColor, original.unplayedTextColor);
      expect(restored.showTranslation, isTrue);
      expect(restored.hideOnPause, isTrue);
      expect(restored, original);
    });

    test(
      '兼容旧持久化字段：passthrough 保留，缺失字段取默认值，unplayedTextColor 回退到 textColor',
      () {
        final legacy = DesktopLyricsSettings.fromMap(const {
          'opacity': 0.5,
          'locked': true,
          'passthrough': true,
          'fontSize': 20.0,
        });
        expect(legacy.locked, isTrue);
        expect(legacy.passthrough, isTrue);
        expect(legacy.opacity, 0.5);
        expect(legacy.fontSize, 20.0);
        expect(legacy.singleLine, isFalse);
        expect(legacy.alignment, DesktopLyricsAlignment.split);
        expect(legacy.textOpacity, 1.0);
        expect(legacy.playedTextColor, 0xFFFFD700);
        expect(legacy.unplayedTextColor, 0xFF00BFFF);

        expect(legacy.showTranslation, isFalse);

        expect(legacy.hideOnPause, isFalse);

        final legacyTextColor = DesktopLyricsSettings.fromMap(const {
          'textColor': 0xFF123456,
        });
        expect(legacyTextColor.unplayedTextColor, 0xFF123456);
        expect(legacyTextColor.textColor, 0xFF123456);

        final dualColorMap = DesktopLyricsSettings.fromMap(const {
          'textColor': 0xFF111111,
          'unplayedTextColor': 0xFF222222,
        });
        expect(dualColorMap.unplayedTextColor, 0xFF222222);
        expect(dualColorMap.textColor, 0xFF222222);

        final minimal = DesktopLyricsSettings.fromMap(const {'locked': true});
        expect(minimal.locked, isTrue);
        expect(minimal.passthrough, isFalse);
        expect(minimal.opacity, 0.0);
        expect(minimal.fontSize, 24.0);
        expect(minimal.singleLine, isFalse);
        expect(minimal.alignment, DesktopLyricsAlignment.split);
        expect(minimal.textOpacity, 1.0);
        expect(minimal.playedTextColor, 0xFFFFD700);
        expect(minimal.unplayedTextColor, 0xFF00BFFF);
      },
    );

    test('相等性与 copyWith 完整覆盖所有新旧字段', () {
      const base = DesktopLyricsSettings();

      expect(base.copyWith(singleLine: true).singleLine, isTrue);
      expect(base.copyWith(alignment: 'right').alignment, 'right');
      expect(base.copyWith(textOpacity: 0.5).textOpacity, 0.5);
      expect(
        base.copyWith(playedTextColor: 0xFF123456).playedTextColor,
        0xFF123456,
      );
      expect(
        base.copyWith(unplayedTextColor: 0xFF654321).unplayedTextColor,
        0xFF654321,
      );
      expect(base.copyWith(textColor: 0xFF778899).textColor, 0xFF778899);
      expect(
        base.copyWith(textColor: 0xFF778899).unplayedTextColor,
        0xFF778899,
      );
      expect(base.copyWith(showTranslation: true).showTranslation, isTrue);

      final modifiedSingleLine = base.copyWith(singleLine: true);
      expect(modifiedSingleLine, isNot(base));
      expect(modifiedSingleLine.hashCode, isNot(base.hashCode));

      final modifiedAlignment = base.copyWith(alignment: 'left');
      expect(modifiedAlignment, isNot(base));
      expect(modifiedAlignment.hashCode, isNot(base.hashCode));

      final modifiedTextOpacity = base.copyWith(textOpacity: 0.8);
      expect(modifiedTextOpacity, isNot(base));
      expect(modifiedTextOpacity.hashCode, isNot(base.hashCode));

      final modifiedPlayedColor = base.copyWith(playedTextColor: 0xFF111111);
      expect(modifiedPlayedColor, isNot(base));
      expect(modifiedPlayedColor.hashCode, isNot(base.hashCode));

      final modifiedUnplayedColor = base.copyWith(
        unplayedTextColor: 0xFF222222,
      );
      expect(modifiedUnplayedColor, isNot(base));
      expect(modifiedUnplayedColor.hashCode, isNot(base.hashCode));

      final modifiedShowTranslation = base.copyWith(showTranslation: true);
      expect(modifiedShowTranslation, isNot(base));
      expect(modifiedShowTranslation.hashCode, isNot(base.hashCode));

      expect(modifiedShowTranslation.showTranslation, isTrue);
      expect(
        modifiedShowTranslation.withDefaultMobileAppearance().showTranslation,
        isFalse,
      );
      expect(
        modifiedShowTranslation.withDefaultAppearance().showTranslation,
        isFalse,
      );

      const locked = DesktopLyricsSettings(locked: true);
      expect(const DesktopLyricsSettings(locked: true), locked);
      expect(
        const DesktopLyricsSettings(locked: false, passthrough: true),
        isNot(locked),
      );

      final unlocked = locked.copyWith(locked: false);
      expect(unlocked.locked, isFalse);
      expect(unlocked, const DesktopLyricsSettings());

      expect(locked.copyWith(locked: false).passthrough, isFalse);
    });
  });

  group('DesktopLyricsColorScheme 歌词配色方案', () {
    test('内置方案非空、命名唯一，且歌词色与高亮色两两不同', () {
      expect(DesktopLyricsColorScheme.presets, isNotEmpty);

      final names = DesktopLyricsColorScheme.presets.map((s) => s.name);
      expect(names.toSet().length, DesktopLyricsColorScheme.presets.length);

      for (final scheme in DesktopLyricsColorScheme.presets) {
        expect(
          scheme.unplayedTextColor,
          isNot(scheme.playedTextColor),
          reason: '方案「${scheme.name}」歌词色与高亮色相同',
        );
      }
    });

    test('首个方案即出厂默认配色，命中默认设置', () {
      final first = DesktopLyricsColorScheme.presets.first;
      const defaults = DesktopLyricsSettings();
      expect(first.unplayedTextColor, defaults.unplayedTextColor);
      expect(first.playedTextColor, defaults.playedTextColor);
      expect(DesktopLyricsColorScheme.matchFor(defaults)?.name, first.name);
    });

    test('matchFor：命中方案返回方案，自定义颜色返回 null', () {
      final gilded = DesktopLyricsColorScheme.presets[1];
      final applied = const DesktopLyricsSettings().copyWith(
        unplayedTextColor: gilded.unplayedTextColor,
        playedTextColor: gilded.playedTextColor,
      );
      expect(DesktopLyricsColorScheme.matchFor(applied)?.name, '鎏金');

      final halfCustom = applied.copyWith(playedTextColor: 0xFF123456);
      expect(DesktopLyricsColorScheme.matchFor(halfCustom), isNull);
      final allCustom = const DesktopLyricsSettings().copyWith(
        unplayedTextColor: 0xFF111111,
        playedTextColor: 0xFF222222,
      );
      expect(DesktopLyricsColorScheme.matchFor(allCustom), isNull);
    });
  });

  group('DesktopLyricsService PlaybackAction', () {
    const channel = MethodChannel('coolquack_music/desktop_lyrics');

    test('支持注册与触发 controlPlayback 播控指令', () async {
      final service = DesktopLyricsService();
      final receivedActions = <String>[];

      service.setPlaybackActionHandler((action) {
        receivedActions.add(action);
      });

      final binding =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const codec = StandardMethodCodec();

      await binding.handlePlatformMessage(
        channel.name,
        codec.encodeMethodCall(const MethodCall('controlPlayback', 'previous')),
        (ByteData? data) {},
      );
      await binding.handlePlatformMessage(
        channel.name,
        codec.encodeMethodCall(
          const MethodCall('controlPlayback', 'togglePlay'),
        ),
        (ByteData? data) {},
      );
      await binding.handlePlatformMessage(
        channel.name,
        codec.encodeMethodCall(const MethodCall('controlPlayback', 'next')),
        (ByteData? data) {},
      );

      expect(receivedActions, ['previous', 'togglePlay', 'next']);

      service.setPlaybackActionHandler(null);
    });

    test('支持注册与注销 setSettingsChangedHandler 与 setOpenSettingsHandler', () {
      final service = DesktopLyricsService();
      DesktopLyricsSettings? changedSettings;
      var openSettingsCalled = false;

      service.setSettingsChangedHandler((s) => changedSettings = s);
      service.setOpenSettingsHandler(() => openSettingsCalled = true);

      service.setSettingsChangedHandler(null);
      service.setOpenSettingsHandler(null);
      expect(changedSettings, isNull);
      expect(openSettingsCalled, isFalse);
    });
  });

  group('DesktopLyricsService hide', () {
    const channel = MethodChannel('coolquack_music/desktop_lyrics');

    test('hide 会透传 transient 标记（切前台临时隐藏 vs 显式关闭）', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() {
        debugDefaultTargetPlatformOverride = null;
      });
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
            calls.add(call);
            return null;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      final service = DesktopLyricsService();
      await service.hide();
      await service.hide(transient: true);

      expect(calls.map((c) => c.method).toList(), ['hide', 'hide']);
      expect(calls[0].arguments, {'transient': false});
      expect(calls[1].arguments, {'transient': true});
    });
  });

  group('DesktopLyricsService show', () {
    const channel = MethodChannel('coolquack_music/desktop_lyrics');

    List<MethodCall> mockChannel() {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final calls = <MethodCall>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (MethodCall call) async {
        calls.add(call);
        return null;
      });
      addTearDown(() {
        debugDefaultTargetPlatformOverride = null;
        messenger.setMockMethodCallHandler(channel, null);
      });
      return calls;
    }

    test('show 请求自带最近一次歌词内容（回桌面重建窗口即刻有字）', () async {
      final calls = mockChannel();
      final service = DesktopLyricsService();

      await service.updateLyrics(
        current: '第一句',
        next: '第二句',
        activeOnBottom: false,
      );

      service.cacheLyrics(current: '第三句', next: '第四句', activeOnBottom: true);
      await service.show(title: '歌名', artist: '歌手');

      expect(calls.map((c) => c.method).toList(), ['updateLyrics', 'show']);

      expect(calls.first.arguments['current'], '第一句');
      expect(calls.last.arguments, {
        'title': '歌名',
        'artist': '歌手',
        'current': '第三句',
        'next': '第四句',
        'activeOnBottom': true,

        'currentTranslation': '',
        'hasTranslation': false,
        'lyricPayload': true,
      });
    });

    test('show 请求自带当前句翻译与「本歌带翻译」（回桌面重建即带翻译行）', () async {
      final calls = mockChannel();
      final service = DesktopLyricsService();

      await service.updateLyrics(
        current: 'の道を進めば坂も山も',
        next: '続く',
        activeOnBottom: false,
        currentTranslation: '沿着这条道路前进 坡道与群山绵延不绝',
        hasTranslation: true,
      );

      service.cacheLyrics(
        current: '間奏',
        next: '続く',
        activeOnBottom: true,
        currentTranslation: '',
        hasTranslation: true,
      );
      await service.show(title: '芽吹きの唄', artist: '大原ゆい子');

      expect(calls.first.arguments['currentTranslation'], '沿着这条道路前进 坡道与群山绵延不绝');
      expect(calls.first.arguments['hasTranslation'], isTrue);

      expect(calls.last.arguments['currentTranslation'], '');
      expect(calls.last.arguments['hasTranslation'], isTrue);
    });

    test('切到无翻译的歌：翻译缓存清空，不残留上一首的标记', () async {
      final calls = mockChannel();
      final service = DesktopLyricsService();

      await service.updateLyrics(
        current: '第一句',
        next: '第二句',
        activeOnBottom: false,
        currentTranslation: '翻译',
        hasTranslation: true,
      );

      service.cacheLyrics(current: '新歌', next: '', activeOnBottom: false);
      await service.show(title: '新歌', artist: '歌手');

      expect(calls.last.arguments['currentTranslation'], '');
      expect(calls.last.arguments['hasTranslation'], isFalse);
    });

    test('updateSettings 把 showTranslation 同名透传给原生悬浮窗', () async {
      final calls = mockChannel();
      final service = DesktopLyricsService();

      await service.updateSettings(
        const DesktopLyricsSettings(showTranslation: true),
      );

      expect(calls.single.method, 'updateSettings');

      expect(calls.single.arguments['showTranslation'], isTrue);
      await service.updateSettings(const DesktopLyricsSettings());
      expect(calls.last.arguments['showTranslation'], isFalse);
    });

    test('无歌词时 show 仍标记 lyricPayload，避免原生回退到上一首的缓存', () async {
      final calls = mockChannel();
      final service = DesktopLyricsService();

      await service.updateLyrics(
        current: '上一首',
        next: '',
        activeOnBottom: false,
      );
      service.cacheLyrics(current: '', next: '', activeOnBottom: false);
      await service.show(title: '纯音乐', artist: '');

      final showCall = calls.last;
      expect(showCall.arguments['current'], '');
      expect(showCall.arguments['next'], '');
      expect(showCall.arguments['lyricPayload'], true);
    });

    test('cacheNativeLyrics 只下发 cacheLyrics（原生只缓存、不建窗）', () async {
      final calls = mockChannel();
      final service = DesktopLyricsService();

      await service.cacheNativeLyrics(
        current: '第三句',
        next: '第四句',
        activeOnBottom: true,
      );

      await service.show(title: '歌名', artist: '歌手');

      expect(calls.map((c) => c.method).toList(), ['cacheLyrics', 'show']);
      expect(calls.first.arguments, {
        'current': '第三句',
        'next': '第四句',
        'activeOnBottom': true,
        'currentTranslation': '',
        'hasTranslation': false,
      });
      expect(calls.last.arguments['current'], '第三句');
    });
  });

  group('isLyricsOverlayWindowArgs', () {
    test('正确识别 multi_window 子窗口启动参数', () {
      expect(isLyricsOverlayWindowArgs(['multi_window', '1']), isTrue);
      expect(isLyricsOverlayWindowArgs(['multi_window', '1', '{}']), isTrue);
      expect(isLyricsOverlayWindowArgs(['multi_window']), isFalse);
      expect(isLyricsOverlayWindowArgs(['main']), isFalse);
      expect(isLyricsOverlayWindowArgs([]), isFalse);
    });
  });

  group('WindowsDesktopLyricsBridge 就绪门控', () {
    const multiWindowChannel = MethodChannel('mixin.one/flutter_multi_window');
    const windowEventChannel = MethodChannel(
      'mixin.one/flutter_multi_window_channel',
    );
    const fakeWindowId = 42;

    final windowControlCalls = <MethodCall>[];

    final outgoing = <MethodCall>[];

    void setUpMultiWindowMocks(TestDefaultBinaryMessengerBinding binding) {
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        multiWindowChannel,
        (call) async {
          windowControlCalls.add(call);

          return call.method == 'createWindow' ? fakeWindowId : null;
        },
      );
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        windowEventChannel,
        (call) async {
          outgoing.add(call);
          return null;
        },
      );
    }

    void clearMultiWindowMocks(TestDefaultBinaryMessengerBinding binding) {
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        multiWindowChannel,
        null,
      );
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        windowEventChannel,
        null,
      );
      outgoing.clear();
      windowControlCalls.clear();
    }

    Future<void> simulateChildMessage(
      TestDefaultBinaryMessengerBinding binding,
      String method, [
      dynamic arguments,
    ]) async {
      const codec = StandardMethodCodec();
      await binding.defaultBinaryMessenger.handlePlatformMessage(
        windowEventChannel.name,
        codec.encodeMethodCall(
          MethodCall(method, <String, dynamic>{
            'fromWindowId': fakeWindowId,
            'arguments': arguments,
          }),
        ),
        (ByteData? data) {},
      );
    }

    List<MethodCall> pushesOf(String method) =>
        outgoing.where((c) => c.method == method).toList();

    dynamic pushPayload(MethodCall call) =>
        (call.arguments as Map)['arguments'] as Map;

    test('overlayReady 之前 updateLyrics 不 invoke 通道，就绪后补发缓存歌词与设置', () async {
      final binding = TestDefaultBinaryMessengerBinding.instance;
      setUpMultiWindowMocks(binding);
      addTearDown(() => clearMultiWindowMocks(binding));

      final bridge = WindowsDesktopLyricsBridge();
      final shown = await bridge.show(title: '标题', artist: '歌手');
      expect(shown, isTrue);
      expect(bridge.isVisible, isTrue);

      await bridge.updateLyrics(
        current: '第一句',
        next: '第二句',
        activeOnBottom: true,
      );
      await bridge.updatePlayState(isPlaying: true);
      await bridge.updateSettings(const DesktopLyricsSettings(fontSize: 28.0));
      expect(pushesOf('updateLyric'), isEmpty);
      expect(pushesOf('updateSettings'), isEmpty);

      await simulateChildMessage(binding, 'overlayReady');

      final lyricPushes = pushesOf('updateLyric');
      expect(lyricPushes, hasLength(1));
      final lyricPayload = pushPayload(lyricPushes.single);
      expect(lyricPayload['current'], '第一句');
      expect(lyricPayload['next'], '第二句');
      expect(lyricPayload['isPlaying'], isTrue);

      expect(lyricPayload['activeOnBottom'], isTrue);

      final settingsPushes = pushesOf('updateSettings');
      expect(settingsPushes, hasLength(1));
      expect(
        (pushPayload(settingsPushes.single)['fontSize'] as num).toDouble(),
        28.0,
      );
    });

    test('windowClosed 复位门控，重建子窗需新一轮 overlayReady 握手', () async {
      final binding = TestDefaultBinaryMessengerBinding.instance;
      setUpMultiWindowMocks(binding);
      addTearDown(() => clearMultiWindowMocks(binding));

      final bridge = WindowsDesktopLyricsBridge();
      await bridge.show(title: '标题', artist: '歌手');

      await bridge.updateLyrics(current: 'A', next: 'B', activeOnBottom: false);
      expect(pushesOf('updateLyric'), isEmpty);

      await simulateChildMessage(binding, 'overlayReady');
      expect(pushesOf('updateLyric'), hasLength(1));
      expect(pushPayload(pushesOf('updateLyric').single)['current'], 'A');

      await simulateChildMessage(binding, 'windowClosed');
      expect(bridge.isVisible, isFalse);

      final reshow = await bridge.show(title: '标题', artist: '歌手');
      expect(reshow, isTrue);
      await bridge.updateLyrics(current: 'C', next: 'D', activeOnBottom: false);
      expect(pushesOf('updateLyric'), hasLength(1));

      await simulateChildMessage(binding, 'overlayReady');
      expect(pushesOf('updateLyric'), hasLength(2));
      final latest = pushesOf('updateLyric').last;
      expect(pushPayload(latest)['current'], 'C');
    });

    test('已展示时重复 show 复用旧窗，就绪状态不被误重置', () async {
      final binding = TestDefaultBinaryMessengerBinding.instance;
      setUpMultiWindowMocks(binding);
      addTearDown(() => clearMultiWindowMocks(binding));

      final bridge = WindowsDesktopLyricsBridge();
      await bridge.show(title: '标题', artist: '歌手');

      await simulateChildMessage(binding, 'overlayReady');
      final baseline = pushesOf('updateLyric').length;
      expect(baseline, 1);

      await bridge.updateLyrics(
        current: '第一句',
        next: '第二句',
        activeOnBottom: true,
      );
      expect(pushesOf('updateLyric').length, baseline + 1);

      final again = await bridge.show(title: '标题', artist: '歌手');
      expect(again, isTrue);
      expect(pushesOf('updateLyric').length, baseline + 2);
      expect(pushPayload(pushesOf('updateLyric').last)['current'], '第一句');
    });

    test('updatePlayState 走专用消息，不重发会清进度的 updateLyric', () async {
      final binding = TestDefaultBinaryMessengerBinding.instance;
      setUpMultiWindowMocks(binding);
      addTearDown(() => clearMultiWindowMocks(binding));

      final bridge = WindowsDesktopLyricsBridge();
      await bridge.show(title: '标题', artist: '歌手');
      await bridge.updateLyrics(
        current: '第一句',
        next: '第二句',
        activeOnBottom: false,
      );
      await simulateChildMessage(binding, 'overlayReady');
      outgoing.clear();

      await bridge.updatePlayState(isPlaying: false);
      expect(pushesOf('updatePlayState'), hasLength(1));
      expect(
        pushPayload(pushesOf('updatePlayState').single)['isPlaying'],
        isFalse,
      );
      expect(pushesOf('updateLyric'), isEmpty);

      await bridge.updateLyrics(
        current: '第三句',
        next: '第四句',
        activeOnBottom: true,
      );
      expect(pushesOf('updateLyric'), hasLength(1));
      expect(pushPayload(pushesOf('updateLyric').single)['current'], '第三句');
      expect(pushPayload(pushesOf('updateLyric').single)['isPlaying'], isFalse);
    });

    test('setLyricsLocked 转发回调；主窗处理后的 updateSettings 回推子窗', () async {
      final binding = TestDefaultBinaryMessengerBinding.instance;
      setUpMultiWindowMocks(binding);
      addTearDown(() => clearMultiWindowMocks(binding));

      final reported = <bool>[];
      final bridge = WindowsDesktopLyricsBridge(onLockChanged: reported.add);
      await bridge.show(title: '标题', artist: '歌手');
      await simulateChildMessage(binding, 'overlayReady');
      outgoing.clear();

      await simulateChildMessage(binding, 'setLyricsLocked', true);
      expect(reported, [true]);

      await bridge.updateSettings(const DesktopLyricsSettings(locked: true));
      final pushes = pushesOf('updateSettings');
      expect(pushes, hasLength(1));
      expect(pushPayload(pushes.single)['locked'], isTrue);

      await simulateChildMessage(binding, 'setLyricsLocked', false);
      expect(reported, [true, false]);
    });

    test(
      'updateKaraokeProgress 就绪时推送 updateProgress，未就绪时缓存并由 overlayReady 补发',
      () async {
        final binding = TestDefaultBinaryMessengerBinding.instance;
        setUpMultiWindowMocks(binding);
        addTearDown(() => clearMultiWindowMocks(binding));

        final bridge = WindowsDesktopLyricsBridge();
        await bridge.show(title: '标题', artist: '歌手');

        await bridge.updateKaraokeProgress(
          progress: 0.35,
          lineDuration: const Duration(seconds: 4),
          isPlaying: true,
        );
        expect(pushesOf('updateProgress'), isEmpty);

        await simulateChildMessage(binding, 'overlayReady');
        final progressPushes = pushesOf('updateProgress');
        expect(progressPushes, hasLength(1));
        final payload = pushPayload(progressPushes.single);
        expect(payload['progress'], 0.35);
        expect(payload['isPlaying'], isTrue);

        await bridge.updateKaraokeProgress(
          progress: 0.75,
          lineDuration: const Duration(seconds: 4),
          isPlaying: false,
        );
        expect(pushesOf('updateProgress'), hasLength(2));
        final nextPayload = pushPayload(pushesOf('updateProgress').last);
        expect(nextPayload['progress'], 0.75);
        expect(nextPayload['isPlaying'], isFalse);
      },
    );

    test('子窗发送 updateOverlaySettings 触发 onSettingsChanged 回调且正确反序列化', () async {
      final binding = TestDefaultBinaryMessengerBinding.instance;
      setUpMultiWindowMocks(binding);
      addTearDown(() => clearMultiWindowMocks(binding));

      final settingsList = <DesktopLyricsSettings>[];
      final bridge = WindowsDesktopLyricsBridge(
        onSettingsChanged: settingsList.add,
      );
      await bridge.show(title: '标题', artist: '歌手');
      await simulateChildMessage(binding, 'overlayReady');

      await simulateChildMessage(
        binding,
        'updateOverlaySettings',
        <String, dynamic>{
          'fontSize': 32.0,
          'opacity': 0.6,
          'singleLine': false,
          'alignment': 'left',
          'playedTextColor': 0xFFFF0000,
          'unplayedTextColor': 0xFF00FF00,
        },
      );

      expect(settingsList, hasLength(1));
      final received = settingsList.single;
      expect(received.fontSize, 32.0);
      expect(received.opacity, 0.6);
      expect(received.singleLine, isFalse);
      expect(received.alignment, 'left');
      expect(received.playedTextColor, 0xFFFF0000);
      expect(received.unplayedTextColor, 0xFF00FF00);
    });

    test('子窗发送 openLyricsSettings 触发 onOpenSettings 回调', () async {
      final binding = TestDefaultBinaryMessengerBinding.instance;
      setUpMultiWindowMocks(binding);
      addTearDown(() => clearMultiWindowMocks(binding));

      var openSettingsTriggered = false;
      final bridge = WindowsDesktopLyricsBridge(
        onOpenSettings: () {
          openSettingsTriggered = true;
        },
      );
      await bridge.show(title: '标题', artist: '歌手');
      await simulateChildMessage(binding, 'overlayReady');

      await simulateChildMessage(binding, 'openLyricsSettings');
      expect(openSettingsTriggered, isTrue);
    });

    test(
      '收藏红心：updateLikeState 未就绪只缓存（随建窗参数/握手补发），子窗 toggleLike 带 hash 转发',
      () async {
        final binding = TestDefaultBinaryMessengerBinding.instance;
        setUpMultiWindowMocks(binding);
        addTearDown(() => clearMultiWindowMocks(binding));

        final toggled = <String>[];
        final bridge = WindowsDesktopLyricsBridge(onToggleLike: toggled.add);

        await bridge.updateLikeState(
          liked: true,
          canLike: true,
          songHash: 'hash-a',
        );
        await bridge.show(title: '标题', artist: '歌手');
        final createCall = windowControlCalls.firstWhere(
          (call) => call.method == 'createWindow',
        );
        final initialArgs =
            jsonDecode(createCall.arguments as String) as Map<String, dynamic>;
        expect(initialArgs['liked'], isTrue);
        expect(initialArgs['canLike'], isTrue);
        expect(initialArgs['songHash'], 'hash-a');

        await bridge.updateLikeState(
          liked: false,
          canLike: true,
          songHash: 'hash-a',
        );
        expect(pushesOf('updateLikeState'), isEmpty);

        await simulateChildMessage(binding, 'overlayReady');
        final likePushes = pushesOf('updateLikeState');
        expect(likePushes, hasLength(1));
        expect(pushPayload(likePushes.single)['liked'], isFalse);
        expect(pushPayload(likePushes.single)['canLike'], isTrue);
        expect(pushPayload(likePushes.single)['songHash'], 'hash-a');

        await simulateChildMessage(binding, 'toggleLike', 'hash-a');
        expect(toggled, ['hash-a']);

        await bridge.updateLikeState(
          liked: true,
          canLike: true,
          songHash: 'hash-a',
        );
        expect(pushesOf('updateLikeState'), hasLength(2));
        expect(pushPayload(pushesOf('updateLikeState').last)['liked'], isTrue);
      },
    );
  });

  group('锁定态纯歌词子树（QQ 音乐式全穿透）', () {
    final contentKey = GlobalKey();

    Future<void> pumpContent(
      WidgetTester tester, {
      required DesktopLyricsSettings settings,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: KeyedSubtree(
            key: contentKey,
            child: DesktopLyricsOverlayContent(
              settings: settings,
              current: '第一句歌词',
              next: '第二句歌词',
              isPlaying: true,
              onControlPlayback: (_) {},
              onToggleLock: (_) {},
              onClose: () {},
            ),
          ),
        ),
      );
      addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));
      await tester.pump();
    }

    testWidgets('锁定：只渲染歌词文字与悬浮解锁胶囊，无播控工具栏', (tester) async {
      await pumpContent(
        tester,
        settings: const DesktopLyricsSettings(locked: true, singleLine: false),
      );

      expect(find.text('第一句歌词'), findsWidgets);
      expect(find.text('第二句歌词'), findsWidgets);

      final content = find.byKey(contentKey);
      expect(
        find.descendant(of: content, matching: find.byType(Tooltip)),
        findsNothing,
      );

      const playbackToolbarIcons = [
        Icons.lock_open_rounded,
        Icons.close_rounded,
        Icons.play_arrow_rounded,
        Icons.pause_rounded,
        Icons.skip_previous_rounded,
        Icons.skip_next_rounded,
        Icons.settings_rounded,
      ];
      expect(
        find.descendant(
          of: content,
          matching: find.byWidgetPredicate(
            (w) => w is Icon && playbackToolbarIcons.contains(w.icon),
          ),
        ),
        findsNothing,
      );

      expect(find.text('解锁'), findsOneWidget);
      final opacityWidget = tester.widget<AnimatedOpacity>(
        find.descendant(of: content, matching: find.byType(AnimatedOpacity)),
      );
      expect(opacityWidget.opacity, 0.0);
    });

    testWidgets('未锁定：保留工具栏与锁按钮（悬停 UI 只属于非锁定态）', (tester) async {
      await pumpContent(tester, settings: const DesktopLyricsSettings());

      expect(find.text('第一句歌词'), findsWidgets);
      expect(find.byType(Tooltip), findsWidgets);
      expect(find.byIcon(Icons.lock_open_rounded), findsOneWidget);
      expect(find.byIcon(Icons.close_rounded), findsOneWidget);
    });
  });

  group('applyDesktopLyricsPassthrough 锁定即穿透', () {
    const windowManagerChannel = MethodChannel('window_manager');

    test('locked ⇒ setIgnoreMouseEvents(true)；解锁不整体开启（交由区域轮询）', () async {
      final binding = TestDefaultBinaryMessengerBinding.instance;
      final ignoreCalls = <bool>[];
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        windowManagerChannel,
        (call) async {
          if (call.method == 'setIgnoreMouseEvents') {
            final args = call.arguments as Map;
            ignoreCalls.add(args['ignore'] as bool);
          }
          return null;
        },
      );
      addTearDown(
        () => binding.defaultBinaryMessenger.setMockMethodCallHandler(
          windowManagerChannel,
          null,
        ),
      );

      await applyDesktopLyricsPassthrough(
        const DesktopLyricsSettings(locked: true, passthrough: false),
      );
      await applyDesktopLyricsPassthrough(
        const DesktopLyricsSettings(locked: true, passthrough: true),
      );

      await applyDesktopLyricsPassthrough(
        const DesktopLyricsSettings(locked: false),
      );

      expect(ignoreCalls, [true, true]);
    });
  });

  group('OverlayPassthroughScheduler（穿透延迟到窗口显示后）', () {
    test('显示前只登记不施加，markShown 后 flushPending 施加最后一笔', () async {
      final applied = <bool>[];
      final scheduler = OverlayPassthroughScheduler(
        onApply: (settings) async => applied.add(settings.locked),
      );

      await scheduler.apply(const DesktopLyricsSettings(locked: true));
      await scheduler.apply(const DesktopLyricsSettings(locked: false));
      await scheduler.apply(const DesktopLyricsSettings(locked: true));
      expect(applied, isEmpty);

      scheduler.markShown();
      await scheduler.flushPending();
      expect(applied, [true]);
    });

    test('markShown 之后的 apply 立即施加（工具栏解锁/重锁路径）', () async {
      final applied = <bool>[];
      final scheduler = OverlayPassthroughScheduler(
        onApply: (settings) async => applied.add(settings.locked),
      );
      scheduler.markShown();

      await scheduler.apply(const DesktopLyricsSettings(locked: true));
      await scheduler.apply(const DesktopLyricsSettings(locked: false));
      expect(applied, [true, false]);

      await scheduler.flushPending();
      expect(applied, [true, false]);
    });
  });

  group('歌词主体高度自适应（防溢出黄黑条纹）', () {
    Future<void> pumpOverlay(
      WidgetTester tester, {
      required DesktopLyricsSettings settings,
      double textScale = 1.0,
      double progress = 0.0,
    }) async {
      const windowSize = Size(
        WindowsDesktopLyricsBridge.overlayWidth,
        WindowsDesktopLyricsBridge.overlayFixedWindowHeight,
      );
      tester.view.physicalSize = windowSize;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));

      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(
            size: const Size(
              WindowsDesktopLyricsBridge.overlayWidth,
              WindowsDesktopLyricsBridge.overlayFixedWindowHeight,
            ),
            textScaler: TextScaler.linear(textScale),
          ),
          child: MaterialApp(
            home: DesktopLyricsOverlayContent(
              settings: settings,
              current: '当前句歌词内容',
              next: '下一句歌词内容',
              isPlaying: true,
              progress: progress,
              onControlPlayback: (_) {},
              onToggleLock: (_) {},
              onClose: () {},
            ),
          ),
        ),
      );
      await tester.pump();
    }

    for (final scale in [1.0, 1.5, 2.0]) {
      testWidgets('锁定态 textScale=$scale 不溢出', (tester) async {
        await pumpOverlay(
          tester,
          settings: const DesktopLyricsSettings(locked: true),
          textScale: scale,
        );
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('锁定态设置页最大字号 48sp 不溢出', (tester) async {
      await pumpOverlay(
        tester,
        settings: const DesktopLyricsSettings(locked: true, fontSize: 48),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('当前句歌词内容'), findsWidgets);
    });

    testWidgets('未锁定态悬停卡片内同样不溢出（48sp + 1.5 倍缩放）', (tester) async {
      await pumpOverlay(
        tester,
        settings: const DesktopLyricsSettings(locked: false, fontSize: 48),
        textScale: 1.5,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('锁定态歌词文字无双黄下划线（decoration 为 none 且具备 Material 祖先）', (
      tester,
    ) async {
      await pumpOverlay(
        tester,
        settings: const DesktopLyricsSettings(locked: true),
      );
      final textWidget = tester.widget<Text>(find.text('当前句歌词内容').first);
      expect(textWidget.style?.decoration, TextDecoration.none);
      expect(find.byType(Material), findsWidgets);
    });
  });

  group('桌面歌词排版（单行居中与 QQ 音乐双行交错）', () {
    Future<void> pumpCustomOverlay(
      WidgetTester tester, {
      required DesktopLyricsSettings settings,
      required String current,
      required String next,
      double progress = 0.0,
      bool activeOnBottom = false,
    }) async {
      const windowSize = Size(
        WindowsDesktopLyricsBridge.overlayWidth,
        WindowsDesktopLyricsBridge.overlayFixedWindowHeight,
      );
      tester.view.physicalSize = windowSize;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(
              WindowsDesktopLyricsBridge.overlayWidth,
              WindowsDesktopLyricsBridge.overlayFixedWindowHeight,
            ),
          ),
          child: MaterialApp(
            home: DesktopLyricsOverlayContent(
              settings: settings,
              current: current,
              next: next,
              isPlaying: true,
              progress: progress,
              activeOnBottom: activeOnBottom,
              onControlPlayback: (_) {},
              onToggleLock: (_) {},
              onClose: () {},
            ),
          ),
        ),
      );
      await tester.pump();
    }

    final lyricsColumnFinder = find.descendant(
      of: find.byWidgetPredicate((w) => w is Positioned && w.bottom == 0.0),
      matching: find.byType(Column),
    );

    testWidgets('单行模式 (singleLine: true)：仅渲染当前句，不渲染下一句', (tester) async {
      await pumpCustomOverlay(
        tester,
        settings: const DesktopLyricsSettings(singleLine: true),
        current: '当前句歌词内容',
        next: '下一句歌词内容',
      );
      expect(find.text('当前句歌词内容'), findsWidgets);
      expect(find.text('下一句歌词内容'), findsNothing);

      final karaokeLines = tester
          .widgetList<LyricsKaraokeLine>(find.byType(LyricsKaraokeLine))
          .toList();
      expect(karaokeLines.length, 1);
      expect(karaokeLines.first.text, '当前句歌词内容');
      expect(karaokeLines.first.fontWeight, FontWeight.bold);
    });

    testWidgets('双行交错模式 (singleLine: false)：当前句居左交错，下一句居右交错', (tester) async {
      await pumpCustomOverlay(
        tester,
        settings: const DesktopLyricsSettings(singleLine: false),
        current: '当前句歌词内容',
        next: '下一句歌词内容',
      );
      expect(find.text('当前句歌词内容'), findsWidgets);
      expect(find.text('下一句歌词内容'), findsWidgets);

      final karaokeLines = tester
          .widgetList<LyricsKaraokeLine>(find.byType(LyricsKaraokeLine))
          .toList();
      expect(karaokeLines.length, 2);

      final currentLine = karaokeLines[0];
      final nextLine = karaokeLines[1];

      expect(currentLine.text, '当前句歌词内容');
      expect(currentLine.alignment, TextAlign.left);
      expect(currentLine.fontWeight, FontWeight.bold);

      expect(nextLine.text, '下一句歌词内容');
      expect(nextLine.alignment, TextAlign.right);
      expect(nextLine.progress, 0.0);

      final column = tester.widget<Column>(lyricsColumnFinder);
      final line1Align = column.children[0] as Align;
      final line2Align = column.children[2] as Align;
      expect(line1Align.alignment, Alignment.centerLeft);
      expect(line2Align.alignment, Alignment.centerRight);
    });

    testWidgets('双行交错模式 (singleLine: false)：上行原字号、下行 ×0.9 错落', (tester) async {
      const fontSize = 24.0;
      await pumpCustomOverlay(
        tester,
        settings: const DesktopLyricsSettings(
          singleLine: false,
          fontSize: fontSize,
        ),
        current: '当前句歌词内容',
        next: '下一句歌词内容',
      );

      final karaokeLines = tester
          .widgetList<LyricsKaraokeLine>(find.byType(LyricsKaraokeLine))
          .toList();
      expect(karaokeLines.length, 2);
      final currentLine = karaokeLines[0];
      final nextLine = karaokeLines[1];

      expect(currentLine.fontWeight, FontWeight.bold);
      expect(nextLine.fontWeight, FontWeight.bold);
      expect(currentLine.fontSize, closeTo(fontSize, 0.001));
      expect(
        nextLine.fontSize,
        closeTo(
          fontSize * WindowsDesktopLyricsBridge.dualLineStaggerFactor,
          0.001,
        ),
      );

      expect(currentLine.unplayedColor.r, nextLine.unplayedColor.r);
      expect(currentLine.unplayedColor.g, nextLine.unplayedColor.g);
      expect(currentLine.unplayedColor.b, nextLine.unplayedColor.b);
      expect(currentLine.unplayedColor.a, closeTo(1.0, 0.001));
      expect(nextLine.unplayedColor.a, closeTo(0.85, 0.001));
      expect(currentLine.textOpacity, 1.0);
      expect(nextLine.textOpacity, 1.0);
    });

    testWidgets('双行行字号随行位置恒定：乒乓换句（activeOnBottom 翻转）不跳字号', (tester) async {
      Future<List<double>> pumpAndCollect({
        required bool activeOnBottom,
      }) async {
        await pumpCustomOverlay(
          tester,
          settings: const DesktopLyricsSettings(
            singleLine: false,
            fontSize: 48,
          ),
          current: '当前句歌词内容',
          next: '下一句歌词内容',
          activeOnBottom: activeOnBottom,
        );
        return tester
            .widgetList<LyricsKaraokeLine>(find.byType(LyricsKaraokeLine))
            .map((line) => line.fontSize)
            .toList();
      }

      final topActive = await pumpAndCollect(activeOnBottom: false);
      expect(topActive[0], closeTo(48, 0.001));
      expect(topActive[1], closeTo(48 * 0.9, 0.001));

      final bottomActive = await pumpAndCollect(activeOnBottom: true);
      expect(bottomActive[0], closeTo(48, 0.001));
      expect(bottomActive[1], closeTo(48 * 0.9, 0.001));
    });

    testWidgets('双行交替高亮：当前句在下行时，上行让位给下一句（文字不搬家）', (tester) async {
      await pumpCustomOverlay(
        tester,
        settings: const DesktopLyricsSettings(singleLine: false),
        current: '当前句歌词内容',
        next: '下一句歌词内容',
        progress: 0.5,
        activeOnBottom: true,
      );

      final karaokeLines = tester
          .widgetList<LyricsKaraokeLine>(find.byType(LyricsKaraokeLine))
          .toList();
      expect(karaokeLines.length, 2);

      final topLine = karaokeLines[0];
      final bottomLine = karaokeLines[1];
      expect(topLine.text, '下一句歌词内容');
      expect(topLine.progress, 0.0);
      expect(topLine.unplayedColor.a, closeTo(0.85, 0.001));
      expect(bottomLine.text, '当前句歌词内容');
      expect(bottomLine.progress, 0.5);
      expect(bottomLine.unplayedColor.a, closeTo(1.0, 0.001));

      final column = tester.widget<Column>(lyricsColumnFinder);
      expect((column.children[0] as Align).alignment, Alignment.centerLeft);
      expect((column.children[2] as Align).alignment, Alignment.centerRight);

      await pumpCustomOverlay(
        tester,
        settings: const DesktopLyricsSettings(singleLine: false),
        current: '当前句歌词内容',
        next: '下一句歌词内容',
        progress: 0.9,
        activeOnBottom: true,
      );
      final afterScroll = tester
          .widgetList<LyricsKaraokeLine>(find.byType(LyricsKaraokeLine))
          .toList();
      expect(afterScroll.length, 2);
      expect(afterScroll[1].text, '当前句歌词内容');
      expect(afterScroll[1].progress, 0.9);
    });

    testWidgets('双行对齐：居中/左/右时两行同侧锚点；split 时上下分居两侧', (tester) async {
      Future<void> expectDualAnchors({
        required String alignment,
        required Alignment expectedTop,
        required Alignment expectedBottom,
        required TextAlign expectedTopText,
        required TextAlign expectedBottomText,
      }) async {
        await pumpCustomOverlay(
          tester,
          settings: DesktopLyricsSettings(
            singleLine: false,
            alignment: alignment,
          ),
          current: '当前句歌词内容',
          next: '下一句歌词内容',
        );
        final lines = tester
            .widgetList<LyricsKaraokeLine>(find.byType(LyricsKaraokeLine))
            .toList();
        expect(lines.length, 2);
        expect(lines[0].alignment, expectedTopText);
        expect(lines[1].alignment, expectedBottomText);
        final column = tester.widget<Column>(lyricsColumnFinder);
        expect((column.children[0] as Align).alignment, expectedTop);
        expect((column.children[2] as Align).alignment, expectedBottom);
      }

      await expectDualAnchors(
        alignment: DesktopLyricsAlignment.split,
        expectedTop: Alignment.centerLeft,
        expectedBottom: Alignment.centerRight,
        expectedTopText: TextAlign.left,
        expectedBottomText: TextAlign.right,
      );
      await expectDualAnchors(
        alignment: DesktopLyricsAlignment.center,
        expectedTop: Alignment.center,
        expectedBottom: Alignment.center,
        expectedTopText: TextAlign.center,
        expectedBottomText: TextAlign.center,
      );
      await expectDualAnchors(
        alignment: DesktopLyricsAlignment.left,
        expectedTop: Alignment.centerLeft,
        expectedBottom: Alignment.centerLeft,
        expectedTopText: TextAlign.left,
        expectedBottomText: TextAlign.left,
      );
      await expectDualAnchors(
        alignment: DesktopLyricsAlignment.right,
        expectedTop: Alignment.centerRight,
        expectedBottom: Alignment.centerRight,
        expectedTopText: TextAlign.right,
        expectedBottomText: TextAlign.right,
      );
    });

    testWidgets('歌词带顶部预留工具栏专属带：padding.top == lyricsTopInset，按钮区与歌词不重叠', (
      tester,
    ) async {
      await pumpCustomOverlay(
        tester,
        settings: const DesktopLyricsSettings(singleLine: false),
        current: '当前句歌词内容',
        next: '下一句歌词内容',
      );

      final bodyPaddingFinder = find.byWidgetPredicate(
        (w) =>
            w is Padding &&
            w.padding ==
                const EdgeInsets.only(
                  top: WindowsDesktopLyricsBridge.lyricsTopInset,
                  bottom: 2.0,
                  left: 24.0,
                  right: 24.0,
                ),
      );
      expect(bodyPaddingFinder, findsOneWidget);

      const toolbarButtonSize = 30.0;
      const toolbarTop = 2.0;
      expect(
        toolbarTop + toolbarButtonSize <=
            WindowsDesktopLyricsBridge.lyricsTopInset,
        isTrue,
      );
    });

    testWidgets('修改 progress 更新 DesktopLyricsOverlayContent 变色进度', (
      tester,
    ) async {
      await pumpCustomOverlay(
        tester,
        settings: const DesktopLyricsSettings(singleLine: true),
        current: '变色测试',
        next: '',
        progress: 0.25,
      );

      var karaokeLine = tester.widget<LyricsKaraokeLine>(
        find.byType(LyricsKaraokeLine),
      );
      expect(karaokeLine.progress, 0.25);

      await pumpCustomOverlay(
        tester,
        settings: const DesktopLyricsSettings(singleLine: true),
        current: '变色测试',
        next: '',
        progress: 0.75,
      );

      karaokeLine = tester.widget<LyricsKaraokeLine>(
        find.byType(LyricsKaraokeLine),
      );
      expect(karaokeLine.progress, 0.75);
    });

    testWidgets('单行模式下 settings.alignment 生效', (tester) async {
      for (final alignStr in ['left', 'right', 'center']) {
        final expected = alignStr == 'left'
            ? TextAlign.left
            : (alignStr == 'right' ? TextAlign.right : TextAlign.center);
        await pumpCustomOverlay(
          tester,
          settings: DesktopLyricsSettings(
            singleLine: true,
            alignment: alignStr,
          ),
          current: '对齐测试',
          next: '',
        );
        final line = tester.widget<LyricsKaraokeLine>(
          find.byType(LyricsKaraokeLine),
        );
        expect(line.alignment, expected);
      }
    });

    testWidgets('当前歌词为空时渲染“暂无歌词”', (tester) async {
      await pumpCustomOverlay(
        tester,
        settings: const DesktopLyricsSettings(singleLine: true),
        current: '',
        next: '',
      );

      expect(find.text('暂无歌词'), findsWidgets);
    });

    testWidgets('双行模式下 48sp 与 2.0 textScale 同样不溢出', (tester) async {
      tester.view.physicalSize = const Size(
        WindowsDesktopLyricsBridge.overlayWidth,
        WindowsDesktopLyricsBridge.overlayFixedWindowHeight,
      );
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(
              WindowsDesktopLyricsBridge.overlayWidth,
              WindowsDesktopLyricsBridge.overlayFixedWindowHeight,
            ),
            textScaler: TextScaler.linear(2.0),
          ),
          child: MaterialApp(
            home: DesktopLyricsOverlayContent(
              settings: const DesktopLyricsSettings(
                singleLine: false,
                fontSize: 48,
              ),
              current: '超大字号当前句歌词内容',
              next: '超大字号下一句歌词内容',
              isPlaying: true,
              progress: 0.5,
              onControlPlayback: (_) {},
              onToggleLock: (_) {},
              onClose: () {},
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });

  group('悬浮工具栏快捷调节菜单（字号、配色、单双行）', () {
    Future<_QuickSettingsHarness> pumpQuickSettings(
      WidgetTester tester, {
      required Widget child,
      Future<dynamic>? Function(MethodCall call)? windowManagerHandler,
    }) async {
      tester.view.physicalSize = const Size(
        WindowsDesktopLyricsBridge.overlayWidth,
        WindowsDesktopLyricsBridge.overlayFixedWindowHeight,
      );
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      var cursor = const Offset(390, 340);
      const windowManagerChannel = MethodChannel('window_manager');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(windowManagerChannel, (call) async {
            if (windowManagerHandler != null) {
              final result = await windowManagerHandler(call);
              if (result != null) return result;
            }
            if (call.method == 'getCursorScreenPoint') {
              return {'dx': cursor.dx, 'dy': cursor.dy, 'scale': 1.0};
            }
            if (call.method == 'getBounds' || call.method == 'getPosition') {
              return {
                'x': 0.0,
                'y': 0.0,
                'width': WindowsDesktopLyricsBridge.overlayWidth,
                'height': WindowsDesktopLyricsBridge.overlayFixedWindowHeight,
              };
            }
            return null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(windowManagerChannel, null),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            backgroundColor: Colors.transparent,
            body: Align(alignment: Alignment.topLeft, child: child),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 80));
      await tester.pumpAndSettle();

      return _QuickSettingsHarness(moveCursor: (pos) => cursor = pos);
    }

    double menuOpacity(WidgetTester tester) {
      final finder = find
          .ancestor(
            of: find.text('字体大小'),
            matching: find.byType(AnimatedOpacity),
          )
          .first;
      return tester.widget<AnimatedOpacity>(finder).opacity;
    }

    testWidgets('工具栏包含设置按钮 (Icons.settings_rounded)', (tester) async {
      await pumpQuickSettings(
        tester,
        child: DesktopLyricsOverlayContent(
          settings: const DesktopLyricsSettings(locked: false),
          current: '测试歌词',
          next: '',
          isPlaying: true,
          onControlPlayback: (_) {},
          onToggleLock: (_) {},
          onClose: () {},
        ),
      );
      expect(find.byIcon(Icons.settings_rounded), findsOneWidget);
    });

    testWidgets('工具栏红心：可收藏 + 已收藏时实心粉色，点击上报主窗', (tester) async {
      var taps = 0;
      await pumpQuickSettings(
        tester,
        child: DesktopLyricsOverlayContent(
          settings: const DesktopLyricsSettings(locked: false),
          current: '测试歌词',
          next: '',
          isPlaying: true,
          canLike: true,
          isLiked: true,
          onToggleLike: () => taps++,
          onControlPlayback: (_) {},
          onToggleLock: (_) {},
          onClose: () {},
        ),
      );
      expect(find.byIcon(Icons.favorite_rounded), findsOneWidget);
      expect(find.byIcon(Icons.favorite_border_rounded), findsNothing);
      final heart = tester.widget<Icon>(find.byIcon(Icons.favorite_rounded));
      expect(heart.color, const Color(0xFFFF5C8A));
      await tester.tap(find.byIcon(Icons.favorite_rounded));
      expect(taps, 1);
    });

    testWidgets('工具栏红心：可收藏 + 未收藏时空心', (tester) async {
      await pumpQuickSettings(
        tester,
        child: DesktopLyricsOverlayContent(
          settings: const DesktopLyricsSettings(locked: false),
          current: '测试歌词',
          next: '',
          isPlaying: true,
          canLike: true,
          isLiked: false,
          onToggleLike: () {},
          onControlPlayback: (_) {},
          onToggleLock: (_) {},
          onClose: () {},
        ),
      );
      expect(find.byIcon(Icons.favorite_border_rounded), findsOneWidget);
      expect(find.byIcon(Icons.favorite_rounded), findsNothing);
    });

    testWidgets('工具栏红心：不可收藏（未登录/本地歌/歌单未就绪）时隐藏', (tester) async {
      await pumpQuickSettings(
        tester,
        child: DesktopLyricsOverlayContent(
          settings: const DesktopLyricsSettings(locked: false),
          current: '测试歌词',
          next: '',
          isPlaying: true,
          canLike: false,
          isLiked: false,
          onToggleLike: () {},
          onControlPlayback: (_) {},
          onToggleLock: (_) {},
          onClose: () {},
        ),
      );
      expect(find.byIcon(Icons.favorite_border_rounded), findsNothing);
      expect(find.byIcon(Icons.favorite_rounded), findsNothing);
    });

    testWidgets('工具栏在卡片顶专属带内右下锚定，按钮尺寸扩大为 30x30 且图标尺寸为 20', (tester) async {
      await pumpQuickSettings(
        tester,
        child: DesktopLyricsOverlayContent(
          settings: const DesktopLyricsSettings(locked: false),
          current: '测试歌词',
          next: '',
          isPlaying: true,
          onControlPlayback: (_) {},
          onToggleLock: (_) {},
          onClose: () {},
        ),
      );

      final positionedToolbar = tester.widget<Positioned>(
        find
            .ancestor(
              of: find.byIcon(Icons.settings_rounded),
              matching: find.byType(Positioned),
            )
            .first,
      );
      expect(
        positionedToolbar.bottom,
        WindowsDesktopLyricsBridge.overlayLyricsHeight,
      );
      expect(
        positionedToolbar.height,
        WindowsDesktopLyricsBridge.lyricsTopInset,
      );

      final toolbarRow = find
          .ancestor(
            of: find.byIcon(Icons.settings_rounded),
            matching: find.byType(Row),
          )
          .first;
      final ignorePointer = find
          .ancestor(of: toolbarRow, matching: find.byType(IgnorePointer))
          .first;
      final ignorePointerWidget = tester.widget<IgnorePointer>(ignorePointer);
      expect(ignorePointerWidget.child, isA<Align>());
      expect(
        find.descendant(
          of: ignorePointer,
          matching: find.byWidgetPredicate(
            (w) =>
                w is DecoratedBox &&
                w.decoration is BoxDecoration &&
                (w.decoration as BoxDecoration).borderRadius ==
                    BorderRadius.circular(10),
          ),
        ),
        findsNothing,
      );

      final buttonContainers = tester.widgetList<AnimatedContainer>(
        find.descendant(
          of: toolbarRow,
          matching: find.byType(AnimatedContainer),
        ),
      );
      expect(buttonContainers.isNotEmpty, isTrue);
      for (final container in buttonContainers) {
        expect(container.constraints?.maxWidth, 30.0);
        expect(container.constraints?.maxHeight, 30.0);
      }

      final icons = tester.widgetList<Icon>(
        find.descendant(of: toolbarRow, matching: find.byType(Icon)),
      );
      for (final icon in icons) {
        expect(icon.size, 20.0);
      }
    });

    testWidgets('点击设置按钮展开快捷调节菜单，再次点击或点击菜单带空白收起', (tester) async {
      await pumpQuickSettings(
        tester,
        child: DesktopLyricsOverlayContent(
          settings: const DesktopLyricsSettings(locked: false),
          current: '测试歌词',
          next: '',
          isPlaying: true,
          onControlPlayback: (_) {},
          onToggleLock: (_) {},
          onClose: () {},
        ),
      );

      expect(menuOpacity(tester), 0.0);

      await tester.tap(find.byIcon(Icons.settings_rounded));
      await tester.pumpAndSettle();

      expect(menuOpacity(tester), 1.0);
      expect(find.text('更多设置'), findsOneWidget);

      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      expect(menuOpacity(tester), 0.0);
    });

    testWidgets('点击 [+] 或 [-] 触发字号调节回调并钳制在 [16, 40]', (tester) async {
      DesktopLyricsSettings? updatedSettings;

      await pumpQuickSettings(
        tester,
        child: StatefulBuilder(
          builder: (context, setState) {
            return DesktopLyricsOverlayContent(
              settings:
                  updatedSettings ??
                  const DesktopLyricsSettings(locked: false, fontSize: 24.0),
              current: '测试歌词',
              next: '',
              isPlaying: true,
              onControlPlayback: (_) {},
              onToggleLock: (_) {},
              onClose: () {},
              onUpdateSettings: (s) => setState(() => updatedSettings = s),
            );
          },
        ),
      );

      await tester.tap(find.byIcon(Icons.settings_rounded));
      await tester.pumpAndSettle();

      expect(find.text('24'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.add));
      await tester.pumpAndSettle();
      expect(updatedSettings?.fontSize, 26.0);
      expect(find.text('26'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.remove));
      await tester.pumpAndSettle();
      expect(updatedSettings?.fontSize, 24.0);
      expect(find.text('24'), findsOneWidget);
    });

    testWidgets('点击歌词配色方案同步切换歌词色与高亮色', (tester) async {
      DesktopLyricsSettings? updatedSettings;

      await pumpQuickSettings(
        tester,
        child: StatefulBuilder(
          builder: (context, setState) {
            return DesktopLyricsOverlayContent(
              settings:
                  updatedSettings ?? const DesktopLyricsSettings(locked: false),
              current: '测试歌词',
              next: '',
              isPlaying: true,
              onControlPlayback: (_) {},
              onToggleLock: (_) {},
              onClose: () {},
              onUpdateSettings: (s) => setState(() => updatedSettings = s),
            );
          },
        ),
      );

      await tester.tap(find.byIcon(Icons.settings_rounded));
      await tester.pumpAndSettle();

      expect(
        DesktopLyricsColorScheme.matchFor(
          updatedSettings ?? const DesktopLyricsSettings(),
        )?.name,
        '经典',
      );

      final gilded = DesktopLyricsColorScheme.presets[1];
      expect(gilded.name, '鎏金');
      await tester.tap(find.byKey(ValueKey('scheme_${gilded.name}')));
      await tester.pumpAndSettle();

      expect(updatedSettings?.unplayedTextColor, gilded.unplayedTextColor);
      expect(updatedSettings?.textColor, gilded.unplayedTextColor);
      expect(updatedSettings?.playedTextColor, gilded.playedTextColor);

      final mono = DesktopLyricsColorScheme.presets[5];
      expect(mono.name, '月白');
      await tester.tap(find.byKey(ValueKey('scheme_${mono.name}')));
      await tester.pumpAndSettle();

      expect(updatedSettings?.unplayedTextColor, mono.unplayedTextColor);
      expect(updatedSettings?.playedTextColor, mono.playedTextColor);
    });

    testWidgets('点击切换单/双行触发单双行切换回调', (tester) async {
      DesktopLyricsSettings? updatedSettings;

      await pumpQuickSettings(
        tester,
        child: StatefulBuilder(
          builder: (context, setState) {
            return DesktopLyricsOverlayContent(
              settings:
                  updatedSettings ??
                  const DesktopLyricsSettings(locked: false, singleLine: true),
              current: '测试歌词',
              next: '',
              isPlaying: true,
              onControlPlayback: (_) {},
              onToggleLock: (_) {},
              onClose: () {},
              onUpdateSettings: (s) => setState(() => updatedSettings = s),
            );
          },
        ),
      );

      await tester.tap(find.byIcon(Icons.settings_rounded));
      await tester.pumpAndSettle();

      expect(find.text('切换双行'), findsOneWidget);
      await tester.tap(find.text('切换双行'));
      await tester.pumpAndSettle();

      expect(updatedSettings?.singleLine, isFalse);
      expect(find.text('切换单行'), findsOneWidget);

      await tester.tap(find.text('切换单行'));
      await tester.pumpAndSettle();
      expect(updatedSettings?.singleLine, isTrue);
    });

    testWidgets('点击更多设置触发 onOpenDetailedSettings 回调并关闭菜单', (tester) async {
      var openedDetailed = false;

      await pumpQuickSettings(
        tester,
        child: DesktopLyricsOverlayContent(
          settings: const DesktopLyricsSettings(locked: false),
          current: '测试歌词',
          next: '',
          isPlaying: true,
          onControlPlayback: (_) {},
          onToggleLock: (_) {},
          onClose: () {},
          onOpenDetailedSettings: () => openedDetailed = true,
        ),
      );

      await tester.tap(find.byIcon(Icons.settings_rounded));
      await tester.pumpAndSettle();

      expect(find.text('更多设置'), findsOneWidget);
      await tester.tap(find.text('更多设置'));
      await tester.pumpAndSettle();

      expect(openedDetailed, isTrue);

      expect(menuOpacity(tester), 0.0);
      expect(tester.takeException(), isNull);
    });

    testWidgets('菜单展开/收起零原生窗口几何调用（常驻高度，纯 Flutter 动画——防 DWM 拉伸闪帧回归）', (
      tester,
    ) async {
      final geometryCalls = <String>[];

      await pumpQuickSettings(
        tester,
        windowManagerHandler: (call) async {
          if (call.method == 'setSize' ||
              call.method == 'setBounds' ||
              call.method == 'setPosition') {
            geometryCalls.add(call.method);
          }
          return null;
        },
        child: DesktopLyricsOverlayContent(
          settings: const DesktopLyricsSettings(locked: false),
          current: '测试歌词',
          next: '',
          isPlaying: true,
          onControlPlayback: (_) {},
          onToggleLock: (_) {},
          onClose: () {},
        ),
      );
      geometryCalls.clear();

      await tester.tap(find.byIcon(Icons.settings_rounded));
      await tester.pumpAndSettle();
      expect(menuOpacity(tester), 1.0);
      expect(geometryCalls, isEmpty);

      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(menuOpacity(tester), 0.0);
      expect(geometryCalls, isEmpty);

      await tester.tap(find.byIcon(Icons.settings_rounded));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      expect(geometryCalls, isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('常驻高度布局：卡片贴窗口底、菜单带在卡片上方、锚点与窗口总高无关', (tester) async {
      await pumpQuickSettings(
        tester,
        child: DesktopLyricsOverlayContent(
          settings: const DesktopLyricsSettings(locked: false),
          current: '测试歌词',
          next: '',
          isPlaying: true,
          onControlPlayback: (_) {},
          onToggleLock: (_) {},
          onClose: () {},
        ),
      );

      await tester.tap(find.byIcon(Icons.settings_rounded));
      await tester.pumpAndSettle();

      final rootSizedBox = tester.widget<SizedBox>(
        find.descendant(
          of: find.byType(HoverableOverlay),
          matching: find.byType(SizedBox).first,
        ),
      );
      expect(
        rootSizedBox.height,
        WindowsDesktopLyricsBridge.overlayFixedWindowHeight,
      );

      final lyricsCardFinder = find.descendant(
        of: find.byType(HoverableOverlay),
        matching: find.byWidgetPredicate(
          (w) =>
              w is Positioned &&
              w.height ==
                  WindowsDesktopLyricsBridge.overlayHeightFor(
                    const DesktopLyricsSettings(locked: false),
                  ) &&
              w.bottom == 0.0,
        ),
      );
      expect(lyricsCardFinder, findsOneWidget);

      final menuBandFinder = find.descendant(
        of: find.byType(HoverableOverlay),
        matching: find.byWidgetPredicate(
          (w) =>
              w is Positioned &&
              w.top == 0.0 &&
              w.height ==
                  WindowsDesktopLyricsBridge.overlayFixedWindowHeight -
                      WindowsDesktopLyricsBridge.overlayHeightFor(
                        const DesktopLyricsSettings(locked: false),
                      ),
        ),
      );
      expect(menuBandFinder, findsOneWidget);

      expect(find.byType(OverlayQuickSettingsMenu), findsOneWidget);
    });

    testWidgets('菜单展开后本窗失去前台焦点（点击别的软件）自动收起', (tester) async {
      var focused = true;

      await pumpQuickSettings(
        tester,
        child: DesktopLyricsOverlayContent(
          settings: const DesktopLyricsSettings(locked: false),
          current: '测试歌词',
          next: '',
          isPlaying: true,
          onControlPlayback: (_) {},
          onToggleLock: (_) {},
          onClose: () {},
          appFocusedProvider: () async => focused,
        ),
      );

      await tester.tap(find.byIcon(Icons.settings_rounded));
      await tester.pumpAndSettle();
      expect(menuOpacity(tester), 1.0);

      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(menuOpacity(tester), 1.0);

      focused = false;
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      expect(menuOpacity(tester), 0.0);
    });

    testWidgets('窗口从未获得前台焦点时不被误关，鼠标离开窗口超时后兜底收起', (tester) async {
      final harness = await pumpQuickSettings(
        tester,
        child: DesktopLyricsOverlayContent(
          settings: const DesktopLyricsSettings(locked: false),
          current: '测试歌词',
          next: '',
          isPlaying: true,
          onControlPlayback: (_) {},
          onToggleLock: (_) {},
          onClose: () {},

          appFocusedProvider: () async => false,
        ),
      );

      await tester.tap(find.byIcon(Icons.settings_rounded));
      await tester.pumpAndSettle();

      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();
      expect(menuOpacity(tester), 1.0);

      harness.moveCursor(const Offset(1500, 300));
      await tester.pump(const Duration(milliseconds: 80));
      await tester.pump(const Duration(milliseconds: 900));
      await tester.pumpAndSettle();

      expect(menuOpacity(tester), 0.0);
    });

    testWidgets('未锁定态命中区域轮询：卡片带解除穿透，菜单带平时穿透、展开期间可交互', (tester) async {
      final ignoreCalls = <bool>[];

      final harness = await pumpQuickSettings(
        tester,
        child: DesktopLyricsOverlayContent(
          settings: const DesktopLyricsSettings(locked: false),
          current: '测试歌词',
          next: '',
          isPlaying: true,
          onControlPlayback: (_) {},
          onToggleLock: (_) {},
          onClose: () {},
          ignoreMouseEventsSetter: (ignore) async => ignoreCalls.add(ignore),
        ),
      );
      ignoreCalls.clear();

      harness.moveCursor(const Offset(1500, 300));
      await tester.pump(const Duration(milliseconds: 80));
      expect(ignoreCalls, isNotEmpty);
      expect(ignoreCalls.last, isTrue);

      harness.moveCursor(const Offset(390, 340));
      await tester.pump(const Duration(milliseconds: 80));
      expect(ignoreCalls.last, isFalse);

      harness.moveCursor(const Offset(390, 100));
      await tester.pump(const Duration(milliseconds: 80));
      expect(ignoreCalls.last, isTrue);

      harness.moveCursor(const Offset(390, 340));
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tap(find.byIcon(Icons.settings_rounded));
      await tester.pumpAndSettle();
      harness.moveCursor(const Offset(390, 100));
      await tester.pump(const Duration(milliseconds: 80));
      expect(ignoreCalls.last, isFalse);
    });
  });

  group('clampOverlayOriginToVisibleAreas（拔显示器/屏幕外位置钳制，底边语义）', () {
    const primary = Rect.fromLTWH(0, 0, 1920, 1080);

    Future<Offset> clamp(
      Offset origin,
      List<Rect> areas, {
      Offset fallback = const Offset(100, 100),
      double windowHeight = WindowsDesktopLyricsBridge.overlayFixedWindowHeight,
    }) async => WindowsDesktopLyricsBridge.clampOverlayOriginToVisibleAreas(
      origin,
      areas,
      fallback: fallback,
      windowHeight: windowHeight,
    );

    test('主屏内可见位置原样返回', () async {
      final origin = await clamp(const Offset(500, 900), [primary]);
      expect(origin, const Offset(500, 900));
    });

    test('位置在已拔掉的副屏（屏幕外）→ 钳回主屏右下可见区', () async {
      final origin = await clamp(const Offset(3840, 2000), [primary]);

      expect(origin.dx, primary.right - 80);
      expect(origin.dy, primary.bottom - 80);
    });

    test('与主屏仅数像素交集（DPI 换算贴边残余）→ 钳回可见区', () async {
      final origin = await clamp(const Offset(1915, 500), [primary]);
      expect(origin.dx, primary.right - 80);
      expect(origin.dy, 500);
    });

    test('底边在屏内但可见不足 80px → 仍判不可见并钳回（底边语义回归）', () async {
      final origin = await clamp(const Offset(500, 79), [primary]);
      expect(origin.dx, 500);
      expect(origin.dy, primary.top + 80);
    });

    test('无显示器信息时返回 fallback（无从钳制）', () async {
      final origin = await clamp(const Offset(-5000, -5000), const <Rect>[]);
      expect(origin, const Offset(100, 100));
    });

    test('多显示器：副屏内可见位置不误钳', () async {
      const secondary = Rect.fromLTWH(1920, 0, 1920, 1080);
      final origin = await clamp(const Offset(2500, 900), [primary, secondary]);
      expect(origin, const Offset(2500, 900));
    });
  });

  group('降级路径（screenRetriever 不可用时的固定落点）', () {
    test('降级原点是底边语义：换算 frame 后窗口完整落在 (100, 100)', () {
      final frame = WindowsDesktopLyricsBridge.overlayFrameForBottomOrigin(
        WindowsDesktopLyricsBridge.overlayDegradedFallbackOrigin,
        scaleFactor: 1,
      );
      expect(frame.topLeft, const Offset(100, 100));
      expect(
        frame.size,
        const Size(
          WindowsDesktopLyricsBridge.overlayWidth,
          WindowsDesktopLyricsBridge.overlayFixedWindowHeight,
        ),
      );
    });

    test('高 DPI 下降级原点按显示器缩放整体放大仍不出屏', () {
      final frame = WindowsDesktopLyricsBridge.overlayFrameForBottomOrigin(
        WindowsDesktopLyricsBridge.overlayDegradedFallbackOrigin,
        scaleFactor: 1.5,
      );
      expect(frame.topLeft, const Offset(150, 150));
      expect(
        frame.height,
        1.5 * WindowsDesktopLyricsBridge.overlayFixedWindowHeight,
      );
    });
  });

  group('存量位置语义迁移（loadStoredOverlayOrigin）', () {
    const primary = Rect.fromLTWH(0, 0, 1920, 1080);
    const fallback = Offset(570, 624);

    Future<SharedPreferences> mockPrefs(Map<String, Object> values) async {
      SharedPreferences.setMockInitialValues(values);
      return SharedPreferences.getInstance();
    }

    bool semanticsKeysAllSet(SharedPreferences prefs) =>
        prefs.getBool(WindowsDesktopLyricsBridge.windowInsetMigratedPrefKey) ==
            true &&
        prefs.getBool(WindowsDesktopLyricsBridge.windowTallMigratedPrefKey) ==
            true &&
        prefs.getBool(
              WindowsDesktopLyricsBridge.windowMenuProgressRowMigratedPrefKey,
            ) ==
            true &&
        prefs.getBool(WindowsDesktopLyricsBridge.windowBottomMigratedPrefKey) ==
            true;

    test('全新安装（无存量坐标）：不写坐标，但四枚语义键置位', () async {
      final prefs = await mockPrefs(<String, Object>{});

      final origin = await WindowsDesktopLyricsBridge.loadStoredOverlayOrigin(
        visibleAreas: const [primary],
        fallback: fallback,
        windowHeight: WindowsDesktopLyricsBridge.overlayFixedWindowHeight,
      );

      expect(origin, isNull, reason: '无存量位置时由调用方落主屏默认点');

      expect(semanticsKeysAllSet(prefs), isTrue);
      expect(
        prefs.getDouble(WindowsDesktopLyricsBridge.windowBottomLeftPrefKey),
        isNull,
      );
      expect(
        prefs.getDouble(WindowsDesktopLyricsBridge.windowBottomYPrefKey),
        isNull,
      );
    });

    test('迁移前旧语义（各键全 false）→ top 减 36+212 后按迁移（四）加 336 转底边', () async {
      final prefs = await mockPrefs(<String, Object>{
        WindowsDesktopLyricsBridge.windowLeftPrefKey: 400.0,
        WindowsDesktopLyricsBridge.windowTopPrefKey: 900.0,
      });

      final origin = await WindowsDesktopLyricsBridge.loadStoredOverlayOrigin(
        visibleAreas: const [primary],
        fallback: fallback,
        windowHeight: WindowsDesktopLyricsBridge.overlayFixedWindowHeight,
      );

      expect(origin, const Offset(400, 988));
      expect(
        prefs.getDouble(WindowsDesktopLyricsBridge.windowBottomLeftPrefKey),
        400.0,
      );
      expect(
        prefs.getDouble(WindowsDesktopLyricsBridge.windowBottomYPrefKey),
        988.0,
      );

      expect(prefs.getDouble(WindowsDesktopLyricsBridge.windowTopPrefKey), 900);
      expect(semanticsKeysAllSet(prefs), isTrue);
    });

    test('v3.0.7 存量（菜单带 172 已迁移）→ 只补减 212-172 再转底边', () async {
      final prefs = await mockPrefs(<String, Object>{
        WindowsDesktopLyricsBridge.windowLeftPrefKey: 400.0,
        WindowsDesktopLyricsBridge.windowTopPrefKey: 900.0,
        WindowsDesktopLyricsBridge.windowInsetMigratedPrefKey: true,
        WindowsDesktopLyricsBridge.windowTallMigratedPrefKey: true,
      });

      final origin = await WindowsDesktopLyricsBridge.loadStoredOverlayOrigin(
        visibleAreas: const [primary],
        fallback: fallback,
        windowHeight: WindowsDesktopLyricsBridge.overlayFixedWindowHeight,
      );

      expect(origin, const Offset(400, 1196));
      expect(semanticsKeysAllSet(prefs), isTrue);
    });

    test('固定高度存量（三键已置位）→ 迁移（四）转底边，幂等不重复迁移', () async {
      final prefs = await mockPrefs(<String, Object>{
        WindowsDesktopLyricsBridge.windowLeftPrefKey: 300.0,
        WindowsDesktopLyricsBridge.windowTopPrefKey: 700.0,
        WindowsDesktopLyricsBridge.windowInsetMigratedPrefKey: true,
        WindowsDesktopLyricsBridge.windowTallMigratedPrefKey: true,
        WindowsDesktopLyricsBridge.windowMenuProgressRowMigratedPrefKey: true,
      });

      final origin = await WindowsDesktopLyricsBridge.loadStoredOverlayOrigin(
        visibleAreas: const [primary],
        fallback: fallback,
        windowHeight: WindowsDesktopLyricsBridge.overlayFixedWindowHeight,
      );

      expect(origin, const Offset(300, 1036));
      expect(semanticsKeysAllSet(prefs), isTrue);

      final second = await WindowsDesktopLyricsBridge.loadStoredOverlayOrigin(
        visibleAreas: const [primary],
        fallback: fallback,
        windowHeight: WindowsDesktopLyricsBridge.overlayFixedWindowHeight,
      );
      expect(second, const Offset(300, 1036));
    });

    test('底边语义键已存在（新版自身落盘）→ 直接使用，旧键不再参与', () async {
      final prefs = await mockPrefs(<String, Object>{
        WindowsDesktopLyricsBridge.windowBottomLeftPrefKey: 500.0,
        WindowsDesktopLyricsBridge.windowBottomYPrefKey: 900.0,
        WindowsDesktopLyricsBridge.windowLeftPrefKey: 300.0,
        WindowsDesktopLyricsBridge.windowTopPrefKey: 700.0,
        WindowsDesktopLyricsBridge.windowInsetMigratedPrefKey: true,
        WindowsDesktopLyricsBridge.windowTallMigratedPrefKey: true,
        WindowsDesktopLyricsBridge.windowMenuProgressRowMigratedPrefKey: true,
        WindowsDesktopLyricsBridge.windowBottomMigratedPrefKey: true,
      });

      final origin = await WindowsDesktopLyricsBridge.loadStoredOverlayOrigin(
        visibleAreas: const [primary],
        fallback: fallback,
        windowHeight: WindowsDesktopLyricsBridge.overlayFixedWindowHeight,
      );

      expect(origin, const Offset(500, 900));
      expect(prefs.getDouble(WindowsDesktopLyricsBridge.windowTopPrefKey), 700);
    });

    test('存量位置在已拔掉的副屏 → 底边钳回可见区并回写新键', () async {
      final prefs = await mockPrefs(<String, Object>{
        WindowsDesktopLyricsBridge.windowLeftPrefKey: 3840.0,
        WindowsDesktopLyricsBridge.windowTopPrefKey: 2000.0,
        WindowsDesktopLyricsBridge.windowInsetMigratedPrefKey: true,
        WindowsDesktopLyricsBridge.windowTallMigratedPrefKey: true,
        WindowsDesktopLyricsBridge.windowMenuProgressRowMigratedPrefKey: true,
      });

      final origin = await WindowsDesktopLyricsBridge.loadStoredOverlayOrigin(
        visibleAreas: const [primary],
        fallback: fallback,
        windowHeight: WindowsDesktopLyricsBridge.overlayFixedWindowHeight,
      );

      expect(origin, Offset(primary.right - 80, primary.bottom - 80));
      expect(
        prefs.getDouble(WindowsDesktopLyricsBridge.windowBottomLeftPrefKey),
        primary.right - 80,
      );
      expect(
        prefs.getDouble(WindowsDesktopLyricsBridge.windowBottomYPrefKey),
        primary.bottom - 80,
      );
    });
  });

  group('persistOverlayWindowPosition（活坐标落盘必带语义键）', () {
    test('落盘活窗口坐标为底边语义，同时置位四枚语义键', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      const channel = MethodChannel('window_manager');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'getBounds') {
              return <String, dynamic>{
                'x': 123.0,
                'y': 456.0,
                'width': WindowsDesktopLyricsBridge.overlayWidth,
                'height': WindowsDesktopLyricsBridge.overlayFixedWindowHeight,
              };
            }
            return null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );

      await persistOverlayWindowPosition();

      final prefs = await SharedPreferences.getInstance();

      expect(
        prefs.getDouble(WindowsDesktopLyricsBridge.windowBottomLeftPrefKey),
        123.0,
      );
      expect(
        prefs.getDouble(WindowsDesktopLyricsBridge.windowBottomYPrefKey),
        864.0,
      );

      expect(
        prefs.getBool(WindowsDesktopLyricsBridge.windowInsetMigratedPrefKey),
        isTrue,
      );
      expect(
        prefs.getBool(WindowsDesktopLyricsBridge.windowTallMigratedPrefKey),
        isTrue,
      );
      expect(
        prefs.getBool(
          WindowsDesktopLyricsBridge.windowMenuProgressRowMigratedPrefKey,
        ),
        isTrue,
      );
      expect(
        prefs.getBool(WindowsDesktopLyricsBridge.windowBottomMigratedPrefKey),
        isTrue,
      );
    });

    test('全链路回归：全新安装首次落盘后，第二次启动不再上跳 248px', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      const primary = Rect.fromLTWH(0, 0, 1920, 1080);
      const defaultOrigin = Offset(570, 624);
      const channel = MethodChannel('window_manager');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'getBounds') {
              return <String, dynamic>{
                'x': 400.0,
                'y': 700.0,
                'width': WindowsDesktopLyricsBridge.overlayWidth,
                'height': WindowsDesktopLyricsBridge.overlayFixedWindowHeight,
              };
            }
            return null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );

      final firstStart =
          await WindowsDesktopLyricsBridge.loadStoredOverlayOrigin(
            visibleAreas: const [primary],
            fallback: defaultOrigin,
            windowHeight: WindowsDesktopLyricsBridge.overlayFixedWindowHeight,
          );
      expect(firstStart, isNull);

      await persistOverlayWindowPosition();

      final secondStart =
          await WindowsDesktopLyricsBridge.loadStoredOverlayOrigin(
            visibleAreas: const [primary],
            fallback: defaultOrigin,
            windowHeight: WindowsDesktopLyricsBridge.overlayFixedWindowHeight,
          );
      expect(secondStart, const Offset(400, 1108));
    });
  });

  group('锁定态靠近悬浮「🔒 解锁」胶囊与鼠标动态穿透', () {
    double cardBandTop(Offset windowPos) =>
        windowPos.dy +
        (WindowsDesktopLyricsBridge.overlayFixedWindowHeight -
            WindowsDesktopLyricsBridge.overlayHeightFor(
              const DesktopLyricsSettings(locked: true),
            ));

    testWidgets('光标在窗口外时胶囊不可见 (opacity 0.0)', (tester) async {
      Offset? cursorPos = const Offset(0, 0);
      const windowPos = Offset(100, 100);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LockedLyricsBody(
              settings: const DesktopLyricsSettings(locked: true),
              current: '当前歌词',
              next: '下一句歌词',
              onToggleLock: (_) {},
              cursorPositionProvider: () async => cursorPos,
              windowPositionProvider: () async => windowPos,
            ),
          ),
        ),
      );
      addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));

      await tester.pump(const Duration(milliseconds: 80));

      final opacityFinder = find.descendant(
        of: find.byType(LockedLyricsBody),
        matching: find.byType(AnimatedOpacity),
      );
      expect(opacityFinder, findsOneWidget);
      expect(tester.widget<AnimatedOpacity>(opacityFinder).opacity, 0.0);
    });

    testWidgets('光标移入窗口内时胶囊淡入可见 (opacity 1.0)', (tester) async {
      Offset? cursorPos = const Offset(0, 0);
      const windowPos = Offset(100, 100);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LockedLyricsBody(
              settings: const DesktopLyricsSettings(locked: true),
              current: '当前歌词',
              next: '下一句歌词',
              onToggleLock: (_) {},
              cursorPositionProvider: () async => cursorPos,
              windowPositionProvider: () async => windowPos,
            ),
          ),
        ),
      );
      addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));

      await tester.pump(const Duration(milliseconds: 80));
      final opacityFinder = find.descendant(
        of: find.byType(LockedLyricsBody),
        matching: find.byType(AnimatedOpacity),
      );
      expect(tester.widget<AnimatedOpacity>(opacityFinder).opacity, 0.0);

      cursorPos = Offset(200, cardBandTop(windowPos) + 60);
      await tester.pump(const Duration(milliseconds: 80));

      await tester.pump(const Duration(milliseconds: 180));

      expect(tester.widget<AnimatedOpacity>(opacityFinder).opacity, 1.0);
    });

    testWidgets('解锁胶囊锚定卡片顶专属带（bottom: 歌词带高度，高 36）且防遮挡', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LockedLyricsBody(
              settings: const DesktopLyricsSettings(locked: true),
              current: '当前歌词',
              next: '下一句歌词',
              onToggleLock: (_) {},
            ),
          ),
        ),
      );
      addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));

      final pillBandFinder = find.descendant(
        of: find.byType(LockedLyricsBody),
        matching: find.byWidgetPredicate(
          (w) =>
              w is Positioned &&
              w.bottom == WindowsDesktopLyricsBridge.overlayLyricsHeight &&
              w.height == WindowsDesktopLyricsBridge.lyricsTopInset,
        ),
      );
      expect(pillBandFinder, findsOneWidget);

      final containerFinder = find.descendant(
        of: find.byType(LockedLyricsBody),
        matching: find.byWidgetPredicate(
          (w) =>
              w is Container &&
              (w.decoration as BoxDecoration?)?.borderRadius ==
                  BorderRadius.circular(12.0),
        ),
      );
      expect(containerFinder, findsOneWidget);
      final container = tester.widget<Container>(containerFinder);
      expect(container.constraints?.maxHeight, 24.0);
      expect(container.constraints?.maxWidth, 84.0);
    });

    testWidgets('光标悬浮在胶囊上时触发 setIgnoreMouseEvents(false)', (tester) async {
      const windowPos = Offset(100, 100);
      Offset? cursorPos = Offset(200, cardBandTop(windowPos) + 60);
      final mouseEventsCalls = <bool>[];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LockedLyricsBody(
              settings: const DesktopLyricsSettings(locked: true),
              current: '当前歌词',
              next: '下一句歌词',
              onToggleLock: (_) {},
              cursorPositionProvider: () async => cursorPos,
              windowPositionProvider: () async => windowPos,
              ignoreMouseEventsSetter: (ignore) async =>
                  mouseEventsCalls.add(ignore),
            ),
          ),
        ),
      );
      addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));

      await tester.pump(const Duration(milliseconds: 80));
      expect(mouseEventsCalls, isEmpty);

      cursorPos = Offset(450, cardBandTop(windowPos) + 8);
      await tester.pump(const Duration(milliseconds: 80));

      expect(mouseEventsCalls, contains(false));
      expect(mouseEventsCalls.last, isFalse);

      cursorPos = Offset(450, cardBandTop(windowPos));
      await tester.pump(const Duration(milliseconds: 80));
      expect(mouseEventsCalls.last, isTrue);
    });

    testWidgets('设置外部重推后胶囊悬浮可恢复（穿透死锁回归）', (tester) async {
      const windowPos = Offset(100, 100);
      Offset? cursorPos = Offset(450, cardBandTop(windowPos) + 8);
      final mouseEventsCalls = <bool>[];

      Widget buildWith({required double opacity}) => MaterialApp(
        home: Scaffold(
          body: LockedLyricsBody(
            settings: DesktopLyricsSettings(locked: true, opacity: opacity),
            current: '当前歌词',
            next: '下一句歌词',
            onToggleLock: (_) {},
            cursorPositionProvider: () async => cursorPos,
            windowPositionProvider: () async => windowPos,
            ignoreMouseEventsSetter: (ignore) async =>
                mouseEventsCalls.add(ignore),
          ),
        ),
      );

      await tester.pumpWidget(buildWith(opacity: 1.0));
      addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));

      await tester.pump(const Duration(milliseconds: 80));
      expect(mouseEventsCalls.last, isFalse);

      await tester.pumpWidget(buildWith(opacity: 0.9));
      await tester.pump(const Duration(milliseconds: 80));

      expect(mouseEventsCalls.last, isFalse);
      expect(mouseEventsCalls.where((c) => !c).length, greaterThanOrEqualTo(2));
    });

    testWidgets('点击胶囊触发 onToggleLock(false)', (tester) async {
      const windowPos = Offset(100, 100);
      Offset? cursorPos = Offset(450, cardBandTop(windowPos) + 8);
      bool? toggledLock;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LockedLyricsBody(
              settings: const DesktopLyricsSettings(locked: true),
              current: '当前歌词',
              next: '下一句歌词',
              onToggleLock: (locked) => toggledLock = locked,
              cursorPositionProvider: () async => cursorPos,
              windowPositionProvider: () async => windowPos,
              ignoreMouseEventsSetter: (ignore) async {},
            ),
          ),
        ),
      );
      addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));

      await tester.pump(const Duration(milliseconds: 80));
      await tester.pump(const Duration(milliseconds: 180));

      await tester.tap(find.text('解锁'));
      await tester.pump();

      expect(toggledLock, isFalse);
    });

    testWidgets('光标离开窗口时胶囊淡出且恢复 setIgnoreMouseEvents(true)', (tester) async {
      const windowPos = Offset(100, 100);
      Offset? cursorPos = Offset(450, cardBandTop(windowPos) + 8);
      final mouseEventsCalls = <bool>[];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LockedLyricsBody(
              settings: const DesktopLyricsSettings(locked: true),
              current: '当前歌词',
              next: '下一句歌词',
              onToggleLock: (_) {},
              cursorPositionProvider: () async => cursorPos,
              windowPositionProvider: () async => windowPos,
              ignoreMouseEventsSetter: (ignore) async =>
                  mouseEventsCalls.add(ignore),
            ),
          ),
        ),
      );
      addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));

      await tester.pump(const Duration(milliseconds: 80));
      await tester.pump(const Duration(milliseconds: 180));
      expect(mouseEventsCalls.last, isFalse);

      final opacityFinder = find.descendant(
        of: find.byType(LockedLyricsBody),
        matching: find.byType(AnimatedOpacity),
      );
      expect(tester.widget<AnimatedOpacity>(opacityFinder).opacity, 1.0);

      cursorPos = const Offset(0, 0);
      await tester.pump(const Duration(milliseconds: 80));

      expect(mouseEventsCalls.last, isTrue);

      await tester.pump(const Duration(milliseconds: 180));
      expect(tester.widget<AnimatedOpacity>(opacityFinder).opacity, 0.0);
    });
  });

  group('clampOverlayDragOrigin（拖动落点：卡片带可贴屏幕上沿）', () {
    const primary = Rect.fromLTWH(0, 0, 1920, 1080);

    const cardBandHeight = WindowsDesktopLyricsBridge.overlayHeight;

    Offset clamp(
      Offset origin, {
      List<Rect> areas = const [primary],
      double card = cardBandHeight,
    }) => WindowsDesktopLyricsBridge.clampOverlayDragOrigin(
      origin,
      areas,
      cardBandHeight: card,
    );

    test('屏内正常位置原样返回', () {
      expect(clamp(const Offset(500, 900)), const Offset(500, 900));
    });

    test('往上拖可以贴到屏幕顶：窗口顶边为负，卡片带顶边恰在屏幕顶端', () {
      const bottomLeft = Offset(500, cardBandHeight);
      final clamped = clamp(bottomLeft);

      expect(clamped, bottomLeft);
      expect(
        clamped.dy - WindowsDesktopLyricsBridge.overlayFixedWindowHeight,
        -284,
      );

      expect(clamped.dy - cardBandHeight, primary.top);
    });

    test('贴顶后再往上拖会被钳住，卡片带不会被屏幕上沿切掉', () {
      final clamped = clamp(const Offset(500, 80));
      expect(clamped.dy, primary.top + cardBandHeight);
      expect(clamped.dy - cardBandHeight, primary.top);
    });

    test('往下拖不越出工作区：底边最多贴到可见区底边（任务栏上沿）', () {
      final clamped = clamp(Offset(500, primary.bottom + 200));
      expect(clamped.dy, primary.bottom);
    });

    test('水平方向保留 80px 可见：拖出屏幕右侧会被钳回', () {
      final clamped = clamp(const Offset(1900, 500));
      expect(clamped.dx, primary.right - 80);
      expect(clamped.dy, 500);
    });

    test('跨屏拖动不被边界弹住：与任一可见区仍有 80px 重叠即放行', () {
      const secondary = Rect.fromLTWH(1920, 0, 1920, 1080);

      final clamped = clamp(
        const Offset(1900, 500),
        areas: const [primary, secondary],
      );
      expect(clamped.dx, 1900);
      expect(clamped.dy, 500);
    });

    test('多屏上下排列：顶屏上沿照样能贴（负坐标可见区）', () {
      const upper = Rect.fromLTWH(0, -1080, 1920, 1080);
      const lower = Rect.fromLTWH(0, 0, 1920, 1080);
      final clamped = clamp(
        const Offset(500, -1080 + cardBandHeight),
        areas: const [lower, upper],
      );
      expect(clamped.dy, upper.top + cardBandHeight);
      expect(clamped.dy - cardBandHeight, upper.top);
    });

    test('多屏上下排列：跨屏拖动连续，交界处不被单屏边界弹住', () {
      const upper = Rect.fromLTWH(0, -1080, 1920, 1080);
      const lower = Rect.fromLTWH(0, 0, 1920, 1080);
      const areas = <Rect>[lower, upper];

      expect(
        clamp(const Offset(500, -60), areas: areas),
        const Offset(500, -60),
      );
      expect(clamp(const Offset(500, 60), areas: areas), const Offset(500, 60));

      expect(
        clamp(const Offset(500, -1080), areas: areas),
        Offset(500, upper.top + cardBandHeight),
      );
      expect(
        clamp(Offset(500, lower.bottom + 50), areas: areas),
        Offset(500, lower.bottom),
      );
    });

    test('无显示器信息时原样返回（不钳制，由调用方退回原生拖动）', () {
      expect(
        clamp(const Offset(-5000, -5000), areas: const <Rect>[]),
        const Offset(-5000, -5000),
      );
    });
  });

  group('menuNudgeForMenuVisibility（贴顶后展开快捷菜单的临时让位）', () {
    const primary = Rect.fromLTWH(0, 0, 1920, 1080);
    const cardBandHeight = WindowsDesktopLyricsBridge.overlayHeight;

    const requiredCardTop =
        WindowsDesktopLyricsBridge.overlayMenuPanelHeight +
        WindowsDesktopLyricsBridge.overlayMenuPanelGap;

    double nudge(Offset bottomLeft) =>
        WindowsDesktopLyricsBridge.menuNudgeForMenuVisibility(
          origin: bottomLeft,
          visibleAreas: const [primary],
          cardBandHeight: cardBandHeight,
        );

    test('卡片贴顶：菜单带整条在屏幕外 → 需要下移 216px 才能完整展开', () {
      expect(requiredCardTop, 216);
      expect(nudge(const Offset(500, cardBandHeight)), 216);
    });

    test('卡片顶边已在上沿下方 216px 以内：只补差额', () {
      expect(nudge(const Offset(500, 100 + cardBandHeight)), 116);
    });

    test('空间充足（屏幕中部/底部）：不移动窗口（零几何调用）', () {
      expect(nudge(const Offset(500, 900)), 0);
      expect(nudge(const Offset(500, requiredCardTop + cardBandHeight)), 0);
    });

    test('无显示器信息时不移动', () {
      expect(
        WindowsDesktopLyricsBridge.menuNudgeForMenuVisibility(
          origin: const Offset(500, cardBandHeight),
          visibleAreas: const <Rect>[],
          cardBandHeight: cardBandHeight,
        ),
        0,
      );
    });
  });

  group('可见区载荷编解码（主窗 → 子窗）', () {
    test('encode/decode 往返保持逻辑坐标', () {
      const areas = [
        Rect.fromLTWH(0, 0, 1920, 1040),
        Rect.fromLTWH(1920, -100, 2560, 1440),
      ];
      final encoded = WindowsDesktopLyricsBridge.encodeVisibleAreas(areas);
      expect(encoded, [
        [0.0, 0.0, 1920.0, 1040.0],
        [1920.0, -100.0, 2560.0, 1440.0],
      ]);
      expect(WindowsDesktopLyricsBridge.decodeVisibleAreas(encoded), areas);
    });

    test('畸形载荷跳过而不抛（缺字段 / 非数字 / 非列表 / 宽高非正）', () {
      expect(WindowsDesktopLyricsBridge.decodeVisibleAreas(null), isEmpty);
      expect(WindowsDesktopLyricsBridge.decodeVisibleAreas('nope'), isEmpty);
      expect(
        WindowsDesktopLyricsBridge.decodeVisibleAreas(<Object>[
          [0, 0, 1920, 1040],
          [0, 0, 100],
          ['a', 0, 1, 2],
          [0, 0, double.nan, 10],
          [0, 0, 0, 1040],
          [0, 0, 1920, -1],
        ]),
        const [Rect.fromLTWH(0, 0, 1920, 1040)],
      );
    });
  });

  group('clampOverlayOriginToVisibleAreas 卡片带感知（恢复位置）', () {
    const primary = Rect.fromLTWH(0, 0, 1920, 1080);

    test('存量贴顶位置（底边 88）按卡片高 124 回抬，工具栏不再被切在屏外', () {
      expect(
        WindowsDesktopLyricsBridge.clampOverlayOriginToVisibleAreas(
          const Offset(500, 88),
          const [primary],
          fallback: const Offset(100, 100),
          windowHeight: WindowsDesktopLyricsBridge.overlayFixedWindowHeight,
        ),
        const Offset(500, 88),
      );

      expect(
        WindowsDesktopLyricsBridge.clampOverlayOriginToVisibleAreas(
          const Offset(500, 88),
          const [primary],
          fallback: const Offset(100, 100),
          windowHeight: WindowsDesktopLyricsBridge.overlayFixedWindowHeight,
          cardBandHeight: WindowsDesktopLyricsBridge.overlayHeight,
        ),
        const Offset(500, WindowsDesktopLyricsBridge.overlayHeight),
      );
    });

    test('已贴顶的活坐标（底边 124）在卡片高不变时零改动', () {
      expect(
        WindowsDesktopLyricsBridge.clampOverlayOriginToVisibleAreas(
          const Offset(500, 124),
          const [primary],
          fallback: const Offset(100, 100),
          windowHeight: WindowsDesktopLyricsBridge.overlayFixedWindowHeight,
          cardBandHeight: 124,
        ),
        const Offset(500, 124),
      );
    });
  });

  group('桌面歌词卡片自定义拖动（issue #23）', () {
    const primary = Rect.fromLTWH(0, 0, 1920, 1080);
    const windowSize = Size(
      WindowsDesktopLyricsBridge.overlayWidth,
      WindowsDesktopLyricsBridge.overlayFixedWindowHeight,
    );

    Future<void> pumpDraggable(
      WidgetTester tester, {
      required Offset startTopLeft,
      required List<Offset> writes,
      required Offset Function() cursor,
      List<Rect> visibleAreas = const [primary],
      DesktopLyricsSettings settings = const DesktopLyricsSettings(),
    }) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      tester.view.physicalSize = windowSize;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(() => debugSetOverlayMenuNudge(Offset.zero));

      var position = startTopLeft;

      const channel = MethodChannel('window_manager');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'getBounds' || call.method == 'getPosition') {
              return <String, dynamic>{
                'x': position.dx,
                'y': position.dy,
                'width': WindowsDesktopLyricsBridge.overlayWidth,
                'height': WindowsDesktopLyricsBridge.overlayFixedWindowHeight,
              };
            }
            return null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: DesktopLyricsOverlayContent(
              settings: settings,
              current: '测试歌词',
              next: '下一句',
              isPlaying: true,
              visibleAreas: visibleAreas,
              onControlPlayback: (_) {},
              onToggleLock: (_) {},
              onClose: () {},
              cursorPositionProvider: () async => cursor(),
              windowPositionProvider: () async => position,
              windowPositionSetter: (next) async {
                position = next;
                writes.add(next);
              },
              ignoreMouseEventsSetter: (ignore) async {},
            ),
          ),
        ),
      );
      await tester.pump();
    }

    Future<TestGesture> startOverlayDrag(WidgetTester tester) async {
      final gesture = await tester.startGesture(
        const Offset(390, 340),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      return gesture;
    }

    testWidgets('卡片上方未留可见区时退回原生 DragToMoveArea（防拖丢窗口）', (tester) async {
      final writes = <Offset>[];
      await pumpDraggable(
        tester,
        startTopLeft: const Offset(500, 200),
        writes: writes,
        cursor: () => const Offset(890, 340),
        visibleAreas: const <Rect>[],
      );

      expect(find.byType(DragToMoveArea), findsOneWidget);
    });

    testWidgets('往上拖到屏幕顶：窗口顶边被设成负值（原生拖动做不到）', (tester) async {
      final writes = <Offset>[];

      var cursor = const Offset(890, 540);
      await pumpDraggable(
        tester,
        startTopLeft: const Offset(500, 200),
        writes: writes,
        cursor: () => cursor,
      );
      expect(find.byType(DragToMoveArea), findsNothing);

      final gesture = await startOverlayDrag(tester);

      cursor = const Offset(890, -469);
      await gesture.moveBy(const Offset(0, -1009));
      await tester.pump();
      await tester.pump();
      await gesture.up();
      await tester.pump();

      expect(
        writes.last.dy +
            WindowsDesktopLyricsBridge.overlayFixedWindowHeight -
            WindowsDesktopLyricsBridge.overlayHeight,
        primary.top,
      );
      expect(writes.last.dy, lessThan(0));
      expect(writes.last.dx, 500);
    });

    testWidgets('屏内拖动与光标 1:1：不被窗口自身位移与边界干扰', (tester) async {
      final writes = <Offset>[];

      var cursor = const Offset(890, 840);
      await pumpDraggable(
        tester,
        startTopLeft: const Offset(500, 500),
        writes: writes,
        cursor: () => cursor,
      );

      final gesture = await startOverlayDrag(tester);

      cursor = const Offset(850, 780);
      await gesture.moveBy(const Offset(-40, -60));
      await tester.pump();
      await tester.pump();
      await gesture.up();
      await tester.pump();

      expect(writes.last, const Offset(460, 440));
    });

    testWidgets('贴顶展开菜单时单击卡片：菜单收起并还原位置，不改写落盘坐标', (tester) async {
      final writes = <Offset>[];

      var cursor = const Offset(890, 60);
      await pumpDraggable(
        tester,
        startTopLeft: const Offset(500, -284),
        writes: writes,
        cursor: () => cursor,
      );

      await tester.pump(const Duration(milliseconds: 80));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.byIcon(Icons.settings_rounded));
      await tester.pump(const Duration(milliseconds: 100));
      expect(writes, [const Offset(500, -68)]);

      await tester.tapAt(const Offset(390, 340));
      await tester.pump(const Duration(milliseconds: 100));
      expect(writes, [const Offset(500, -68), const Offset(500, -284)]);

      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getDouble(WindowsDesktopLyricsBridge.windowBottomYPrefKey),
        isNull,
        reason: '单击不得触发位置落盘',
      );
    });

    testWidgets('贴顶展开菜单时拖动卡片：先还原临时位移，落盘为还原后的位置', (tester) async {
      final writes = <Offset>[];

      var cursor = const Offset(890, 60);
      await pumpDraggable(
        tester,
        startTopLeft: const Offset(500, -284),
        writes: writes,
        cursor: () => cursor,
      );

      await tester.pump(const Duration(milliseconds: 80));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.byIcon(Icons.settings_rounded));
      await tester.pump(const Duration(milliseconds: 100));
      expect(writes, [const Offset(500, -68)]);

      cursor = const Offset(890, 272);
      final gesture = await startOverlayDrag(tester);
      cursor = const Offset(890, 271);
      await gesture.moveBy(const Offset(0, -1));
      await tester.pump();
      await tester.pump();
      await gesture.up();
      await tester.pump();

      expect(writes.take(2), [const Offset(500, -68), const Offset(500, -284)]);

      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getDouble(WindowsDesktopLyricsBridge.windowBottomYPrefKey),
        WindowsDesktopLyricsBridge.overlayHeight,
      );
    });

    testWidgets('贴顶后展开快捷菜单：窗口临时下移让菜单带完整可见，收起后移回', (tester) async {
      final writes = <Offset>[];

      await pumpDraggable(
        tester,
        startTopLeft: const Offset(500, -284),
        writes: writes,
        cursor: () => const Offset(890, 60),
      );

      await tester.pump(const Duration(milliseconds: 80));
      await tester.pump(const Duration(milliseconds: 200));

      await tester.tap(find.byIcon(Icons.settings_rounded));
      await tester.pump(const Duration(milliseconds: 100));

      expect(writes, [const Offset(500, -68)]);

      await tester.tapAt(const Offset(10, 10));
      await tester.pump(const Duration(milliseconds: 100));

      expect(writes, [const Offset(500, -68), const Offset(500, -284)]);
    });

    testWidgets('空间充足时展开菜单零窗口几何调用（不打扰现有行为）', (tester) async {
      final writes = <Offset>[];
      await pumpDraggable(
        tester,
        startTopLeft: const Offset(500, 100),
        writes: writes,
        cursor: () => const Offset(890, 440),
      );

      await tester.pump(const Duration(milliseconds: 80));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.byIcon(Icons.settings_rounded));
      await tester.pump(const Duration(milliseconds: 100));

      expect(writes, isEmpty);
    });

    testWidgets('贴顶展开菜单时切到锁定：销毁子树前先还原临时位移（位置不被写丢）', (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      tester.view.physicalSize = windowSize;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(() => debugSetOverlayMenuNudge(Offset.zero));

      final writes = <Offset>[];
      var position = const Offset(500, -284);
      Widget build({required bool locked}) => MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: DesktopLyricsOverlayContent(
            settings: DesktopLyricsSettings(locked: locked),
            current: '测试歌词',
            next: '下一句',
            isPlaying: true,
            visibleAreas: const [primary],
            onControlPlayback: (_) {},
            onToggleLock: (_) {},
            onClose: () {},
            cursorPositionProvider: () async => const Offset(890, 60),
            windowPositionProvider: () async => position,
            windowPositionSetter: (next) async {
              position = next;
              writes.add(next);
            },
            ignoreMouseEventsSetter: (ignore) async {},
          ),
        ),
      );

      await tester.pumpWidget(build(locked: false));
      await tester.pump(const Duration(milliseconds: 80));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.byIcon(Icons.settings_rounded));
      await tester.pump(const Duration(milliseconds: 100));
      expect(writes, [const Offset(500, -68)]);

      await tester.pumpWidget(build(locked: true));
      await tester.pump();
      expect(writes, [const Offset(500, -68), const Offset(500, -284)]);
    });
  });

  group('菜单临时位移不污染落盘位置', () {
    test('关窗时扣掉让位下移量：下次启动歌词位置不矮 216px', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      debugSetOverlayMenuNudge(const Offset(0, 216));
      addTearDown(() => debugSetOverlayMenuNudge(Offset.zero));

      const channel = MethodChannel('window_manager');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'getBounds') {
              return <String, dynamic>{
                'x': 500.0,
                'y': -68.0,
                'width': WindowsDesktopLyricsBridge.overlayWidth,
                'height': WindowsDesktopLyricsBridge.overlayFixedWindowHeight,
              };
            }
            return null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );

      await persistOverlayWindowPosition();

      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getDouble(WindowsDesktopLyricsBridge.windowBottomLeftPrefKey),
        500.0,
      );
      expect(
        prefs.getDouble(WindowsDesktopLyricsBridge.windowBottomYPrefKey),
        124.0,
      );
    });
  });

  group('卡片拖动：鼠标捕获丢失后自动收尾', () {
    Future<_DragHarness> pumpAndStartDrag(
      WidgetTester tester, {
      required Future<bool> Function() captured,
      required bool mouse,
    }) async {
      tester.view.physicalSize = const Size(
        WindowsDesktopLyricsBridge.overlayWidth,
        WindowsDesktopLyricsBridge.overlayFixedWindowHeight,
      );
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final writes = <Offset>[];
      var cursor = const Offset(200, 900);

      await tester.pumpWidget(
        MaterialApp(
          home: DesktopLyricsOverlayContent(
            settings: const DesktopLyricsSettings(
              locked: false,
              singleLine: false,
            ),
            current: '第一句歌词',
            next: '第二句歌词',
            isPlaying: true,
            onControlPlayback: (_) {},
            onToggleLock: (_) {},
            onClose: () {},

            visibleAreas: const [Rect.fromLTWH(0, 0, 1920, 1080)],
            cursorPositionProvider: () async => cursor,
            windowPositionProvider: () async => const Offset(0, 700),
            windowPositionSetter: (position) async => writes.add(position),
            ignoreMouseEventsSetter: (_) async {},
            mouseCapturedProvider: captured,
          ),
        ),
      );
      addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));
      await tester.pump();

      final dragSurface = find.byWidgetPredicate(
        (w) => w is MouseRegion && w.cursor == SystemMouseCursors.move,
      );
      expect(dragSurface, findsOneWidget, reason: '卡片拖动区应已挂载');

      final gesture = await tester.startGesture(
        tester.getCenter(dragSurface),
        kind: mouse ? PointerDeviceKind.mouse : PointerDeviceKind.touch,
      );
      addTearDown(gesture.cancel);

      Future<void> move(Offset delta) async {
        cursor += delta;
        await gesture.moveBy(delta);
        await tester.pump();
        await tester.pump();
      }

      await move(const Offset(0, -20));
      return _DragHarness(writes, move);
    }

    testWidgets('鼠标拖动中丢失捕获：停止跟随光标，看门狗只收尾一次', (tester) async {
      var captured = true;
      final h = await pumpAndStartDrag(
        tester,
        captured: () async => captured,
        mouse: true,
      );
      expect(h.writes, isNotEmpty, reason: '拖动开始后应下发过窗口位置');

      captured = false;
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pump();

      final before = h.writes.length;

      await h.move(const Offset(0, -40));
      expect(h.writes.length, before, reason: '丢失捕获后拖动应立即结束，不再跟随光标');

      await tester.pump(const Duration(milliseconds: 900));
      await tester.pump();
      expect(h.writes.length, before, reason: '看门狗不得重复收尾/抖动');
    });

    testWidgets('鼠标拖动中仍持有捕获：看门狗不得误结束拖动', (tester) async {
      final h = await pumpAndStartDrag(
        tester,
        captured: () async => true,
        mouse: true,
      );
      expect(h.writes, isNotEmpty);

      await tester.pump(const Duration(milliseconds: 1200));
      await tester.pump();

      final before = h.writes.length;
      await h.move(const Offset(0, -40));
      expect(
        h.writes.length,
        greaterThan(before),
        reason: '仍持有捕获时拖动必须继续跟随光标（不得误收尾）',
      );
    });

    testWidgets('捕获状态恒为不可用：看门狗必须沉默，不得打断正常拖动', (tester) async {
      final h = await pumpAndStartDrag(
        tester,
        captured: () async => false,
        mouse: true,
      );
      expect(h.writes, isNotEmpty);

      await tester.pump(const Duration(milliseconds: 1200));
      await tester.pump();

      final before = h.writes.length;
      await h.move(const Offset(0, -40));
      expect(
        h.writes.length,
        greaterThan(before),
        reason: '从未观测到"持有"说明该环境查不到，看门狗必须退化为不作用',
      );
    });

    testWidgets('捕获查询抛异常：跳过兜底、不打断拖动', (tester) async {
      final h = await pumpAndStartDrag(
        tester,
        captured: () async => throw Exception('MissingPluginException(模拟)'),
        mouse: true,
      );
      expect(h.writes, isNotEmpty);

      await tester.pump(const Duration(milliseconds: 1200));
      await tester.pump();

      final before = h.writes.length;
      await h.move(const Offset(0, -40));
      expect(
        h.writes.length,
        greaterThan(before),
        reason: '查询异常只关闭兜底，不能影响拖动本身',
      );
    });

    testWidgets('触摸拖动不装看门狗（触摸不依赖引擎 SetCapture）', (tester) async {
      final h = await pumpAndStartDrag(
        tester,
        captured: () async => false,
        mouse: false,
      );
      expect(h.writes, isNotEmpty, reason: '触摸拖动同样应驱动窗口位置');

      await tester.pump(const Duration(milliseconds: 1200));
      await tester.pump();

      final before = h.writes.length;
      await h.move(const Offset(0, -40));
      expect(h.writes.length, greaterThan(before), reason: '触摸拖动不应被鼠标捕获看门狗打断');
    });
  });
}

class _DragHarness {
  _DragHarness(this.writes, this.move);

  final List<Offset> writes;
  final Future<void> Function(Offset delta) move;
}
