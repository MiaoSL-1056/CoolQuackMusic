import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../controllers/auth_controller.dart';
import '../../controllers/player_controller.dart';
import '../../models/music_models.dart';
import '../../models/playlist.dart';
import '../../services/music_api.dart';
import '../pages/artist_detail_page.dart';
import '../pages/playlist_detail_page.dart';
import '../widgets/song_action_sheets.dart';
import '../widgets/song_share.dart';
import '../widgets/toast.dart';

/// CQ 歌曲行共用操作面板；长按与右侧更多按钮走同一组动作。
Future<void> showCoolSongActions({
  required BuildContext context,
  required Song song,
  required MusicApi api,
  required AuthController auth,
  required PlayerController player,
}) {
  return showSongActionSheet(
    context: context,
    song: song,
    actions: [
      SongSheetAction(
        icon: Icons.queue_music_rounded,
        title: '下一首播放',
        onTap: () => addSongToQueueWithFeedback(
          context: context,
          player: player,
          song: song,
        ),
      ),
      SongSheetAction(
        icon: Icons.playlist_add_rounded,
        title: '添加到歌单',
        onTap: () => showAddToPlaylistSheet(
          context: context,
          auth: auth,
          song: song,
        ),
      ),
      SongSheetAction(
        icon: Icons.share_rounded,
        title: '分享歌曲',
        onTap: () => copySongShareText(song),
      ),
      SongSheetAction(
        icon: Icons.person_rounded,
        title: '查看歌手',
        onTap: () {
          final artist = song.artists.where((item) => item.name.isNotEmpty).firstOrNull;
          if (artist == null) {
            Clipboard.setData(ClipboardData(text: song.artist));
            Toast.success('已复制歌手名：${song.artist}');
            return;
          }
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => ArtistDetailPage(
                api: api,
                auth: auth,
                artist: artist,
                player: player,
              ),
            ),
          );
        },
      ),
      if (song.albumId?.isNotEmpty == true && song.albumName?.isNotEmpty == true)
        SongSheetAction(
          icon: Icons.album_rounded,
          title: '查看专辑',
          onTap: () {
            final albumId = song.albumId!;
            Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => PlaylistDetailPage(
                  api: api,
                  auth: auth,
                  player: player,
                  playlist: PlaylistSummary(
                    id: albumId,
                    title: song.albumName!,
                    subtitle: song.artist,
                    coverUrl: song.coverUrl,
                    sourceListId: albumId,
                  ),
                ),
              ),
            );
          },
        ),
      if (player.downloadController != null)
        SongSheetAction(
          icon: player.downloadController!.isDownloaded(song)
              ? Icons.download_done_rounded
              : Icons.download_rounded,
          title: player.downloadController!.isDownloaded(song) ? '已下载' : '下载',
          onTap: () => player.downloadController!
              .download(song, player.audioQuality),
        ),
    ],
  );
}
