import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';

import '../../config/app_config.dart';
import '../models.dart';
import 'bilibili_source.dart';
import 'package:shiyin_music/ui/theme/squircle.dart';

/// 嵌入播放页封面的 B站视频框：视频 + 画质选择 + 下载音频。
///
/// 作为播放页封面区域的替代内容使用，播放页原有功能（歌词、控制条等）
/// 全部保留。
class BilibiliVideoBox extends StatefulWidget {
  const BilibiliVideoBox({super.key, required this.song});

  final SongResult song;

  @override
  State<BilibiliVideoBox> createState() => _BilibiliVideoBoxState();
}

class _BilibiliVideoBoxState extends State<BilibiliVideoBox> {
  final _source = BilibiliSource();
  VideoPlayerController? _controller;
  List<Map<String, dynamic>> _qualities = const [];
  int _quality = 80;
  String? _error;
  bool _busy = true;

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    _controller?.dispose();
    _source.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    try {
      _qualities = await _source.qualities(widget.song);
      if (_qualities.isNotEmpty) {
        _quality = _qualities
            .map((e) => e['quality'] as int? ?? 0)
            .reduce((a, b) => a > b ? a : b);
      }
      await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _busy = false;
      });
    }
  }

  Future<void> _load() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final media = await _source.resolveVideoUrl(widget.song, qn: _quality);
      final old = _controller;
      final controller = VideoPlayerController.networkUrl(
        Uri.parse(media.url),
        httpHeaders: media.headers,
      );
      await controller.initialize();
      await controller.play();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      await old?.dispose();
      setState(() {
        _controller = controller;
        _busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _busy = false;
      });
    }
  }

  Future<void> _downloadAudio() async {
    try {
      final options = await _source.audioOptions(widget.song);
      if (!mounted) return;
      if (options.isEmpty) {
        _toast('该视频没有可下载的音频');
        return;
      }
      final picked = await showModalBottomSheet<Map<String, dynamic>>(
        context: context,
        showDragHandle: true,
        builder: (_) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Padding(
                padding: EdgeInsets.all(12),
                child: Text(
                  '选择下载音质',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              for (final o in options)
                ListTile(
                  leading: const Icon(Icons.music_note),
                  title: Text((o['label'] ?? o['id'] ?? '音频').toString()),
                  subtitle: Text(
                    '${((int.tryParse('${o['bandwidth'] ?? 0}') ?? 0) / 1000).toStringAsFixed(0)} kbps',
                  ),
                  onTap: () => Navigator.of(context).pop(o),
                ),
            ],
          ),
        ),
      );
      if (picked == null || !mounted) return;
      final dir = await getExternalStorageDirectory();
      if (dir == null) {
        _toast('无法获取下载目录');
        return;
      }
      final baseDir = Directory('${dir.path}/${AppConfig.downloadDirName}');
      await baseDir.create(recursive: true);
      final safeName = widget.song.name
          .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
          .trim();
      final target =
          '${baseDir.path}/${safeName.isEmpty ? widget.song.id : safeName}'
          '.${_audioExt(picked)}';
      await _source.downloadAudio(widget.song, picked, target);
      if (!mounted) return;
      _toast('已保存到下载目录');
    } catch (e) {
      if (!mounted) return;
      _toast('下载失败：$e');
    }
  }

  static String _audioExt(Map<String, dynamic> o) {
    final mime = (o['mime'] ?? '').toString();
    if (mime.contains('flac')) return 'flac';
    if (mime.contains('mpeg')) return 'mp3';
    return 'm4a';
  }

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return CqClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (_busy)
              const Center(child: CircularProgressIndicator())
            else if (_error != null)
              ColoredBox(
                color: Colors.black87,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      '视频加载失败：$_error',
                      style: const TextStyle(color: Colors.white70),
                      textAlign: TextAlign.center,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              )
            else ...[
              Center(
                child: AspectRatio(
                  aspectRatio: _controller!.value.aspectRatio == 0
                      ? 16 / 9
                      : _controller!.value.aspectRatio,
                  child: VideoPlayer(_controller!),
                ),
              ),
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() {
                    _controller!.value.isPlaying
                        ? _controller!.pause()
                        : _controller!.play();
                  }),
                ),
              ),
            ],
            // 底部：画质 + 下载音频
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                color: Colors.black54,
                child: Row(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (final q in _qualities)
                              Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: GestureDetector(
                                  onTap: () {
                                    if (_quality == q['quality']) return;
                                    setState(
                                      () => _quality =
                                          q['quality'] as int? ?? 0,
                                    );
                                    _load();
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 4,
                                    ),
                                    decoration: CqSquircleDecoration(
                                      color: _quality == q['quality']
                                          ? scheme.primary
                                          : Colors.white24,
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      '${q['label'] ?? q['quality']}',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: '下载音频',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                      onPressed: _busy ? null : _downloadAudio,
                      icon: const Icon(
                        Icons.audio_file_outlined,
                        color: Colors.white,
                        size: 18,
                      ),
                    ),
                    IconButton(
                      tooltip: '重新加载',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                      onPressed: _busy ? null : _load,
                      icon: const Icon(
                        Icons.refresh_rounded,
                        color: Colors.white,
                        size: 18,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
