import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../config/app_config.dart';
import '../../controllers/auth_controller.dart';
import '../../controllers/player_controller.dart';
import '../../controllers/theme_controller.dart';
import '../../models/music_models.dart';
import '../../services/cache_service.dart';
import '../../services/music_api.dart';
import '../adaptive_layout.dart';
import '../m3/m3_section_header.dart';
import '../form_factor.dart';
import '../widgets/app_feedback.dart' show friendlyServiceErrorMessage;
import '../widgets/artwork.dart';
import '../widgets/horizontal_wheel_scroll.dart';
import '../widgets/mini_player.dart';
import '../widgets/refresh_equalizer.dart';
import '../widgets/song_action_sheets.dart';
import '../widgets/swr_section_state.dart';
import '../player/song_tap_handler.dart';
import '../widgets/desktop_song_table_row.dart'
    show DesktopSongTableHeader, DesktopSongTableRow;
import 'artist_detail_page.dart';
import 'package:coolquack_music/ui/theme/squircle.dart';

class RankPage extends StatefulWidget {
  const RankPage({
    super.key,
    required this.api,
    required this.auth,
    required this.player,
    required this.cache,
    this.showNewSongs = true,
    this.embedded = false,
  });

  final MusicApi api;
  final AuthController auth;
  final PlayerController player;
  final CacheService cache;

  final bool showNewSongs;

  final bool embedded;

  @override
  State<RankPage> createState() => RankPageState();
}

class RankPageState extends SwrSectionState<RankPage, List<RankCategory>>
    with AutomaticKeepAliveClientMixin {
  static List<RankCategory>? _cachedRanks;
  static List<Song>? _cachedNewSongs;

  Future<List<Song>>? _newSongsFuture;

  @override
  bool get wantKeepAlive => true;

  @override
  CacheService get cache => widget.cache;

  @override
  List<RankCategory>? get cachedData => _cachedRanks;

  @override
  set cachedData(List<RankCategory>? value) => _cachedRanks = value;

  @override
  String get cacheKey => 'cache_rank';

  @override
  Duration get cacheTtl => AppConfig.rankCacheTtl;

  @override
  List<RankCategory> decodeCache(Map<String, dynamic> json) =>
      (json['ranks'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(RankCategory.fromCache)
          .where((c) => c.rankId > 0)
          .toList();

  @override
  Map<String, dynamic> encodeCache(List<RankCategory> ranks) => {
    'ranks': ranks.map((r) => r.toCache()).toList(),
  };

  @override
  bool hasContent(List<RankCategory> ranks) => ranks.isNotEmpty;

  @override
  Future<List<RankCategory>> fetchData() => widget.api.rankList(withSong: 1);

  @override
  Future<void> restoreSidecarFromDisk() async {
    try {
      final songsCache = await cache.read<Map<String, dynamic>>(
        'cache_rank_new',
        decode: (json) => json,
        ttl: AppConfig.rankCacheTtl,
      );
      if (!mounted) return;
      _cachedNewSongs = (songsCache?.data['songs'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(Song.fromCache)
          .where((s) => s.hash.isNotEmpty)
          .toList();
    } catch (_) {}
  }

  @override
  void onSectionRestored() {
    _newSongsFuture ??= Future.value(_cachedNewSongs ?? const <Song>[]);
  }

  @override
  Future<void> loadSidecar(int epoch) {
    final future = _loadNewSongs(epoch: epoch);
    _newSongsFuture = future;
    return future;
  }

  void _persistNewSongs(List<Song> songs) {
    unawaited(() async {
      try {
        await widget.cache.write('cache_rank_new', {
          'songs': songs.map((s) => s.toCache()).toList(),
        });
      } catch (_) {}
    }());
  }

  Future<List<Song>> _loadNewSongs({int? epoch}) async {
    try {
      final songs = await widget.api.newSongs();

      if (songs.isNotEmpty && (epoch == null || epoch == currentEpoch)) {
        _cachedNewSongs = songs;
        _persistNewSongs(songs);
      }
      return songs;
    } catch (_) {
      return _cachedNewSongs ?? const <Song>[];
    }
  }

  void _openRankDetail(RankCategory rank) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => RankDetailPage(
          api: widget.api,
          auth: widget.auth,
          player: widget.player,
          rank: rank,
        ),
      ),
    );
  }

  int? _playingRankId;

  Future<void> _playRank(RankCategory rank) async {
    if (_playingRankId != null) return;
    setState(() => _playingRankId = rank.rankId);
    try {
      final first = await widget.api.rankAudio(
        rankId: rank.rankId,
        page: 1,
        pageSize: 50,
      );
      if (!mounted) return;
      if (first.songs.isEmpty) return;

      final queueSongs = List<Song>.of(first.songs);
      await widget.player.playSong(first.songs.first, queue: queueSongs);
      if (!mounted) return;
      setState(() => _playingRankId = null);

      unawaited(_expandRankQueue(rank, first.songs));
    } catch (_) {
    } finally {
      if (mounted) setState(() => _playingRankId = null);
    }
  }

  Future<void> _expandRankQueue(
    RankCategory rank,
    List<Song> startedWith,
  ) async {
    if (startedWith.isEmpty) return;
    String keyOf(Song s) => s.hash.isNotEmpty ? s.hash : s.id;

    final queueLengthAtStart = widget.player.queue.length;
    try {
      final fetched = await widget.api.rankAudioAll(rankId: rank.rankId);

      final seen = <String>{};
      final all = <Song>[
        for (final song in fetched)
          if (seen.add(keyOf(song))) song,
      ];
      if (!mounted || all.length <= startedWith.length) return;
      if (widget.player.queue.length != queueLengthAtStart) return;
      final current = widget.player.currentSong;
      final startedKeys = startedWith.map(keyOf).toSet();
      final currentKey = current == null ? '' : keyOf(current);
      final queueStillOurs = widget.player.queue.any(
        (s) => startedKeys.contains(keyOf(s)),
      );

      if ((currentKey.isEmpty || !startedKeys.contains(currentKey)) &&
          !queueStillOurs) {
        return;
      }
      if (all.length <= widget.player.queue.length) return;
      await widget.player.replaceQueue(all);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final size = MediaQuery.sizeOf(context);
    final isCarLandscape =
        size.width > size.height && ThemeController.instance.carModeEnabled;

    final initialFuture = sectionFuture;
    if (initialFuture == null) {
      return _RankSkeleton(isCarLandscape: isCarLandscape);
    }
    return FutureBuilder<List<RankCategory>>(
      future: initialFuture,
      builder: (context, snapshot) {
        final ranks = snapshot.data ?? _cachedRanks ?? const <RankCategory>[];
        if (snapshot.connectionState == ConnectionState.waiting &&
            ranks.isEmpty) {
          return _RankSkeleton(isCarLandscape: isCarLandscape);
        }
        if (snapshot.hasError && ranks.isEmpty) {
          return _RankError(
            message: snapshot.error.toString(),
            onRetry: refresh,
          );
        }
        if (ranks.isEmpty) {
          return const _RankEmpty();
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            RefreshEqualizer(visible: showRefreshEqualizer),
            if (widget.showNewSongs)
              _NewSongsSection(
                key: ValueKey('rank_newsongs_$railResetEpoch'),
                future: _newSongsFuture,
                player: widget.player,
                auth: widget.auth,
                fallback: _cachedNewSongs ?? const <Song>[],
              ),

            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 0),
              child: M3SectionHeader(title: '排行榜', icon: Icons.leaderboard),
            ),

            const SizedBox(height: 12),

            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final multiColumn =
                      isCarLandscape ||
                      (!isDesktopFormFactor &&
                          AdaptiveLayout.isGridWidth(constraints.maxWidth));
                  final count = !multiColumn
                      ? 1
                      : (constraints.maxWidth > 1000
                            ? 3
                            : (constraints.maxWidth > 640 ? 2 : 1));
                  final gap = multiColumn ? 10.0 : 12.0;
                  if (count == 1) {
                    return ListView.separated(
                      padding: EdgeInsets.zero,
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: ranks.length,
                      separatorBuilder: (_, _) => SizedBox(height: gap),
                      itemBuilder: (context, index) {
                        final rank = ranks[index];
                        return _RankCard(
                          rank: rank,
                          onTap: () => _openRankDetail(rank),
                          onPlay: () => _playRank(rank),
                          playing: _playingRankId == rank.rankId,
                        );
                      },
                    );
                  }
                  final rowCount = (ranks.length + count - 1) ~/ count;
                  return ListView.separated(
                    padding: EdgeInsets.zero,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: rowCount,
                    separatorBuilder: (_, _) => SizedBox(height: gap),
                    itemBuilder: (context, row) {
                      final items = ranks
                          .skip(row * count)
                          .take(count)
                          .toList();
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (var i = 0; i < items.length; i++) ...[
                            if (i > 0) SizedBox(width: gap),
                            Expanded(
                              child: _RankCard(
                                rank: items[i],
                                onTap: () => _openRankDetail(items[i]),
                                onPlay: () => _playRank(items[i]),
                                playing: _playingRankId == items[i].rankId,
                              ),
                            ),
                          ],

                          for (var i = items.length; i < count; i++) ...[
                            SizedBox(width: gap),
                            const Expanded(child: SizedBox.shrink()),
                          ],
                        ],
                      );
                    },
                  );
                },
              ),
            ),
            SizedBox(height: widget.embedded ? 24 : 166),
          ],
        );
      },
    );
  }
}

class _NewSongsSection extends StatelessWidget {
  const _NewSongsSection({
    super.key,
    required this.future,
    required this.player,
    required this.auth,
    this.fallback = const <Song>[],
  });

  final Future<List<Song>>? future;
  final PlayerController player;
  final AuthController auth;
  final List<Song> fallback;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return FutureBuilder<List<Song>>(
      future: future,
      builder: (context, snapshot) {
        final songs = snapshot.data ?? fallback;

        if (songs.isEmpty) return const SizedBox.shrink();

        final queueSongs = List<Song>.of(songs);

        final isDark = Theme.of(context).brightness == Brightness.dark;
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: CqSquircleDecoration(
                      color: colorScheme.primary.withValues(
                        alpha: isDark ? .18 : .12,
                      ),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      Icons.fiber_new_rounded,
                      size: 18,
                      color: colorScheme.primary,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    '新歌推荐',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontSize: 17,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const Spacer(),
                  FilledButton.icon(
                    onPressed: () =>
                        player.playSong(songs.first, queue: queueSongs),
                    icon: const Icon(Icons.play_arrow_rounded, size: 18),
                    label: const Text('播放'),
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      shape: RoundedSuperellipseBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      textStyle: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                      ),
                      elevation: 0,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              LayoutBuilder(
                builder: (context, constraints) {
                  final showCount = songs.length > 10 ? 10 : songs.length;

                  if (AdaptiveLayout.isGridWidth(constraints.maxWidth)) {
                    return GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      padding: EdgeInsets.zero,
                      itemCount: showCount,
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 120,
                            mainAxisExtent: 142,
                            mainAxisSpacing: 12,
                            crossAxisSpacing: 12,
                          ),
                      itemBuilder: (context, index) {
                        final song = songs[index];

                        return AnimatedBuilder(
                          animation: player,
                          builder: (context, _) => _NewSongCard(
                            song: song,
                            onTap: () {
                              if (openPlayerIfSameSong(
                                context,
                                player: player,
                                auth: auth,
                                song: song,
                              )) {
                                return;
                              }
                              player.playSong(song, queue: queueSongs);
                            },
                            isPlaying:
                                player.currentSong?.hash == song.hash &&
                                song.hash.isNotEmpty,
                          ),
                        );
                      },
                    );
                  }

                  return SizedBox(
                    height: 142,
                    child: HorizontalWheelScroll(
                      builder: (context, controller) => ListView.separated(
                        controller: controller,
                        scrollDirection: Axis.horizontal,
                        itemCount: showCount,
                        separatorBuilder: (_, _) => const SizedBox(width: 12),
                        itemBuilder: (context, index) {
                          final song = songs[index];
                          return AnimatedBuilder(
                            animation: player,
                            builder: (context, _) => _NewSongCard(
                              song: song,
                              onTap: () {
                                if (openPlayerIfSameSong(
                                  context,
                                  player: player,
                                  auth: auth,
                                  song: song,
                                )) {
                                  return;
                                }
                                player.playSong(song, queue: queueSongs);
                              },
                              isPlaying:
                                  player.currentSong?.hash == song.hash &&
                                  song.hash.isNotEmpty,
                            ),
                          );
                        },
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }
}

class _NewSongCard extends StatelessWidget {
  const _NewSongCard({
    required this.song,
    required this.onTap,
    required this.isPlaying,
  });

  final Song song;
  final VoidCallback onTap;
  final bool isPlaying;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          width: 108,
          decoration: CqSquircleDecoration(
            color: isPlaying
                ? colorScheme.primary.withValues(alpha: isDark ? .14 : .07)
                : (isDark ? Colors.white.withValues(alpha: .06) : Colors.white),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isPlaying
                  ? colorScheme.primary.withValues(alpha: .30)
                  : (isDark
                        ? Colors.white.withValues(alpha: .10)
                        : Colors.white.withValues(alpha: .92)),
              width: 1.1,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? .18 : .06),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(
                children: [
                  CqClipRRect(
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(16),
                    ),
                    child: Artwork(
                      url: song.coverUrl,
                      size: 108,
                      borderRadius: 0,
                    ),
                  ),
                  if (isPlaying)
                    Positioned(
                      right: 6,
                      bottom: 6,
                      child: Container(
                        width: 26,
                        height: 26,
                        decoration: CqSquircleDecoration(
                          color: colorScheme.primary,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: colorScheme.primary.withValues(alpha: .40),
                              blurRadius: 8,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        child: Icon(
                          Icons.equalizer_rounded,
                          size: 14,
                          color: colorScheme.onPrimary,
                        ),
                      ),
                    ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 7, 8, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      song.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        height: 1.2,
                        color: isPlaying
                            ? colorScheme.primary
                            : colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      song.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: isPlaying
                            ? colorScheme.primary.withValues(alpha: .75)
                            : colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RankCard extends StatelessWidget {
  const _RankCard({
    required this.rank,
    required this.onTap,
    required this.onPlay,
    this.playing = false,
  });

  final RankCategory rank;
  final VoidCallback onTap;

  final VoidCallback onPlay;

  final bool playing;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final size = MediaQuery.sizeOf(context);
    final isCarMode =
        size.width > size.height && ThemeController.instance.carModeEnabled;

    final cardPadding = isCarMode ? 14.0 : 12.0;
    final hasRows = rank.songs.isNotEmpty || rank.topPreviews.isNotEmpty;
    final artworkSize = hasRows ? (isCarMode ? 136.0 : 132.0) : 84.0;
    final nameFontSize = isCarMode ? 18.0 : 17.0;
    final songTitleFontSize = isCarMode ? 14.0 : 13.5;
    final songArtistFontSize = isCarMode ? 12.5 : 12.0;
    final spacing = isCarMode ? 16.0 : 12.0;
    const maxSongs = 3;

    return Container(
      decoration: CqSquircleDecoration(
        color: isDark ? Colors.white.withValues(alpha: .06) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: .10)
              : Colors.white.withValues(alpha: .92),
          width: 1.1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? .18 : .06),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: onTap,
          mouseCursor: SystemMouseCursors.click,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: EdgeInsets.all(cardPadding),
            child: Row(
              children: [
                Container(
                  decoration: CqSquircleDecoration(
                    borderRadius: BorderRadius.circular(12),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(
                          alpha: isDark ? .20 : .08,
                        ),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: CqClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: SizedBox.square(
                      dimension: artworkSize,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Artwork(
                            url: rank.cardCoverUrl,
                            size: artworkSize,
                            borderRadius: 12,
                            icon: Icons.leaderboard_rounded,
                          ),
                          Positioned(
                            right: 6,
                            bottom: 6,
                            child: _RankCoverPlayButton(
                              playing: playing,
                              onPlay: onPlay,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                SizedBox(width: spacing),

                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              rank.rankName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: nameFontSize,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.2,
                                color: colorScheme.onSurface,
                              ),
                            ),
                          ),
                        ],
                      ),

                      ...(() {
                        final rows = rank.songs.isNotEmpty
                            ? rank.songs
                                  .take(maxSongs)
                                  .map(
                                    (s) => (title: s.title, artist: s.artist),
                                  )
                                  .toList()
                            : rank.topPreviews
                                  .take(maxSongs)
                                  .map(
                                    (s) => (title: s.title, artist: s.artist),
                                  )
                                  .toList();
                        if (rows.isEmpty) {
                          return <Widget>[
                            const SizedBox(height: 6),
                            Text(
                              '查看完整榜单歌曲',
                              style: TextStyle(
                                fontSize: songTitleFontSize,
                                color: colorScheme.onSurfaceVariant.withValues(
                                  alpha: .75,
                                ),
                              ),
                            ),
                          ];
                        }
                        return <Widget>[
                          const SizedBox(height: 6),
                          ...rows.asMap().entries.map((entry) {
                            final i = entry.key;
                            final s = entry.value;
                            return Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  SizedBox(
                                    width: 20,
                                    child: Text(
                                      '${i + 1}',
                                      style: TextStyle(
                                        fontSize: songTitleFontSize + 1,
                                        fontWeight: FontWeight.w800,
                                        height: 1.2,
                                        color: colorScheme.onSurface,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          s.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: songTitleFontSize,
                                            height: 1.2,
                                            fontWeight: FontWeight.w700,
                                            color: colorScheme.onSurface,
                                          ),
                                        ),
                                        const SizedBox(height: 1),
                                        Text(
                                          s.artist.isEmpty ? '未知艺人' : s.artist,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: songArtistFontSize,
                                            height: 1.2,
                                            fontWeight: FontWeight.w400,
                                            color: colorScheme.onSurfaceVariant
                                                .withValues(alpha: .8),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }),
                        ];
                      })(),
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
}

class _RankCoverPlayButton extends StatelessWidget {
  const _RankCoverPlayButton({required this.playing, required this.onPlay});

  final bool playing;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: isDark
          ? colorScheme.primary.withValues(alpha: .30)
          : const Color(0xFFE8F2FF),
      shape: const CircleBorder(),
      elevation: 2,
      shadowColor: colorScheme.primary.withValues(alpha: isDark ? .25 : .15),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onPlay,
        mouseCursor: SystemMouseCursors.click,
        child: SizedBox.square(
          dimension: 32,
          child: Center(
            child: playing
                ? SizedBox.square(
                    dimension: 15,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.0,
                      color: colorScheme.primary,
                    ),
                  )
                : Icon(
                    Icons.play_arrow_rounded,
                    color: isDark ? Colors.white : colorScheme.primary,
                    size: 20,
                  ),
          ),
        ),
      ),
    );
  }
}

class RankDetailPage extends StatefulWidget {
  const RankDetailPage({
    super.key,
    required this.api,
    required this.auth,
    required this.player,
    required this.rank,
  });

  final MusicApi api;
  final AuthController auth;
  final PlayerController player;
  final RankCategory rank;

  @override
  State<RankDetailPage> createState() => _RankDetailPageState();
}

class _RankDetailPageState extends State<RankDetailPage> {
  final _scrollController = ScrollController();
  final _songs = <Song>[];
  var _page = 1;
  var _hasMore = true;
  var _isLoadingMore = false;
  var _isLoading = true;
  var _isLoadingAllSongs = false;
  var _allSongsLoaded = false;

  int? _serverTotal;
  String? _error;
  String? _focusedSongKey;

  static const _headerExpandedHeightMobile = 220.0;
  var _isHeaderCollapsed = false;

  @override
  void initState() {
    super.initState();

    if (widget.rank.songs.isNotEmpty) {
      _songs.addAll(widget.rank.songs);
    }
    _scrollController.addListener(_onScroll);
    _loadInitial();
  }

  void _onScroll() {
    _maybeLoadMore();

    final collapsed =
        _scrollController.hasClients &&
        _scrollController.offset >=
            _headerExpandedHeightMobile - kToolbarHeight;
    if (collapsed != _isHeaderCollapsed) {
      setState(() => _isHeaderCollapsed = collapsed);
    }
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  Future<void> _loadInitial() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final result = await widget.api.rankAudio(
        rankId: widget.rank.rankId,
        page: 1,
        pageSize: 50,
      );
      if (!mounted) return;
      setState(() {
        _songs
          ..clear()
          ..addAll(result.songs);
        _page = 2;
        _serverTotal = result.total > 0 ? result.total : null;
        _hasMore =
            _songs.isNotEmpty &&
            (_serverTotal != null
                ? _songs.length < _serverTotal!
                : result.songs.length >= 50);
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _isLoading = false;
      });
    }
  }

  void _maybeLoadMore() {
    if (_isLoading) return;
    if (!_scrollController.hasClients || !_hasMore || _isLoadingMore) return;
    if (_scrollController.position.extentAfter < 400) _loadMore();
  }

  Future<void> _loadMore() async {
    if (_isLoading || _isLoadingMore || !_hasMore) return;
    setState(() => _isLoadingMore = true);
    try {
      final result = await widget.api.rankAudio(
        rankId: widget.rank.rankId,
        page: _page,
        pageSize: 50,
      );
      if (!mounted) return;
      setState(() {
        final existingKeys = _songs.map(_songKey).toSet();
        var added = 0;
        for (final song in result.songs) {
          final key = _songKey(song);
          if (existingKeys.contains(key)) continue;
          _songs.add(song);
          existingKeys.add(key);
          added++;
        }
        _page++;
        if (result.songs.isEmpty || added == 0) {
          _hasMore = false;
        } else if (_serverTotal != null) {
          _hasMore = _songs.length < _serverTotal!;
        } else {
          _hasMore = result.songs.length >= 50;
        }
        _isLoadingMore = false;
      });
    } catch (_) {
      if (mounted) setState(() => _isLoadingMore = false);
    }
  }

  void _playSong(Song song) {
    if (openPlayerIfSameSong(
      context,
      player: widget.player,
      auth: widget.auth,
      song: song,
    )) {
      return;
    }
    widget.player.playSong(song, queue: List.of(_songs));
    _expandQueueInBackgroundIfNeeded(startedWith: song);
  }

  void _playAll() {
    if (_songs.isNotEmpty) {
      final first = _songs.first;
      widget.player.playSong(first, queue: List.of(_songs));
      _expandQueueInBackgroundIfNeeded(startedWith: first);
    }
  }

  void _expandQueueInBackgroundIfNeeded({required Song startedWith}) {
    if (_allSongsLoaded || !_hasMore) return;
    final startedKey = startedWith.hash.isNotEmpty
        ? startedWith.hash
        : startedWith.id;
    if (startedKey.isEmpty) return;

    final queueLengthAtStart = widget.player.queue.length;
    unawaited(() async {
      await _loadAllSongs();
      if (!mounted) return;
      if (widget.player.queue.length != queueLengthAtStart) return;
      final current = widget.player.currentSong;
      if (current == null) return;
      final currentKey = current.hash.isNotEmpty ? current.hash : current.id;
      final queueStillOurs = widget.player.queue.any((s) {
        final k = s.hash.isNotEmpty ? s.hash : s.id;
        return k == startedKey;
      });

      if (currentKey != startedKey && !queueStillOurs) return;
      final expanded = List<Song>.of(_songs);
      if (expanded.length <= widget.player.queue.length) return;
      await widget.player.replaceQueue(expanded);
    }());
  }

  Future<void> _loadAllSongs() async {
    if (_isLoadingAllSongs || _allSongsLoaded) return;
    setState(() => _isLoadingAllSongs = true);
    try {
      final allSongs = await widget.api.rankAudioAll(
        rankId: widget.rank.rankId,
      );
      if (!mounted) return;
      setState(() {
        final existingKeys = _songs.map(_songKey).toSet();
        for (final song in allSongs) {
          final key = _songKey(song);
          if (existingKeys.contains(key)) continue;
          _songs.add(song);
          existingKeys.add(key);
        }
        _hasMore = false;
        _allSongsLoaded = true;
        _isLoadingAllSongs = false;
      });
    } catch (_) {
      if (mounted) setState(() => _isLoadingAllSongs = false);
    }
  }

  String _songKey(Song song) => song.hash.isNotEmpty ? song.hash : song.id;

  void _openArtist(Song song) {
    final artist = song.artists.firstWhere(
      (a) => a.name.isNotEmpty,
      orElse: () => ArtistRef(id: '', name: song.artist),
    );
    if (artist.name.isEmpty) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ArtistDetailPage(
          api: widget.api,
          auth: widget.auth,
          artist: artist,
          player: widget.player,
        ),
      ),
    );
  }

  void _showSongMenu(Song song, {Offset? anchor}) {
    showSongActionSheet(
      context: context,
      song: song,
      anchor: anchor,
      actions: [
        SongSheetAction(
          icon: Icons.queue_music_rounded,
          title: '下一首播放',
          onTap: () => addSongToQueueWithFeedback(
            context: context,
            player: widget.player,
            song: song,
          ),
        ),
        SongSheetAction(
          icon: Icons.playlist_add_rounded,
          title: '添加到歌单',
          onTap: () => showAddToPlaylistSheet(
            context: context,
            auth: widget.auth,
            song: song,
          ),
        ),
        SongSheetAction(
          icon: Icons.person_rounded,
          title: '查看歌手',
          onTap: () => _openArtist(song),
        ),
        if (widget.player.downloadController != null)
          SongSheetAction(
            icon: widget.player.downloadController!.isDownloaded(song)
                ? Icons.download_done_rounded
                : Icons.download_rounded,
            title: widget.player.downloadController!.isDownloaded(song)
                ? '已下载'
                : '下载',
            onTap: () => widget.player.downloadController!.download(
              song,
              widget.player.audioQuality,
            ),
          ),
      ],
    );
  }

  Widget _buildDesktopAppBar(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return SliverAppBar(
      pinned: true,
      expandedHeight: 200,
      surfaceTintColor: Colors.transparent,
      backgroundColor: colorScheme.surface,
      elevation: 0,
      scrolledUnderElevation: 1,
      shadowColor: Colors.black.withValues(alpha: .08),
      title: AnimatedBuilder(
        animation: _scrollController,
        builder: (context, _) {
          var collapsed = false;
          if (_scrollController.hasClients) {
            final delta = 200.0 - kToolbarHeight;
            collapsed = delta <= 0 || _scrollController.offset > delta - 40;
          }
          return AnimatedOpacity(
            opacity: collapsed ? 1 : 0,
            duration: const Duration(milliseconds: 180),
            child: Text(
              widget.rank.rankName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            ),
          );
        },
      ),
      flexibleSpace: FlexibleSpaceBar(
        background: _buildDesktopHeroHeader(context),
      ),
    );
  }

  Widget _buildDesktopHeroHeader(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colorScheme = Theme.of(context).colorScheme;
    final updateFreq = widget.rank.updateFrequency.isNotEmpty
        ? widget.rank.updateFrequency
        : '实时更新';

    return DecoratedBox(
      decoration: CqSquircleDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: isDark
              ? const [Color(0xFF1B2E49), Color(0xFF0D121E), Color(0xFF06070A)]
              : const [Color(0xFFD3E8FF), Color(0xFFEDF4FF), Color(0xFFFFFFFF)],
          stops: isDark ? const [0, 0.55, 1] : const [0, 0.62, 1],
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, kToolbarHeight + 4, 24, 16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                decoration: CqSquircleDecoration(
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: isDark ? .35 : .18),
                      blurRadius: 16,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Artwork(
                  url: widget.rank.imageUrl,
                  size: 120,
                  borderRadius: 16,
                ),
              ),
              const SizedBox(width: 22),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.rank.rankName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.3,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: CqSquircleDecoration(
                        color: colorScheme.primary.withValues(
                          alpha: isDark ? .20 : .10,
                        ),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        '${_songs.length} 首歌曲  $updateFreq',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: colorScheme.primary,
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        FilledButton.icon(
                          onPressed: _playAll,
                          icon: const Icon(Icons.play_arrow_rounded, size: 18),
                          label: const Text('播放全部'),
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 10,
                            ),
                            shape: RoundedSuperellipseBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            textStyle: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 13.5,
                            ),
                            elevation: 0,
                          ),
                        ),
                        if (_isLoading)
                          const Padding(
                            padding: EdgeInsets.only(left: 12),
                            child: SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMobileAppBar(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final surface = theme.colorScheme.surface;
    return SliverAppBar(
      pinned: true,
      expandedHeight: _headerExpandedHeightMobile,
      surfaceTintColor: Colors.transparent,

      backgroundColor: _isHeaderCollapsed ? surface : Colors.transparent,
      foregroundColor: _isHeaderCollapsed
          ? theme.colorScheme.onSurface
          : Colors.white,
      systemOverlayStyle: _isHeaderCollapsed
          ? (isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
          : SystemUiOverlayStyle.light,
      elevation: 0,
      scrolledUnderElevation: 0,
      shadowColor: Colors.black.withValues(alpha: .08),
      title: AnimatedOpacity(
        opacity: _isHeaderCollapsed ? 1 : 0,
        duration: const Duration(milliseconds: 150),
        child: Text(
          widget.rank.rankName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
        ),
      ),
      flexibleSpace: FlexibleSpaceBar(
        stretchModes: const [StretchMode.zoomBackground],
        background: Stack(
          fit: StackFit.expand,
          children: [
            if (widget.rank.imageUrl != null)
              RetryableNetworkImage(
                url: widget.rank.imageUrl!,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),

            const DecoratedBox(
              decoration: CqSquircleDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.center,
                  colors: [
                    Color.fromRGBO(0, 0, 0, 0.45),
                    Color.fromRGBO(0, 0, 0, 0.0),
                  ],
                  stops: [0, 0.45],
                ),
              ),
            ),
            DecoratedBox(
              decoration: CqSquircleDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: .05),
                    isDark ? const Color(0xFF06070A) : Colors.white,
                  ],
                  stops: const [0.45, 1],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorState(ColorScheme colorScheme) {
    final friendly = friendlyServiceErrorMessage(_error ?? '加载失败');
    return SliverFillRemaining(
      hasScrollBody: false,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.wifi_off_rounded,
                size: 44,
                color: colorScheme.primary,
              ),
              const SizedBox(height: 14),
              Text(
                '暂时连接不上音乐服务',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              Text(
                friendly,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: _loadInitial,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('重试'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      extendBody: true,
      body: Stack(
        children: [
          CustomScrollView(
            controller: _scrollController,
            slivers: [
              if (isDesktopFormFactor)
                _buildDesktopAppBar(context)
              else
                _buildMobileAppBar(context),
              if (isDesktopFormFactor) ...[
                if (_error != null && _songs.isEmpty)
                  _buildErrorState(colorScheme)
                else ...[
                  if (_songs.isNotEmpty)
                    SliverPersistentHeader(
                      pinned: true,
                      delegate: _RankTableStickyHeaderDelegate(
                        child: Container(
                          color: colorScheme.surface,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: const DesktopSongTableHeader(
                            selecting: false,
                            allSelected: false,
                            onToggleSelectAll: null,
                          ),
                        ),
                      ),
                    ),
                  if (_songs.isEmpty && _isLoading)
                    const SliverFillRemaining(
                      hasScrollBody: false,
                      child: Center(
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  else ...[
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                      sliver: SliverFixedExtentList(
                        itemExtent: DesktopSongTableRow.rowHeight,
                        delegate: SliverChildBuilderDelegate((context, index) {
                          final song = _songs[index];
                          return DesktopSongTableRow(
                            song: song,
                            index: index + 1,
                            player: widget.player,
                            auth: widget.auth,
                            canDelete: false,
                            selecting: false,
                            selected: false,
                            isFocused: _focusedSongKey == _songKey(song),
                            onTap: () => setState(
                              () => _focusedSongKey = _songKey(song),
                            ),
                            onDoubleTap: () => _playSong(song),
                            onPlay: () => _playSong(song),
                            onAddToPlaylist: () => showAddToPlaylistSheet(
                              context: context,
                              auth: widget.auth,
                              song: song,
                            ),
                            onDelete: () {},
                            onViewArtist: () => _openArtist(song),
                            onMore: () => _showSongMenu(song),
                            onSecondaryMore: (position) =>
                                _showSongMenu(song, anchor: position),
                          );
                        }, childCount: _songs.length),
                      ),
                    ),
                    if (_isLoadingMore)
                      const SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsets.all(16),
                          child: Center(
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        ),
                      ),
                  ],
                ],
              ] else ...[
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: CqSquircleDecoration(
                        color: isDark
                            ? Colors.white.withValues(alpha: .06)
                            : Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: isDark
                              ? Colors.white.withValues(alpha: .10)
                              : Colors.white.withValues(alpha: .92),
                          width: 1.1,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(
                              alpha: isDark ? .18 : .06,
                            ),
                            blurRadius: 10,
                            offset: const Offset(0, 3),
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 30,
                            height: 30,
                            decoration: CqSquircleDecoration(
                              color: colorScheme.primary.withValues(
                                alpha: isDark ? .18 : .12,
                              ),
                              borderRadius: BorderRadius.circular(9),
                            ),
                            child: Icon(
                              Icons.music_note_rounded,
                              size: 16,
                              color: colorScheme.primary,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            '${_songs.length} 首歌曲',
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13.5,
                                ),
                          ),
                          const Spacer(),
                          FilledButton.icon(
                            onPressed: _playAll,
                            icon: const Icon(
                              Icons.play_arrow_rounded,
                              size: 18,
                            ),
                            label: const Text('播放全部'),
                            style: FilledButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 8,
                              ),
                              shape: RoundedSuperellipseBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              textStyle: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 13,
                              ),
                              elevation: 0,
                            ),
                          ),
                          if (_isLoading)
                            const Padding(
                              padding: EdgeInsets.only(left: 12),
                              child: SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),

                if (_error != null && _songs.isEmpty)
                  _buildErrorState(colorScheme)
                else
                  SliverList(
                    delegate: SliverChildBuilderDelegate((context, index) {
                      if (index >= _songs.length) {
                        return _isLoadingMore
                            ? const Padding(
                                padding: EdgeInsets.all(16),
                                child: Center(
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                ),
                              )
                            : const SizedBox.shrink();
                      }
                      final song = _songs[index];
                      return _RankSongRow(
                        index: index + 1,
                        song: song,
                        onTap: () => _playSong(song),
                        api: widget.api,
                        auth: widget.auth,
                        player: widget.player,
                        queue: _songs,
                      );
                    }, childCount: _songs.length + (_hasMore ? 1 : 0)),
                  ),
              ],
              const SliverToBoxAdapter(child: SizedBox(height: 166)),
            ],
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: bottomInset + 10,
            child: MiniPlayerSlot(player: widget.player, auth: widget.auth),
          ),
        ],
      ),
    );
  }
}

class _RankTableStickyHeaderDelegate extends SliverPersistentHeaderDelegate {
  _RankTableStickyHeaderDelegate({required this.child});

  final Widget child;

  @override
  double get minExtent => 36.0;

  @override
  double get maxExtent => 36.0;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) => child;

  @override
  bool shouldRebuild(covariant _RankTableStickyHeaderDelegate oldDelegate) =>
      child != oldDelegate.child;
}

class _RankSongRow extends StatelessWidget {
  const _RankSongRow({
    required this.index,
    required this.song,
    required this.onTap,
    required this.api,
    required this.auth,
    required this.player,
    required this.queue,
  });

  final int index;
  final Song song;
  final VoidCallback onTap;
  final MusicApi api;
  final AuthController auth;
  final PlayerController player;
  final List<Song> queue;

  void _showActions(BuildContext context) {
    showSongActionSheet(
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
          onTap: () =>
              showAddToPlaylistSheet(context: context, auth: auth, song: song),
        ),
        SongSheetAction(
          icon: Icons.person_rounded,
          title: '查看歌手',
          onTap: () {
            final artist = song.artists.firstWhere(
              (a) => a.name.isNotEmpty,
              orElse: () => const ArtistRef(id: '', name: ''),
            );
            if (artist.name.isEmpty) return;
            Navigator.of(context).push(
              MaterialPageRoute(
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
        if (player.downloadController != null)
          SongSheetAction(
            icon: player.downloadController!.isDownloaded(song)
                ? Icons.download_done_rounded
                : Icons.download_rounded,
            title: player.downloadController!.isDownloaded(song) ? '已下载' : '下载',
            onTap: () =>
                player.downloadController!.download(song, player.audioQuality),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isTop3 = index <= 3;

    return AnimatedBuilder(
      animation: player,
      builder: (context, _) {
        final isPlaying =
            song.hash.isNotEmpty && player.currentSong?.hash == song.hash;
        final isActive = isPlaying;

        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Container(
            decoration: CqSquircleDecoration(
              color: isActive
                  ? colorScheme.primary.withValues(alpha: .08)
                  : (isDark
                        ? Colors.white.withValues(alpha: .06)
                        : Colors.white),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isActive
                    ? colorScheme.primary.withValues(alpha: .18)
                    : (isDark
                          ? Colors.white.withValues(alpha: .10)
                          : Colors.white.withValues(alpha: .92)),
                width: 1.1,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? .18 : .06),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Material(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(16),
              child: InkWell(
                onTap: onTap,
                mouseCursor: SystemMouseCursors.click,
                onLongPress: () => _showActions(context),
                borderRadius: BorderRadius.circular(16),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 30,
                        height: 30,
                        decoration: CqSquircleDecoration(
                          color: isTop3
                              ? colorScheme.primary.withValues(
                                  alpha: isDark ? .18 : .12,
                                )
                              : (isDark
                                    ? Colors.white.withValues(alpha: .06)
                                    : colorScheme.surfaceContainerHighest
                                          .withValues(alpha: .9)),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Center(
                          child: Text(
                            '$index',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: isTop3 ? 14 : 13,
                              fontWeight: isTop3
                                  ? FontWeight.w900
                                  : FontWeight.w700,
                              color: isTop3
                                  ? colorScheme.primary
                                  : colorScheme.onSurfaceVariant,
                              fontStyle: isTop3
                                  ? FontStyle.italic
                                  : FontStyle.normal,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),

                      Container(
                        decoration: CqSquircleDecoration(
                          borderRadius: BorderRadius.circular(10),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: .06),
                              blurRadius: 6,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        child: CqClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: Artwork(
                            url: song.coverUrl,
                            size: 48,
                            borderRadius: 10,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),

                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              song.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: isPlaying
                                    ? colorScheme.primary
                                    : colorScheme.onSurface,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              song.artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 4),

                      if (isPlaying)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: Icon(
                            Icons.equalizer_rounded,
                            size: 20,
                            color: colorScheme.primary,
                          ),
                        )
                      else
                        IconButton(
                          tooltip: '更多',
                          onPressed: () => _showActions(context),
                          icon: Icon(
                            Icons.more_vert_rounded,
                            size: 20,
                            color: colorScheme.onSurfaceVariant.withValues(
                              alpha: .6,
                            ),
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _RankSkeleton extends StatelessWidget {
  const _RankSkeleton({this.isCarLandscape = false});

  final bool isCarLandscape;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final placeholder = CqSquircleDecoration(
      color: colorScheme.surfaceContainerHighest.withValues(alpha: .5),
      borderRadius: BorderRadius.circular(10),
    );

    Widget buildItem() => Container(
      padding: const EdgeInsets.all(10),
      decoration: CqSquircleDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Container(width: 72, height: 72, decoration: placeholder),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(width: 120, height: 14, decoration: placeholder),
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  height: 10,
                  decoration: placeholder,
                ),
                const SizedBox(height: 6),
                Container(width: 160, height: 10, decoration: placeholder),
              ],
            ),
          ),
        ],
      ),
    );

    Widget buildGridItem() => Container(
      decoration: CqSquircleDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            height: 88,
            decoration: const CqSquircleDecoration(
              borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
            ),
            clipBehavior: Clip.antiAlias,
            child: Container(
              width: double.infinity,
              height: double.infinity,
              decoration: placeholder,
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(width: 90, height: 13, decoration: placeholder),
                const SizedBox(height: 7),
                Container(
                  width: double.infinity,
                  height: 10,
                  decoration: placeholder,
                ),
              ],
            ),
          ),
        ],
      ),
    );

    if (isCarLandscape) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final crossAxisCount = constraints.maxWidth > 600 ? 2 : 1;
            return GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: crossAxisCount,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 3.6,
              ),
              itemCount: 8,
              itemBuilder: (context, index) => buildItem(),
            );
          },
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final count = constraints.maxWidth > 600 ? 3 : 2;
          const spacing = 12.0;
          const cardHeight = 148.0;
          final cellWidth =
              ((constraints.maxWidth - spacing * (count - 1)) / count).clamp(
                1.0,
                double.infinity,
              );
          return GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: count,
              mainAxisSpacing: spacing,
              crossAxisSpacing: spacing,
              childAspectRatio: cellWidth / cardHeight,
            ),
            itemCount: 6,
            itemBuilder: (context, index) => buildGridItem(),
          );
        },
      ),
    );
  }
}

class _RankError extends StatelessWidget {
  const _RankError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final friendly = friendlyServiceErrorMessage(message);
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 80, horizontal: 24),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.wifi_off_rounded, size: 44, color: colorScheme.primary),
            const SizedBox(height: 14),
            Text(
              '暂时连接不上音乐服务',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(
              friendly,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('重试'),
            ),
          ],
        ),
      ),
    );
  }
}

class _RankEmpty extends StatelessWidget {
  const _RankEmpty();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 80),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.leaderboard_rounded,
              size: 48,
              color: colorScheme.onSurfaceVariant.withValues(alpha: .5),
            ),
            const SizedBox(height: 12),
            Text(
              '暂无榜单数据',
              style: TextStyle(color: colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}
