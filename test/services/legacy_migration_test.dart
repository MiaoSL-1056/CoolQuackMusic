import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:coolquack_music/services/legacy_migration.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('精确键全部复制到 coolquack_* 并删除旧键', () async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('ka_music_token', 'tok-123');
    await prefs.setString('ka_music_t1', 't1-456');
    await prefs.setString('ka_music_session_id', 'sid');
    await prefs.setString('ka_music_user_id', 'uid');
    await prefs.setStringList('ka_music_liked_hashes', ['h1', 'h2']);

    await LegacyMigration.run(includePlatformDataDirs: false);

    expect(prefs.getString('coolquack_token'), 'tok-123');
    expect(prefs.getString('coolquack_t1'), 't1-456');
    expect(prefs.getString('coolquack_session_id'), 'sid');
    expect(prefs.getString('coolquack_user_id'), 'uid');
    expect(prefs.getStringList('coolquack_liked_hashes'), ['h1', 'h2']);
    expect(prefs.getKeys().where((k) => k.startsWith('ka_music')), isEmpty);
  });

  test('动态前缀键（用户歌单缓存）逐键改名', () async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('ka_music_cached_playlists_u1', 'A');
    await prefs.setInt('ka_music_playlist_empty_count_u1', 2);

    await LegacyMigration.run(includePlatformDataDirs: false);

    expect(prefs.getString('coolquack_cached_playlists_u1'), 'A');
    expect(prefs.getInt('coolquack_playlist_empty_count_u1'), 2);
    expect(prefs.containsKey('ka_music_cached_playlists_u1'), isFalse);
    expect(prefs.containsKey('ka_music_playlist_empty_count_u1'), isFalse);
  });

  test('新键已存在时以新键为准，仅清理旧键', () async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('ka_music_token', 'old');
    await prefs.setString('coolquack_token', 'new');

    await LegacyMigration.run(includePlatformDataDirs: false);

    expect(prefs.getString('coolquack_token'), 'new');
    expect(prefs.containsKey('ka_music_token'), isFalse);
  });

  test('重复执行幂等（迁移后的键不受影响）', () async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('ka_music_token', 'tok');

    await LegacyMigration.run(includePlatformDataDirs: false);

    await LegacyMigration.run(includePlatformDataDirs: false);

    expect(prefs.getString('coolquack_token'), 'tok');
  });

  test('索引仅复制不重写：宿主目录不可达时保留旧绝对路径', () async {
    final prefs = await SharedPreferences.getInstance();
    final index = jsonEncode([
      {
        'filePath':
            '/storage/emulated/0/Android/data/pkg/files'
            '/ka_music_downloads/a.mp3',
      },
    ]);
    await prefs.setString('ka_music_downloads_index', index);

    await LegacyMigration.run(includePlatformDataDirs: false);

    final migrated = prefs.getString('coolquack_downloads_index');
    expect(migrated, isNotNull);
    final decoded = jsonDecode(migrated!) as List;
    final path = (decoded.first as Map)['filePath'] as String;
    expect(path, contains('ka_music_downloads'));
  });

  group('平台数据目录路径计算', () {
    test('Windows：com.example\\时音 → coolquack\\时音（Roaming/Local 同构）', () {
      final (roamingOld, roamingNew) = LegacyMigration.windowsCompanyDirMoves(
        r'C:\Users\u\AppData\Roaming',
        '时音',
      );
      expect(roamingOld, r'C:\Users\u\AppData\Roaming\com.example\时音');
      expect(roamingNew, r'C:\Users\u\AppData\Roaming\coolquack\时音');

      final (localOld, localNew) = LegacyMigration.windowsCompanyDirMoves(
        r'C:\Users\u\AppData\Local',
        '时音',
      );
      expect(localOld, r'C:\Users\u\AppData\Local\com.example\时音');
      expect(localNew, r'C:\Users\u\AppData\Local\coolquack\时音');
    });

    test('Linux：XDG_DATA_HOME 优先，旧 app id 与旧二进制名双候选', () {
      final moves = LegacyMigration.linuxDataDirMoves(
        '/custom/data',
        '/home/u',
      );
      expect(moves, hasLength(2));
      expect(moves[0], (
        '/custom/data/com.hoilai.mm.music',
        '/custom/data/top.famlife.coolquack',
      ));
      expect(moves[1], (
        '/custom/data/kgka_music_hl',
        '/custom/data/top.famlife.coolquack',
      ));

      final fallback = LegacyMigration.linuxDataDirMoves(null, '/home/u');
      expect(fallback[0].$1, '/home/u/.local/share/com.hoilai.mm.music');
      expect(fallback[0].$2, '/home/u/.local/share/top.famlife.coolquack');

      expect(LegacyMigration.linuxDataDirMoves(null, null), isEmpty);
      expect(LegacyMigration.linuxDataDirMoves('', ''), isEmpty);
    });

    test('macOS：容器 / Application Support / Preferences plist 三路径', () {
      final moves = LegacyMigration.macosDataDirMoves('/Users/u');
      expect(
        moves['containers'],
        '/Users/u/Library/Containers/com.example.kgkaMusicHl',
      );
      expect(
        moves['containersNew'],
        '/Users/u/Library/Containers/top.famlife.coolquack',
      );
      expect(
        moves['support'],
        '/Users/u/Library/Application Support/com.example.kgkaMusicHl',
      );
      expect(
        moves['supportNew'],
        '/Users/u/Library/Application Support/top.famlife.coolquack',
      );
      expect(
        moves['prefs'],
        '/Users/u/Library/Preferences/com.example.kgkaMusicHl.plist',
      );
      expect(
        moves['prefsNew'],
        '/Users/u/Library/Preferences/top.famlife.coolquack.plist',
      );
    });
  });
}
