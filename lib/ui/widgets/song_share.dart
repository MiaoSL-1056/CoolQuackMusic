import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart';

import '../../models/music_models.dart';
import 'toast.dart';

String buildSongShareText(Song song) {
  final album = song.albumName?.trim() ?? '';
  final albumSegment = album.isEmpty ? '' : '（专辑：$album）';

  final hasTitle = song.title.trim().isNotEmpty;
  final hasArtist = song.artist.trim().isNotEmpty;
  final displayTitle = hasTitle ? song.title : '未知歌曲';
  final artistSegment = hasArtist ? ' - ${song.artist}' : '';
  return '歌曲：《$displayTitle》$artistSegment$albumSegment';
}

Future<void> copySongShareText(Song song) async {
  try {
    await Clipboard.setData(ClipboardData(text: buildSongShareText(song)));
  } catch (error) {
    debugPrint('[SongShare] 写入剪贴板失败: $error');
    Toast.error('复制失败，请稍后重试');
    return;
  }
  Toast.success('已复制歌曲分享信息到剪贴板');
}
