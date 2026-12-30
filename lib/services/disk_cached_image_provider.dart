import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import 'image_disk_cache.dart';

class DiskCachedImageProvider extends ImageProvider<DiskCachedImageProvider> {
  const DiskCachedImageProvider(this.url, {this.scale = 1.0});

  final String url;
  final double scale;

  static final HttpClient _sharedHttpClient = HttpClient()
    ..autoUncompress = false;

  static HttpClient get _httpClient {
    HttpClient? client;
    assert(() {
      if (debugNetworkImageHttpClientProvider != null) {
        client = debugNetworkImageHttpClientProvider!();
      }
      return true;
    }());
    return client ?? _sharedHttpClient;
  }

  @override
  Future<DiskCachedImageProvider> obtainKey(ImageConfiguration configuration) {
    return SynchronousFuture<DiskCachedImageProvider>(this);
  }

  @override
  ImageStreamCompleter loadImage(
    DiskCachedImageProvider key,
    ImageDecoderCallback decode,
  ) {
    final chunkEvents = StreamController<ImageChunkEvent>();

    return MultiFrameImageStreamCompleter(
      codec: _loadAsync(key, chunkEvents, decode: decode),
      chunkEvents: chunkEvents.stream,
      scale: key.scale,
      debugLabel: key.url,
      informationCollector: () => <DiagnosticsNode>[
        DiagnosticsProperty<ImageProvider>('Image provider', this),
        DiagnosticsProperty<DiskCachedImageProvider>('Image key', key),
      ],
    );
  }

  Future<ui.Codec> _loadAsync(
    DiskCachedImageProvider key,
    StreamController<ImageChunkEvent> chunkEvents, {
    required ImageDecoderCallback decode,
  }) async {
    try {
      assert(key == this);

      final cached = await ImageDiskCache.instance.lookup(key.url);
      if (cached != null) {
        try {
          final buffer = await ui.ImmutableBuffer.fromFilePath(cached.path);
          return await decode(buffer);
        } catch (_) {
          await ImageDiskCache.instance.remove(key.url);
        }
      }

      final bytes = await _fetch(key.url, chunkEvents);
      unawaited(ImageDiskCache.instance.store(key.url, bytes));
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      return await decode(buffer);
    } catch (error) {
      scheduleMicrotask(() {
        PaintingBinding.instance.imageCache.evict(key);
      });
      rethrow;
    } finally {
      unawaited(chunkEvents.close());
    }
  }

  Future<Uint8List> _fetch(
    String url,
    StreamController<ImageChunkEvent> chunkEvents,
  ) async {
    final resolved = Uri.base.resolve(url);
    final request = await _httpClient.getUrl(resolved);

    request.headers.set(
      'User-Agent',
      'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 '
          '(KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36',
    );
    request.headers.set('Accept', 'image/avif,image/webp,image/*,*/*;q=0.8');
    final response = await request.close();
    if (response.statusCode != HttpStatus.ok) {
      await response.drain<List<int>>(<int>[]);
      throw NetworkImageLoadException(
        statusCode: response.statusCode,
        uri: resolved,
      );
    }
    final bytes = await consolidateHttpClientResponseBytes(
      response,
      onBytesReceived: (int cumulative, int? total) {
        if (!chunkEvents.isClosed) {
          chunkEvents.add(
            ImageChunkEvent(
              cumulativeBytesLoaded: cumulative,
              expectedTotalBytes: total,
            ),
          );
        }
      },
    );
    if (bytes.isEmpty) {
      throw Exception('DiskCachedImageProvider: 响应为空: $resolved');
    }
    return bytes;
  }

  @override
  bool operator ==(Object other) {
    if (other.runtimeType != runtimeType) {
      return false;
    }
    return other is DiskCachedImageProvider &&
        other.url == url &&
        other.scale == scale;
  }

  @override
  int get hashCode => Object.hash(url, scale);

  @override
  String toString() =>
      '${objectRuntimeType(this, 'DiskCachedImageProvider')}'
      '("$url", scale: ${scale.toStringAsFixed(1)})';
}
