import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum NotificationSlotAction {
  none('none', '不显示'),
  like('like', '收藏'),
  desktopLyrics('desktop_lyrics', '桌面歌词'),
  playbackMode('playback_mode', '播放模式');

  const NotificationSlotAction(this.storedValue, this.label);

  final String storedValue;

  final String label;

  static NotificationSlotAction fromStored(
    String? stored,
    NotificationSlotAction fallback,
  ) => values.firstWhere(
    (action) => action.storedValue == stored,
    orElse: () => fallback,
  );
}

class NotificationButtonSlots {
  const NotificationButtonSlots({required this.left, required this.right});

  static const defaults = NotificationButtonSlots(
    left: NotificationSlotAction.like,
    right: NotificationSlotAction.desktopLyrics,
  );

  static const leftKey = 'settings.notification_button_left';
  static const rightKey = 'settings.notification_button_right';

  final NotificationSlotAction left;

  final NotificationSlotAction right;

  static final ValueNotifier<NotificationButtonSlots> current =
      ValueNotifier<NotificationButtonSlots>(defaults);

  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      current.value = NotificationButtonSlots(
        left: NotificationSlotAction.fromStored(
          prefs.getString(leftKey),
          defaults.left,
        ),
        right: NotificationSlotAction.fromStored(
          prefs.getString(rightKey),
          defaults.right,
        ),
      );
    } catch (error) {
      debugPrint('[设置] 读取通知栏按钮配置失败，沿用默认: $error');
    }
  }

  static Future<void> save(NotificationButtonSlots slots) async {
    final prefs = await SharedPreferences.getInstance();

    await prefs.setString(leftKey, slots.left.storedValue);
    await prefs.setString(rightKey, slots.right.storedValue);

    if (current.value != slots) current.value = slots;
  }

  static NotificationButtonSlots resolve(
    NotificationButtonSlots slots, {
    required bool isLeft,
    required NotificationSlotAction action,
  }) {
    if (isLeft) {
      if (action == slots.left) return slots;
      final right =
          action != NotificationSlotAction.none && action == slots.right
          ? slots.left
          : slots.right;
      return NotificationButtonSlots(left: action, right: right);
    }
    if (action == slots.right) return slots;
    final left = action != NotificationSlotAction.none && action == slots.left
        ? slots.right
        : slots.left;
    return NotificationButtonSlots(left: left, right: action);
  }

  @override
  bool operator ==(Object other) =>
      other is NotificationButtonSlots &&
      other.left == left &&
      other.right == right;

  @override
  int get hashCode => Object.hash(left, right);

  @override
  String toString() => 'NotificationButtonSlots(left: $left, right: $right)';
}
