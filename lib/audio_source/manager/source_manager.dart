import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../adapter/adapter_factory.dart';
import '../adapter/audio_source_adapter.dart';
import '../bilibili/bilibili_source.dart';
import '../netease/netease_source.dart';
import '../models.dart';
import '../../models/music_models.dart';

/// 聚合搜索结果里的一组（按源分组）。
class SourceResultGroup {
  SourceResultGroup({
    required this.sourceId,
    required this.sourceName,
    required this.items,
    this.failed = false,
    this.timedOut = false,
  });

  final String sourceId;
  final String sourceName;
  final List<SongResult> items;
  final bool failed;
  final bool timedOut;

  bool get isEmpty => items.isEmpty;
}

/// 播放回退链结果。
class ResolvedPlayback {
  const ResolvedPlayback({
    required this.media,
    required this.sourceId,
    required this.switched,
  });

  final MediaUrl media;
  final String sourceId;

  /// 是否发生了「换源播放」（UI 据此提示已切换至 XX 源）。
  final bool switched;
}

/// 音源管理器：注册内置源 + 脚本源，提供聚合搜索与播放回退链。
class SourceManager extends ChangeNotifier {
  SourceManager._();

  static final SourceManager instance = SourceManager._();

  final List<AudioSourceAdapter> _adapters = [];

  /// 已启用的脚本源 id（持久化由调用方负责）。
  final Set<String> _enabled = {};

  bool _bootstrapped = false;

  /// 「其他音乐源」总开关：关闭时只保留主源（酷狗），
  /// 搜索页不显示源选择，B站/脚本源也不参与聚合。
  bool _otherSourcesEnabled = true;
  bool get otherSourcesEnabled => _otherSourcesEnabled;

  /// bilibili源是否使用视频播放样式（true）还是传统音乐播放界面（false）。
  bool _bilibiliVideoMode = true;
  bool get bilibiliVideoMode => _bilibiliVideoMode;

  static const _biliVideoKey = 'bilibili_video_mode';

  Future<void> loadBilibiliVideoMode() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _bilibiliVideoMode = prefs.getBool(_biliVideoKey) ?? true;
    } catch (_) {}
    notifyListeners();
  }

  Future<void> setBilibiliVideoMode(bool value) async {
    if (_bilibiliVideoMode == value) return;
    _bilibiliVideoMode = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_biliVideoKey, value);
    } catch (_) {}
    notifyListeners();
  }

  /// 外部源歌曲（按 Song.hash 索引）：播放/下载时用原始 SongResult 重新解析。
  final Map<String, SongResult> _externalSongs = {};

  void registerExternalSong(String songHash, SongResult result) {
    _externalSongs[songHash] = result;
  }

  SongResult? externalSongOf(String songHash) => _externalSongs[songHash];

  /// 根据 Song 取外部源信息；B站歌曲 hash 为 `ext_bilibili_<bvid>`，
  /// 即使外部映射在重启后丢失，也能识别为 B站源（修复再次打开退回
  /// 默认播放器/加载歌词的问题）。
  SongResult? externalSongForSong(Song song) {
    final found = _externalSongs[song.hash];
    if (found != null) return found;
    if (song.hash.startsWith('ext_bilibili_')) {
      final id = song.hash.substring('ext_bilibili_'.length);
      if (id.isNotEmpty) {
        final rebuilt = SongResult(
          id: id,
          name: song.title,
          artist: song.artist,
          sourceId: SourceId.bilibili,
          album: song.albumName ?? '',
          coverUrl: song.coverUrl,
          duration: song.duration,
          isVideo: true,
          upName: song.artist,
        );
        _externalSongs[song.hash] = rebuilt;
        return rebuilt;
      }
    }
    return null;
  }

  static const _otherEnabledKey = 'other_sources_enabled';
  static const _otherEnabledMigrationKey = 'other_sources_default_on_v1';

  Future<void> loadOtherSourcesEnabled() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final migrated = prefs.getBool(_otherEnabledMigrationKey) ?? false;
      if (!migrated) {
        _otherSourcesEnabled = true;
        await prefs.setBool(_otherEnabledKey, true);
        await prefs.setBool(_otherEnabledMigrationKey, true);
      } else {
        _otherSourcesEnabled = prefs.getBool(_otherEnabledKey) ?? true;
      }
    } catch (_) {}
    notifyListeners();
  }

  Future<void> setOtherSourcesEnabled(bool value) async {
    if (_otherSourcesEnabled == value) return;
    _otherSourcesEnabled = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_otherEnabledKey, value);
    } catch (_) {}
    notifyListeners();
  }

  SourceRegistry get registry => SourceRegistry(_adapters);

  List<AudioSourceAdapter> get adapters => List.unmodifiable(_adapters);

  bool isEnabled(String sourceId) =>
      sourceId == SourceId.bilibili || _enabled.contains(sourceId);

  Future<void> bootstrap() async {
    if (_bootstrapped) return;
    _bootstrapped = true;
    await loadOtherSourcesEnabled();
    await loadBilibiliVideoMode();
    await BilibiliSource.loadAccessKey();
    // 仅保留确定可用的音源，按 〇一、〇二… 编号。
    // 〇一：网易云（官方 Web API，实测搜索/播放/歌词可用）
    final netease = NeteaseSource(
      sourceId: 'netease',
      displayName: '网易云',
      bitrate: 128000,
    );
    _adapters.add(netease);
    _enabled.add(netease.sourceId);
    await netease.initialize();
    // 〇二：B站（自建解析服务）
    final bili = BilibiliSource();
    _adapters.add(bili);
    await bili.initialize();
    notifyListeners();
  }

  /// 从脚本文本注册一个脚本源（自动判定洛雪 / MusicFree）。
  Future<String?> registerScript({
    required String script,
    String? sourceId,
    bool enabled = true,
  }) async {
    final error = AdapterFactory.validate(script);
    if (error != null) return error;
    final id = sourceId ??
        AdapterFactory.suggestId(script, index: _adapters.length);
    final adapter = AdapterFactory.create(
      script: script,
      sourceId: id,
      name: AdapterFactory.parseName(script),
    );
    if (adapter == null) return '未识别的脚本格式';
    await adapter.initialize();
    register(adapter, enabled: enabled);
    return null;
  }

  /// 仅供测试：清空注册表。
  @visibleForTesting
  void resetForTest() {
    _adapters.clear();
    _enabled.clear();
    _bootstrapped = true;
  }

  void register(AudioSourceAdapter adapter, {bool enabled = true}) {
    _adapters.removeWhere((a) => a.sourceId == adapter.sourceId);
    _adapters.add(adapter);
    if (enabled) _enabled.add(adapter.sourceId);
    notifyListeners();
  }

  Future<void> remove(String sourceId) async {
    final i = _adapters.indexWhere((a) => a.sourceId == sourceId);
    if (i < 0) return;
    final adapter = _adapters.removeAt(i);
    _enabled.remove(sourceId);
    await adapter.dispose();
    notifyListeners();
  }

  /// 重新初始化某个源（例如改了访问密钥后）。
  Future<void> reinitialize(String sourceId) async {
    final adapter = registry.byId(sourceId);
    if (adapter == null) return;
    await adapter.initialize();
    notifyListeners();
  }

  void setEnabled(String sourceId, bool value) {
    if (value) {
      _enabled.add(sourceId);
    } else {
      _enabled.remove(sourceId);
    }
    notifyListeners();
  }

  /// 参与搜索的源：已启用且 health == ready。
  /// 总开关关闭时只剩主源。
  List<AudioSourceAdapter> get activeSources {
    if (!_otherSourcesEnabled) {
      final primary = registry.byId(SourceId.primary);
      return primary != null && primary.health == SourceHealth.ready
          ? [primary]
          : const [];
    }
    return _adapters
        .where((a) => isEnabled(a.sourceId) && a.health == SourceHealth.ready)
        .toList(growable: false);
  }

  /// 多源聚合搜索。
  ///
  /// - 总超时 [totalTimeout]（默认 6s）；
  /// - 每个源单独 try-catch，超时/异常不阻塞其它源；
  /// - 跨源按 dedupeKey 去重，保留优先级最高的源（主源优先）。
  Future<List<SourceResultGroup>> aggregateSearch(
    String keyword, {
    Duration totalTimeout = const Duration(seconds: 6),
    Set<String>? onlySourceIds,
  }) async {
    final explicit = onlySourceIds != null;
    final sources = (explicit
            ? _adapters.where((a) => onlySourceIds.contains(a.sourceId))
            : activeSources)
        .where((a) => a.capabilities.search || a is BilibiliSource)
        .toList(growable: false);
    if (sources.isEmpty) return const [];

    final futures = <Future<SourceResultGroup>>[];
    for (final source in sources) {
      futures.add(
        source
            .search(keyword)
            .timeout(totalTimeout)
            .then(
              (items) => SourceResultGroup(
                sourceId: source.sourceId,
                sourceName: source.displayName,
                items: items,
              ),
            )
            .catchError((Object e) {
              final timeout = e is TimeoutException;
              return SourceResultGroup(
                sourceId: source.sourceId,
                sourceName: source.displayName,
                items: const [],
                failed: !timeout,
                timedOut: timeout,
              );
            }),
      );
    }
    final groups = await Future.wait(futures);

    // 去重：优先级 主源 > 其余（保持注册顺序）。
    final seen = <String>{};
    final ordered = groups.toList()
      ..sort((a, b) {
        final ap = a.sourceId == SourceId.primary ? 0 : 1;
        final bp = b.sourceId == SourceId.primary ? 0 : 1;
        return ap.compareTo(bp);
      });
    final kept = <String, List<SongResult>>{};
    for (final g in ordered) {
      final bucket = kept.putIfAbsent(g.sourceId, () => []);
      for (final item in g.items) {
        if (seen.add(item.dedupeKey)) bucket.add(item);
      }
    }
    return groups
        .map(
          (g) => SourceResultGroup(
            sourceId: g.sourceId,
            sourceName: g.sourceName,
            items: kept[g.sourceId] ?? const [],
            failed: g.failed,
            timedOut: g.timedOut,
          ),
        )
        .toList(growable: false);
  }

  /// 播放回退链。
  ///
  /// 1. 先用歌曲原本的源；
  /// 2. 失败则按「歌名 + 歌手」在其他已启用源里重新搜索并取第一条；
  /// 3. 总超时 [totalTimeout]（默认 10s），最多尝试 [maxFallback] 个源。
  Future<ResolvedPlayback> resolvePlayback(
    SongResult song, {
    Duration totalTimeout = const Duration(seconds: 10),
    int maxFallback = 3,
  }) async {
    final deadline = DateTime.now().add(totalTimeout);

    final primaryAdapter = _adapters
        .where((a) => a.sourceId == song.sourceId)
        .cast<AudioSourceAdapter?>()
        .firstWhere((a) => a != null, orElse: () => null);
    if (primaryAdapter != null) {
      try {
        final media = await primaryAdapter
            .resolveMediaUrl(song)
            .timeout(const Duration(seconds: 8));
        return ResolvedPlayback(
          media: media,
          sourceId: song.sourceId,
          switched: false,
        );
      } catch (_) {
        // 落到回退链。
      }
    }

    final others = activeSources
        .where(
          (a) => a.sourceId != song.sourceId && a.capabilities.search,
        )
        .take(maxFallback)
        .toList(growable: false);

    for (final source in others) {
      if (DateTime.now().isAfter(deadline)) break;
      try {
        final found = await source
            .search('${song.name} ${song.artist}'.trim())
            .timeout(const Duration(seconds: 5));
        if (found.isEmpty) continue;
        final media = await source
            .resolveMediaUrl(found.first)
            .timeout(const Duration(seconds: 5));
        return ResolvedPlayback(
          media: media,
          sourceId: source.sourceId,
          switched: true,
        );
      } catch (_) {
        continue;
      }
    }
    throw SourceException(song.sourceId, '所有音源都无法播放该歌曲');
  }
}
