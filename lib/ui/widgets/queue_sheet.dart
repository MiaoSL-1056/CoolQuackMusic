import 'dart:async' show unawaited;

import 'package:flutter/material.dart';

import '../../controllers/player_controller.dart';
import '../../models/music_models.dart';
import '../player/song_tap_handler.dart';
import 'artwork.dart';
import 'marquee_text.dart';
import 'queue_locate.dart';
import 'toast.dart';
import 'package:shiyin_music/ui/theme/squircle.dart';

import '../cool/cool_sheet.dart';

Future<void> showQueueSheet(BuildContext context, PlayerController player) {
  return showCoolBottomSheet<void>(
    context: context,
    showDragHandle: true,
    backgroundColor: Theme.of(context).colorScheme.surface,

    constraints: BoxConstraints(
      maxHeight: MediaQuery.sizeOf(context).height * 0.45,
    ),
    shape: const RoundedSuperellipseBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => _QueueSheetBody(player: player),
  );
}

class _QueueSheetBody extends StatefulWidget {
  const _QueueSheetBody({required this.player});

  final PlayerController player;

  @override
  State<_QueueSheetBody> createState() => _QueueSheetBodyState();
}

class _QueueSheetBodyState extends State<_QueueSheetBody> {
  static const double _rowStride = 58;

  final GlobalKey _activeRowKey = GlobalKey();
  late final QueueLocateController _locate;
  Animation<double>? _entrance;
  bool _correctScheduled = false;

  int _indexOfCurrent() {
    final current = widget.player.currentSong;
    if (current == null) return -1;
    return widget.player.queue.indexWhere((song) => isSameSong(current, song));
  }

  @override
  void initState() {
    super.initState();
    _locate = QueueLocateController(
      rowStride: _rowStride,
      initialIndex: _indexOfCurrent(),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _entrance ??= ModalRoute.of(context)?.animation;
    if (_correctScheduled) return;
    _correctScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _locate.correctWhenEntranceSettled(
          _entrance,
          _activeRowKey,
          index: _indexOfCurrent(),
          itemCount: widget.player.queue.length,
        );
      }
    });
  }

  @override
  void dispose() {
    _locate.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(0, 0, 0, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AnimatedBuilder(
              animation: widget.player,
              builder: (context, _) {
                final activeIndex = _indexOfCurrent();
                return Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Row(
                    children: [
                      Text(
                        '播放队列',
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${widget.player.queue.length} 首',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const Spacer(),

                      IconButton(
                        tooltip: '定位到正在播放',
                        visualDensity: VisualDensity.compact,
                        onPressed: activeIndex >= 0
                            ? () => unawaited(
                                _locate.locate(
                                  activeIndex,
                                  _activeRowKey,
                                  itemCount: widget.player.queue.length,
                                ),
                              )
                            : null,
                        icon: const Icon(Icons.my_location_rounded, size: 20),
                        color: colorScheme.onSurfaceVariant,
                      ),
                      TextButton(
                        onPressed: widget.player.queue.length > 1
                            ? () => clearQueue(context, widget.player)
                            : null,
                        child: Text(
                          '清空',
                          style: TextStyle(color: colorScheme.error),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
            Flexible(
              child: AnimatedBuilder(
                animation: widget.player,
                builder: (context, _) {
                  if (widget.player.queue.isEmpty) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 32),
                      child: Center(
                        child: Text(
                          '播放队列为空',
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: colorScheme.onSurfaceVariant),
                        ),
                      ),
                    );
                  }

                  final activeIndex = _indexOfCurrent();
                  return ListView.separated(
                    controller: _locate.controller,
                    shrinkWrap: true,
                    itemCount: widget.player.queue.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 2),
                    itemBuilder: (context, index) {
                      final song = widget.player.queue[index];
                      final active = isSameSong(
                        widget.player.currentSong,
                        song,
                      );
                      return KeyedSubtree(
                        key: index == activeIndex ? _activeRowKey : null,
                        child: QueueTile(
                          song: song,
                          index: index + 1,
                          active: active,
                          isPlaying: active && widget.player.isPlaying,
                          onTap: () {
                            if (isSameSong(widget.player.currentSong, song)) {
                              Navigator.of(context).pop();
                              return;
                            }
                            Navigator.of(context).pop();
                            widget.player.playSong(
                              song,
                              queue: widget.player.queue,
                            );
                          },
                          onDelete: widget.player.queue.length > 1
                              ? () => removeFromQueue(
                                  context,
                                  widget.player,
                                  index,
                                )
                              : null,
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

void removeFromQueue(
  BuildContext sheetContext,
  PlayerController player,
  int index,
) {
  final newQueue = List<Song>.of(player.queue);
  if (index < 0 || index >= newQueue.length) return;
  final removed = newQueue.removeAt(index);
  final current = player.currentSong;
  if (current == null) return;

  if (isSameSong(current, removed)) {
    final nextIndex = index.clamp(0, newQueue.length - 1);
    if (newQueue.isEmpty) {
      Navigator.of(sheetContext).pop();
      unawaited(player.replaceQueue([current]));
      return;
    }
    Navigator.of(sheetContext).pop();
    unawaited(player.playSong(newQueue[nextIndex], queue: newQueue));
  } else {
    unawaited(player.replaceQueue(newQueue));
  }
}

void clearQueue(BuildContext sheetContext, PlayerController player) {
  final current = player.currentSong;
  if (current == null) return;
  Navigator.of(sheetContext).pop();
  unawaited(player.replaceQueue([current]));
  Toast.success('已清空播放队列');
}

class QueueTile extends StatelessWidget {
  const QueueTile({
    super.key,
    required this.song,
    required this.index,
    required this.active,
    required this.isPlaying,
    required this.onTap,
    this.onDelete,
  });

  final Song song;
  final int index;
  final bool active;
  final bool isPlaying;
  final VoidCallback onTap;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return InkWell(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),

        decoration: CqSquircleDecoration(
          color: active
              ? colorScheme.primary.withValues(alpha: .10)
              : Colors.transparent,
        ),
        child: Row(
          children: [
            SizedBox(
              width: 24,
              child: Text(
                '$index',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: active
                      ? colorScheme.primary
                      : colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Artwork(url: song.coverUrl, size: 40, borderRadius: 8),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  MarqueeText.text(
                    song.title,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      color: active ? colorScheme.primary : null,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    song.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: active
                          ? colorScheme.primary.withValues(alpha: .72)
                          : colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            if (active)
              Icon(
                isPlaying ? Icons.equalizer_rounded : Icons.pause_rounded,
                size: 18,
                color: colorScheme.primary,
              ),
            if (onDelete != null) ...[
              const SizedBox(width: 4),
              IconButton(
                icon: const Icon(Icons.remove_circle_outline_rounded, size: 20),
                onPressed: onDelete,
                visualDensity: VisualDensity.compact,
                tooltip: '从队列移除',
                color: colorScheme.onSurfaceVariant,
                constraints: const BoxConstraints(),
                padding: EdgeInsets.zero,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
