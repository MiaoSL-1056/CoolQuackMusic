import 'dart:async';

import 'package:flutter/material.dart';

import '../../controllers/auth_controller.dart';
import '../../controllers/player_controller.dart';
import '../../controllers/theme_controller.dart';
import '../../core/api_client.dart';
import '../../models/music_models.dart';
import '../form_factor.dart';
import 'artwork.dart';
import 'desktop_anchored_menu.dart';
import 'song_share.dart';
import 'toast.dart';
import '../theme/coolquack_ui.dart';
import 'package:coolquack_music/ui/theme/squircle.dart';

import '../cool/cool_sheet.dart';

class SongSheetAction {
  const SongSheetAction({
    required this.icon,
    required this.title,
    this.subtitle,
    this.tooltip,
    this.danger = false,
    this.isGrid = false,
    this.active = false,
    this.selected = false,
    this.closeOnTap = true,
    this.onTap,
    this.submenu,
    this.submenuBuilder,
  }) : assert(
         onTap != null || submenu != null || submenuBuilder != null,
         'SongSheetAction 需要 onTap 或 submenu',
       );

  final IconData icon;
  final String title;
  final String? subtitle;

  final String? tooltip;
  final bool danger;
  final bool isGrid;

  final bool active;

  final bool selected;

  final bool closeOnTap;

  final FutureOr<void> Function()? onTap;

  final List<SongSheetAction>? submenu;

  final List<SongSheetAction> Function()? submenuBuilder;

  bool get hasSubmenu =>
      (submenu != null && submenu!.isNotEmpty) || submenuBuilder != null;

  List<SongSheetAction> resolveSubmenu() =>
      submenuBuilder?.call() ?? submenu ?? const <SongSheetAction>[];
}

Future<void> showSongActionSheet({
  required BuildContext context,
  required Song song,
  required List<SongSheetAction> actions,
  Offset? anchor,
}) {
  if (isDesktopFormFactor) {
    return _showDesktopSongActionMenu(
      context: context,
      song: song,
      actions: actions,
      anchor: anchor,
    );
  }

  final isLandscape =
      MediaQuery.sizeOf(context).width > MediaQuery.sizeOf(context).height;

  final isCarMode = isLandscape && ThemeController.instance.carModeEnabled;

  if (isCarMode) {
    return showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Dismiss',
      barrierColor: Colors.black.withValues(alpha: 0.5),
      transitionDuration: const Duration(milliseconds: 280),
      pageBuilder: (context, animation, secondaryAnimation) {
        return Align(
          alignment: Alignment.centerLeft,
          child: Container(
            margin: const EdgeInsets.only(left: 24, top: 24, bottom: 24),
            width: 320,
            decoration: CqSquircleDecoration(
              color: Theme.of(context).colorScheme.surface,
              borderRadius: BorderRadius.circular(28),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.2),
                  blurRadius: 15,
                  offset: const Offset(5, 5),
                ),
              ],
            ),
            child: _buildCarActionDialogContent(context, song, actions),
          ),
        );
      },
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        return SlideTransition(
          position:
              Tween<Offset>(
                begin: const Offset(-1.0, 0.0),
                end: Offset.zero,
              ).animate(
                CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
              ),
          child: child,
        );
      },
    );
  }

  const gridLimit = 4;
  final gridActions = <SongSheetAction>[];
  final listActions = <SongSheetAction>[];
  var gridCount = 0;
  for (final action in actions) {
    if (action.isGrid && gridCount < gridLimit) {
      gridActions.add(action);
      gridCount++;
    } else {
      listActions.add(action);
    }
  }

  return showCoolBottomSheet<void>(
    context: context,
    showDragHandle: true,

    backgroundColor: Theme.of(context).colorScheme.surfaceContainer,
    shape: const RoundedSuperellipseBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (sheetContext) {
      final colorScheme = Theme.of(sheetContext).colorScheme;
      final isDark = Theme.of(sheetContext).brightness == Brightness.dark;

      final floatColor = isDark
          ? colorScheme.surfaceContainerHighest
          : Colors.white;
      final content = SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 16, 20),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Artwork(url: song.coverUrl, size: 44, borderRadius: 10),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            song.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(sheetContext).textTheme.titleMedium
                                ?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 16,
                                  height: 1.25,
                                ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            song.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(sheetContext).textTheme.bodyMedium
                                ?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                  fontSize: 12.5,
                                  height: 1.2,
                                ),
                          ),
                        ],
                      ),
                    ),

                    IconButton(
                      tooltip: '分享歌曲',
                      icon: _cqOrIcon(Icons.share_outlined),
                      visualDensity: VisualDensity.compact,
                      onPressed: () {
                        Navigator.of(sheetContext).pop();
                        copySongShareText(song);
                      },
                    ),
                  ],
                ),

                if (gridActions.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var row = 0; row * 4 < gridActions.length; row++)
                        Padding(
                          padding: EdgeInsets.only(
                            bottom: (row + 1) * 4 < gridActions.length ? 12 : 0,
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (var col = 0; col < 4; col++)
                                Expanded(
                                  child: row * 4 + col < gridActions.length
                                      ? _GridItem(
                                          action: gridActions[row * 4 + col],
                                          floatColor: floatColor,
                                        )
                                      : const SizedBox.shrink(),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ],

                if (listActions.isNotEmpty) ...[
                  SizedBox(height: gridActions.isNotEmpty ? 10 : 6),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (
                        var index = 0;
                        index < listActions.length;
                        index++
                      ) ...[
                        _SongActionTile(action: listActions[index]),
                        if (index != listActions.length - 1)
                          Divider(
                            height: 1,
                            thickness: 1,
                            indent: 50,
                            endIndent: 4,
                            color: colorScheme.outlineVariant.withValues(
                              alpha: 0.7,
                            ),
                          ),
                      ],
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      );
      return content;
    },
  );
}

class _GridItem extends StatelessWidget {
  const _GridItem({required this.action, required this.floatColor});

  final SongSheetAction action;
  final Color floatColor;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final active = action.active;
    final iconColor = action.danger
        ? colorScheme.error
        : active
        ? colorScheme.primary
        : colorScheme.onSurface;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: action.onTap == null
          ? null
          : () {
              Navigator.of(context).pop();
              Future<void>.delayed(
                const Duration(milliseconds: 120),
                () => action.onTap!(),
              );
            },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 54,
            height: 54,
            decoration: CqSquircleDecoration(
              color: active
                  ? colorScheme.primary.withValues(alpha: .12)
                  : floatColor,
              borderRadius: BorderRadius.circular(28),
              border: active
                  ? Border.all(
                      color: colorScheme.primary.withValues(alpha: .35),
                    )
                  : isDark
                  ? Border.all(color: Colors.white.withValues(alpha: 0.08))
                  : null,
              boxShadow: active || isDark
                  ? null
                  : const [
                      BoxShadow(
                        color: Color(0x140F1E3D),
                        blurRadius: 14,
                        offset: Offset(0, 5),
                      ),
                    ],
            ),
            child: _cqOrIcon(action.icon, color: iconColor, size: 24),
          ),
          const SizedBox(height: 6),
          Text(
            action.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurface,
              fontWeight: FontWeight.w600,
              fontSize: 12,
              height: 1.2,
            ),
          ),
          if (action.subtitle != null) ...[
            const SizedBox(height: 1),
            Text(
              action.subtitle!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: active
                    ? colorScheme.primary
                    : colorScheme.onSurfaceVariant,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                fontSize: 10.5,
                height: 1.2,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

Future<bool> showAddToPlaylistSheet({
  required BuildContext context,
  required AuthController auth,
  required Song song,
}) {
  return showAddSongsToPlaylistSheet(
    context: context,
    auth: auth,
    songs: [song],
  );
}

Future<bool> showAddSongsToPlaylistSheet({
  required BuildContext context,
  required AuthController auth,
  required List<Song> songs,
}) async {
  if (songs.isEmpty) return false;
  final playlists = auth.createdPlaylists
      .where((playlist) => playlist.listId?.isNotEmpty == true)
      .toList();
  final title = songs.length == 1 ? '添加到歌单' : '添加 ${songs.length} 首到歌单';

  final PlaylistSummary? picked;
  if (isDesktopFormFactor) {
    picked = await showDialog<PlaylistSummary>(
      context: context,
      builder: (dialogContext) =>
          _DesktopAddToPlaylistDialog(title: title, playlists: playlists),
    );
  } else {
    picked = await showCoolBottomSheet<PlaylistSummary>(
      context: context,
      showDragHandle: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (sheetContext) {
        final colorScheme = Theme.of(sheetContext).colorScheme;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: Theme.of(
                    sheetContext,
                  ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 12),
                if (playlists.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      '还没有可添加的歌单',
                      style: Theme.of(sheetContext).textTheme.bodyMedium
                          ?.copyWith(color: colorScheme.onSurfaceVariant),
                    ),
                  )
                else
                  Flexible(
                    child: Material(
                      color: Colors.transparent,
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: playlists.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 4),
                        itemBuilder: (context, index) {
                          final playlist = playlists[index];
                          return ListTile(
                            shape: RoundedSuperellipseBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                            leading: Artwork(
                              url: playlist.coverUrl,
                              size: 46,
                              borderRadius: 9,
                            ),
                            title: Text(
                              playlist.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text('${playlist.songCount ?? 0} 首歌'),
                            onTap: () => Navigator.of(context).pop(playlist),
                          );
                        },
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  if (picked == null || !context.mounted) return false;

  try {
    await auth.addSongsToPlaylist(picked, songs);
    if (auth.errorMessage != null) {
      throw Exception(auth.errorMessage);
    }
    Toast.success(
      songs.length == 1
          ? '已添加到 ${picked.title}'
          : '已添加 ${songs.length} 首到 ${picked.title}',
    );
    return true;
  } catch (error) {
    Toast.error('添加失败：$error');
    return false;
  }
}

class _DesktopAddToPlaylistDialog extends StatelessWidget {
  const _DesktopAddToPlaylistDialog({
    required this.title,
    required this.playlists,
  });

  final String title;
  final List<PlaylistSummary> playlists;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Dialog(
      backgroundColor: colorScheme.surface,
      shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(28)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400, maxHeight: 480),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 12, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '关闭',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (playlists.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 8, 8, 16),
                  child: Text(
                    '还没有可添加的歌单',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                )
              else
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: playlists.length,
                    itemBuilder: (context, index) {
                      final playlist = playlists[index];
                      return _DesktopPlaylistPickTile(
                        playlist: playlist,
                        onTap: () => Navigator.of(context).pop(playlist),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DesktopPlaylistPickTile extends StatefulWidget {
  const _DesktopPlaylistPickTile({required this.playlist, required this.onTap});

  final PlaylistSummary playlist;
  final VoidCallback onTap;

  @override
  State<_DesktopPlaylistPickTile> createState() =>
      _DesktopPlaylistPickTileState();
}

class _DesktopPlaylistPickTileState extends State<_DesktopPlaylistPickTile> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hoverColor = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : colorScheme.surfaceContainerHigh;
    final playlist = widget.playlist;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          decoration: CqSquircleDecoration(
            color: _hovering ? hoverColor : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              Artwork(url: playlist.coverUrl, size: 36, borderRadius: 6),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      playlist.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        fontSize: 13.5,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${playlist.songCount ?? 0} 首歌',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
              if (_hovering)
                Icon(Icons.add_rounded, size: 18, color: colorScheme.primary),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> addSongToQueueWithFeedback({
  required BuildContext context,
  required PlayerController player,
  required Song song,
}) async {
  try {
    final added = await player.addToQueue(song);
    Toast.show(added ? '已设为下一首播放' : '当前歌曲已在播放中');
  } catch (error) {
    Toast.error('添加失败：$error');
  }
}

void toggleLikeWithFeedback(AuthController auth, Song song) {
  auth
      .toggleLike(song)
      .then(
        (_) {},
        onError: (Object error) {
          Toast.error(likeFailureMessage(error));
        },
      );
}

String likeFailureMessage(Object error) {
  if (error is ApiException) {
    return error.message.trim().isNotEmpty ? error.message : '操作失败，请重试';
  }
  final msg = '$error'.replaceFirst(
    RegExp(r'^(?:ApiException(?:\(\d+\))?|Exception|StateError):\s*'),
    '',
  );
  return msg.trim().isNotEmpty ? msg : '操作失败，请重试';
}

class _SongActionTile extends StatelessWidget {
  const _SongActionTile({required this.action});

  final SongSheetAction action;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final color = action.danger ? colorScheme.error : colorScheme.onSurface;

    final active = action.active;
    final accent = colorScheme.primary;

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      minLeadingWidth: 30,
      leading: _cqOrIcon(action.icon, color: active ? accent : color, size: 21),
      title: Text(
        action.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
          color: color,
          fontWeight: FontWeight.w600,
          fontSize: 14.5,
          height: 1.25,
        ),
      ),
      subtitle: action.subtitle == null
          ? null
          : Text(
              action.subtitle!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: active ? accent : colorScheme.onSurfaceVariant,
                fontWeight: active ? FontWeight.w700 : FontWeight.w400,
                fontSize: 12,
                height: 1.2,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
      onTap: action.onTap == null
          ? null
          : () {
              Navigator.of(context).pop();
              Future<void>.delayed(
                const Duration(milliseconds: 120),
                () => action.onTap!(),
              );
            },
    );
  }
}

Widget _buildCarActionDialogContent(
  BuildContext context,
  Song song,
  List<SongSheetAction> actions,
) {
  final colorScheme = Theme.of(context).colorScheme;
  return Material(
    color: Colors.transparent,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconButton(
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close_rounded),
                style: IconButton.styleFrom(
                  backgroundColor: colorScheme.surfaceContainerHighest
                      .withValues(alpha: 0.5),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      song.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    Text(
                      song.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),

              IconButton(
                tooltip: '分享歌曲',
                icon: _cqOrIcon(Icons.share_outlined),
                visualDensity: VisualDensity.compact,
                color: colorScheme.onSurfaceVariant,
                onPressed: () {
                  Navigator.of(context).pop();
                  copySongShareText(song);
                },
              ),
            ],
          ),
          const SizedBox(height: 20),
          Flexible(
            child: GridView.builder(
              shrinkWrap: true,
              itemCount: actions.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 1.35,
              ),
              itemBuilder: (context, index) {
                final action = actions[index];
                return _CarGridActionItem(action: action);
              },
            ),
          ),
        ],
      ),
    ),
  );
}

class _CarGridActionItem extends StatelessWidget {
  const _CarGridActionItem({required this.action});

  final SongSheetAction action;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final active = action.active;
    final color = action.danger ? colorScheme.error : colorScheme.onSurface;

    return Material(
      color: active
          ? colorScheme.primary.withValues(alpha: .10)
          : colorScheme.surfaceContainer,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: action.onTap == null
            ? null
            : () {
                Navigator.of(context).pop();
                Future<void>.delayed(
                  const Duration(milliseconds: 120),
                  () => action.onTap!(),
                );
              },
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _cqOrIcon(
                action.icon,
                color: active ? colorScheme.primary : color,
                size: 22,
              ),
              const SizedBox(height: 6),
              Text(
                action.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w700,
                  fontSize: 12,
                ),
              ),
              if (action.subtitle != null)
                Text(
                  action.subtitle!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: active
                        ? colorScheme.primary
                        : colorScheme.onSurfaceVariant,
                    fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                    fontSize: 9,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> _showDesktopSongActionMenu({
  required BuildContext context,
  required Song song,
  required List<SongSheetAction> actions,
  Offset? anchor,
}) {
  if (anchor != null && anchor != Offset.zero && anchor.isFinite) {
    return showDesktopCascadeMenu(
      context: context,
      anchor: anchor,
      header: _DesktopSongMenuHeader(song: song),
      width: 220,
      submenuWidth: 180,
      items: [for (final action in actions) _toCascadeNode(action)],
    );
  }

  return showDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierColor: Colors.black.withValues(alpha: 0.28),
    builder: (dialogContext) {
      return _DesktopSongActionMenuDialog(song: song, actions: actions);
    },
  );
}

CascadeMenuNode _toCascadeNode(SongSheetAction action) {
  return CascadeMenuNode(
    title: action.title,
    icon: action.icon,
    trailingLabel: action.subtitle,
    tooltip: action.tooltip ?? action.title,
    selected: action.selected,
    closeOnTap: action.closeOnTap,
    childrenBuilder: action.hasSubmenu
        ? () => [
            for (final child in action.resolveSubmenu()) _toCascadeNode(child),
          ]
        : null,
    onTap: action.onTap == null ? null : () => action.onTap!(),
  );
}

class _DesktopSongMenuHeader extends StatelessWidget {
  const _DesktopSongMenuHeader({required this.song});

  final Song song;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      child: Row(
        children: [
          Artwork(url: song.coverUrl, size: 32, borderRadius: 6),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  song.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  song.artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                    fontSize: 11,
                    height: 1.2,
                  ),
                ),
              ],
            ),
          ),

          Tooltip(
            message: '分享歌曲',
            child: InkResponse(
              radius: 18,
              containedInkWell: true,
              customBorder: const CircleBorder(),
              onTap: () {
                Navigator.of(context).pop();
                copySongShareText(song);
              },
              child: SizedBox.square(
                dimension: 28,
                child: _cqOrIcon(
                  Icons.share_outlined,
                  size: 18,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DesktopSongActionMenuDialog extends StatelessWidget {
  const _DesktopSongActionMenuDialog({
    required this.song,
    required this.actions,
  });

  final Song song;
  final List<SongSheetAction> actions;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: Center(
        child: _DesktopSongActionMenuPanel(
          song: song,
          actions: actions,
          width: 236,
        ),
      ),
    );
  }
}

class _DesktopSongActionMenuPanel extends StatelessWidget {
  const _DesktopSongActionMenuPanel({
    required this.song,
    required this.actions,
    required this.width,
  });

  final Song song;
  final List<SongSheetAction> actions;
  final double width;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    final bgColor = isDark ? const Color(0xFF1E212B) : colorScheme.surface;
    final borderColor = isDark
        ? Colors.white.withValues(alpha: 0.12)
        : colorScheme.outlineVariant.withValues(alpha: 0.8);
    final dividerColor = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : colorScheme.outlineVariant.withValues(alpha: 0.6);

    return Container(
      width: width,
      constraints: const BoxConstraints(maxHeight: 460),
      decoration: CqSquircleDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor, width: 1),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.12),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Material(
        type: MaterialType.transparency,
        child: CqClipRRect(
          borderRadius: BorderRadius.circular(13),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _DesktopSongMenuHeader(song: song),
              Divider(height: 1, thickness: 1, color: dividerColor),

              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final action in actions)
                        _DesktopSongActionItem(action: action),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DesktopSongActionItem extends StatefulWidget {
  const _DesktopSongActionItem({required this.action});

  final SongSheetAction action;

  @override
  State<_DesktopSongActionItem> createState() => _DesktopSongActionItemState();
}

class _DesktopSongActionItemState extends State<_DesktopSongActionItem> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final hoverColor = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : colorScheme.surfaceContainerHigh;
    final color = widget.action.danger
        ? colorScheme.error
        : colorScheme.onSurface;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: Semantics(
        button: true,
        label: widget.action.title,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.action.onTap == null
              ? null
              : () {
                  Navigator.of(context).pop();
                  Future<void>.delayed(
                    const Duration(milliseconds: 100),
                    () => widget.action.onTap!(),
                  );
                },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),

            constraints: const BoxConstraints(minHeight: 38),
            margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: CqSquircleDecoration(
              color: _hovering ? hoverColor : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                Icon(widget.action.icon, size: 18, color: color),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    widget.action.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: color,
                      decoration: TextDecoration.none,
                    ),
                  ),
                ),
                if (widget.action.subtitle != null) ...[
                  const SizedBox(width: 6),
                  Text(
                    widget.action.subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 11,
                      color: colorScheme.onSurfaceVariant,
                      decoration: TextDecoration.none,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Widget _cqOrIcon(IconData icon, {double size = 24, Color? color}) {
  final kind = cqKindForIcon(icon);
  if (kind == null) return Icon(icon, size: size, color: color);
  return CqIcon(kind, icon: icon, size: size, color: color);
}
