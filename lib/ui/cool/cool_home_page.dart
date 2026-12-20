import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../controllers/auth_controller.dart';
import '../../controllers/player_controller.dart';
import '../../models/music_models.dart';
import '../../services/cache_service.dart';
import '../../services/music_api.dart';
import '../pages/home_page.dart' show CoolRadioSection;
import '../pages/playlist_detail_page.dart';
import '../pages/rank_page.dart';
import '../player/song_tap_handler.dart';
import '../widgets/artwork.dart';
import '../theme/squircle.dart';
import 'cool_widgets.dart';

/// CoolQuack 全新首页：每日推荐大头部 + 推荐歌单横排 + 歌曲列表 + 推荐卡片。
/// 不复用旧 M3 首页的任何布局组件。
class CoolHomePage extends StatefulWidget {
  const CoolHomePage({
    super.key,
    required this.api,
    required this.auth,
    required this.player,
    required this.cache,
  });

  final MusicApi api;
  final AuthController auth;
  final PlayerController player;
  final CacheService cache;

  @override
  State<CoolHomePage> createState() => _CoolHomePageState();
}

class _CoolHomePageState extends State<CoolHomePage> {
  late Future<_CoolHomeData> _future = _load();
  final ScrollController _scroll = ScrollController();
  int _section = 0; // 0 推荐 / 1 排行榜 / 2 电台

  Future<_CoolHomeData> _load() async {
    final results = await Future.wait<Object>([
      widget.api.dailyRecommend(),
      widget.api.recommendedPlaylists(),
      widget.api.topSongs(),
      widget.api.recommendedSongCards(),
    ]);
    return _CoolHomeData(
      daily: results[0] as DailyRecommend,
      playlists: results[1] as List<PlaylistSummary>,
      topSongs: results[2] as List<Song>,
      cards: results[3] as List<RecommendedSongCard>,
    );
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

  void _openPlaylist(PlaylistSummary playlist) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PlaylistDetailPage(
          api: widget.api,
          auth: widget.auth,
          player: widget.player,
          playlist: playlist,
        ),
      ),
    );
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 0, 22, 6),
          child: Row(
            children: [
              CoolPill(
                label: '推荐',
                selected: _section == 0,
                onTap: () => setState(() => _section = 0),
              ),
              const SizedBox(width: 8),
              CoolPill(
                label: '排行榜',
                selected: _section == 1,
                onTap: () => setState(() => _section = 1),
              ),
              const SizedBox(width: 8),
              CoolPill(
                label: '电台',
                selected: _section == 2,
                onTap: () => setState(() => _section = 2),
              ),
            ],
          ),
        ),
        Expanded(
          child: _section == 1
              ? RankPage(
                  api: widget.api,
                  auth: widget.auth,
                  player: widget.player,
                  cache: widget.cache,
                )
              : _section == 2
              ? CoolRadioSection(
                  api: widget.api,
                  player: widget.player,
                  cache: widget.cache,
                )
              : _feed(context),
        ),
      ],
    );
  }

  Widget _feed(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return FutureBuilder<_CoolHomeData>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return ListView(
            padding: const EdgeInsets.fromLTRB(22, 24, 22, 140),
            children: [
              CoolCard(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(LucideIcons.cloudOff, size: 28),
                    const SizedBox(height: 10),
                    const Text('暂时连不上音乐服务',
                        style: TextStyle(
                            fontSize: 17, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Text(
                      snapshot.error.toString(),
                      style: TextStyle(
                        fontSize: 12,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 14),
                    CoolPill(
                      label: '重试',
                      icon: LucideIcons.refreshCw,
                      onTap: _refresh,
                    ),
                  ],
                ),
              ),
            ],
          );
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator(strokeWidth: 2.4));
        }
        final d = snapshot.data!;
        return RefreshIndicator(
          onRefresh: () async => _refresh(),
          child: ListView(
            controller: _scroll,
            padding: const EdgeInsets.only(bottom: 150),
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              if (d.daily.songs.isNotEmpty) _dailyHero(context, d.daily),
              if (d.playlists.isNotEmpty) ...[
                const CoolSectionTitle(title: '推荐歌单',
                    subtitle: '为你挑选的歌单'),
                _playlistRail(d.playlists),
              ],
              if (d.topSongs.isNotEmpty) ...[
                const CoolSectionTitle(title: '大家都在听',
                    subtitle: '热门单曲'),
                for (var i = 0; i < d.topSongs.length; i++)
                  CoolSongRow(
                    song: d.topSongs[i],
                    trailing: Text(
                      '${i + 1}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurfaceVariant.withValues(alpha: .7),
                      ),
                    ),
                    onTap: () => _play(d.topSongs[i], d.topSongs),
                  ),
              ],
              if (d.cards.isNotEmpty) ...[
                const CoolSectionTitle(title: '为你推荐',
                    subtitle: '按口味推荐'),
                for (final card in d.cards)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(22, 0, 22, 12),
                    child: CoolCard(
                      padding: const EdgeInsets.all(12),
                      onTap: card.songs.isEmpty
                          ? null
                          : () => _play(card.songs.first, card.songs),
                      child: Row(
                        children: [
                          ClipPath(
                            clipper: ShapeBorderClipper(shape: squircle(18)),
                            child: Artwork(
                              url: card.coverUrl,
                              size: 58,
                              borderRadius: 0,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(card.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                    )),
                                const SizedBox(height: 3),
                                Text(
                                  card.description ?? card.songSummary,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Icon(LucideIcons.play, size: 20,
                              color: scheme.primary),
                        ],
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

  Widget _dailyHero(BuildContext context, DailyRecommend daily) {
    final scheme = Theme.of(context).colorScheme;
    final cover = daily.coverUrl ?? daily.songs.first.coverUrl;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 6, 18, 4),
      child: CoolPress(
        scale: .98,
        onTap: () => _play(daily.songs.first, daily.songs),
        child: ClipPath(
          clipper: ShapeBorderClipper(shape: squircle(30)),
          child: SizedBox(
            height: 190,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (cover != null)
                  Artwork(url: cover, size: double.infinity, borderRadius: 0)
                else
                  ColoredBox(color: scheme.primary.withValues(alpha: .2)),
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.transparent,
                        Colors.black.withValues(alpha: .68),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  left: 20,
                  right: 20,
                  bottom: 18,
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
                                fontSize: 22,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                                letterSpacing: -.3,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${daily.songs.length} 首  ·  为你精选',
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.white.withValues(alpha: .82),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        width: 46,
                        height: 46,
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(LucideIcons.play,
                            size: 22, color: Colors.black),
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
      height: 178,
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
              width: 128,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipPath(
                    clipper: ShapeBorderClipper(shape: squircle(22)),
                    child: Artwork(
                      url: p.coverUrl,
                      size: 128,
                      borderRadius: 0,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    p.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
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

class _CoolHomeData {
  const _CoolHomeData({
    required this.daily,
    required this.playlists,
    required this.topSongs,
    required this.cards,
  });

  final DailyRecommend daily;
  final List<PlaylistSummary> playlists;
  final List<Song> topSongs;
  final List<RecommendedSongCard> cards;
}
