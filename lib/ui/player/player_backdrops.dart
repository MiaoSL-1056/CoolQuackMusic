import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/material.dart';

import '../../models/music_models.dart';
import '../../services/local_artwork_service.dart';
import '../form_factor.dart';
import '../widgets/artwork.dart';
import 'package:coolquack_music/ui/theme/squircle.dart';

class ArtworkBackground extends StatefulWidget {
  const ArtworkBackground({
    super.key,
    required this.song,
    this.playing = true,
    this.pageVisible = true,
  });

  final Song song;

  final bool playing;

  final bool pageVisible;

  @override
  State<ArtworkBackground> createState() => _ArtworkBackgroundState();
}

class _ArtworkBackgroundState extends State<ArtworkBackground>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _rotationController;
  bool _appHidden = false;

  @override
  void initState() {
    super.initState();
    _rotationController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 40),
    );
    WidgetsBinding.instance.addObserver(this);

    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _appHidden = lifecycle != null && _isHiddenState(lifecycle);
    _syncRotation();
  }

  static bool _isHiddenState(AppLifecycleState state) =>
      state != AppLifecycleState.resumed && state != AppLifecycleState.inactive;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appHidden = _isHiddenState(state);
    _syncRotation();
  }

  @override
  void didUpdateWidget(covariant ArtworkBackground oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playing != widget.playing ||
        oldWidget.pageVisible != widget.pageVisible) {
      _syncRotation();
    }
  }

  void _syncRotation() {
    if (widget.playing && widget.pageVisible && !_appHidden) {
      if (!_rotationController.isAnimating) {
        _rotationController.repeat();
      }
    } else if (_rotationController.isAnimating) {
      _rotationController.stop(canceled: false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _rotationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final coverUrl = widget.song.coverUrl;
    final size = MediaQuery.sizeOf(context);
    final maxDim = math.max(size.width, size.height);
    final squareSize = maxDim * 1.2;

    return RepaintBoundary(
      child: ExcludeSemantics(
        excluding: isDesktopPlatform,
        child: Stack(
          fit: StackFit.expand,
          children: [
            const FallbackBackground(),
            if (coverUrl != null)
              OverflowBox(
                maxWidth: squareSize,
                maxHeight: squareSize,
                minWidth: squareSize,
                minHeight: squareSize,

                child: RotationTransition(
                  turns: _rotationController,
                  child: RepaintBoundary(
                    child: ImageFiltered(
                      imageFilter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),

                      child: LocalArtworkService.isArtworkUrl(coverUrl)
                          ? _LocalCoverBackdrop(url: coverUrl)
                          : RetryableNetworkImage(
                              url: coverUrl,
                              fit: BoxFit.cover,
                              cacheWidth: 100,
                              cacheHeight: 100,
                              errorBuilder: (context, error, stackTrace) =>
                                  const SizedBox.shrink(),
                            ),
                    ),
                  ),
                ),
              ),
            DecoratedBox(
              decoration: CqSquircleDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: .32),
                    Colors.black.withValues(alpha: .56),
                    Colors.black.withValues(alpha: .82),
                  ],
                ),
              ),
            ),
            ColoredBox(color: Colors.black.withValues(alpha: .12)),
          ],
        ),
      ),
    );
  }
}

class FallbackBackground extends StatelessWidget {
  const FallbackBackground({super.key});

  @override
  Widget build(BuildContext context) {
    return const DecoratedBox(
      decoration: CqSquircleDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF153D35), Color(0xFF061219), Color(0xFF2C1320)],
        ),
      ),
    );
  }
}

class _LocalCoverBackdrop extends StatefulWidget {
  const _LocalCoverBackdrop({required this.url});

  final String url;

  @override
  State<_LocalCoverBackdrop> createState() => _LocalCoverBackdropState();
}

class _LocalCoverBackdropState extends State<_LocalCoverBackdrop> {
  Uint8List? _bytes;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(_LocalCoverBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      _bytes = null;
      _load();
    }
  }

  Future<void> _load() async {
    final url = widget.url;
    final target = LocalArtworkService.targetOf(url);
    if (target == null) return;
    final bytes = await LocalArtworkService.load(target);
    if (!mounted || widget.url != url) return;
    setState(() => _bytes = bytes);
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    if (bytes == null) return const SizedBox.shrink();
    return Image.memory(
      bytes,
      fit: BoxFit.cover,

      cacheWidth: 100,
      cacheHeight: 100,
      gaplessPlayback: true,
      errorBuilder: (context, error, stackTrace) => const SizedBox.shrink(),
    );
  }
}
