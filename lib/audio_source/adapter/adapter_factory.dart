import '../models.dart';
import 'audio_source_adapter.dart';
import 'lx_adapter.dart';
import 'musicfree_adapter.dart';

/// 根据脚本内容自动判定适配器类型。
///
/// 判定顺序：
/// 1. 出现 `globalThis.lx` / `lx.on(` → 洛雪；
/// 2. 出现 `module.exports` 且带 `search` / `getMediaSource` → MusicFree。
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

  /// 从脚本首部 `/** @name xxx */` 解析展示名。
  static String? parseName(String script) {
    final m = RegExp(r'@name\s+(.+)').firstMatch(script);
    return m?.group(1)?.trim();
  }

  /// 校验脚本：UTF-8 可解码 + 有元信息 + 能命中一种适配器。
  static String? validate(String script) {
    if (script.trim().isEmpty) return '脚本为空';
    if (!script.contains('/**')) return '缺少 /** @name ... */ 元信息';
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
