import 'package:flutter/material.dart';

import '../../controllers/auth_controller.dart';
import '../../models/music_models.dart';
import '../../services/music_api.dart';
import '../pages/login_page.dart';
import 'app_dialog.dart';
import 'artwork.dart';
import 'toast.dart';
import 'package:coolquack_music/ui/theme/squircle.dart';

import '../cool/cool_sheet.dart';

Future<void> showAccountSwitcherSheet(
  BuildContext context,
  AuthController auth,
  MusicApi api,
) async {
  final addAccount = await showCoolBottomSheet<bool>(
    context: context,
    isScrollControlled: true,

    isDismissible: true,

    enableDrag: false,
    barrierLabel: '关闭切换账号面板',
    backgroundColor: Theme.of(context).colorScheme.surfaceContainerHigh,
    builder: (_) => AccountSwitcherSheet(auth: auth),
  );
  if (addAccount == true && context.mounted) {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => LoginPage(auth: auth, api: api, isAddAccount: true),
      ),
    );
  }
}

class AccountSwitcherSheet extends StatefulWidget {
  const AccountSwitcherSheet({super.key, required this.auth});

  final AuthController auth;

  @override
  State<AccountSwitcherSheet> createState() => _AccountSwitcherSheetState();
}

class _AccountSwitcherSheetState extends State<AccountSwitcherSheet> {
  bool _busy = false;

  Future<void> _setBusy(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _switch(SavedAccount account) async {
    if (_busy || widget.auth.isLoading) return;
    await _setBusy(() async {
      final ok = await widget.auth.switchAccount(account.userId);
      if (!mounted) return;
      if (ok) {
        final nickname = widget.auth.profile?.nickname.trim();
        Toast.success(
          '已切换到 ${(nickname != null && nickname.isNotEmpty) ? nickname : account.displayName}',
        );
        Navigator.of(context).pop();
        return;
      }

      final error = widget.auth.errorMessage;
      if (error == null || error.isEmpty) return;
      Toast.error(error);
    });
  }

  Future<void> _remove(SavedAccount account) async {
    if (_busy) return;
    final wasCurrent = account.userId == widget.auth.currentUserId;
    final confirmed = await showAppConfirmDialog(
      context,
      title: '移除账号',
      message: '确定将「${account.displayName}」从本机移除吗？移除后需要重新登录才能使用。',
      confirmText: '移除',
    );
    if (!confirmed || !mounted) return;
    await _setBusy(() async {
      await widget.auth.removeAccount(account.userId);
      if (!mounted) return;

      if (wasCurrent) Navigator.of(context).pop();
    });
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return PopScope(
      canPop: !_busy && !widget.auth.isLoading,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: AnimatedBuilder(
            animation: widget.auth,
            builder: (context, _) {
              final accounts = widget.auth.savedAccounts;
              final currentUserId = widget.auth.currentUserId;
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '切换账号',
                          style: textTheme.titleLarge?.copyWith(
                            color: colorScheme.onSurface,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),

                      IconButton(
                        tooltip: '关闭',
                        visualDensity: VisualDensity.compact,
                        icon: Icon(
                          Icons.close_rounded,
                          color: colorScheme.onSurfaceVariant,
                        ),

                        onPressed: _busy || widget.auth.isLoading
                            ? null
                            : () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '点击账号快速切换，右侧按钮从本机移除',
                    style: textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (_busy) ...[
                    const SizedBox(height: 10),
                    LinearProgressIndicator(
                      minHeight: 2.5,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Flexible(
                    child: IgnorePointer(
                      ignoring: _busy,
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: accounts.length + 1,
                        separatorBuilder: (_, _) => Divider(
                          height: 1,
                          indent: 62,
                          color: Theme.of(
                            context,
                          ).colorScheme.outlineVariant.withValues(alpha: .24),
                        ),
                        itemBuilder: (context, index) {
                          if (index == accounts.length) {
                            return _AddAccountTile(
                              onTap: () => Navigator.of(context).pop(true),
                            );
                          }
                          final account = accounts[index];
                          return _SavedAccountTile(
                            account: account,
                            isCurrent: account.userId == currentUserId,
                            onTap: () => _switch(account),
                            onRemove: () => _remove(account),
                          );
                        },
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _SavedAccountTile extends StatelessWidget {
  const _SavedAccountTile({
    required this.account,
    required this.isCurrent,
    required this.onTap,
    required this.onRemove,
  });

  final SavedAccount account;
  final bool isCurrent;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final avatarUrl = account.avatarUrl;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: isCurrent ? null : onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
          child: Row(
            children: [
              SizedBox.square(
                dimension: 48,
                child: ClipOval(
                  child: avatarUrl == null || avatarUrl.isEmpty
                      ? ColoredBox(
                          color: colorScheme.primary.withValues(alpha: .12),
                          child: Center(
                            child: Text(
                              account.displayName.substring(0, 1),
                              style: TextStyle(
                                color: colorScheme.primary,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                        )
                      : RetryableNetworkImage(
                          url: avatarUrl,
                          fit: BoxFit.cover,
                          cacheWidth: decodeSizeFor(48),
                          cacheHeight: decodeSizeFor(48),
                          errorBuilder: (_, _, _) => ColoredBox(
                            color: colorScheme.primary.withValues(alpha: .12),
                            child: Center(
                              child: Icon(
                                Icons.person_rounded,
                                size: 22,
                                color: colorScheme.primary,
                              ),
                            ),
                          ),
                        ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            account.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.titleMedium?.copyWith(
                              color: colorScheme.onSurface,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        if (isCurrent) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: CqSquircleDecoration(
                              color: colorScheme.primary.withValues(alpha: .12),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              '当前',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: colorScheme.primary,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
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
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  Icons.close_rounded,
                  size: 20,
                  color: colorScheme.onSurfaceVariant,
                ),
                onPressed: onRemove,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AddAccountTile extends StatelessWidget {
  const _AddAccountTile({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: CqSquircleDecoration(
                  color: colorScheme.primary.withValues(alpha: .10),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.person_add_alt_1_rounded,
                  size: 22,
                  color: colorScheme.primary,
                ),
              ),
              const SizedBox(width: 14),
              Text(
                '添加账号',
                style: textTheme.titleMedium?.copyWith(
                  color: colorScheme.primary,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
