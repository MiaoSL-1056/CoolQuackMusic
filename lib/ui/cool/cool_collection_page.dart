import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
  List<Song> _songs = const [];

  Future<List<Song>>? _future;
  String? _playlistId;
  int _likedRevision = 0;
  int _identityRevision = 0;
  int _loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    _playlistId = widget.auth.likedPlaylist?.id;
    _likedRevision = widget.auth.likedRevision;
    _identityRevision = widget.auth.identityRevision;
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
    // 行高固定 68（52 封面 + 上下各 8 内边距）。只做一次滚动动画，把
    // 当前曲目停在视口约 1/3 处；不要在滚动结束后再 ensureVisible 二段
    // 矫正，否则会出现「先飞到顶部再滑下来」的抽搐感。
    final position = _scroll.position;
    final target = (widget.topPadding +
            6 +
            index * 68.0 -
            position.viewportDimension * .28)
        .clamp(0.0, position.maxScrollExtent);
    await _scroll.animateTo(
      target,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  void _onAuthChanged() {
    final id = widget.auth.likedPlaylist?.id;
    final likedRevision = widget.auth.likedRevision;
    final identityRevision = widget.auth.identityRevision;
    if (id == _playlistId &&
        likedRevision == _likedRevision &&
        identityRevision == _identityRevision) {
      return;
    }
    if (!mounted) return;
    setState(() {
      _playlistId = id;
      _likedRevision = likedRevision;
      _identityRevision = identityRevision;
      _future = _load();
    });
  }

  static const _cacheKeyPrefix = 'cq_liked_songs_cache_';

  static Map<String, dynamic> _songToCacheJson(Song s) => {
    'id': s.id,
    'title': s.title,
    'rawTitle': s.rawTitle,
    'artist': s.artist,
    'hash': s.hash,
    'albumId': s.albumId,
    'albumAudioId': s.albumAudioId,
    'albumName': s.albumName,
    'coverUrl': s.coverUrl,
    'durationMs': s.duration?.inMilliseconds,
    'isCloudDrive': s.isCloudDrive,
    'source': s.source.name,
    'localContentUri': s.localContentUri,
    'artists': [
      for (final a in s.artists) {'id': a.id, 'name': a.name, 'avatarUrl': a.avatarUrl},
    ],
  };

  static Song _songFromCacheJson(Map<String, dynamic> j) {
    final sourceName = j['source'];
    final source = SongSource.values.firstWhere(
      (v) => v.name == sourceName,
      orElse: () => SongSource.kugou,
    );
    final dur = j['durationMs'];
    final artistsRaw = j['artists'];
    final artists = <ArtistRef>[];
    if (artistsRaw is List) {
      for (final item in artistsRaw) {
        if (item is Map) {
          final id = item['id']?.toString() ?? '';
          final name = item['name']?.toString() ?? '';
          if (name.isNotEmpty) {
            artists.add(ArtistRef(
              id: id,
              name: name,
              avatarUrl: item['avatarUrl']?.toString(),
            ));
          }
        }
      }
    }
    return Song(
      id: j['id']?.toString() ?? '',
      title: j['title']?.toString() ?? '',
      rawTitle: j['rawTitle']?.toString(),
      artist: j['artist']?.toString() ?? '',
      hash: j['hash']?.toString() ?? '',
      albumId: j['albumId']?.toString(),
      albumAudioId: j['albumAudioId']?.toString(),
      albumName: j['albumName']?.toString(),
      coverUrl: j['coverUrl']?.toString(),
      duration: dur is int ? Duration(milliseconds: dur) : null,
      isCloudDrive: j['isCloudDrive'] == true,
      source: source,
      localContentUri: j['localContentUri']?.toString(),
      artists: artists,
    );
  }

  /// 先读本地缓存秒开，再后台刷新远端并回写缓存；离线时仍可看收藏列表。
  Future<List<Song>> _load() async {
    final generation = ++_loadGeneration;
    final liked = widget.auth.likedPlaylist;
    if (liked == null) {
      if (mounted && generation == _loadGeneration) _songs = const [];
      return const [];
    }
    final cacheKey = '$_cacheKeyPrefix${liked.id}';
    List<Song>? cached;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(cacheKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          cached = [
            for (final item in decoded)
              if (item is Map<String, dynamic>) _songFromCacheJson(item)
              else if (item is Map) _songFromCacheJson(Map<String, dynamic>.from(item)),
          ];
        }
      }
    } catch (_) {}

    if (cached != null && cached.isNotEmpty) {
      if (mounted && generation == _loadGeneration) _songs = cached;
      // 后台刷新，不阻塞展示。
      unawaited(_refreshFromNetwork(liked.id, generation).then((songs) {
        if (mounted && generation == _loadGeneration) {
          setState(() => _future = Future.value(songs));
        }
      }).catchError((_) {}));
      return cached;
    }
    return _refreshFromNetwork(liked.id, generation);
  }

  Future<List<Song>> _refreshFromNetwork(String playlistId, int generation) async {
    try {
      final songs = await widget.api.playlistSongs(playlistId, fetchAll: true);
      if (mounted && generation == _loadGeneration) {
        _songs = songs;
        if (songs.isNotEmpty) {
          try {
            final prefs = await SharedPreferences.getInstance();
            await prefs.setString(
              '$_cacheKeyPrefix$playlistId',
              jsonEncode(songs.map(_songToCacheJson).toList()),
            );
          } catch (_) {}
        }
      }
      return songs;
    } catch (_) {
      // 远端失败：已有缓存时保持缓存内容，不再抛错打断页面。
      if (_songs.isNotEmpty) return _songs;
      rethrow;
    }
  }

  Future<void> _refresh() async {
    final future = _load();
    if (!mounted) return;
    setState(() => _future = future);
    await future;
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
          onRefresh: _refresh,
          child: ListView.builder(
            controller: _scroll,
            itemExtent: 68,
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
