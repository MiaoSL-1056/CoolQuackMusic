import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../audio_source/bilibili/bilibili_source.dart';
import '../../audio_source/models.dart';
import '../../config/app_config.dart';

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
      return list.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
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
class BilibiliDownload {
  static Future<String> _dir() async {
    final base = await getExternalStorageDirectory();
    final dir = Directory(
      '${base!.path}/${AppConfig.downloadDirName}',
    );
    await dir.create(recursive: true);
    return dir.path;
  }

  static String _safe(String name) =>
      name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();

  static Future<void> downloadAudio({
    required BuildContext context,
    required SongResult song,
  }) async {
    final source = BilibiliSource();
    try {
      final options = await source.audioOptions(song);
      if (!context.mounted) return;
      if (options.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('该视频没有可下载的音频')),
        );
        return;
      }
      final picked = await showModalBottomSheet<Map<String, dynamic>>(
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
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              for (final o in options)
                ListTile(
                  leading: const Icon(Icons.music_note),
                  title: Text('${o['label'] ?? o['id'] ?? '音频'}'),
                  subtitle: Text(
                    '${((int.tryParse('${o['bandwidth'] ?? 0}') ?? 0) / 1000).toStringAsFixed(0)} kbps',
                  ),
                  onTap: () => Navigator.of(context).pop(o),
                ),
            ],
          ),
        ),
      );
      if (picked == null) return;
      final dir = await _dir();
      final mime = (picked['mime'] ?? '').toString();
      final ext = mime.contains('flac')
          ? 'flac'
          : (mime.contains('mpeg') ? 'mp3' : 'm4a');
      final name = _safe(song.name);
      final target =
          '$dir/${name.isEmpty ? song.id : name}.$ext';
      await source.downloadAudio(song, picked, target);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('音频已保存：$target')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('下载失败：$e')),
        );
      }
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
      final media = await source.resolveVideoUrl(song, qn: quality, cid: cid);
      final dir = await _dir();
      final name = _safe(song.name);
      final target = '$dir/${name.isEmpty ? song.id : name}.mp4';
      final client = HttpClient();
      final req = await client.getUrl(Uri.parse(media.url));
      media.headers.forEach(req.headers.set);
      final resp = await req.close();
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        throw Exception('HTTP ${resp.statusCode}');
      }
      final sink = File(target).openWrite();
      await for (final chunk in resp) {
        sink.add(chunk);
      }
      await sink.close();
      client.close();
      await BilibiliVideoStore.add({
        'name': song.name,
        'artist': song.artist,
        'cover': song.coverUrl ?? '',
        'bvid': song.id,
        'path': target,
        'quality': quality,
      });
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('视频已保存：$target')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('视频下载失败：$e')),
        );
      }
    } finally {
      await source.dispose();
    }
  }
}
