import 'package:flutter/material.dart';

import '../../controllers/theme_controller.dart';

/// CoolQuack 主题可用的鸭子图标（文件名见 lib/assets/coolquack/）。
enum CqIconKind {
  favorite,
  downloaded,
  recent,
  local,
  settings,
  search,
  more,
  playlist,
  shuffle,
  repeat,
  addPlaylist,
  download,
  share,
  delete,
  like,
  dislike,
  play,
  pause,
  prev,
  next,
  volume,
  btnLike,
  btnDownload,
  queue,
}

String _assetOf(CqIconKind kind) => switch (kind) {
      CqIconKind.addPlaylist => 'add_playlist',
      CqIconKind.btnLike => 'btn_like',
      CqIconKind.btnDownload => 'btn_download',
      _ => kind.name,
    };

/// 默认唱片/封面图（图二）。
const cqDefaultCoverAsset = 'lib/assets/coolquack/default_cover.jpg';

/// 按 Material 图标语义映射到 CoolQuack 素材；无对应素材返回 null（保留原图标）。
CqIconKind? cqKindForIcon(IconData icon) {
  if (icon == Icons.favorite_rounded ||
      icon == Icons.favorite ||
      icon == Icons.favorite_border_rounded ||
      icon == Icons.favorite_border) {
    return CqIconKind.favorite;
  }
  if (icon == Icons.download_done_rounded ||
      icon == Icons.download_done ||
      icon == Icons.download_done_outlined) {
    return CqIconKind.downloaded;
  }
  if (icon == Icons.download_rounded ||
      icon == Icons.download ||
      icon == Icons.file_download_outlined) {
    return CqIconKind.download;
  }
  if (icon == Icons.access_time_filled_rounded ||
      icon == Icons.access_time_rounded ||
      icon == Icons.access_time ||
      icon == Icons.history_rounded ||
      icon == Icons.history) {
    return CqIconKind.recent;
  }
  if (icon == Icons.save_rounded ||
      icon == Icons.save ||
      icon == Icons.folder_rounded ||
      icon == Icons.folder ||
      icon == Icons.folder_outlined ||
      icon == Icons.sd_storage_rounded) {
    return CqIconKind.local;
  }
  if (icon == Icons.settings_rounded ||
      icon == Icons.settings_outlined ||
      icon == Icons.settings) {
    return CqIconKind.settings;
  }
  if (icon == Icons.search_rounded ||
      icon == Icons.search ||
      icon == Icons.search_outlined) {
    return CqIconKind.search;
  }
  if (icon == Icons.more_horiz ||
      icon == Icons.more_horiz_rounded ||
      icon == Icons.more_vert ||
      icon == Icons.more_vert_rounded) {
    return CqIconKind.more;
  }
  if (icon == Icons.queue_music_rounded ||
      icon == Icons.queue_music ||
      icon == Icons.playlist_play_rounded ||
      icon == Icons.playlist_play) {
    return CqIconKind.playlist;
  }
  if (icon == Icons.shuffle_rounded || icon == Icons.shuffle) {
    return CqIconKind.shuffle;
  }
  if (icon == Icons.repeat_rounded ||
      icon == Icons.repeat ||
      icon == Icons.repeat_one_rounded ||
      icon == Icons.repeat_one) {
    return CqIconKind.repeat;
  }
  if (icon == Icons.playlist_add_rounded ||
      icon == Icons.playlist_add ||
      icon == Icons.add_rounded) {
    return CqIconKind.addPlaylist;
  }
  if (icon == Icons.share_rounded ||
      icon == Icons.share ||
      icon == Icons.share_outlined) {
    return CqIconKind.share;
  }
  if (icon == Icons.delete_outline_rounded ||
      icon == Icons.delete_outline ||
      icon == Icons.delete_rounded ||
      icon == Icons.delete) {
    return CqIconKind.delete;
  }
  if (icon == Icons.thumb_up_rounded ||
      icon == Icons.thumb_up_alt_rounded ||
      icon == Icons.thumb_up_outlined ||
      icon == Icons.thumb_up) {
    return CqIconKind.like;
  }
  if (icon == Icons.thumb_down_rounded ||
      icon == Icons.thumb_down_alt_rounded ||
      icon == Icons.thumb_down_outlined ||
      icon == Icons.thumb_down) {
    return CqIconKind.dislike;
  }
  return null;
}

/// 默认图标：CoolQuack 主题开启时显示鸭子素材，否则显示原 Material 图标。
class CqIcon extends StatelessWidget {
  const CqIcon(
    this.kind, {
    super.key,
    required this.icon,
    this.size = 24,
    this.color,
    this.semanticLabel,
  });

  final CqIconKind kind;
  final IconData icon;
  final double size;
  final Color? color;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final fallback = Icon(
      icon,
      size: size,
      color: color,
      semanticLabel: semanticLabel,
    );
    // 主动监听主题控制器：切回默认 UI 时 CqIcon 自己也会立刻换回 Material 图标，
    // 不依赖宿主页面是否被重建。
    return AnimatedBuilder(
      animation: ThemeController.instance,
      builder: (context, _) {
        if (!ThemeController.instance.isCoolQuack) return fallback;
        return Image.asset(
          'lib/assets/coolquack/${_assetOf(kind)}.png',
          width: size,
          height: size,
          fit: BoxFit.contain,
          semanticLabel: semanticLabel,
          errorBuilder: (_, _, _) => fallback,
        );
      },
    );
  }
}

/// 默认封面/唱片图（图二）通用组件；失败时回退到音符图标。
class CqDefaultCover extends StatelessWidget {
  const CqDefaultCover({super.key, this.size, this.iconSize = 24});

  final double? size;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Image.asset(
      cqDefaultCoverAsset,
      width: size,
      height: size,
      fit: BoxFit.cover,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => ColoredBox(
        color: scheme.surfaceContainerHighest,
        child: Center(
          child: Icon(
            Icons.music_note_rounded,
            color: scheme.primary,
            size: iconSize,
          ),
        ),
      ),
    );
  }
}

/// 无封面时的占位：统一用图二（默认唱片图）。
class CqFallbackCover extends StatelessWidget {
  const CqFallbackCover({super.key, this.icon = Icons.music_note_rounded});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final side = constraints.biggest.shortestSide;
        return Image.asset(
          cqDefaultCoverAsset,
          fit: BoxFit.cover,
          width: double.infinity,
          height: double.infinity,
          errorBuilder: (_, _, _) => ColoredBox(
            color: scheme.primaryContainer,
            child: Center(
              child: Icon(
                icon,
                color: scheme.onPrimaryContainer.withValues(alpha: .75),
                size: side.isFinite ? (side * .46).clamp(24.0, 96.0) : 40.0,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// 图三第三行的 7 张鸭子封面（CoolQuack 主题里无封面歌曲的兜底背景）。
const cqCoverAssets = <String>[
  'lib/assets/coolquack/cover_default.png',
  'lib/assets/coolquack/cover_scenery.png',
  'lib/assets/coolquack/cover_gradient.png',
  'lib/assets/coolquack/cover_music.png',
  'lib/assets/coolquack/cover_night.png',
  'lib/assets/coolquack/cover_space.png',
  'lib/assets/coolquack/cover_nature.png',
];

String cqCoverAssetForSong(String title) {
  final index = title.isEmpty
      ? 0
      : title.codeUnits.fold<int>(0, (a, b) => (a * 31 + b) & 0x7fffffff) %
            cqCoverAssets.length;
  return cqCoverAssets[index];
}
