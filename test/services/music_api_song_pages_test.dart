import 'package:flutter_test/flutter_test.dart';
import 'package:coolquack_music/core/api_client_interface.dart';
import 'package:coolquack_music/services/music_api.dart';

List<Map<String, dynamic>> _playlistItems(int total, {int hashlessCount = 0}) {
  return List.generate(total, (index) {
    final hasHash = index >= hashlessCount;
    return <String, dynamic>{
      'name': '歌曲$index',
      'fileid': index,
      'timelen': 180000,
      if (hasHash) 'hash': 'hash_$index',
    };
  });
}

List<Map<String, dynamic>> _albumItems(int total, {int hashlessCount = 0}) {
  return List.generate(total, (index) {
    final hasHash = index >= hashlessCount;
    return <String, dynamic>{
      'base': {
        'audio_name': '歌曲$index',
        'author_name': '歌手',
        'album_id': 'album_1',
      },
      'audio_info': {if (hasHash) 'hash': 'hash_$index', 'duration': 180000},
      'album_info': {'album_name': '专辑', 'cover': 'https://example.com/c.jpg'},
    };
  });
}

class _FakeSongPageApiClient implements ApiClientInterface {
  _FakeSongPageApiClient({
    required this.playlistItems,
    required this.albumItems,
  });

  final List<Map<String, dynamic>> playlistItems;
  final List<Map<String, dynamic>> albumItems;

  @override
  String? token;
  @override
  String? t1;
  @override
  String? sessionId;

  @override
  Future<dynamic> get(
    String path, [
    Map<String, Object?> query = const {},
  ]) async {
    final page = (query['page'] as int?) ?? 1;
    final pageSize = (query['pagesize'] as int?) ?? 80;
    final start = (page - 1) * pageSize;
    switch (path) {
      case '/playlist/track/all':
        return <String, dynamic>{
          'songs': playlistItems.skip(start).take(pageSize).toList(),
        };
      case '/playlist/track/all/new':
        final info = playlistItems
            .map(
              (item) => <String, dynamic>{
                'fileid': item['fileid'],
                'name': '歌手 - ${item['name']}.mp3',
                'singerinfo': [
                  {'id': 0, 'name': ''},
                ],
                'timelen': item['timelen'],
              },
            )
            .toList();
        return <String, dynamic>{
          'count': info.length,
          'info': info.skip(start).take(pageSize).toList(),
        };
      case '/album/songs':
        return albumItems.skip(start).take(pageSize).toList();
      default:
        throw ArgumentError('Unexpected path: $path');
    }
  }

  @override
  Future<dynamic> post(
    String path, {
    Map<String, Object?> query = const {},
    Map<String, Object?>? body,
  }) async => throw UnimplementedError();

  @override
  void close() {}
}

void main() {
  group('歌单曲目分页的原始条数口径', () {
    late MusicApi api;

    setUp(() {
      api = MusicApi(
        _FakeSongPageApiClient(
          playlistItems: _playlistItems(530, hashlessCount: 9),

          albumItems: _albumItems(120, hashlessCount: 3),
        ),
      );
    });

    test('playlistSongPage：songs 过滤无 hash，allSongs 保留原始顺序', () async {
      final page = await api.playlistSongPage('pl_1', page: 1, pageSize: 50);

      expect(page.rawItemCount, 50);
      expect(page.songs.length, 41);
      expect(page.songs.every((song) => song.hash.isNotEmpty), isTrue);
      expect(page.unavailableCount, 9);

      expect(page.orderedSongs.length, 50);
      expect(
        page.orderedSongs.take(9).every((song) => song.hash.isEmpty),
        isTrue,
      );
      expect(page.orderedSongs[9].hash, 'hash_9');
      expect(page.orderedSongs.first.title, '歌曲0');
    });

    test('playlistSongsPageAll：翻满所有页并累计原始条数', () async {
      final page = await api.playlistSongsPageAll('pl_1');

      expect(page.rawItemCount, 530);
      expect(page.songs.length, 521);
      expect(page.orderedSongs.length, 530);
      expect(page.orderedSongs.where((song) => song.hash.isEmpty).length, 9);
    });

    test('playlistSongs(fetchAll:true) 行为不变：返回全部可播放曲目', () async {
      final songs = await api.playlistSongs('pl_1', fetchAll: true);

      expect(songs.length, 521);
    });

    test('albumSongsPageAll：songs 过滤无 hash，allSongs 保留原始顺序', () async {
      final page = await api.albumSongsPageAll('album_1');

      expect(page.rawItemCount, 120);
      expect(page.songs.length, 117);
      expect(page.orderedSongs.length, 120);
      expect(
        page.orderedSongs.take(3).every((song) => song.hash.isEmpty),
        isTrue,
      );
      expect(page.orderedSongs[3].hash, 'hash_3');
    });

    test('albumSongs：翻满所有页返回可播放曲目', () async {
      final songs = await api.albumSongs('album_1');

      expect(songs.length, 117);
    });

    test('includeShieldedMeta：下架曲用 cloudlist 文件名补全歌名/歌手，hash 仍为空', () async {
      final page = await api.playlistSongPage(
        'collection_3_1_99_0',
        page: 1,
        pageSize: 50,
        includeShieldedMeta: true,
        listId: '99',
      );

      expect(page.rawItemCount, 50);
      expect(page.songs.length, 41);

      expect(page.orderedSongs.length, 50);
      final first = page.orderedSongs.first;
      expect(first.hash, isEmpty);
      expect(first.title, '歌曲0');
      expect(first.artist, '歌手');
      expect(page.orderedSongs[9].hash, 'hash_9');
    });

    test('playlistSongsPageAll(includeShieldedMeta)：全量下架曲均补全名称', () async {
      final page = await api.playlistSongsPageAll(
        'collection_3_1_99_0',
        includeShieldedMeta: true,
      );

      expect(page.rawItemCount, 530);
      expect(page.songs.length, 521);
      expect(page.orderedSongs.length, 530);
      expect(page.orderedSongs.where((song) => song.hash.isEmpty).length, 9);
      expect(
        page.orderedSongs
            .where((song) => song.hash.isEmpty)
            .every((song) => song.title != '未知歌曲' && song.artist == '歌手'),
        isTrue,
      );
    });
  });
}
