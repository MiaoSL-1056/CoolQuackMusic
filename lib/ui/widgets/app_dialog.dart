import 'package:flutter/material.dart';
import 'package:coolquack_music/ui/theme/squircle.dart';

class AppDialogShell extends StatelessWidget {
  const AppDialogShell({super.key, required this.child, this.maxWidth = 320});

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final dialogBg = isDark ? colorScheme.surfaceContainerLow : Colors.white;
    return Dialog(
      backgroundColor: dialogBg,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(18)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 48, vertical: 24),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 22),
          child: child,
        ),
      ),
    );
  }
}

class AppDialogTitle extends StatelessWidget {
  const AppDialogTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Text(
      text,
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.titleMedium?.copyWith(
        fontSize: 17,
        fontWeight: FontWeight.w800,
        color: isDark ? colorScheme.onSurface : const Color(0xFF1A1D24),
        height: 1.3,
      ),
    );
  }
}

class AppDialogMessage extends StatelessWidget {
  const AppDialogMessage(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Text(
      text,
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
        fontSize: 14,
        color: isDark ? colorScheme.onSurfaceVariant : const Color(0xFF5B606B),
        height: 1.6,
      ),
    );
  }
}

class AppPillButton extends StatelessWidget {
  const AppPillButton({
    super.key,
    required this.label,
    required this.foreground,
    required this.onTap,
    this.background,
    this.gradient,
  });

  final String label;
  final Color foreground;
  final Color? background;
  final Gradient? gradient;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: Ink(
          height: 46,
          decoration: CqSquircleDecoration(
            color: gradient == null ? background : null,
            gradient: gradient,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Center(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: foreground,
                fontSize: 15,
                fontWeight: FontWeight.w700,
                height: 1.2,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class AppDialogPillActions extends StatelessWidget {
  const AppDialogPillActions({
    super.key,
    this.cancelText = '取消',
    required this.confirmText,
    required this.onCancel,
    required this.onConfirm,
    this.confirmEnabled = true,
  });

  final String cancelText;
  final String confirmText;
  final VoidCallback? onCancel;
  final VoidCallback? onConfirm;
  final bool confirmEnabled;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cancelBg = isDark
        ? colorScheme.surfaceContainerHighest
        : const Color(0xFFF4F5F7);
    final cancelFg = isDark ? colorScheme.onSurface : const Color(0xFF1A1D24);
    final canConfirm = confirmEnabled && onConfirm != null;
    return Row(
      children: [
        Expanded(
          child: AppPillButton(
            label: cancelText,
            foreground: cancelFg,
            background: cancelBg,
            onTap: onCancel,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: canConfirm
              ? AppPillButton(
                  label: confirmText,
                  foreground: colorScheme.onPrimary,
                  gradient: AppDialogStyle.confirmGradient(colorScheme),
                  onTap: onConfirm,
                )
              : AppPillButton(
                  label: confirmText,
                  foreground: colorScheme.onSurfaceVariant.withValues(
                    alpha: 0.55,
                  ),
                  background: cancelBg,
                  onTap: null,
                ),
        ),
      ],
    );
  }
}

abstract final class AppDialogStyle {
  static LinearGradient confirmGradient(ColorScheme colorScheme) {
    return LinearGradient(
      begin: Alignment.centerLeft,
      end: Alignment.centerRight,
      colors: [
        Color.lerp(colorScheme.primary, Colors.white, 0.22) ??
            colorScheme.primary,
        colorScheme.primary,
      ],
    );
  }

  static Color barrierColor() => Colors.black.withValues(alpha: 0.4);
}

Future<bool> showAppConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmText = '确定',
  String cancelText = '取消',
  bool barrierDismissible = false,
}) async {
  var resolved = false;
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierColor: AppDialogStyle.barrierColor(),
    builder: (ctx) {
      void close(bool value) {
        if (resolved) return;
        resolved = true;
        Navigator.of(ctx).pop(value);
      }

      return AppDialogShell(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppDialogTitle(title),
            const SizedBox(height: 12),
            AppDialogMessage(message),
            const SizedBox(height: 22),
            AppDialogPillActions(
              confirmText: confirmText,
              cancelText: cancelText,
              onCancel: () => close(false),
              onConfirm: () => close(true),
            ),
          ],
        ),
      );
    },
  );
  return result ?? false;
}
