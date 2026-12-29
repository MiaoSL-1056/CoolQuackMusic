import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';

import '../../controllers/player_controller.dart';
import '../cool/cool_sheet.dart';

/// A-B 复读底部弹层（从下向上出现）。
///
/// 在播放位置打 A 点（起点）与 B 点（终点）后，播放到 B 会自动跳回 A 循环
/// 这一段——适合练歌、反复听副歌/间奏、语言学习。切歌后自动失效。
Future<void> showAbLoopSheet({
  required BuildContext context,
  required PlayerController player,
}) {
  return showCoolBottomSheet<void>(
    context: context,
    showDragHandle: true,
    backgroundColor: Theme.of(context).colorScheme.surfaceContainerHigh,
    builder: (_) => _AbLoopSheet(player: player),
  );
}

String _fmtAbTime(Duration? d) {
  if (d == null) return '--:--';
  final minutes = d.inMinutes;
  final seconds = d.inSeconds % 60;
  return '${minutes.toString().padLeft(2, '0')}:'
      '${seconds.toString().padLeft(2, '0')}';
}

class _AbLoopSheet extends StatelessWidget {
  const _AbLoopSheet({required this.player});

  final PlayerController player;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: player,
      builder: (context, _) {
        final scheme = Theme.of(context).colorScheme;
        final start = player.abLoopStart;
        final end = player.abLoopEnd;
        final active = player.isAbLoopActive;
        final now = player.smoothPosition;

        final String hint;
        if (active) {
          hint = '复读中：${_fmtAbTime(start)} – ${_fmtAbTime(end)}，到 B 点自动跳回 A 点';
        } else if (start == null) {
          hint = '在想要开始的位置点「设为当前」打 A 点';
        } else {
          hint = 'A 点已设为 ${_fmtAbTime(start)}；再在结束位置打一个更晚的 B 点';
        }

        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.loop_rounded,
                      size: 22,
                      color: active ? scheme.primary : scheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'A-B 复读',
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        color: scheme.onSurface,
                      ),
                    ),
                    const Spacer(),
                    ValueListenableBuilder<Duration>(
                      valueListenable: player.positionListenable,
                      builder: (context, live, _) => Text(
                        '当前 ${_fmtAbTime(live > Duration.zero ? live : now)}',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: scheme.onSurfaceVariant,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  hint,
                  style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
                ),
                const SizedBox(height: 12),
                _AbPointTile(
                  label: 'A 点（起点）',
                  value: start,
                  onSet: () => player.setAbLoopStart(player.smoothPosition),
                  onJump: start == null ? null : () => player.seek(start),
                ),
                const SizedBox(height: 8),
                _AbPointTile(
                  label: 'B 点（终点）',
                  value: end,
                  onSet: () => player.setAbLoopEnd(player.smoothPosition),
                  onJump: end == null ? null : () => player.seek(end),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: start == null && end == null
                            ? null
                            : () => player.clearAbLoop(),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(46),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(23),
                          ),
                        ),
                        child: const Text('清除复读'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton(
                        onPressed: () => Navigator.of(context).pop(),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(46),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(23),
                          ),
                        ),
                        child: const Text('完成'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _AbPointTile extends StatelessWidget {
  const _AbPointTile({
    required this.label,
    required this.value,
    required this.onSet,
    required this.onJump,
  });

  final String label;
  final Duration? value;
  final VoidCallback onSet;
  final VoidCallback? onJump;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final set = value != null;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
      decoration: BoxDecoration(
        color: scheme.surface.withValues(alpha: .55),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                _fmtAbTime(value),
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: set ? scheme.primary : scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const Spacer(),
          if (set)
            IconButton(
              tooltip: '跳到此处',
              onPressed: onJump,
              icon: const Icon(Icons.my_location_rounded, size: 20),
              color: scheme.onSurfaceVariant,
            ),
          TextButton(
            onPressed: onSet,
            child: Text(set ? '更新' : '设为当前'),
          ),
        ],
      ),
    );
  }
}
