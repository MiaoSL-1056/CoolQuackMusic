import 'package:lpinyin/lpinyin.dart';

const int _kPinyinCacheLimit = 2048;

class PinyinUtils {
  static final Map<String, String> _pinyinCache = <String, String>{};

  static String getPinyinSortKey(String input) {
    if (input.isEmpty) return '';

    final cached = _pinyinCache.remove(input);
    if (cached != null) {
      _pinyinCache[input] = cached;
      return cached;
    }

    final value = _computePinyinSortKey(input);
    _pinyinCache[input] = value;

    while (_pinyinCache.length > _kPinyinCacheLimit) {
      _pinyinCache.remove(_pinyinCache.keys.first);
    }
    return value;
  }

  static String _computePinyinSortKey(String input) {
    try {
      final pinyin = PinyinHelper.getPinyinE(
        input,
        separator: '',
        defPinyin: '',
        format: PinyinFormat.WITHOUT_TONE,
      );
      return pinyin.toLowerCase();
    } catch (_) {
      return input.toLowerCase();
    }
  }

  static int comparePinyin(String a, String b) {
    final keyA = getPinyinSortKey(a);
    final keyB = getPinyinSortKey(b);
    final result = keyA.compareTo(keyB);
    if (result != 0) return result;
    return a.compareTo(b);
  }
}
