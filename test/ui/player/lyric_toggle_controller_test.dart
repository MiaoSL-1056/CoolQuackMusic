import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:coolquack_music/ui/player/lyric_toggle_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  test('load 读回已持久化的译/音开关', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      kLyricShowTranslationPrefKey: false,
      kLyricShowRomanizationPrefKey: true,
    });
    final controller = LyricToggleController();
    addTearDown(controller.dispose);

    await controller.load();

    expect(controller.showTranslation, isFalse);
    expect(controller.showRomanization, isTrue);
  });

  test('load 未完成就被 dispose：迟到的结果不再应用', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      kLyricShowTranslationPrefKey: false,
    });
    final controller = LyricToggleController();

    final loading = controller.load();
    controller.dispose();
    await loading;

    expect(controller.showTranslation, isTrue);
  });

  test('dispose 后 set：不通知也不抛错，仍尽力落盘', () async {
    final controller = LyricToggleController();
    controller.dispose();

    await expectLater(controller.setShowTranslation(false), completes);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(kLyricShowTranslationPrefKey), isFalse);
  });

  test('set 同值幂等，异值通知并落盘', () async {
    final controller = LyricToggleController();
    addTearDown(controller.dispose);
    var notifications = 0;
    controller.addListener(() => notifications++);

    await controller.setShowTranslation(true);
    expect(notifications, 0);

    await controller.setShowTranslation(false);
    expect(controller.showTranslation, isFalse);
    expect(notifications, 1);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(kLyricShowTranslationPrefKey), isFalse);

    await controller.setShowTranslation(false);
    expect(notifications, 1);
  });
}
