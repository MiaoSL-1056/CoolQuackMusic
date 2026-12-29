import 'package:flutter_test/flutter_test.dart';
import 'package:shiyin_music/controllers/player_logic.dart';

void main() {
  group('PlayerAbLoopLogic', () {
    test('两端都设置且 B 晚于 A：到达/越过 B 才回跳', () {
      const a = Duration(seconds: 10);
      const b = Duration(seconds: 30);
      expect(
        PlayerAbLoopLogic.shouldLoopBack(position: const Duration(seconds: 29), start: a, end: b),
        isFalse,
      );
      expect(
        PlayerAbLoopLogic.shouldLoopBack(position: const Duration(seconds: 30), start: a, end: b),
        isTrue,
      );
      expect(
        PlayerAbLoopLogic.shouldLoopBack(position: const Duration(seconds: 31), start: a, end: b),
        isTrue,
      );
    });

    test('未设置完成或非法区间不回跳', () {
      expect(
        PlayerAbLoopLogic.shouldLoopBack(position: const Duration(seconds: 40), start: null, end: const Duration(seconds: 30)),
        isFalse,
      );
      expect(
        PlayerAbLoopLogic.shouldLoopBack(position: const Duration(seconds: 40), start: const Duration(seconds: 20), end: null),
        isFalse,
      );
      expect(
        PlayerAbLoopLogic.shouldLoopBack(position: const Duration(seconds: 40), start: const Duration(seconds: 30), end: const Duration(seconds: 30)),
        isFalse,
      );
      expect(
        PlayerAbLoopLogic.shouldLoopBack(position: const Duration(seconds: 40), start: const Duration(seconds: 40), end: const Duration(seconds: 20)),
        isFalse,
      );
    });

    test('设置 A 后旧 B 不晚于 A 则丢弃', () {
      expect(
        PlayerAbLoopLogic.keepEndForStart(start: const Duration(seconds: 20), end: const Duration(seconds: 30)),
        const Duration(seconds: 30),
      );
      expect(
        PlayerAbLoopLogic.keepEndForStart(start: const Duration(seconds: 20), end: const Duration(seconds: 20)),
        isNull,
      );
      expect(
        PlayerAbLoopLogic.keepEndForStart(start: const Duration(seconds: 20), end: const Duration(seconds: 10)),
        isNull,
      );
    });

    test('设置 B 时 A 未设或 B 不晚于 A 视为无效', () {
      expect(
        PlayerAbLoopLogic.normalizeEnd(start: null, end: const Duration(seconds: 10)),
        isNull,
      );
      expect(
        PlayerAbLoopLogic.normalizeEnd(start: const Duration(seconds: 20), end: const Duration(seconds: 20)),
        isNull,
      );
      expect(
        PlayerAbLoopLogic.normalizeEnd(start: const Duration(seconds: 20), end: const Duration(seconds: 25)),
        const Duration(seconds: 25),
      );
    });
  });
}
