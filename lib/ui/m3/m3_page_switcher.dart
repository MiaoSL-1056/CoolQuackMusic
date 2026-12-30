import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

class M3PageSwitcher extends StatefulWidget {
  const M3PageSwitcher({
    super.key,
    required this.index,
    required this.children,
    this.progress,
  });

  final int index;
  final List<Widget> children;

  final ValueListenable<double>? progress;

  @override
  State<M3PageSwitcher> createState() => _M3PageSwitcherState();
}

class _M3PageSwitcherState extends State<M3PageSwitcher> {
  @override
  Widget build(BuildContext context) {
    final external = widget.progress;
    if (external == null) {
      return Stack(
        fit: StackFit.expand,
        children: [
          for (var i = 0; i < widget.children.length; i++)
            IgnorePointer(
              ignoring: i != widget.index,
              child: AnimatedSlide(
                offset: widget.index == i
                    ? Offset.zero
                    : Offset(i < widget.index ? -1 : 1, 0),
                duration: const Duration(milliseconds: 380),
                curve: const Cubic(0.2, 0.0, 0.0, 1.0),
                child: widget.children[i],
              ),
            ),
        ],
      );
    }

    return ValueListenableBuilder<double>(
      valueListenable: external,
      builder: (context, p, _) => Stack(
        fit: StackFit.expand,
        children: [
          for (var i = 0; i < widget.children.length; i++)
            if ((i - p).abs() < 0.999)
              IgnorePointer(
                ignoring: i != widget.index,
                child: FractionalTranslation(
                  translation: Offset(i - p, 0),
                  child: RepaintBoundary(child: widget.children[i]),
                ),
              ),
        ],
      ),
    );
  }
}
