import 'package:flutter/material.dart';

import '../../controllers/auth_controller.dart';
import '../../models/saved_account.dart';
import 'app_dialog.dart';
import 'artwork.dart';
import 'toast.dart';

class SavedAccountsQuickLogin extends StatefulWidget {
  const SavedAccountsQuickLogin({super.key, required this.auth});

  final AuthController auth;

  @override
  State<SavedAccountsQuickLogin> createState() =>
      _SavedAccountsQuickLoginState();
}

class _SavedAccountsQuickLoginState extends State<SavedAccountsQuickLogin> {
  bool _busy = false;

  bool get _inFlight => _busy || widget.auth.isLoading;

  Future<void> _switch(SavedAccount account) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final ok = await widget.auth.switchAccount(account.userId);
      if (!mounted) return;
      if (ok) {
        Toast.success('已切换到 ${account.displayName}');
        return;
      }

      final message = widget.auth.errorMessage;
      if (message == null || message.isEmpty) return;
      Toast.error(message);

      if (message.contains('失效')) {
        await _confirmRemove(account, expired: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _remove(SavedAccount account) async {
    if (_busy) return;
    await _confirmRemove(account, expired: false);
  }

  Future<void> _confirmRemove(
    SavedAccount account, {
    required bool expired,
  }) async {
    final confirmed = await showAppConfirmDialog(
      context,
      title: expired ? '移除失效账号' : '移除账号',
      message: expired
          ? '「${account.displayName}」的本机登录凭证已失效，移除后将不再出现在这里。'
          : '确定将「${account.displayName}」从本机移除吗？移除后需要重新登录才能使用。',
      confirmText: '移除',
    );
    if (!confirmed || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.auth.removeAccount(account.userId);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.auth,
      builder: (context, _) {
        final accounts = widget.auth.savedAccounts;

        if (widget.auth.isRestoring ||
            accounts.isEmpty ||
            widget.auth.currentUserId != null) {
          return const SizedBox.shrink();
        }

        final colorScheme = Theme.of(context).colorScheme;
        final textTheme = Theme.of(context).textTheme;

        return Padding(
          padding: const EdgeInsets.only(top: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '已保存账号',
                      style: textTheme.titleSmall?.copyWith(
                        color: colorScheme.onSurface,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Text(
                    '点按直接登录',
                    style: textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              if (_inFlight) ...[
                const SizedBox(height: 8),
                const LinearProgressIndicator(minHeight: 2),
              ],
              const SizedBox(height: 10),

              IgnorePointer(
                ignoring: _inFlight,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < accounts.length; i++) ...[
                      if (i > 0) const SizedBox(height: 8),
                      _QuickLoginTile(
                        account: accounts[i],
                        onTap: () => _switch(accounts[i]),
                        onRemove: () => _remove(accounts[i]),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 18),

              Row(
                children: [
                  Expanded(
                    child: Divider(
                      height: 1,
                      color: colorScheme.outlineVariant.withValues(alpha: .7),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Text(
                      '或使用其他方式登录',
                      style: textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Divider(
                      height: 1,
                      color: colorScheme.outlineVariant.withValues(alpha: .7),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _QuickLoginTile extends StatelessWidget {
  const _QuickLoginTile({
    required this.account,
    required this.onTap,
    required this.onRemove,
  });

  final SavedAccount account;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final avatarUrl = account.avatarUrl;
    const avatarSize = 34.0;

    Widget initialFallback() => ColoredBox(
      color: colorScheme.primary.withValues(alpha: .12),
      child: Center(
        child: Text(
          account.displayName.substring(0, 1),
          style: TextStyle(
            color: colorScheme.primary,
            fontWeight: FontWeight.w900,
            fontSize: 14,
          ),
        ),
      ),
    );

    return Material(
      color: colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: SizedBox(
          height: 56,
          child: Padding(
            padding: const EdgeInsets.only(left: 12, right: 4),
            child: Row(
              children: [
                SizedBox.square(
                  dimension: avatarSize,
                  child: ClipOval(
                    child: avatarUrl == null || avatarUrl.isEmpty
                        ? initialFallback()
                        : RetryableNetworkImage(
                            url: avatarUrl,
                            fit: BoxFit.cover,
                            cacheWidth: decodeSizeFor(avatarSize),
                            cacheHeight: decodeSizeFor(avatarSize),
                            errorBuilder: (_, _, _) => initialFallback(),
                          ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        account.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onSurface,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'UID ${account.userId}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),

                IconButton(
                  tooltip: '移除账号',
                  icon: const Icon(Icons.close_rounded, size: 16),
                  color: colorScheme.onSurfaceVariant,
                  padding: EdgeInsets.zero,
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints.tightFor(
                    width: 40,
                    height: 40,
                  ),
                  onPressed: onRemove,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
