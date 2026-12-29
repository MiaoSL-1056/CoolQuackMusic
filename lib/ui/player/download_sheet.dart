import 'package:flutter/material.dart';

import '../../controllers/player_controller.dart';
import '../../models/music_models.dart';
import '../cool/cool_sheet.dart';
import '../widgets/toast.dart';

/// 播放页「下载」底部弹层：从屏幕底部上滑出现，选择要下载的音质档位。
///
/// 之前播放页的下载按钮直接用「当前播放音质」静默入队，用户无法选择；
/// 现在统一走这个弹层：三档音质（标准 / 高品 / 无损）一屏可选，标注当前
/// 播放档位与已下载状态，选完才入队。版式与 B 站播放器的下载弹层一致：
/// 简洁的标题 + 列表行，不用卡片框、彩色圆形底与徽标。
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
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                '${q.badge} · ${_hintFor(q)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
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
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 2, 20, 14),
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
    );
  }
}
