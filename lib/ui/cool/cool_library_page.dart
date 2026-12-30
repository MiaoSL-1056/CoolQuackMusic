import 'package:flutter/material.dart';

import '../../controllers/auth_controller.dart';
import '../../controllers/download_controller.dart';
import '../../controllers/local_music_controller.dart';
import '../../controllers/player_controller.dart';
import '../../models/music_models.dart';
import '../../services/music_api.dart';
import '../pages/cloud_drive_page.dart';
import '../pages/downloaded_songs_page.dart';
import '../pages/local_songs_page.dart';
import '../pages/playback_history_page.dart';
import '../pages/playlist_detail_page.dart';
import '../theme/squircle.dart';
import '../widgets/artwork.dart';
import '../widgets/account_switcher_sheet.dart';
import 'cool_widgets.dart';

class CoolLibraryPage extends StatefulWidget {
  const CoolLibraryPage({
    super.key,
    required this.api,
    required this.auth,
    required this.player,
    required this.downloads,
    required this.localMusic,
    this.topPadding = 0,
  });

  final MusicApi api;
  final AuthController auth;
  final PlayerController player;
  final DownloadController downloads;
  final LocalMusicController localMusic;
  final double topPadding;

  @override
  State<CoolLibraryPage> createState() => _CoolLibraryPageState();
}

class _CoolLibraryPageState extends State<CoolLibraryPage> {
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
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: widget.auth,
      builder: (context, _) {
        final created = widget.auth.createdPlaylists;
        final collected = widget.auth.collectedPlaylists;
        final albums = widget.auth.collectedAlbums;
        final loggedIn = widget.auth.isLoggedIn;
        final profile = widget.auth.profile;
        final nickname = profile?.nickname ?? 'CoolQuack 用户';
        final avatar = profile?.avatarUrl ?? widget.auth.session?.avatarUrl;
        final vipInfo = widget.auth.vipInfo;
        final hasVip = vipInfo?.hasVip ?? false;
        final expiry = vipInfo?.expiryDisplay;
        final statusText = hasVip && expiry != null
            ? expiry
            : (loggedIn ? '已登录' : '未登录');
        return ListView(
          padding: EdgeInsets.only(top: widget.topPadding, bottom: 150),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
              child: CoolGlassPanel(
                radius: 28,
                scrollSafe: true,
                padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
                child: CoolPress(
                  scale: .98,
                  onTap: () => showAccountSwitcherSheet(
                    context,
                    widget.auth,
                    widget.api,
                  ),
                  child: Row(
                    children: [
                      ClipOval(
                        child: SizedBox(
                          width: 54,
                          height: 54,
                          child: avatar == null
                              ? ColoredBox(
                                  color: scheme.surfaceContainerHighest,
                                  child: Icon(
                                    Icons.person_rounded,
                                    color: scheme.primary,
                                    size: 30,
                                  ),
                                )
                              : Artwork(url: avatar, size: 54, borderRadius: 0),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              nickname,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Row(
                              children: [
                                Container(
                                  width: 7.5,
                                  height: 7.5,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: loggedIn
                                        ? const Color(0xFF4CAF50)
                                        : scheme.onSurfaceVariant.withValues(
                                            alpha: .45,
                                          ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    statusText,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: scheme.onSurfaceVariant,
                                      fontWeight: FontWeight.w500,
                                    ),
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
            ),
            const CoolSectionTitle(title: '我的音乐'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 22),
              child: GridView.count(
                crossAxisCount: 4,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 18,
                crossAxisSpacing: 10,
                childAspectRatio: .82,
                children: [
                  _quick(
                    icon: 'lib/assets/coolquack/favorite.png',
                    label: '喜欢',
                    onTap: widget.auth.likedPlaylist == null
                        ? null
                        : () => _openPlaylist(widget.auth.likedPlaylist!),
                  ),
                  _quick(
                    icon: 'lib/assets/coolquack/recent.png',
                    label: '最近',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => PlaybackHistoryPage(
                          api: widget.api,
                          auth: widget.auth,
                          player: widget.player,
                        ),
                      ),
                    ),
                  ),
                  _quick(
                    icon: 'lib/assets/coolquack/local.png',
                    label: '本地',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => LocalSongsPage(
                          player: widget.player,
                          auth: widget.auth,
                          localMusic: widget.localMusic,
                        ),
                      ),
                    ),
                  ),
                  _quick(
                    icon: 'lib/assets/coolquack/downloaded.png',
                    label: '下载',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => DownloadedSongsPage(
                          api: widget.api,
                          auth: widget.auth,
                          player: widget.player,
                          downloads: widget.downloads,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 18, 22, 0),
              child: CoolCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => CloudDrivePage(
                      api: widget.api,
                      auth: widget.auth,
                      player: widget.player,
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(Icons.cloud_rounded, size: 22, color: scheme.primary),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Text(
                        '我的云盘',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: scheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
            if (created.isNotEmpty) ...[
              CoolSectionTitle(
                title: '我创建的歌单',
                subtitle: '${created.length} 个',
              ),
              for (final p in created) _playlistRow(p),
            ],
            if (collected.isNotEmpty) ...[
              CoolSectionTitle(
                title: '我收藏的歌单',
                subtitle: '${collected.length} 个',
              ),
              for (final p in collected) _playlistRow(p),
            ],
            if (albums.isNotEmpty) ...[
              CoolSectionTitle(title: '收藏的专辑', subtitle: '${albums.length} 张'),
              for (final a in albums) _playlistRow(a),
            ],
            if (!widget.auth.isLoggedIn && created.isEmpty && collected.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 30),
                child: CoolEmpty(message: '登录后显示你的歌单和收藏'),
              ),
          ],
        );
      },
    );
  }

  Widget _quick({
    required String icon,
    required String label,
    VoidCallback? onTap,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return CoolPress(
      onTap: onTap,
      scale: .94,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ClipPath(
            clipper: ShapeBorderClipper(shape: squircle(20)),
            child: Image.asset(icon, width: 54, height: 54, fit: BoxFit.cover),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: scheme.onSurface,
            ),
          ),
        ],
      ),
    );
  }

  Widget _playlistRow(PlaylistSummary p) {
    final scheme = Theme.of(context).colorScheme;
    return CoolSongRow(
      song: Song(
        id: p.id,
        title: p.title,
        artist: p.subtitle ?? (p.songCount == null ? '歌单' : '${p.songCount} 首'),
        hash: '',
        coverUrl: p.coverUrl,
      ),
      coverSize: 52,
      onTap: () => _openPlaylist(p),
      trailing: Icon(
        Icons.chevron_right_rounded,
        size: 16,
        color: scheme.onSurfaceVariant,
      ),
    );
  }
}
