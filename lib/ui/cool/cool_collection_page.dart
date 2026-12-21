import 'package:flutter/material.dart';

import '../../controllers/auth_controller.dart';
import '../../controllers/player_controller.dart';
import '../../models/music_models.dart';
import '../../services/music_api.dart';
import '../pages/login_page.dart';
import '../player/song_tap_handler.dart';
import '../widgets/song_action_sheets.dart';
import 'cool_widgets.dart';

/// 默认开屏：极简收藏页。单列收藏歌曲，不展示管理菜单/扫描/统计。
class CoolCollectionPage extends StatefulWidget {
  const CoolCollectionPage({
    super.key,
    required this.api,
    required this.auth,
    required this.player,
    this.topPadding = 0,
  });

  final MusicApi api;
  final AuthController auth;
  final PlayerController player;
  final double topPadding;

  @override
  State<CoolCollectionPage> createState() => _CoolCollectionPageState();
}

class _CoolCollectionPageState extends State<CoolCollectionPage> {
  Future<List<Song>>? _future;
  String? _playlistId;

  @override
  void initState() {
    super.initState();
    _playlistId = widget.auth.likedPlaylist?.id;
    _future = _load();
    widget.auth.addListener(_onAuthChanged);
  }

  @override
  void dispose() {
    widget.auth.removeListener(_onAuthChanged);
    super.dispose();
  }

  void _onAuthChanged() {
    final id = widget.auth.likedPlaylist?.id;
    if (id == _playlistId) return;
    if (!mounted) return;
    setState(() {
      _playlistId = id;
      _future = _load();
    });
  }

  Future<List<Song>> _load() {
    final liked = widget.auth.likedPlaylist;
    if (liked == null) return Future.value(const []);
    return widget.api.playlistSongs(liked.id, fetchAll: true);
  }

  void _refresh() {
    setState(() => _future = _load());
  }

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

  Future<void> _addToPlaylist(Song song) async {
    await showAddToPlaylistSheet(
      context: context,
      auth: widget.auth,
      song: song,
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Song>>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return const Center(
            child: SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2.2),
            ),
          );
        }
        if (snapshot.hasError) {
          return ListView(
            padding: EdgeInsets.fromLTRB(22, widget.topPadding + 40, 22, 140),
            children: [
              CoolEmpty(message: '收藏加载失败\n${snapshot.error}'),
              Center(
                child: CoolPill(
                  label: '重试',
                  icon: Icons.refresh_rounded,
                  onTap: _refresh,
                ),
              ),
            ],
          );
        }
        final songs = snapshot.data ?? const <Song>[];
        if (songs.isEmpty) {
          return _empty();
        }
        return RefreshIndicator(
          onRefresh: () async => _refresh(),
          child: ListView.builder(
            padding: EdgeInsets.only(top: widget.topPadding + 6, bottom: 140),
            physics: const AlwaysScrollableScrollPhysics(),
            itemCount: songs.length,
            itemBuilder: (context, i) {
              final song = songs[i];
              return CoolSongRow(
                song: song,
                coverSize: 52,
                onTap: () => _play(song, songs),
                trailing: CoolPress(
                  scale: .9,
                  onTap: () => _addToPlaylist(song),
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Icon(
                      Icons.playlist_add_rounded,
                      size: 18,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }

  Widget _empty() {
    final loggedIn = widget.auth.isLoggedIn;
    return ListView(
      padding: EdgeInsets.fromLTRB(22, widget.topPadding + 80, 22, 140),
      children: [
        CoolEmpty(
          message: loggedIn ? '还没有收藏歌曲' : '登录后同步你的收藏歌曲',
          icon: Icons.favorite_rounded,
        ),
        if (!loggedIn)
          Center(
            child: CoolPill(
              label: '去登录',
              icon: Icons.login_rounded,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => LoginPage(
                    auth: widget.auth,
                    api: widget.api,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
