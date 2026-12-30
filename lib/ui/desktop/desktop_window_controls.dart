import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

class DesktopWindowCaptionButton extends StatefulWidget {
  const DesktopWindowCaptionButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.height = 40,
    this.hoverColor,
    this.hoverIconColor,
    this.iconColor,
    this.tooltip,
  });

  final IconData icon;
  final VoidCallback onTap;

  final double height;
  final Color? hoverColor;
  final Color? hoverIconColor;

  final Color? iconColor;
  final String? tooltip;

  @override
  State<DesktopWindowCaptionButton> createState() =>
      _DesktopWindowCaptionButtonState();
}

class _DesktopWindowCaptionButtonState
    extends State<DesktopWindowCaptionButton> {
  bool _isHovering = false;

  @override
  Widget build(BuildContext context) {
    final defaultIconColor =
        widget.iconColor ?? Theme.of(context).colorScheme.onSurfaceVariant;
    final defaultHoverBg = defaultIconColor.withValues(alpha: .12);

    final bgColor = _isHovering
        ? (widget.hoverColor ?? defaultHoverBg)
        : Colors.transparent;
    final iconColor = _isHovering
        ? (widget.hoverIconColor ?? defaultIconColor)
        : defaultIconColor;

    Widget button = MouseRegion(
      onEnter: (_) => setState(() => _isHovering = true),
      onExit: (_) => setState(() => _isHovering = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Container(
          width: 46,
          height: widget.height,
          color: bgColor,
          alignment: Alignment.center,
          child: Icon(widget.icon, size: 16, color: iconColor),
        ),
      ),
    );

    if (widget.tooltip != null) {
      button = Tooltip(
        message: widget.tooltip!,
        waitDuration: const Duration(milliseconds: 600),
        child: button,
      );
    }

    return button;
  }
}

class DesktopWindowControlsOverlay extends StatefulWidget {
  const DesktopWindowControlsOverlay({super.key, this.iconColor});

  final Color? iconColor;

  @override
  State<DesktopWindowControlsOverlay> createState() =>
      _DesktopWindowControlsOverlayState();
}

class _DesktopWindowControlsOverlayState
    extends State<DesktopWindowControlsOverlay>
    with WindowListener {
  bool _isMaximized = false;

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    _checkMaximized();
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    super.dispose();
  }

  Future<void> _checkMaximized() async {
    try {
      final maximized = await windowManager.isMaximized();
      if (mounted) setState(() => _isMaximized = maximized);
    } catch (_) {}
  }

  @override
  void onWindowMaximize() {
    if (mounted) setState(() => _isMaximized = true);
  }

  @override
  void onWindowUnmaximize() {
    if (mounted) setState(() => _isMaximized = false);
  }

  Future<void> _toggleMaximize() async {
    try {
      if (await windowManager.isMaximized()) {
        await windowManager.unmaximize();
      } else {
        await windowManager.maximize();
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      height: 40,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onDoubleTap: _toggleMaximize,
        child: DragToMoveArea(
          child: Row(
            children: [
              const Spacer(),
              DesktopWindowCaptionButton(
                icon: Icons.remove_rounded,
                tooltip: '最小化',
                iconColor: widget.iconColor,
                onTap: () async {
                  try {
                    await windowManager.minimize();
                  } catch (_) {}
                },
              ),
              DesktopWindowCaptionButton(
                icon: _isMaximized
                    ? Icons.filter_none_rounded
                    : Icons.crop_square_rounded,
                tooltip: _isMaximized ? '还原' : '最大化',
                iconColor: widget.iconColor,
                onTap: () async {
                  try {
                    if (await windowManager.isMaximized()) {
                      await windowManager.unmaximize();
                    } else {
                      await windowManager.maximize();
                    }
                  } catch (_) {}
                },
              ),
              DesktopWindowCaptionButton(
                icon: Icons.close_rounded,
                tooltip: '关闭',

                iconColor: widget.iconColor,
                hoverColor: const Color(0xFFE81123),
                hoverIconColor: Colors.white,
                onTap: () async {
                  try {
                    await windowManager.close();
                  } catch (_) {}
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
