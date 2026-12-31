import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_config.dart';
import 'prefs_compaction.dart';

class LegacyMigration {
  const LegacyMigration._();

  static const _oldDownloadsDirName = AppConfig.legacyDownloadDirName;

  static const _oldPlayCacheDirName = AppConfig.legacyPlayCacheDirName;

  static const _exactKeys = <String, String>{
    'ka_music_token': 'coolquack_token',
    'ka_music_t1': 'coolquack_t1',
    'ka_music_session_id': 'coolquack_session_id',
    'ka_music_user_id': 'coolquack_user_id',
    'ka_music_liked_hashes': 'coolquack_liked_hashes',
    'ka_music_cached_playlists': 'coolquack_cached_playlists',
    'ka_music_playlist_empty_count': 'coolquack_playlist_empty_count',
    'ka_music_downloads_index': 'coolquack_downloads_index',
    'ka_music_play_cache_index': 'coolquack_play_cache_index',
  };

  static const _prefixPairs = <(String, String)>[
    ('ka_music_cached_playlists', 'coolquack_cached_playlists'),
    ('ka_music_playlist_empty_count', 'coolquack_playlist_empty_count'),
  ];

  static const _oldLinuxAppId = 'com.hoilai.mm.music';

  static const _oldLinuxBinaryName = 'kgka_music_hl';

  static const _newLinuxAppId = 'top.famlife.coolquack';

  static const _oldMacosBundleId = 'com.example.kgkaMusicHl';

  static const _newMacosBundleId = 'top.famlife.coolquack';

  static Future<void> run({bool includePlatformDataDirs = true}) async {
    final migrationWatch = Stopwatch()..start();

    if (includePlatformDataDirs) {
      final platformWatch = Stopwatch()..start();
      try {
        await _migratePlatformDataDirs();
      } catch (error, stack) {
        debugPrint('[KGGM][migration] 平台数据目录迁移异常（已跳过）: $error\n$stack');
      }
      debugPrint('[startup] 迁移-平台目录 +${platformWatch.elapsedMilliseconds}ms');

      final compactionWatch = Stopwatch()..start();
      await PrefsCompaction.runIfNeeded();
      debugPrint(
        '[startup] 迁移-prefs 瘦身 +${compactionWatch.elapsedMilliseconds}ms',
      );
    }
    SharedPreferences? prefs;
    try {
      final prefsWatch = Stopwatch()..start();
      prefs = await SharedPreferences.getInstance();
      final keys = prefs.getKeys();
      var stringChars = 0;
      for (final key in keys) {
        final value = prefs.get(key);
        if (value is String) stringChars += value.length;
      }
      debugPrint(
        '[startup] prefs 读取 +${prefsWatch.elapsedMilliseconds}ms '
        'keys=${keys.length} stringChars=$stringChars',
      );
      final keyMigrationWatch = Stopwatch()..start();
      await _migratePrefKeys(prefs);
      debugPrint(
        '[startup] 迁移-旧键扫描 +${keyMigrationWatch.elapsedMilliseconds}ms',
      );
    } catch (error, stack) {
      debugPrint('[KGGM][migration] 旧键迁移异常（已跳过）: $error\n$stack');
    }
    if (prefs == null) return;

    try {
      await _migrateDownloadsDir(prefs);
    } catch (error, stack) {
      debugPrint('[KGGM][migration] 下载目录迁移异常（已跳过）: $error\n$stack');
    }
    try {
      await _migratePlayCacheDir(prefs);
    } catch (error, stack) {
      debugPrint('[KGGM][migration] 播放缓存目录迁移异常（已跳过）: $error\n$stack');
    }
    debugPrint('[startup] 迁移总计 +${migrationWatch.elapsedMilliseconds}ms');
  }

  static Future<void> _migratePrefKeys(SharedPreferences prefs) async {
    final keys = prefs.getKeys();

    for (final entry in _exactKeys.entries) {
      if (keys.contains(entry.key)) {
        await _copyPref(prefs, entry.key, entry.value);
      }
    }

    for (final (oldPrefix, newPrefix) in _prefixPairs) {
      for (final key in keys) {
        if (key.startsWith(oldPrefix) && !_exactKeys.containsKey(key)) {
          await _copyPref(
            prefs,
            key,
            newPrefix + key.substring(oldPrefix.length),
          );
        }
      }
    }
  }

  static Future<void> _copyPref(
    SharedPreferences prefs,
    String from,
    String to,
  ) async {
    final value = prefs.get(from);
    if (value == null) return;
    if (prefs.containsKey(to)) {
      await prefs.remove(from);
      return;
    }
    final ok = switch (value) {
      final String s => await prefs.setString(to, s),
      final bool b => await prefs.setBool(to, b),
      final int i => await prefs.setInt(to, i),
      final double d => await prefs.setDouble(to, d),
      final List<String> l => await prefs.setStringList(to, l),
      _ => false,
    };
    if (ok) {
      await prefs.remove(from);
    } else {
      debugPrint('[KGGM][migration] 迁移键 $from → $to 写入失败，保留旧键');
    }
  }

  static Future<void> _migrateDownloadsDir(SharedPreferences prefs) async {
    final parent = await _downloadsParentDir();
    if (parent == null) return;
    await _migrateDir(
      prefs,
      oldPath: '${parent.path}${Platform.pathSeparator}$_oldDownloadsDirName',
      newPath:
          '${parent.path}${Platform.pathSeparator}${AppConfig.downloadDirName}',
      indexKey: 'coolquack_downloads_index',
      oldName: _oldDownloadsDirName,
      newName: AppConfig.downloadDirName,
    );
  }

  static Future<void> _migratePlayCacheDir(SharedPreferences prefs) async {
    Directory? base;
    try {
      base = await getTemporaryDirectory();
    } catch (_) {}
    if (base == null) return;
    await _migrateDir(
      prefs,
      oldPath: '${base.path}${Platform.pathSeparator}$_oldPlayCacheDirName',
      newPath:
          '${base.path}${Platform.pathSeparator}${AppConfig.playCacheDirName}',
      indexKey: 'coolquack_play_cache_index',
      oldName: _oldPlayCacheDirName,
      newName: AppConfig.playCacheDirName,
    );
  }

  static Future<Directory?> _downloadsParentDir() async {
    try {
      if (Platform.isAndroid) {
        final external = await getExternalStorageDirectory();
        if (external != null) return external;
        return await getApplicationDocumentsDirectory();
      }
      if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
        final downloads = await getDownloadsDirectory();
        if (downloads != null) return downloads;
      }
      return await getApplicationDocumentsDirectory();
    } catch (_) {
      return null;
    }
  }

  static Future<void> _migrateDir(
    SharedPreferences prefs, {
    required String oldPath,
    required String newPath,
    required String indexKey,
    required String oldName,
    required String newName,
  }) async {
    final oldDir = Directory(oldPath);
    final newDir = Directory(newPath);
    if (!await oldDir.exists()) {
      await _rewriteIndex(prefs, indexKey, oldName, newName);
      return;
    }
    if (await newDir.exists() && await _directoryHasEntries(newDir)) {
      debugPrint('[KGGM][migration] $oldName 与 $newName 并存，跳过目录合并');
      return;
    }
    try {
      if (await newDir.exists()) await newDir.delete();
      await oldDir.rename(newPath);
      await _rewriteIndex(prefs, indexKey, oldName, newName);
      debugPrint('[KGGM][migration] 已迁移目录 $oldName → $newName');
    } catch (error) {
      debugPrint('[KGGM][migration] 目录 $oldName 迁移失败（保留旧路径）: $error');
    }
  }

  static Future<bool> _directoryHasEntries(Directory dir) async {
    try {
      return dir.listSync(recursive: false, followLinks: false).isNotEmpty;
    } catch (_) {
      return true;
    }
  }

  static Future<void> _rewriteIndex(
    SharedPreferences prefs,
    String indexKey,
    String oldName,
    String newName,
  ) async {
    final raw = prefs.getString(indexKey);
    if (raw == null || !raw.contains(oldName)) return;
    await prefs.setString(indexKey, raw.replaceAll(oldName, newName));
  }

  static Future<void> _migratePlatformDataDirs() async {
    if (Platform.isWindows) {
      await _migrateWindowsCompanyDirs();
    } else if (Platform.isLinux) {
      await _migrateLinuxDataDirs();
    } else if (Platform.isMacOS) {
      await _migrateMacosDataDirs();
    }
  }

  static Future<void> _migrateWindowsCompanyDirs() async {
    final env = Platform.environment;
    for (final (envKey, label) in [
      ('APPDATA', 'Roaming'),
      ('LOCALAPPDATA', 'Local'),
    ]) {
      final root = env[envKey];
      if (root == null || root.isEmpty) continue;
      final moves = windowsCompanyDirMoves(root, AppConfig.appName);
      await _moveDataDir(
        oldPath: moves.$1,
        newPath: moves.$2,
        label: '$label 应用数据目录（com.example → coolquack）',
      );
    }
  }

  @visibleForTesting
  static (String, String) windowsCompanyDirMoves(String root, String appName) {
    return ('$root\\com.example\\$appName', '$root\\coolquack\\$appName');
  }

  static Future<void> _migrateLinuxDataDirs() async {
    final env = Platform.environment;
    final dataHome = env['XDG_DATA_HOME'];
    final home = env['HOME'];
    if ((dataHome == null || dataHome.isEmpty) &&
        (home == null || home.isEmpty)) {
      return;
    }
    final base = linuxDataHome(dataHome, home);
    for (final (oldPath, newPath) in linuxDataDirMoves(dataHome, home)) {
      await _moveDataDir(
        oldPath: oldPath,
        newPath: newPath,
        label: 'Linux 数据目录（$base 内，改名前标识 → $_newLinuxAppId）',
      );
    }
  }

  @visibleForTesting
  static String linuxDataHome(String? xdgDataHome, String? home) {
    final dataHome = xdgDataHome;
    if (dataHome != null && dataHome.isNotEmpty) return dataHome;
    return '$home/.local/share';
  }

  @visibleForTesting
  static List<(String, String)> linuxDataDirMoves(
    String? xdgDataHome,
    String? home,
  ) {
    if ((xdgDataHome == null || xdgDataHome.isEmpty) &&
        (home == null || home.isEmpty)) {
      return const [];
    }
    final base = linuxDataHome(xdgDataHome, home);
    return [
      ('$base/$_oldLinuxAppId', '$base/$_newLinuxAppId'),
      ('$base/$_oldLinuxBinaryName', '$base/$_newLinuxAppId'),
    ];
  }

  static Future<void> _migrateMacosDataDirs() async {
    final home = Platform.environment['HOME'];
    if (home == null || home.isEmpty) return;

    final moves = macosDataDirMoves(home);
    await _moveDataDir(
      oldPath: moves['containers']!,
      newPath: moves['containersNew']!,
      label: 'macOS 沙盒容器目录（$_oldMacosBundleId → $_newMacosBundleId）',
    );

    await _moveDataDir(
      oldPath: moves['support']!,
      newPath: moves['supportNew']!,
      label:
          'macOS Application Support 目录（$_oldMacosBundleId → $_newMacosBundleId）',
    );

    final oldPlist = File(moves['prefs']!);
    final newPlist = File(moves['prefsNew']!);
    try {
      if (await oldPlist.exists() && !await newPlist.exists()) {
        await oldPlist.copy(newPlist.path);
        debugPrint(
          '[KGGM][migration] 已复制 macOS 偏好域 $_oldMacosBundleId → $_newMacosBundleId',
        );
      }
    } catch (error) {
      debugPrint('[KGGM][migration] macOS 偏好域复制失败: $error');
    }
  }

  @visibleForTesting
  static Map<String, String> macosDataDirMoves(String home) {
    final prefRoot = '$home/Library/Preferences';
    final supportRoot = '$home/Library/Application Support';
    return {
      'containers': '$home/Library/Containers/$_oldMacosBundleId',
      'containersNew': '$home/Library/Containers/$_newMacosBundleId',
      'support': '$supportRoot/$_oldMacosBundleId',
      'supportNew': '$supportRoot/$_newMacosBundleId',
      'prefs': '$prefRoot/$_oldMacosBundleId.plist',
      'prefsNew': '$prefRoot/$_newMacosBundleId.plist',
    };
  }

  static Future<void> _moveDataDir({
    required String oldPath,
    required String newPath,
    required String label,
  }) async {
    final oldDir = Directory(oldPath);
    final newDir = Directory(newPath);
    if (!await oldDir.exists()) return;
    try {
      if (await newDir.exists()) {
        if (await _directoryHasEntries(newDir)) {
          debugPrint('[KGGM][migration] $label：目标已存在且非空，跳过合并');
          return;
        }

        await newDir.delete();
      }

      final parent = newDir.parent;
      if (!await parent.exists()) await parent.create(recursive: true);
      await oldDir.rename(newPath);
      debugPrint('[KGGM][migration] 已迁移 $label');
    } catch (error) {
      debugPrint('[KGGM][migration] $label 迁移失败（保留旧路径）: $error');
    }
  }
}
