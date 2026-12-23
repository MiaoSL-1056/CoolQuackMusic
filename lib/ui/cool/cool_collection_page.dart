import 'package:flutter/material.dart';

import '../../controllers/auth_controller.dart';
import '../../controllers/player_controller.dart';
import '../../models/music_models.dart';
import '../../services/music_api.dart';
import '../pages/login_page.dart';
import '../player/song_tap_handler.dart';
import '../widgets/toast.dart';
import 'cool_widgets.dart';
import 'cool_song_actions.dart';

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
  State<CoolCollectionPage> createState() => CoolCollectionPageState();
}

class CoolCollectionPageState extends State<CoolCollectionPage> {
  final ScrollController _scroll = ScrollController();
  final GlobalKey _currentRowKey = GlobalKey();
  List<Song> _songs = const [];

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
    _scroll.dispose();
    super.dispose();
  }

  /// 定位到正在播放的歌曲（底部迷你播放器右上角定位按钮调用）。
  Future<void> locateCurrentSong() async {
    final current = widget.player.currentSong;
    final index = current == null
        ? -1
        : _songs.indexWhere((song) => isSameSong(current, song));
    if (index < 0) {
      Toast.info('当前歌曲不在收藏列表中');
      return;
    }
    if (!_scroll.hasClients) return;
    // 行高约 68（52 封面 + 上下各 8 内边距），先滚到估算位置，再用
    // ensureVisible 精修到可见区域内。
    final target = (widget.topPadding + 6 + index * 68.0)
        .clamp(0.0, _scroll.position.maxScrollExtent);
    await _scroll.animateTo(
      target,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
    if (!mounted) return;
    final rowContext = _currentRowKey.currentContext;
    if (rowContext != null && rowContext.mounted) {
      await Scrollable.ensureVisible(
        rowContext,
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOutCubic,
        alignment: .35,
      );
    }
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

  Future<List<Song>> _load() async {
    final liked = widget.auth.likedPlaylist;
    if (liked == null) {
      _songs = const [];
      return const [];
    }
    final songs = await widget.api.playlistSongs(liked.id, fetchAll: true);
    _songs = songs;
    return songs;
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
            controller: _scroll,
            padding: EdgeInsets.only(top: widget.topPadding + 6, bottom: 140),
            physics: const AlwaysScrollableScrollPhysics(),
            itemCount: songs.length,
            itemBuilder: (context, i) {
              final song = songs[i];
              return AnimatedBuilder(
                animation: widget.player,
                builder: (context, _) {
                  final current = widget.player.currentSong;
                  final active = current != null &&
                      song.hash.isNotEmpty &&
                      current.hash == song.hash;
                  return _coolRow(song, songs, active);
                },
              );
            },
          ),
        );
      },
    );
  }

  Widget _coolRow(Song song, List<Song> songs, bool active) {
    return CoolSongRow(
      key: active ? _currentRowKey : null,
      song: song,
      coverSize: 52,
      active: active,
      onTap: () => _play(song, songs),
      onLongPress: () => showCoolSongActions(
        context: context,
        song: song,
        api: widget.api,
        auth: widget.auth,
        player: widget.player,
      ),
      trailing: CoolPress(
        scale: .9,
        onTap: () => showCoolSongActions(
          context: context,
          song: song,
          api: widget.api,
          auth: widget.auth,
          player: widget.player,
        ),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Icon(
            Icons.more_horiz_rounded,
            size: 20,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ),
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
