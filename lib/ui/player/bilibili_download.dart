import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../audio_source/bilibili/bilibili_source.dart';
import '../../audio_source/models.dart';
import '../../config/app_config.dart';
import '../widgets/toast.dart';

import '../cool/cool_sheet.dart';
/// 已下载视频的记录（本地索引，供「我的 → 已下载」列表展示）。
class BilibiliVideoStore {
  static const _key = 'bilibili_video_downloads';

  static Future<List<Map<String, dynamic>>> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw == null) return const [];
      final list = jsonDecode(raw);
      if (list is! List) return const [];
      return list
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList();
    } catch (_) {
      return const [];
    }
  }

  static Future<void> add(Map<String, dynamic> entry) async {
    final list = await load();
    final next = [entry, ...list];
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(next));
  }

  static Future<void> removeAt(int index) async {
    final list = await load();
    if (index < 0 || index >= list.length) return;
    list.removeAt(index);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(list));
  }
}

/// B站源的下载：视频 / 音乐。
///
/// 所有操作（开始 / 成功 / 失败）都用全局 Toast 提示，弹层之上也可见；
/// 视频下载走「直连 CDN 优先、代理兜底」，与播放页同一套线路策略。
class BilibiliDownload {
  static Future<String> _dir() async {
    final base = await getExternalStorageDirectory();
    final dir = Directory('${base!.path}/${AppConfig.downloadDirName}');
    await dir.create(recursive: true);
    return dir.path;
  }

  static String _safe(String name) =>
      name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();

  static String _baseName(String path) {
    final idx = path.lastIndexOf(Platform.pathSeparator);
    return idx < 0 ? path : path.substring(idx + 1);
  }

  static String _friendly(Object e) {
    var text = e.toString();
    if (text.startsWith('Exception: ')) {
      text = text.substring('Exception: '.length);
    }
    text = text.replaceFirst(RegExp(r'^\[bilibili\]\s*'), '');
    if (text.length > 60) text = '${text.substring(0, 60)}…';
    return text;
  }

  static Future<void> downloadAudio({
    required BuildContext context,
    required SongResult song,
  }) async {
    Toast.info('正在获取音频列表…');
    final source = BilibiliSource();
    List<Map<String, dynamic>> options;
    try {
      options = await source.audioOptions(song);
    } catch (e) {
      Toast.error('音频列表获取失败：${_friendly(e)}');
      return;
    } finally {
      await source.dispose();
    }
    if (!context.mounted) return;
    if (options.isEmpty) {
      Toast.info('该视频没有可下载的音频');
      return;
    }
    final picked = await showCoolBottomSheet<Map<String, dynamic>>(
      context: context,
      showDragHandle: true,
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text(
                '选择下载音质',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
              ),
            ),
            for (final o in options)
              ListTile(
                leading: const Icon(Icons.music_note),
                title: Text(optionLabel(o)),
                subtitle: Text(optionBandwidthText(o)),
                onTap: () => Navigator.of(context).pop(o),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (picked == null) return;
    await downloadAudioOption(context: context, song: song, option: picked);
  }

  /// 音频音质选项的展示文案（B 站下载弹层共用）。
  static String optionLabel(Map<String, dynamic> o) =>
      '${o['label'] ?? o['id'] ?? '音频'}';

  /// 音频码率展示（如 `132 kbps`）。
  static String optionBandwidthText(Map<String, dynamic> o) =>
      '${((int.tryParse('${o['bandwidth'] ?? 0}') ?? 0) / 1000).toStringAsFixed(0)} kbps';

  /// 下载已选定的音频轨道（B 站下载弹层里点具体音质时直接调用）。
  static Future<void> downloadAudioOption({
    required BuildContext context,
    required SongResult song,
    required Map<String, dynamic> option,
  }) async {
    final source = BilibiliSource();
    try {
      final dir = await _dir();
      final mime = (option['mime'] ?? '').toString();
      final ext = mime.contains('flac')
          ? 'flac'
          : (mime.contains('mpeg') ? 'mp3' : 'm4a');
      final name = _safe(song.name);
      final target = '$dir/${name.isEmpty ? song.id : name}.$ext';
      Toast.info('开始下载音频：${_baseName(target)}');
      await source.downloadAudio(song, option, target);
      Toast.success('音频已保存：${_baseName(target)}');
    } catch (e) {
      Toast.error('音频下载失败：${_friendly(e)}');
    } finally {
      await source.dispose();
    }
  }

  static Future<void> downloadVideo({
    required BuildContext context,
    required SongResult song,
    required int quality,
    int? cid,
  }) async {
    final source = BilibiliSource();
    try {
      final name = _safe(song.name);
      final dir = await _dir();
      final target = '$dir/${name.isEmpty ? song.id : name}.mp4';
      Toast.info('开始下载视频：${_baseName(target)}');
      final sources = await source.resolveVideoSources(
        song,
        qn: quality,
        cid: cid,
      );
      Object? lastError;
      var saved = false;
      for (final media in sources) {
        final client = HttpClient();
        IOSink? sink;
        try {
          final req = await client
              .getUrl(Uri.parse(media.url))
              .timeout(const Duration(seconds: 10));
          media.headers.forEach(req.headers.set);
          final resp = await req.close().timeout(const Duration(seconds: 20));
          if (resp.statusCode < 200 || resp.statusCode >= 300) {
            throw Exception('HTTP ${resp.statusCode}');
          }
          sink = File(target).openWrite();
          await for (final chunk in resp) {
            sink.add(chunk);
          }
          await sink.flush();
          await sink.close();
          sink = null;
          saved = true;
          break;
        } catch (e) {
          lastError = e;
          try {
            await sink?.close();
          } catch (_) {}
          // 直连失败时清掉半截文件，换代理线路重下。
          try {
            final f = File(target);
            if (await f.exists()) await f.delete();
          } catch (_) {}
        } finally {
          client.close(force: true);
        }
      }
      if (!saved) {
        throw lastError ?? Exception('视频下载失败');
      }
      await BilibiliVideoStore.add({
        'name': song.name,
        'artist': song.artist,
        'cover': song.coverUrl ?? '',
        'bvid': song.id,
        'path': target,
        'quality': quality,
      });
      Toast.success('视频已保存：${_baseName(target)}');
    } catch (e) {
      Toast.error('视频下载失败：${_friendly(e)}');
    } finally {
      await source.dispose();
    }
  }
}
