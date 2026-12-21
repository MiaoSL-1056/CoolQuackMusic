import 'package:flutter/material.dart';

import '../../controllers/auth_controller.dart';
import '../../controllers/player_controller.dart';
import '../../models/music_models.dart';
import '../../services/music_api.dart';
import '../pages/playlist_detail_page.dart';
import '../player/song_tap_handler.dart';
import '../theme/squircle.dart';
import '../widgets/artwork.dart';
import 'cool_widgets.dart';
import 'package:shiyin_music/ui/theme/squircle.dart';

/// CoolQuack 新风格简洁推荐页：每日推荐大图 + 推荐歌单横排 + 热门歌曲。
class CoolRecommendPage extends StatefulWidget {
  const CoolRecommendPage({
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
  State<CoolRecommendPage> createState() => _CoolRecommendPageState();
}

class _CoolRecommendPageState extends State<CoolRecommendPage> {
  late Future<_RecommendData> _future = _load();

  Future<_RecommendData> _load() async {
    final r = await Future.wait<Object>([
      widget.api.dailyRecommend(),
      widget.api.recommendedPlaylists(),
      widget.api.topSongs(),
    ]);
    return _RecommendData(
      daily: r[0] as DailyRecommend,
      playlists: r[1] as List<PlaylistSummary>,
      topSongs: r[2] as List<Song>,
    );
  }

  void _refresh() => setState(() => _future = _load());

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

  void _openPlaylist(PlaylistSummary p) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PlaylistDetailPage(
          api: widget.api,
          auth: widget.auth,
          player: widget.player,
          playlist: p,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return FutureBuilder<_RecommendData>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return ListView(
            padding: EdgeInsets.fromLTRB(22, widget.topPadding + 10, 22, 140),
            children: [
              CoolEmpty(message: '推荐内容加载失败\n${snapshot.error}'),
              Center(
                child: CoolPill(label: '重试', onTap: _refresh),
              ),
            ],
          );
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator(strokeWidth: 2.2));
        }
        final d = snapshot.data!;
        return RefreshIndicator(
          onRefresh: () async => _refresh(),
          child: ListView(
            padding: EdgeInsets.only(
              top: widget.topPadding + 6,
              bottom: 140,
            ),
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              if (d.daily.songs.isNotEmpty) _daily(context, d.daily),
              if (d.playlists.isNotEmpty) ...[
                const CoolSectionTitle(title: '推荐歌单'),
                _playlistRail(d.playlists),
              ],
              if (d.topSongs.isNotEmpty) ...[
                const CoolSectionTitle(title: '热门歌曲'),
                for (var i = 0; i < d.topSongs.length && i < 10; i++)
                  CoolSongRow(
                    song: d.topSongs[i],
                    onTap: () => _play(d.topSongs[i], d.topSongs),
                    trailing: Text(
                      '${i + 1}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurfaceVariant.withValues(alpha: .6),
                      ),
                    ),
                  ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _daily(BuildContext context, DailyRecommend daily) {
    final scheme = Theme.of(context).colorScheme;
    final cover = daily.coverUrl ?? daily.songs.first.coverUrl;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 4),
      child: CoolPress(
        scale: .98,
        onTap: () => _play(daily.songs.first, daily.songs),
        child: ClipPath(
          clipper: ShapeBorderClipper(shape: squircle(26)),
          child: SizedBox(
            height: 168,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (cover != null)
                  Artwork(url: cover, size: double.infinity, borderRadius: 0)
                else
                  ColoredBox(color: scheme.primary.withValues(alpha: .18)),
                DecoratedBox(
                  decoration: CqSquircleDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.transparent,
                        Colors.black.withValues(alpha: .62),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  left: 18,
                  right: 18,
                  bottom: 16,
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              daily.title.isEmpty ? '每日推荐' : daily.title,
                              style: const TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '${daily.songs.length} 首',
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.white.withValues(alpha: .82),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        width: 42,
                        height: 42,
                        decoration: const CqSquircleDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.play_arrow_rounded,
                          size: 24,
                          color: Colors.black,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _playlistRail(List<PlaylistSummary> playlists) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: 168,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 22),
        itemCount: playlists.length,
        separatorBuilder: (_, _) => const SizedBox(width: 14),
        itemBuilder: (context, i) {
          final p = playlists[i];
          return CoolPress(
            scale: .96,
            onTap: () => _openPlaylist(p),
            child: SizedBox(
              width: 120,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipPath(
                    clipper: ShapeBorderClipper(shape: squircle(20)),
                    child: Artwork(url: p.coverUrl, size: 120, borderRadius: 0),
                  ),
                  const SizedBox(height: 7),
                  Text(
                    p.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    p.songCount == null ? '歌单' : '${p.songCount} 首',
                    style: TextStyle(
                      fontSize: 11,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _RecommendData {
  const _RecommendData({
    required this.daily,
    required this.playlists,
    required this.topSongs,
  });

  final DailyRecommend daily;
  final List<PlaylistSummary> playlists;
  final List<Song> topSongs;
}
