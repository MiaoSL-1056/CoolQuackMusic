import 'package:flutter/material.dart';

import '../../controllers/player_controller.dart';
import '../../models/music_models.dart';
import '../cool/cool_sheet.dart';
import '../widgets/toast.dart';

Future<void> showPlaybackDownloadSheet({
  required BuildContext context,
  required Song song,
  required PlayerController player,
}) async {
  final downloads = player.downloadController;
  if (downloads == null) {
    Toast.info('下载功能未就绪');
    return;
  }
  if (song.source == SongSource.local) {
    Toast.info('本地歌曲无需下载');
    return;
  }
  final playbackQuality = player.audioQuality;
  final alreadyDownloaded = downloads.isDownloaded(song);

  final picked = await showCoolBottomSheet<AudioQuality>(
    context: context,
    showDragHandle: true,
    backgroundColor: Theme.of(context).colorScheme.surfaceContainerHigh,
    builder: (sheetContext) => _DownloadQualitySheet(
      song: song,
      playbackQuality: playbackQuality,
      alreadyDownloaded: alreadyDownloaded,
    ),
  );
  if (picked == null) return;

  await downloads.download(song, picked, respectQualityOverride: false);
  Toast.success('已加入下载队列  ${picked.label}（${picked.badge}）');
}

class _DownloadQualitySheet extends StatelessWidget {
  const _DownloadQualitySheet({
    required this.song,
    required this.playbackQuality,
    required this.alreadyDownloaded,
  });

  final Song song;
  final AudioQuality playbackQuality;
  final bool alreadyDownloaded;

  static IconData _iconFor(AudioQuality q) => switch (q) {
    AudioQuality.standard => Icons.music_note_outlined,
    AudioQuality.high => Icons.high_quality_outlined,
    AudioQuality.lossless => Icons.album_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
            child: Text(
              '选择下载音质',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: scheme.onSurface,
              ),
            ),
          ),
          for (final q in AudioQuality.values)
            ListTile(
              leading: Icon(_iconFor(q), color: scheme.onSurfaceVariant),
              title: Text(
                q.label,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: Text(q.badge),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (q == playbackQuality)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: Text(
                        '当前播放',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  if (alreadyDownloaded)
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: Icon(
                        Icons.download_done_rounded,
                        size: 18,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: scheme.onSurfaceVariant.withValues(alpha: .55),
                  ),
                ],
              ),
              onTap: () => Navigator.of(context).pop(q),
            ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}
