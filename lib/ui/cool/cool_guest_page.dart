import 'package:flutter/material.dart';

import '../../controllers/auth_controller.dart';
import '../../controllers/player_controller.dart';
import '../../services/music_api.dart';
import '../pages/search_page.dart';
import 'cool_widgets.dart';

class CoolGuestPage extends StatelessWidget {
  const CoolGuestPage({
    super.key,
    required this.api,
    required this.auth,
    required this.player,
    required this.topPadding,
    this.onRequestLogin,
  });

  final MusicApi api;
  final AuthController auth;
  final PlayerController player;
  final double topPadding;
  final VoidCallback? onRequestLogin;

  void _openSearch(BuildContext context) {
    Navigator.of(context).push(
      searchPageRoute(
        builder: (_) => SearchPage(
          api: api,
          auth: auth,
          player: player,
          initialSourceId: 'netease',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListView(
      padding: EdgeInsets.fromLTRB(22, topPadding + 38, 22, 160),
      children: [
        Center(
          child: Container(
            width: 76,
            height: 76,
            decoration: BoxDecoration(
              color: scheme.primary.withValues(alpha: .13),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.music_note_rounded,
              size: 38,
              color: scheme.primary,
            ),
          ),
        ),
        const SizedBox(height: 18),
        Text(
          '免登录模式',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w700,
            color: scheme.onSurface,
            letterSpacing: -.2,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '可以直接搜索歌曲和使用播放器，登录后可同步歌单与收藏',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 13.5,
            height: 1.5,
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 30),
        _GuestActionButton(
          primary: true,
          icon: Icons.search_rounded,
          iconWidget: CqSearchGlyph(
            size: 20,
            color: Theme.of(context).colorScheme.onPrimary,
          ),
          label: '搜索歌曲',
          onTap: () => _openSearch(context),
        ),
        if (onRequestLogin != null) ...[
          const SizedBox(height: 12),
          _GuestActionButton(
            icon: Icons.login_rounded,
            label: '登录',
            onTap: onRequestLogin!,
          ),
        ],
      ],
    );
  }
}

class _GuestActionButton extends StatelessWidget {
  const _GuestActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.primary = false,
    this.iconWidget,
  });

  final IconData icon;
  final Widget? iconWidget;
  final String label;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return CoolCard(
      radius: 26,
      padding: EdgeInsets.zero,
      color: primary ? scheme.primary : null,
      onTap: onTap,
      child: SizedBox(
        height: 54,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            iconWidget ??
                Icon(
                  icon,
                  size: 20,
                  color: primary ? scheme.onPrimary : scheme.onSurface,
                ),
            const SizedBox(width: 9),
            Text(
              label,
              style: TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w600,
                color: primary ? scheme.onPrimary : scheme.onSurface,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
