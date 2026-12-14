import 'package:flutter/material.dart';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';

import '../../config/app_config.dart';
import '../models.dart';
import 'bilibili_source.dart';

/// B站视频播放页：视频画面 + 画质选择 + 音频下载。
class BilibiliVideoPage extends StatefulWidget {
  const BilibiliVideoPage({super.key, required this.song});

  final SongResult song;

  @override
  State<BilibiliVideoPage> createState() => _BilibiliVideoPageState();
}

class _BilibiliVideoPageState extends State<BilibiliVideoPage> {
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
        // 默认取最高画质。
        _quality = (_qualities.map((e) => e['quality'] as int? ?? 0).reduce(
          (a, b) => a > b ? a : b,
        ));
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

  /// 下载音频：先让用户选音质，再下载到应用下载目录。
  Future<void> _downloadAudio() async {
    try {
      setState(() => _busy = true);
      final options = await _source.audioOptions(widget.song);
      if (!mounted) return;
      setState(() => _busy = false);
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
      final safeName = widget.song.name
          .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
          .trim();
      final target =
          '${dir.path}/${AppConfig.downloadDirName}/'
          '${safeName.isEmpty ? widget.song.id : safeName}'
          '.${_audioExt(picked)}';
      await Directory('${dir.path}/${AppConfig.downloadDirName}')
          .create(recursive: true);
      setState(() => _busy = true);
      await _source.downloadAudio(widget.song, picked, target);
      if (!mounted) return;
      setState(() => _busy = false);
      _toast('已保存到下载目录');
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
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
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(
          widget.song.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 15),
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: Center(
              child: _busy
                  ? const CircularProgressIndicator()
                  : _error != null
                  ? Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        '视频加载失败：$_error',
                        style: const TextStyle(color: Colors.white70),
                        textAlign: TextAlign.center,
                      ),
                    )
                  : AspectRatio(
                      aspectRatio: _controller!.value.aspectRatio == 0
                          ? 16 / 9
                          : _controller!.value.aspectRatio,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          VideoPlayer(_controller!),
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
                      ),
                    ),
            ),
          ),
          if (_qualities.isNotEmpty)
            SizedBox(
              height: 48,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                children: [
                  for (final q in _qualities)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text('${q['label'] ?? q['quality']}'),
                        selected: _quality == q['quality'],
                        onSelected: (_) {
                          if (_quality == q['quality']) return;
                          setState(() => _quality = q['quality'] as int? ?? 0);
                          _load();
                        },
                      ),
                    ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                IconButton(
                  tooltip: '重新加载',
                  onPressed: _busy ? null : _load,
                  icon: const Icon(Icons.refresh_rounded, color: Colors.white),
                ),
                const Spacer(),
                TextButton.icon(
                  onPressed: _busy ? null : _downloadAudio,
                  icon: const Icon(Icons.audio_file_outlined, color: Colors.white),
                  label: const Text(
                    '下载音频',
                    style: TextStyle(color: Colors.white),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
