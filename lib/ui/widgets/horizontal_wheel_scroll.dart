import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

class HorizontalWheelScroll extends StatefulWidget {
  const HorizontalWheelScroll({super.key, required this.builder});

  final Widget Function(BuildContext context, ScrollController controller)
  builder;

  @override
  State<HorizontalWheelScroll> createState() => _HorizontalWheelScrollState();
}

class _HorizontalWheelScrollState extends State<HorizontalWheelScroll> {
  final _controller = ScrollController(keepScrollOffset: false);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerSignal: (event) => _scrollOnWheel(event, _controller),
      child: widget.builder(context, _controller),
    );
  }
}

class HorizontalWheelPageScroll extends StatelessWidget {
  const HorizontalWheelPageScroll({
    super.key,
    required this.controller,
    required this.child,
  });

  final ScrollController controller;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerSignal: (event) => _scrollOnWheel(event, controller),
      child: child,
    );
  }
}

bool horizontalWheelConsumes({
  required double delta,
  required bool hasClients,
  required double maxScrollExtent,
  required double pixels,
  double epsilon = 0.5,
}) {
  if (delta == 0) return false;
  if (!hasClients || maxScrollExtent <= 0) return false;
  if (delta > 0) return pixels < maxScrollExtent - epsilon;
  return pixels > epsilon;
}

void _scrollOnWheel(PointerSignalEvent event, ScrollController controller) {
  if (event is! PointerScrollEvent) return;
  final delta = event.scrollDelta.dy;
  if (delta == 0 || !controller.hasClients) return;
  final position = controller.position;
  if (!horizontalWheelConsumes(
    delta: delta,
    hasClients: true,
    maxScrollExtent: position.maxScrollExtent,
    pixels: position.pixels,
  )) {
    return;
  }

  GestureBinding.instance.pointerSignalResolver.register(event, (
    resolvedEvent,
  ) {
    if (resolvedEvent is PointerScrollEvent) {
      position.pointerScroll(resolvedEvent.scrollDelta.dy);
    }
  });
}
