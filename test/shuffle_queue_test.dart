import 'package:flutter_test/flutter_test.dart';
import 'package:coolquack_music/controllers/shuffle_queue.dart';

void main() {
  group('ShuffleQueue 算法与循环调度测试', () {
    test('空队列与单曲队列边界测试', () {
      final shuffle = ShuffleQueue();
      expect(shuffle.next(0), -1);
      expect(shuffle.previous(0), -1);

      expect(shuffle.next(1), 0);
      expect(shuffle.previous(1), 0);
    });

    test('一整轮内无重复播放每一首歌', () {
      final shuffle = ShuffleQueue();
      const length = 20;

      shuffle.reset(length, currentIndex: 5);
      expect(shuffle.cursor, 0);
      expect(shuffle.indices.first, 5);
      expect(shuffle.indices.toSet().length, length);

      final playedIndices = <int>[shuffle.indices.first];

      for (var i = 0; i < length - 1; i++) {
        final nextIndex = shuffle.next(length);
        playedIndices.add(nextIndex);
      }

      expect(playedIndices.length, length);
      expect(playedIndices.toSet().length, length);
      for (var i = 0; i < length; i++) {
        expect(playedIndices.contains(i), isTrue);
      }
    });

    test('两轮衔接时首尾防撞（新一轮第一首不等于上一轮最后一首）', () {
      final shuffle = ShuffleQueue();
      const length = 10;
      shuffle.reset(length);

      for (var i = 0; i < length - 1; i++) {
        shuffle.next(length);
      }
      final lastOfFirstRound = shuffle.indices.last;

      final firstOfSecondRound = shuffle.next(length);

      expect(firstOfSecondRound, isNot(equals(lastOfFirstRound)));
    });

    test('「上一首」精确回退到前序播放歌曲', () {
      final shuffle = ShuffleQueue();
      const length = 15;
      shuffle.reset(length, currentIndex: 2);

      final track1 = shuffle.next(length);
      final track2 = shuffle.next(length);
      final track3 = shuffle.next(length);

      expect(track3, isNot(equals(track2)));
      expect(track2, isNot(equals(track1)));

      expect(shuffle.previous(length), track2);
      expect(shuffle.previous(length), track1);
    });

    test('外部点播歌单中任意单曲后平滑对齐', () {
      final shuffle = ShuffleQueue();
      const length = 12;
      shuffle.reset(length);

      shuffle.syncCurrentIndex(length, 8);
      expect(shuffle.indices[shuffle.cursor], 8);

      final nextSong = shuffle.next(length);
      expect(nextSong, isNot(equals(8)));
      expect(shuffle.indices[shuffle.cursor], nextSong);
    });

    test('peekNext 查看下一首且绝不推进游标', () {
      final shuffle = ShuffleQueue();
      const length = 10;
      shuffle.reset(length, currentIndex: 3);

      final initialCursor = shuffle.cursor;
      final peeked = shuffle.peekNext(length);

      expect(shuffle.cursor, initialCursor);

      final next = shuffle.next(length);
      expect(next, peeked);
      expect(shuffle.cursor, initialCursor + 1);
    });
  });
}
