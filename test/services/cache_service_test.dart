import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:coolquack_music/services/cache_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('getCacheSize/getCacheCount 与 clearAllCache 覆盖同一批 key', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'cache_home': '{"savedAt":1,"payload":{}}',
      'cache_playlist_42': '{"savedAt":1,"payload":{}}',

      'coolquack_cached_playlists_42': '[{"id":"a"},{"id":"b"}]',

      'coolquack_token': 'secret',
      'coolquack_liked_hashes': '[]',
    });

    final service = CacheService();
    expect(await service.getCacheCount(), 3);
    expect(await service.getCacheSize(), greaterThan(0));

    await service.clearAllCache();

    expect(await service.getCacheCount(), 0);
    expect(await service.getCacheSize(), 0);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('coolquack_token'), 'secret');
    expect(prefs.getString('coolquack_liked_hashes'), '[]');
    expect(
      prefs.getKeys(),
      unorderedEquals(<String>['coolquack_token', 'coolquack_liked_hashes']),
    );
  });

  test('按账号清理只动该账号的用户缓存，保留全站内容缓存与首页缓存', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'cache_home': '{}',
      'cache_user_42': '{}',
      'cache_user_playlists_42': '{}',
      'cache_user_playlists_43': '{}',

      'cache_playlist_42': '{}',
      'cache_artist_42': '{}',
      'coolquack_cached_playlists_42': '[]',
    });

    final service = CacheService();

    await service.clearUserCache(null);
    await service.clearUserCache('');

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('cache_user_playlists_42'), '{}');
    expect(prefs.getString('cache_user_playlists_43'), '{}');

    await service.clearUserCache('42');

    expect(prefs.getString('cache_user_42'), isNull);
    expect(prefs.getString('cache_user_playlists_42'), isNull);
    expect(
      prefs.getString('cache_user_playlists_43'),
      '{}',
      reason: '别的账号的用户缓存不得被连带清掉',
    );
    expect(prefs.getString('cache_home'), '{}');
    expect(prefs.getString('cache_playlist_42'), '{}');
    expect(prefs.getString('cache_artist_42'), '{}');
  });
}
