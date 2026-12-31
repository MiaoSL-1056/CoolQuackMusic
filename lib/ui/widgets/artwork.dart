import 'dart:async';
import 'dart:math' show cos, min, pi;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/disk_cached_image_provider.dart';
import '../../services/local_artwork_service.dart';
import '../../services/network_monitor.dart';
import '../form_factor.dart';
import '../theme/coolquack_ui.dart';
import 'package:coolquack_music/ui/theme/squircle.dart';

const _decodeSizeSteps = <int>[64, 96, 128, 160, 200, 256, 320, 400, 480, 600];

int decodeSizeFor(double size, {bool highRes = false}) {
  final highTier = highRes || !isDesktopFormFactor;
  final cap = highTier ? 600 : 400;
  if (!size.isFinite) return cap;
  final scale = highTier ? 2.0 : 1.5;

  final target = min((size * scale).ceil(), cap);
  for (final step in _decodeSizeSteps) {
    if (target <= step) return step;
  }
  return cap;
}

class RetryableNetworkImage extends StatefulWidget {
  const RetryableNetworkImage({
    super.key,
    required this.url,
    this.fit,
    this.alignment = Alignment.center,
    this.cacheWidth,
    this.cacheHeight,
    this.loadingBuilder,
    this.errorBuilder,
  });

  final String url;
  final BoxFit? fit;

  final Alignment alignment;
  final int? cacheWidth;
  final int? cacheHeight;
  final ImageLoadingBuilder? loadingBuilder;
  final ImageErrorWidgetBuilder? errorBuilder;

  @override
  State<RetryableNetworkImage> createState() => _RetryableNetworkImageState();
}

class _RetryableNetworkImageState extends State<RetryableNetworkImage> {
  int _generation = 0;

  bool _failed = false;
  StreamSubscription<void>? _networkRestoredSub;

  @override
  void initState() {
    super.initState();
    _networkRestoredSub = NetworkMonitor.instance.onConnectivityRestored.listen(
      (_) {
        if (!mounted || !_failed) return;
        setState(() {
          _failed = false;
          _generation++;
        });
      },
    );
  }

  @override
  void dispose() {
    _networkRestoredSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final provider = DiskCachedImageProvider(widget.url);

    final resized = widget.cacheWidth != null && widget.cacheHeight != null
        ? ResizeImage(
            provider,
            width: widget.cacheWidth,
            height: widget.cacheHeight,
            policy: ResizeImagePolicy.fit,
          )
        : ResizeImage.resizeIfNeeded(
            widget.cacheWidth,
            widget.cacheHeight,
            provider,
          );
    return Image(
      image: resized,

      key: ValueKey('retry-$_generation'),
      fit: widget.fit,
      alignment: widget.alignment,

      errorBuilder: (context, error, stackTrace) {
        _failed = true;
        return widget.errorBuilder?.call(context, error, stackTrace) ??
            const SizedBox.shrink();
      },
      loadingBuilder: widget.loadingBuilder,
    );
  }
}

class Artwork extends StatefulWidget {
  const Artwork({
    super.key,
    this.url,
    required this.size,
    this.borderRadius = 8,
    this.icon = Icons.music_note_rounded,
    this.highRes = false,
  });

  final String? url;
  final double size;
  final double borderRadius;
  final IconData icon;

  final bool highRes;

  @override
  State<Artwork> createState() => _ArtworkState();
}

class _ArtworkState extends State<Artwork> {
  @override
  Widget build(BuildContext context) {
    final imageUrl = widget.url;
    final Widget child;
    if (imageUrl == null) {
      child = _Fallback(icon: widget.icon);
    } else if (LocalArtworkService.isArtworkUrl(imageUrl)) {
      child = _LocalArtworkImage(
        url: imageUrl,
        size: widget.size,
        borderRadius: widget.borderRadius,
        icon: widget.icon,
        highRes: widget.highRes,
      );
    } else if (imageUrl.startsWith('content://')) {
      child = _ContentUriImage(
        uri: imageUrl,
        size: widget.size,
        borderRadius: widget.borderRadius,
        icon: widget.icon,
        highRes: widget.highRes,
      );
    } else {
      child = RetryableNetworkImage(
        url: imageUrl,

        cacheWidth: decodeSizeFor(widget.size, highRes: widget.highRes),
        cacheHeight: decodeSizeFor(widget.size, highRes: widget.highRes),
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) =>
            _Fallback(icon: widget.icon),
        loadingBuilder: (context, child, progress) {
          if (progress == null) {
            return child;
          }
          return _ShimmerBox(
            size: widget.size,
            borderRadius: widget.borderRadius,
          );
        },
      );
    }

    return CqClipRRect(
      borderRadius: BorderRadius.circular(widget.borderRadius),
      child: widget.size.isFinite
          ? SizedBox.square(dimension: widget.size, child: child)
          : SizedBox.expand(child: child),
    );
  }
}

class _ContentUriImage extends StatefulWidget {
  const _ContentUriImage({
    required this.uri,
    required this.size,
    required this.borderRadius,
    required this.icon,
    required this.highRes,
  });

  final String uri;
  final double size;
  final double borderRadius;
  final IconData icon;
  final bool highRes;

  @override
  State<_ContentUriImage> createState() => _ContentUriImageState();
}

class _ContentUriImageState extends State<_ContentUriImage> {
  static const _channel = MethodChannel('coolquack_music/local_music');
  Uint8List? _bytes;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadImage();
  }

  Future<void> _loadImage() async {
    try {
      final uri = widget.uri;
      final albumId = int.tryParse(uri.split('/').last);
      if (albumId == null || albumId <= 0) {
        if (mounted) setState(() => _loading = false);
        return;
      }
      final bytes = await _channel.invokeMethod<Uint8List>('getAlbumArt', {
        'albumId': albumId,
      });
      if (mounted) {
        setState(() {
          _bytes = bytes;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return _ShimmerBox(size: widget.size, borderRadius: widget.borderRadius);
    }
    if (_bytes == null) {
      return _Fallback(icon: widget.icon);
    }
    return Image.memory(
      _bytes!,
      fit: BoxFit.cover,
      cacheWidth: decodeSizeFor(widget.size, highRes: widget.highRes),
      cacheHeight: decodeSizeFor(widget.size, highRes: widget.highRes),
    );
  }
}

class _LocalArtworkImage extends StatefulWidget {
  const _LocalArtworkImage({
    required this.url,
    required this.size,
    required this.borderRadius,
    required this.icon,
    required this.highRes,
  });

  final String url;
  final double size;
  final double borderRadius;
  final IconData icon;
  final bool highRes;

  @override
  State<_LocalArtworkImage> createState() => _LocalArtworkImageState();
}

class _LocalArtworkImageState extends State<_LocalArtworkImage> {
  Uint8List? _bytes;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(_LocalArtworkImage oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.url != widget.url) {
      _bytes = null;
      _loading = true;
      _load();
    }
  }

  Future<void> _load() async {
    final url = widget.url;
    final target = LocalArtworkService.targetOf(url);
    if (target == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    final bytes = await LocalArtworkService.load(target);

    if (!mounted || widget.url != url) return;
    setState(() {
      _bytes = bytes;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return _ShimmerBox(size: widget.size, borderRadius: widget.borderRadius);
    }
    final bytes = _bytes;
    if (bytes == null) {
      return _Fallback(icon: widget.icon);
    }
    final decodeSize = decodeSizeFor(widget.size, highRes: widget.highRes);
    return Image.memory(
      bytes,
      fit: BoxFit.cover,
      cacheWidth: decodeSize,
      cacheHeight: decodeSize,
      gaplessPlayback: true,
      errorBuilder: (context, error, stackTrace) =>
          _Fallback(icon: widget.icon),
    );
  }
}

class _Fallback extends StatelessWidget {
  const _Fallback({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return CqFallbackCover(icon: icon);
  }
}

class _ShimmerBox extends StatefulWidget {
  const _ShimmerBox({required this.size, required this.borderRadius});

  final double size;
  final double borderRadius;

  @override
  State<_ShimmerBox> createState() => _ShimmerBoxState();
}

class _ShimmerBoxState extends State<_ShimmerBox> {
  static final _shared = _ShimmerNotifier();

  @override
  void initState() {
    super.initState();
    _shared.attach();
  }

  @override
  void dispose() {
    _shared.detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final baseColor = isDark
        ? colorScheme.surfaceContainerHighest
        : colorScheme.surfaceContainer;
    final highlightColor = isDark
        ? colorScheme.surfaceContainerHighest.withValues(alpha: .4)
        : Colors.white.withValues(alpha: .6);

    return AnimatedBuilder(
      animation: _shared,
      builder: (context, child) {
        return CqClipRRect(
          borderRadius: BorderRadius.circular(widget.borderRadius),
          child: DecoratedBox(
            decoration: CqSquircleDecoration(
              gradient: LinearGradient(
                begin: Alignment(_shared.value - 0.5, 0),
                end: Alignment(_shared.value + 0.5, 0),
                colors: [baseColor, highlightColor, baseColor],
                stops: const [0, 0.5, 1],
              ),
            ),
            child: child,
          ),
        );
      },
      child: SizedBox(
        width: widget.size.isFinite ? widget.size : null,
        height: widget.size.isFinite ? widget.size : null,
      ),
    );
  }
}

class _ShimmerNotifier extends ChangeNotifier {
  Timer? _timer;
  int _refCount = 0;

  void attach() {
    _refCount++;
    _timer ??= Timer.periodic(const Duration(milliseconds: 16), (_) {
      _elapsed = (_elapsed + 16) % 1200;
      _value = -cos(_elapsed / 1200.0 * pi);
      notifyListeners();
    });
  }

  void detach() {
    _refCount--;
    if (_refCount <= 0) {
      _refCount = 0;
      _timer?.cancel();
      _timer = null;
    }
  }

  double _elapsed = 0;
  double _value = -1.0;
  double get value => _value;
}
