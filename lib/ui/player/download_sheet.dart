import 'package:flutter/material.dart';

import '../../controllers/download_controller.dart';
import '../../controllers/player_controller.dart';
import '../../models/music_models.dart';
import '../cool/cool_sheet.dart';
import '../widgets/toast.dart';

/// 播放页「下载」底部弹层：从屏幕底部上滑出现，选择要下载的音质档位。
///
/// 之前播放页的下载按钮直接用「当前播放音质」静默入队，用户无法选择；
/// 现在统一走这个弹层：三档音质（标准 / 高品 / 无损）一屏可选，标注当前
/// 播放档位与已下载状态，选完才入队。B 站视频在 B 站播放器里另有
/// 「画质 + 音质全部展示」的下载弹层（见 bilibili_player_body.dart）。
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

  await downloads.download(
    song,
    picked,
    // 用户在这里明确选了档位：不再被「设置→下载音质」的跟随/固定档覆盖。
    respectQualityOverride: false,
  );
  Toast.success('已加入下载队列 · ${picked.label}（${picked.badge}）');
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

  static String _hintFor(AudioQuality q) => switch (q) {
    AudioQuality.standard => '省流量，文件最小',
    AudioQuality.high => '体积与音质均衡，推荐',
    AudioQuality.lossless => '单曲约 30–50MB；无无损源时自动降级',
  };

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
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 0, 6, 2),
              child: Text(
                '选择下载音质',
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                  color: scheme.onSurface,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 0, 6, 12),
              child: Text(
                song.artist.isEmpty
                    ? song.title
                    : '${song.title} · ${song.artist}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
            for (final q in AudioQuality.values)
              _QualityTile(
                quality: q,
                icon: _iconFor(q),
                hint: _hintFor(q),
                isCurrentPlayback: q == playbackQuality,
                alreadyDownloaded: alreadyDownloaded,
                onTap: () => Navigator.of(context).pop(q),
              ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Text(
                alreadyDownloaded
                    ? '这首歌已下载过；重新选择档位会补下新档位'
                    : '下载文件保存到设置中的下载目录',
                style: TextStyle(
                  fontSize: 12,
                  color: scheme.onSurfaceVariant.withValues(alpha: .8),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QualityTile extends StatelessWidget {
  const _QualityTile({
    required this.quality,
    required this.icon,
    required this.hint,
    required this.isCurrentPlayback,
    required this.alreadyDownloaded,
    required this.onTap,
  });

  final AudioQuality quality;
  final IconData icon;
  final String hint;
  final bool isCurrentPlayback;
  final bool alreadyDownloaded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: scheme.surface.withValues(alpha: .55),
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: .14),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, size: 21, color: scheme.primary),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            quality.label,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: scheme.onSurface,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.primary.withValues(alpha: .16),
                              borderRadius: BorderRadius.circular(7),
                            ),
                            child: Text(
                              quality.badge,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                color: scheme.primary,
                              ),
                            ),
                          ),
                          if (isCurrentPlayback) ...[
                            const SizedBox(width: 6),
                            Text(
                              '当前播放',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        hint,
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
                if (alreadyDownloaded)
                  Icon(
                    Icons.download_done_rounded,
                    size: 20,
                    color: scheme.primary.withValues(alpha: .8),
                  )
                else
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 20,
                    color: scheme.onSurfaceVariant.withValues(alpha: .55),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 供播放页其它入口复用的下载控制器读取（与 PosterActionRail 一致）。
DownloadController? downloadControllerOf(PlayerController player) {
  try {
    return player.downloadController;
  } catch (_) {
    return null;
  }
}
