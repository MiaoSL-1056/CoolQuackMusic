import 'dart:math' as math;

import 'package:flutter/material.dart';

class QueueLocateController {
  QueueLocateController({
    required double rowStride,
    int? initialIndex,
    double assumedViewportExtent = 360,
  }) : _rowStride = rowStride,
       controller = ScrollController(
         initialScrollOffset: initialIndex == null || initialIndex < 0
             ? 0
             : math.max(
                 0.0,
                 (initialIndex + 0.5) * rowStride - assumedViewportExtent / 2,
               ),
       );

  static const int _maxJumpRounds = 3;

  final double _rowStride;
  final ScrollController controller;

  void correctWhenEntranceSettled(
    Animation<double>? entrance,
    GlobalKey rowKey, {
    required int index,
    required int itemCount,
  }) {
    if (entrance == null || entrance.isCompleted) {
      _scheduleCorrection(rowKey, index: index, itemCount: itemCount);
      return;
    }
    void listener(AnimationStatus status) {
      switch (status) {
        case AnimationStatus.completed:
          entrance.removeStatusListener(listener);
          _scheduleCorrection(rowKey, index: index, itemCount: itemCount);
        case AnimationStatus.dismissed:
          entrance.removeStatusListener(listener);
        default:
          break;
      }
    }

    entrance.addStatusListener(listener);
  }

  void _scheduleCorrection(
    GlobalKey rowKey, {
    required int index,
    required int itemCount,
  }) {
    WidgetsBinding.instance.addPostFrameCallback(
      (_) =>
          _centerOn(rowKey, index: index, itemCount: itemCount, animate: false),
    );
  }

  Future<void> locate(int index, GlobalKey rowKey, {required int itemCount}) =>
      _centerOn(rowKey, index: index, itemCount: itemCount, animate: true);

  Future<void> _centerOn(
    GlobalKey rowKey, {
    required int index,
    required int itemCount,
    required bool animate,
  }) async {
    if (!controller.hasClients) return;

    BuildContext? rowContext = rowKey.currentContext;
    if (rowContext == null || !rowContext.mounted) {
      for (var round = 0; round < _maxJumpRounds; round++) {
        controller.jumpTo(_centerEstimate(index, _measuredStride(itemCount)));

        WidgetsBinding.instance.scheduleFrame();
        await WidgetsBinding.instance.endOfFrame;
        if (!controller.hasClients) return;
        rowContext = rowKey.currentContext;
        if (rowContext != null && rowContext.mounted) break;
        rowContext = null;
      }
      if (rowContext == null || !rowContext.mounted) return;
    }

    await Scrollable.ensureVisible(
      rowContext,
      alignment: 0.5,
      duration: animate ? const Duration(milliseconds: 250) : Duration.zero,
      curve: Curves.easeOutCubic,
    );
  }

  double _centerEstimate(int index, double stride) {
    final position = controller.position;
    return ((index + 0.5) * stride - position.viewportDimension / 2).clamp(
      0.0,
      position.maxScrollExtent,
    );
  }

  double _measuredStride(int itemCount) {
    if (itemCount <= 0) return _rowStride;
    final position = controller.position;
    final extent = position.maxScrollExtent + position.viewportDimension;
    if (extent <= 0) return _rowStride;
    return extent / itemCount;
  }

  void dispose() => controller.dispose();
}
