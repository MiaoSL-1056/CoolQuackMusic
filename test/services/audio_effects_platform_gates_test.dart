import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:coolquack_music/services/audio_effects_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
  });

  test('isAndroidEffectsChannel 仅 Android 为真', () {
    for (final platform in TargetPlatform.values) {
      debugDefaultTargetPlatformOverride = platform;
      expect(
        AudioEffectsService().isAndroidEffectsChannel,
        platform == TargetPlatform.android,
        reason: '$platform 应只在 android 为真',
      );
    }
  });

  test('isDesktopEffectsPlatform 仅 Linux 为真（Windows DLL 不支持音效图）', () {
    for (final platform in TargetPlatform.values) {
      debugDefaultTargetPlatformOverride = platform;
      expect(
        AudioEffectsService().isDesktopEffectsPlatform,
        platform == TargetPlatform.linux,
        reason:
            '$platform 应只在 linux 为真（Windows audio-only libmpv '
            '缺少 aresample，lavfi 图无法配置）',
      );
    }
  });

  test('isAudioEffectsSupported 为两门之或，低音跟随聚合门，环绕缺 Windows', () {
    for (final platform in TargetPlatform.values) {
      debugDefaultTargetPlatformOverride = platform;
      final expected =
          platform == TargetPlatform.android ||
          platform == TargetPlatform.linux;
      final service = AudioEffectsService();
      expect(service.isAudioEffectsSupported, expected, reason: '$platform');
      expect(service.isBassBoostSupported, expected, reason: '$platform');
      expect(service.isSurroundSupported, expected, reason: '$platform');
    }
  });
}
