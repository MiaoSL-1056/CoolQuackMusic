import 'package:flutter/material.dart';

class LazyIndexedStack extends StatefulWidget {
  const LazyIndexedStack({
    super.key,
    required this.index,
    required this.children,
    this.maxKeepAlive = defaultMaxKeepAlive,
  });

  static const int defaultMaxKeepAlive = 3;

  final int index;

  final List<Widget> children;

  final int maxKeepAlive;

  @override
  State<LazyIndexedStack> createState() => _LazyIndexedStackState();
}

class _LazyIndexedStackState extends State<LazyIndexedStack> {
  final _built = <int>{};

  void _touch(int index) {
    _built
      ..remove(index)
      ..add(index);

    var limit = widget.maxKeepAlive;
    if (limit < 1) limit = 1;
    while (_built.length > limit) {
      final oldest = _built.first;

      if (oldest == widget.index) break;
      _built.remove(oldest);
    }
  }

  @override
  void initState() {
    super.initState();
    _touch(widget.index);
  }

  @override
  void didUpdateWidget(covariant LazyIndexedStack oldWidget) {
    super.didUpdateWidget(oldWidget);

    _built.removeWhere((i) => i >= widget.children.length);

    _touch(widget.index);
  }

  @override
  Widget build(BuildContext context) {
    return IndexedStack(
      index: widget.index,
      children: [
        for (var i = 0; i < widget.children.length; i++)
          _built.contains(i) ? widget.children[i] : const SizedBox.shrink(),
      ],
    );
  }
}
