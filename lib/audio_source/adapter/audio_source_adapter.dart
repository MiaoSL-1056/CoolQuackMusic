import '../models.dart';

/// 统一适配器接口：向下适配洛雪 / MusicFree / 内置源。
///
/// 上层（搜索聚合、播放回退链、音源管理 UI）只依赖这个接口，
/// 新增一种脚本生态时只需再加一个实现。
abstract class AudioSourceAdapter {
  /// 音源唯一 id（洛雪脚本的 source key、内置源的固定名）。
  String get sourceId;

  /// 展示名（来自脚本 `/** @name */` 或内置源名字）。
  String get displayName;

  /// 当前健康状态。
  SourceHealth get health;

  /// 探测到的能力矩阵。
  SourceCapabilities get capabilities;

  /// 初始化（加载脚本、触发 inited、解析能力）。失败不抛异常，置 health。
  Future<void> initialize();

  /// 搜索。返回该源的结果（已映射为 SongResult）。
  Future<List<SongResult>> search(String keyword, {int page = 1});

  /// 解析播放地址。失败抛 [SourceException]。
  Future<MediaUrl> resolveMediaUrl(SongResult song, {String? quality});

  /// 歌词（不支持时抛 [SourceException]）。
  Future<String?> lyric(SongResult song);

  /// 释放资源（JsRuntime 等）。
  Future<void> dispose();
}

/// 可选能力：暴露最近一次失败原因（脚本源实现）。
mixin SourceErrorReporter {
  String? get lastError;
}

/// 已启用音源的注册表快照（供搜索聚合使用）。
class SourceRegistry {
  SourceRegistry(this._adapters);

  final List<AudioSourceAdapter> _adapters;

  List<AudioSourceAdapter> get all => List.unmodifiable(_adapters);

  List<AudioSourceAdapter> get enabled => _adapters
      .where((a) => a.health == SourceHealth.ready)
      .toList(growable: false);

  AudioSourceAdapter? byId(String id) {
    for (final a in _adapters) {
      if (a.sourceId == id) return a;
    }
    return null;
  }

  /// 主源（发现型区域绑定的源）。
  AudioSourceAdapter? get primary {
    final p = byId(SourceId.primary);
    return p != null && p.health == SourceHealth.ready ? p : null;
  }
}
