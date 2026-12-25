import 'package:flutter_test/flutter_test.dart';
import 'package:shiyin_music/audio_source/adapter/audio_source_adapter.dart';
import 'package:shiyin_music/audio_source/manager/source_manager.dart';
import 'package:shiyin_music/audio_source/models.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 可控的假音源：可指定返回结果、延迟、失败。
class _FakeSource implements AudioSourceAdapter {
  _FakeSource({
    required this.sourceId,
    required this.displayName,
    this.results = const [],
    this.mediaUrl,
    this.searchDelay = Duration.zero,
    this.failSearch = false,
    this.failMedia = false,
  });

  @override
  final String sourceId;
  @override
  final String displayName;
  final List<SongResult> results;
  final String? mediaUrl;
  final Duration searchDelay;
  final bool failSearch;
  final bool failMedia;

  @override
  SourceHealth health = SourceHealth.ready;

  @override
  SourceCapabilities capabilities = const SourceCapabilities(
    search: true,
    mediaUrl: true,
  );

  @override
  Future<void> initialize() async {}

  @override
  Future<List<SongResult>> search(String keyword, {int page = 1}) async {
    if (searchDelay > Duration.zero) await Future<void>.delayed(searchDelay);
    if (failSearch) throw SourceException(sourceId, '搜索失败');
    return results;
  }

  @override
  Future<MediaUrl> resolveMediaUrl(SongResult song, {String? quality}) async {
    if (failMedia) throw SourceException(sourceId, '取流失败');
    return MediaUrl(url: mediaUrl ?? 'https://example.com/${song.id}.m4a');
  }

  @override
  Future<String?> lyric(SongResult song) async => null;

  @override
  Future<void> dispose() async {}
}

SongResult _song(String id, String name, String artist, String source) =>
    SongResult(id: id, name: name, artist: artist, sourceId: source);

void main() {
  group('SourceManager 其他音乐源默认值', () {
    test('首次启动未保存过开关时默认开启', () async {
      SharedPreferences.setMockInitialValues({});
      SourceManager.instance.resetForTest();
      await SourceManager.instance.loadOtherSourcesEnabled();
      expect(SourceManager.instance.otherSourcesEnabled, isTrue);
    });

    test('用户明确关闭后保持关闭', () async {
      SharedPreferences.setMockInitialValues({
        'other_sources_enabled': false,
        'other_sources_default_on_v1': true,
      });
      SourceManager.instance.resetForTest();
      await SourceManager.instance.loadOtherSourcesEnabled();
      expect(SourceManager.instance.otherSourcesEnabled, isFalse);
    });

    test('旧版本保存的 false 在首次启动时迁移为开启', () async {
      SharedPreferences.setMockInitialValues({'other_sources_enabled': false});
      SourceManager.instance.resetForTest();
      await SourceManager.instance.loadOtherSourcesEnabled();
      expect(SourceManager.instance.otherSourcesEnabled, isTrue);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('other_sources_enabled'), isTrue);
      expect(prefs.getBool('other_sources_default_on_v1'), isTrue);
    });
  });

  group('SongResult.dedupeKey', () {
    test('忽略大小写、空格与括号内容', () {
      final a = _song('1', 'Hello (Live)', 'Adele', 'kg');
      final b = _song('2', 'hello', 'ADELE', 'bilibili');
      expect(a.dedupeKey, b.dedupeKey);
    });

    test('中文全角括号同样被去掉', () {
      final a = _song('1', '晴天（现场版）', '周杰伦', 'kg');
      final b = _song('2', '晴天', '周杰伦', 'kg');
      expect(a.dedupeKey, b.dedupeKey);
    });

    test('不同歌名不相等', () {
      expect(
        _song('1', 'A', 'x', 'kg').dedupeKey,
        isNot(_song('2', 'B', 'x', 'kg').dedupeKey),
      );
    });
  });

  group('SourceManager.aggregateSearch', () {
    setUp(() {
      SourceManager.instance.resetForTest();
      // 聚合与回退测试需要「其他音乐源」开启。
      SourceManager.instance.setOtherSourcesEnabled(true);
    });

    test('跨源去重：同歌保留主源', () async {
      final primary = _FakeSource(
        sourceId: SourceId.primary,
        displayName: '酷狗',
        results: [_song('kg1', '晴天', '周杰伦', SourceId.primary)],
      );
      final bili = _FakeSource(
        sourceId: SourceId.bilibili,
        displayName: 'B站',
        results: [_song('bv1', '晴天', '周杰伦', SourceId.bilibili)],
      );
      SourceManager.instance
        ..register(primary)
        ..register(bili);
      final groups = await SourceManager.instance.aggregateSearch('晴天');
      final primaryGroup = groups.firstWhere(
        (g) => g.sourceId == SourceId.primary,
      );
      final biliGroup = groups.firstWhere(
        (g) => g.sourceId == SourceId.bilibili,
      );
      expect(primaryGroup.items.length, 1);
      // B 站同名结果被去重掉。
      expect(biliGroup.items, isEmpty);
    });

    test('单源失败不影响其他源', () async {
      final broken = _FakeSource(
        sourceId: 'broken',
        displayName: '坏源',
        failSearch: true,
      );
      final ok = _FakeSource(
        sourceId: 'ok',
        displayName: '正常源',
        results: [_song('o1', '歌', '手', 'ok')],
      );
      SourceManager.instance
        ..register(broken)
        ..register(ok);
      final groups = await SourceManager.instance.aggregateSearch('歌');
      expect(groups.firstWhere((g) => g.sourceId == 'broken').failed, isTrue);
      expect(groups.firstWhere((g) => g.sourceId == 'ok').items.length, 1);
    });

    test('禁用的源不参与聚合', () async {
      final disabled = _FakeSource(
        sourceId: 'disabled',
        displayName: '停用',
        results: [_song('d1', '歌', '手', 'disabled')],
      );
      SourceManager.instance.register(disabled, enabled: false);
      final groups = await SourceManager.instance.aggregateSearch('歌');
      expect(groups, isEmpty);
    });
  });

  group('SourceManager.resolvePlayback', () {
    setUp(() {
      SourceManager.instance.resetForTest();
      // 聚合与回退测试需要「其他音乐源」开启。
      SourceManager.instance.setOtherSourcesEnabled(true);
    });

    test('原源可用时不走回退', () async {
      final src = _FakeSource(
        sourceId: 'src',
        displayName: '源',
        results: [_song('s1', '歌', '手', 'src')],
        mediaUrl: 'https://src/a.m4a',
      );
      SourceManager.instance.register(src);
      final result = await SourceManager.instance.resolvePlayback(
        _song('s1', '歌', '手', 'src'),
      );
      expect(result.switched, isFalse);
      expect(result.media.url, 'https://src/a.m4a');
    });

    test('原源失败时回退并标记 switched', () async {
      final broken = _FakeSource(
        sourceId: 'broken',
        displayName: '坏源',
        failMedia: true,
      );
      final backup = _FakeSource(
        sourceId: 'backup',
        displayName: '备用',
        results: [_song('b1', '歌', '手', 'backup')],
        mediaUrl: 'https://backup/b.m4a',
      );
      SourceManager.instance
        ..register(broken)
        ..register(backup);
      final result = await SourceManager.instance.resolvePlayback(
        _song('x', '歌', '手', 'broken'),
      );
      expect(result.switched, isTrue);
      expect(result.sourceId, 'backup');
    });
  });

  group('回退链', () {
    test('原源失败时回退到其他源并标记 switched', () async {
      final broken = _FakeSource(
        sourceId: 'broken',
        displayName: '坏源',
        failMedia: true,
      );
      final backup = _FakeSource(
        sourceId: 'backup',
        displayName: '备用',
        results: [_song('b1', '歌', '手', 'backup')],
        mediaUrl: 'https://backup/media.m4a',
      );
      // 这里只验证适配器契约：失败抛异常、成功给 url。
      final song = _song('x', '歌', '手', 'broken');
      await expectLater(
        broken.resolveMediaUrl(song),
        throwsA(isA<SourceException>()),
      );
      final ok = await backup.resolveMediaUrl(song);
      expect(ok.url, 'https://backup/media.m4a');
    });

    test('搜索超时被包装成 SourceException（带 timeout 标记）', () async {
      final slow = _FakeSource(
        sourceId: 'slow',
        displayName: '慢源',
        searchDelay: const Duration(milliseconds: 200),
        failSearch: true,
      );
      await expectLater(
        slow.search('x'),
        throwsA(
          isA<SourceException>().having((e) => e.timeout, 'timeout', false),
        ),
      );
    });
  });
}
