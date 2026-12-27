import 'package:flutter/material.dart';

import '../../controllers/auth_controller.dart';
import '../../controllers/player_controller.dart';
import '../../controllers/theme_controller.dart';
import '../../models/music_models.dart';
import '../../services/music_api.dart';
import '../widgets/toast.dart';

import '../cool/cool_sheet.dart';
/// 启动播放来源选择（issue #43）。
///
/// 流程：来源列表 →（歌单/榜单）二级目标列表 → 由 [PlayerController]
/// 落盘。需要登录的来源在未登录时只提示、不关闭弹层。
Future<void> showStartupPlayPicker(
  BuildContext context, {
  required PlayerController player,
  required AuthController auth,
  required MusicApi api,
}) async {
  final current = player.startupPlaySelection;
  final source = await showCoolBottomSheet<StartupPlaySource>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) {
      final colorScheme = Theme.of(sheetContext).colorScheme;
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
                child: Text(
                  '启动播放内容',
                  style: Theme.of(sheetContext).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              for (final option in StartupPlaySource.values)
                InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () {
                    if (option.needsLogin && !auth.isLoggedIn) {
                      Toast.info('登录后才能选择该来源');
                      return;
                    }
                    Navigator.of(sheetContext).pop(option);
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          option == current.source
                              ? Icons.radio_button_checked_rounded
                              : Icons.radio_button_off_rounded,
                          size: 22,
                          color: option == current.source
                              ? colorScheme.primary
                              : colorScheme.outline,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                option.label,
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                option.description,
                                style: Theme.of(sheetContext)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(color: colorScheme.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
  if (source == null || !context.mounted) return;

  var selection = StartupPlaySelection(source: source);
  if (source == StartupPlaySource.playlist) {
    final playlist = await _pickPlaylist(context, auth);
    if (playlist == null) return;
    selection = StartupPlaySelection(
      source: source,
      targetId: playlist.id,
      targetName: playlist.title,
    );
  } else if (source == StartupPlaySource.rank) {
    final rank = await _pickRank(context, api);
    if (rank == null) return;
    selection = StartupPlaySelection(
      source: source,
      targetId: '${rank.rankId}',
      targetName: rank.rankName,
    );
  }

  await player.setStartupPlaySelection(selection);
}

Future<PlaylistSummary?> _pickPlaylist(
  BuildContext context,
  AuthController auth,
) async {
  final seen = <String>{};
  final playlists = <PlaylistSummary>[];
  for (final playlist in <PlaylistSummary>[
    ...auth.createdPlaylists,
    ...auth.collectedPlaylists,
  ]) {
    // 「我喜欢」有独立来源入口；系统默认收藏不可删也不该作为目标。
    if (playlist.isLikedPlaylist || playlist.isSystemDefaultCollect) continue;
    if (playlist.id.isEmpty || !seen.add(playlist.id)) continue;
    playlists.add(playlist);
  }
  if (playlists.isEmpty) {
    Toast.info('暂无可选歌单，请稍后重试');
    return null;
  }
  return _showPickerList<PlaylistSummary>(
    context,
    title: '选择歌单',
    items: playlists,
    titleOf: (playlist) => playlist.title,
    subtitleOf: (playlist) =>
        playlist.songCount == null ? null : '${playlist.songCount} 首',
  );
}

Future<RankCategory?> _pickRank(BuildContext context, MusicApi api) async {
  List<RankCategory> ranks;
  try {
    ranks = await api.rankList();
  } catch (_) {
    Toast.error('排行榜加载失败');
    return null;
  }
  if (!context.mounted) return null;

  // 榜单接口可能下发分组 + 子榜单：展平并去重，分组本身也可作为目标。
  final seen = <int>{};
  final flat = <RankCategory>[];
  void add(RankCategory rank) {
    if (rank.rankId > 0 && seen.add(rank.rankId)) flat.add(rank);
    for (final child in rank.children) {
      add(child);
    }
  }

  for (final rank in ranks) {
    add(rank);
  }
  if (flat.isEmpty) {
    Toast.info('暂无可用排行榜');
    return null;
  }
  return _showPickerList<RankCategory>(
    context,
    title: '选择排行榜',
    items: flat,
    titleOf: (rank) => rank.rankName,
    subtitleOf: (rank) =>
        rank.updateFrequency.isEmpty ? null : rank.updateFrequency,
  );
}

Future<T?> _showPickerList<T>(
  BuildContext context, {
  required String title,
  required List<T> items,
  required String Function(T) titleOf,
  String? Function(T)? subtitleOf,
}) {
  return showCoolBottomSheet<T>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) {
      return SafeArea(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 460),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  title,
                  style: Theme.of(sheetContext).textTheme.titleLarge,
                ),
              ),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: items.length,
                  itemBuilder: (context, index) {
                    final item = items[index];
                    final subtitle = subtitleOf?.call(item);
                    return ListTile(
                      title: Text(titleOf(item)),
                      subtitle: subtitle == null ||
                              ThemeController.instance.isCoolQuack
                          ? null
                          : Text(subtitle),
                      onTap: () => Navigator.of(sheetContext).pop(item),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}
