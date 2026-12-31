import 'dart:async';

import 'package:flutter/material.dart';
import 'package:coolquack_music/ui/theme/squircle.dart';

enum ToastType { info, success, error }

class Toast {
  Toast._();

  static final GlobalKey<NavigatorState> navigatorKey =
      GlobalKey<NavigatorState>();

  static OverlayEntry? _currentEntry;
  static Timer? _dismissTimer;

  static void show(
    String message, {
    ToastType type = ToastType.info,
    Duration duration = const Duration(seconds: 4),
  }) {
    final overlay = navigatorKey.currentState?.overlay;
    if (overlay == null) return;

    _dismissTimer?.cancel();
    _currentEntry?.remove();

    final entry = OverlayEntry(
      builder: (context) => _ToastView(
        message: message,
        type: type,
        onDismissed: () {
          if (_currentEntry != null) {
            _currentEntry?.remove();
            _currentEntry = null;
          }
        },
      ),
    );
    _currentEntry = entry;
    overlay.insert(entry);

    _dismissTimer = Timer(duration, () {
      _currentState?.dismiss();
    });
  }

  static _ToastViewState? _currentState;

  static void _registerState(_ToastViewState state) {
    _currentState = state;
  }

  static void _unregisterState(_ToastViewState state) {
    if (identical(_currentState, state)) {
      _currentState = null;
    }
  }

  static void info(String message, {Duration? duration}) => show(
    message,
    type: ToastType.info,
    duration: duration ?? const Duration(seconds: 4),
  );

  static void success(String message, {Duration? duration}) => show(
    message,
    type: ToastType.success,
    duration: duration ?? const Duration(seconds: 4),
  );

  static void error(String message, {Duration? duration}) => show(
    message,
    type: ToastType.error,
    duration: duration ?? const Duration(seconds: 4),
  );
}

class _ToastView extends StatefulWidget {
  const _ToastView({
    required this.message,
    required this.type,
    required this.onDismissed,
  });

  final String message;
  final ToastType type;
  final VoidCallback onDismissed;

  @override
  State<_ToastView> createState() => _ToastViewState();
}

class _ToastViewState extends State<_ToastView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _fade;
  late final Animation<Offset> _slide;
  bool _dismissed = false;

  @override
  void initState() {
    super.initState();
    Toast._registerState(this);
    _controller = AnimationController(
      duration: const Duration(milliseconds: 220),
      reverseDuration: const Duration(milliseconds: 180),
      vsync: this,
    );
    _fade = CurvedAnimation(parent: _controller, curve: Curves.easeOut);
    _slide = Tween<Offset>(
      begin: const Offset(0, 0.35),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));
    _controller.forward();
  }

  @override
  void dispose() {
    Toast._unregisterState(this);
    _controller.dispose();
    super.dispose();
  }

  void dismiss() {
    if (_dismissed || !mounted) return;
    _dismissed = true;
    _controller.reverse().whenComplete(() {
      if (mounted) widget.onDismissed();
    });
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final (icon, accentColor) = switch (widget.type) {
      ToastType.info => (Icons.info_outline_rounded, colorScheme.primary),
      ToastType.success => (
        Icons.check_circle_rounded,
        const Color(0xFF24C768),
      ),
      ToastType.error => (Icons.error_outline_rounded, colorScheme.error),
    };

    return Positioned(
      left: 0,
      right: 0,
      bottom:
          MediaQuery.viewInsetsOf(context).bottom +
          MediaQuery.paddingOf(context).bottom +
          96,
      child: SafeArea(
        top: false,
        child: Center(
          child: FadeTransition(
            opacity: _fade,
            child: SlideTransition(
              position: _slide,
              child: Material(
                color: Colors.transparent,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 24),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    decoration: CqSquircleDecoration(
                      color:
                          (isDark
                                  ? const Color(0xFF1F242E)
                                  : const Color(0xFFFFFFFF))
                              .withValues(alpha: isDark ? .96 : .98),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: accentColor.withValues(alpha: .28),
                        width: 1,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(
                            alpha: isDark ? .45 : .14,
                          ),
                          blurRadius: 22,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(icon, size: 20, color: accentColor),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            widget.message,
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(
                                  color: isDark
                                      ? Colors.white
                                      : const Color(0xFF1A1F2B),
                                  fontWeight: FontWeight.w600,
                                  height: 1.35,
                                ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
