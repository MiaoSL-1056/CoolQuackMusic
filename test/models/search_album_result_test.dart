import 'package:flutter_test/flutter_test.dart';
import 'package:coolquack_music/models/music_models.dart';

void main() {
  group('SearchAlbumResult.fromJson 字段契约', () {
    test('按 api.json 的 SearchAlbumItem 真实形状解析出全部展示字段', () {
      final album = SearchAlbumResult.fromJson({
        'albumid': 123456789,
        'albumname': '范特西',
        'singer': '周杰伦',
        'songcount': '10',
        'publish_time': '2001-09-14',
        'ostremark': '',
        'img': 'https://imge.kugou.com/album/{size}/abc.jpg',
        'status': 0,
      });

      expect(album.albumId, '123456789');
      expect(album.albumName, '范特西');

      expect(album.artistName, '周杰伦');
      expect(album.songCount, 10);

      expect(album.coverUrl, contains('/480/'));
      expect(album.coverUrl, isNot(contains('{size}')));
    });

    test('albumid 为字符串时同样解析（网关声明 int|string 双类型）', () {
      final album = SearchAlbumResult.fromJson({
        'albumid': '99887766',
        'albumname': '叶惠美',
        'singer': '周杰伦',
      });

      expect(album.albumId, '99887766');
      expect(album.artistName, '周杰伦');
    });

    test('保留 singername / author_name 兜底，兼容其他专辑来源', () {
      expect(
        SearchAlbumResult.fromJson({
          'albumid': '1',
          'singername': 'A',
        }).artistName,
        'A',
      );
      expect(
        SearchAlbumResult.fromJson({
          'albumid': '1',
          'author_name': 'B',
        }).artistName,
        'B',
      );
      expect(
        SearchAlbumResult.fromJson({
          'albumid': '1',
          'singer_name': 'C',
        }).artistName,
        'C',
      );

      expect(
        SearchAlbumResult.fromJson({
          'albumid': '1',
          'singer': '真实',
          'singername': '兜底',
        }).artistName,
        '真实',
      );
    });

    test('字段缺失时不抛异常，给出稳定的默认值', () {
      final album = SearchAlbumResult.fromJson(const {});

      expect(album.albumId, '');
      expect(album.albumName, '未知专辑');
      expect(album.artistName, '');
      expect(album.coverUrl, isNull);
      expect(album.songCount, 0);
    });

    test('albumId 为空是调用方的过滤条件（专辑 tab 靠它判空）', () {
      final album = SearchAlbumResult.fromJson({'albumid': '0'});
      expect(album.albumId, '0');
      expect(album.albumId.isNotEmpty, isTrue);
    });
  });
}
