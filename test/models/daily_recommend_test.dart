import 'package:flutter_test/flutter_test.dart';
import 'package:coolquack_music/models/music_models.dart';

void main() {
  test('今天拉取的每日推荐 isForToday 为 true', () {
    final daily = DailyRecommend(
      title: '每日推荐',
      songs: const [],
      fetchedAtMs: DateTime.now().millisecondsSinceEpoch,
    );

    expect(daily.isForToday, isTrue);
  });

  test('昨天拉取的、或旧缓存无时间戳的每日推荐 isForToday 为 false', () {
    final yesterday = DateTime.now().subtract(const Duration(days: 1));
    expect(
      DailyRecommend(
        title: '每日推荐',
        songs: const [],
        fetchedAtMs: yesterday.millisecondsSinceEpoch,
      ).isForToday,
      isFalse,
    );

    expect(const DailyRecommend(title: '每日推荐', songs: []).isForToday, isFalse);
  });

  test('缓存往返保留 fetchedAtMs', () {
    const daily = DailyRecommend(
      title: '每日推荐 2026-12-08',
      songs: [],
      fetchedAtMs: 123456789,
    );

    final restored = DailyRecommend.fromCache(daily.toCache());

    expect(restored.fetchedAtMs, 123456789);
    expect(restored.title, '每日推荐 2026-12-08');
  });
}
