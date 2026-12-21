import 'package:flutter/material.dart';

import '../../controllers/auth_controller.dart';
import '../../controllers/download_controller.dart';
import '../../controllers/player_controller.dart';
import '../../models/music_models.dart';
import '../player/song_tap_handler.dart';
import 'cool_widgets.dart';

/// CoolQuack 简洁已下载页：单列已下载歌曲。
class CoolDownloadsPage extends StatefulWidget {
  const CoolDownloadsPage({
    super.key,
    required this.auth,
    required this.player,
    required this.downloads,
    this.topPadding = 0,
  });

  final AuthController auth;
  final PlayerController player;
  final DownloadController downloads;
  final double topPadding;

  @override
  State<CoolDownloadsPage> createState() => _CoolDownloadsPageState();
}

class _CoolDownloadsPageState extends State<CoolDownloadsPage> {
  void _play(Song song, List<Song> queue) {
    if (openPlayerIfSameSong(
      context,
      player: widget.player,
      auth: widget.auth,
      song: song,
    )) {
      return;
    }
    widget.player.playSong(song, queue: List<Song>.of(queue));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.downloads,
      builder: (context, _) {
        final songs = widget.downloads.downloadedSongs;
        if (songs.isEmpty) {
          return ListView(
            padding: EdgeInsets.fromLTRB(
              22,
              widget.topPadding + 60,
              22,
              140,
            ),
            children: const [
              CoolEmpty(message: '还没有已下载的歌曲', icon: Icons.download_rounded),
            ],
          );
        }
        return ListView.builder(
          padding: EdgeInsets.only(top: widget.topPadding + 6, bottom: 140),
          itemCount: songs.length,
          itemBuilder: (context, i) => CoolSongRow(
            song: songs[i],
            coverSize: 52,
            onTap: () => _play(songs[i], songs),
          ),
        );
      },
    );
  }
}
