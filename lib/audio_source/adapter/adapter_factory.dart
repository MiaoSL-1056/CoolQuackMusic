import 'audio_source_adapter.dart';
import 'lx_adapter.dart';
import 'musicfree_adapter.dart';

class AdapterFactory {
  static AudioSourceAdapter? create({
    required String script,
    required String sourceId,
    String? name,
  }) {
    if (_looksLikeLx(script)) {
      return LxAdapter(script: script, sourceId: sourceId, name: name);
    }
    if (_looksLikeMusicFree(script)) {
      return MusicFreeAdapter(script: script, sourceId: sourceId, name: name);
    }
    return null;
  }

  static bool _looksLikeLx(String s) =>
      s.contains('globalThis.lx') ||
      s.contains('lx.on(') ||
      s.contains("EVENT_NAMES");

  static bool _looksLikeMusicFree(String s) =>
      s.contains('module.exports') &&
      (s.contains('search') || s.contains('getMediaSource'));

  static String? parseName(String script) {
    final m = RegExp(r'@name\s+(.+)').firstMatch(script);
    return m?.group(1)?.trim();
  }

  static String? validate(String script) {
    if (script.trim().isEmpty) return '脚本为空';

    if (parseName(script) == null) return '缺少 @name 名称声明';
    if (!_looksLikeLx(script) && !_looksLikeMusicFree(script)) {
      return '未识别的脚本格式（洛雪 / MusicFree）';
    }
    return null;
  }

  static String suggestId(String script, {int index = 0}) {
    final name = parseName(script) ?? 'source';
    final slug = name
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    return '${slug.isEmpty ? 'src' : slug}_$index';
  }
}
