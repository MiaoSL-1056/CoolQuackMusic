import 'dart:math' as math;

class ShuffleQueue {
  ShuffleQueue({math.Random? random}) : _random = random ?? math.Random();

  final math.Random _random;

  List<int> _indices = const [];
  int _cursor = -1;

  List<int> get indices => List.unmodifiable(_indices);

  int get cursor => _cursor;

  int get length => _indices.length;

  void reset(int queueLength, {int? currentIndex, int? avoidFirstIndex}) {
    if (queueLength <= 0) {
      _indices = const [];
      _cursor = -1;
      return;
    }
    if (queueLength == 1) {
      _indices = const [0];
      _cursor = 0;
      return;
    }

    final list = List<int>.generate(queueLength, (i) => i);

    for (var i = queueLength - 1; i > 0; i--) {
      final j = _random.nextInt(i + 1);
      final temp = list[i];
      list[i] = list[j];
      list[j] = temp;
    }

    if (currentIndex != null &&
        currentIndex >= 0 &&
        currentIndex < queueLength) {
      list.remove(currentIndex);
      list.insert(0, currentIndex);
      _cursor = 0;
    } else if (avoidFirstIndex != null && queueLength > 1) {
      if (list.first == avoidFirstIndex) {
        final swapTarget = queueLength > 2
            ? 1 + _random.nextInt(queueLength - 1)
            : 1;
        final temp = list[0];
        list[0] = list[swapTarget];
        list[swapTarget] = temp;
      }
      _cursor = 0;
    } else {
      _cursor = 0;
    }

    _indices = list;
  }

  void syncCurrentIndex(int queueLength, int targetIndex) {
    if (_indices.length != queueLength) {
      reset(queueLength, currentIndex: targetIndex);
      return;
    }

    final pos = _indices.indexOf(targetIndex);
    if (pos >= 0) {
      _cursor = pos;
    } else {
      reset(queueLength, currentIndex: targetIndex);
    }
  }

  int next(int queueLength) {
    if (queueLength <= 0) return -1;
    if (queueLength == 1) return 0;

    if (_indices.length != queueLength || _cursor < 0) {
      reset(queueLength);
    }

    _cursor++;
    if (_cursor >= _indices.length) {
      final last = _indices.isNotEmpty ? _indices.last : null;
      reset(queueLength, avoidFirstIndex: last);
      _cursor = 0;
    }

    return _indices[_cursor];
  }

  int peekNext(int queueLength) {
    if (queueLength <= 0) return -1;
    if (queueLength == 1) return 0;

    if (_indices.length != queueLength || _cursor < 0) {
      reset(queueLength);
    }

    final nextCursor = _cursor + 1;
    if (nextCursor < _indices.length) {
      return _indices[nextCursor];
    }

    return _indices.isNotEmpty ? _indices.first : 0;
  }

  int previous(int queueLength) {
    if (queueLength <= 0) return -1;
    if (queueLength == 1) return 0;

    if (_indices.length != queueLength || _cursor < 0) {
      reset(queueLength);
    }

    if (_cursor > 0) {
      _cursor--;
    } else {
      _cursor = _indices.length - 1;
    }

    return _indices[_cursor];
  }
}
