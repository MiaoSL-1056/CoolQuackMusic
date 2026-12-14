import 'dart:async';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../../audio_source/bilibili/bilibili_source.dart';
import '../../audio_source/models.dart';
import '../../controllers/auth_controller.dart';
import '../../controllers/player_controller.dart';
import '../../models/music_models.dart';
import 'bilibili_download.dart';

/// B站源的播放页（第一页）：标题在封面上方、封面/视频原比例贴边、
/// 进度条与上一首下一首上移、下方为清晰度/弹幕/选集/下载。
class BilibiliPlayerBody extends StatefulWidget {
  const BilibiliPlayerBody({
    super.key,
    required this.player,
    required this.song,
    required this.bili,
    required this.auth,
    this.isPageVisible = true,
  });

  final PlayerController player;
  final Song song;
  final SongResult bili;
  final AuthController auth;
  final bool isPageVisible;

  @override
  State<BilibiliPlayerBody> createState() => _BilibiliPlayerBodyState();
}

class _BilibiliPlayerBodyState extends State<BilibiliPlayerBody> {
  final _source = BilibiliSource();
  VideoPlayerController? _video;
  List<Map<String, dynamic>> _qualities = const [];
  List<Map<String, dynamic>> _pages = const [];
  int _quality = 80;
  int? _cid;
  bool _showVideo = false;
  bool _busy = false;
  String? _error;
  bool _danmakuOn = false;
  List<({double time, String text})> _danmaku = const [];
  Timer? _danmakuTimer;
  bool _audioWasPlaying = false;
  final PageController _pageController = PageController();
  int _page = 0;
  List<Map<String, dynamic>> _comments = const [];
  bool _commentsLoading = false;

  @override
  void initState() {
    super.initState();
    _loadMeta();
    _loadComments();
  }

  Future<void> _loadComments() async {
    try {
      if (mounted) setState(() => _commentsLoading = true);
      final list = await _source.comments(widget.bili);
      if (!mounted) return;
      setState(() {
        _comments = list;
        _commentsLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _commentsLoading = false);
    }
  }

  @override
  void didUpdateWidget(covariant BilibiliPlayerBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.bili.id != widget.bili.id) {
      _showVideo = false;
      _cid = null;
      _video?.dispose();
      _video = null;
      _danmaku = const [];
      _loadMeta();
    }
  }

  @override
  void dispose() {
    _danmakuTimer?.cancel();
    _video?.dispose();
    _source.dispose();
    super.dispose();
  }

  Future<void> _loadMeta() async {
    try {
      final qualities = await _source.qualities(widget.bili);
      final info = await _source.videoInfo(widget.bili);
      final pages = info['pages'];
      if (!mounted) return;
      setState(() {
        _qualities = qualities;
        if (qualities.isNotEmpty) {
          _quality = qualities
              .map((e) => e['quality'] as int? ?? 0)
              .reduce((a, b) => a > b ? a : b);
        }
        _pages = pages is List
            ? pages.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList()
            : const [];
      });
    } catch (_) {
      // 画质/选集获取失败不影响播放。
    }
  }

  Duration get _audioPosition => widget.player.smoothPosition;

  Future<void> _enterVideo() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      _audioWasPlaying = widget.player.isPlaying;
      if (_audioWasPlaying) await widget.player.togglePlay();
      final pos = _audioPosition;
      final media = await _source.resolveVideoUrl(
        widget.bili,
        qn: _quality,
        cid: _cid,
      );
      final controller = VideoPlayerController.networkUrl(
        Uri.parse(media.url),
        httpHeaders: media.headers,
      );
      await controller.initialize();
      await controller.seekTo(pos);
      await controller.play();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() {
        _video = controller;
        _showVideo = true;
        _busy = false;
      });
      if (_danmakuOn) _loadDanmaku();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _busy = false;
      });
    }
  }

  Future<void> _exitVideo() async {
    final video = _video;
    var pos = _audioPosition;
    if (video != null) {
      pos = video.value.position;
      await video.pause();
      await video.dispose();
    }
    if (!mounted) return;
    setState(() {
      _video = null;
      _showVideo = false;
      _error = null;
    });
    await widget.player.seek(pos);
    if (_audioWasPlaying) {
      await widget.player.togglePlay();
    }
  }

  Future<void> _loadDanmaku() async {
    try {
      final list = await _source.danmaku(widget.bili, cid: _cid);
      if (!mounted) return;
      setState(() => _danmaku = list);
    } catch (_) {}
  }

  void _toggleDanmaku() {
    setState(() => _danmakuOn = !_danmakuOn);
    if (_danmakuOn) {
      _loadDanmaku();
      _danmakuTimer?.cancel();
      _danmakuTimer = Timer.periodic(
        const Duration(milliseconds: 200),
        (_) {
          if (mounted && _danmakuOn) setState(() {});
        },
      );
    } else {
      _danmakuTimer?.cancel();
    }
  }

  Future<void> _pickQuality() async {
    if (_qualities.isEmpty) return;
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
                '选择清晰度',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            for (final q in _qualities)
              ListTile(
                title: Text('${q['label'] ?? q['quality']}'),
                trailing: _quality == q['quality']
                    ? const Icon(Icons.check)
                    : null,
                onTap: () => Navigator.of(context).pop(q),
              ),
          ],
        ),
      ),
    );
    if (picked == null) return;
    setState(() => _quality = picked['quality'] as int? ?? _quality);
    if (_showVideo) {
      await _reloadVideo();
    }
  }

  Future<void> _reloadVideo() async {
    final old = _video;
    if (old == null) return;
    final pos = old.value.position;
    await _enterVideoWithPosition(pos);
  }

  Future<void> _enterVideoWithPosition(Duration pos) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final media = await _source.resolveVideoUrl(
        widget.bili,
        qn: _quality,
        cid: _cid,
      );
      final controller = VideoPlayerController.networkUrl(
        Uri.parse(media.url),
        httpHeaders: media.headers,
      );
      await controller.initialize();
      await controller.seekTo(pos);
      await controller.play();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      final old = _video;
      await old?.dispose();
      setState(() {
        _video = controller;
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

  Future<void> _pickPage() async {
    if (_pages.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('该视频没有选集')),
      );
      return;
    }
    final picked = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      showDragHandle: true,
      builder: (_) => SafeArea(
        child: SizedBox(
          height: 400,
          child: Column(
            children: [
              const Padding(
                padding: EdgeInsets.all(12),
                child: Text(
                  '选集',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              Expanded(
                child: ListView.builder(
                  itemCount: _pages.length,
                  itemBuilder: (context, i) {
                    final p = _pages[i];
                    return ListTile(
                      title: Text('${p['part'] ?? p['cid']}'),
                      trailing: _cid == p['cid']
                          ? const Icon(Icons.check)
                          : null,
                      onTap: () => Navigator.of(context).pop(p),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (picked == null) return;
    final cid = picked['cid'] as int?;
    setState(() => _cid = cid);
    if (_showVideo) {
      await _enterVideoWithPosition(Duration.zero);
    }
  }

  Future<void> _downloadMenu() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.video_file_outlined),
              title: const Text('视频下载'),
              onTap: () => Navigator.of(context).pop('video'),
            ),
            ListTile(
              leading: const Icon(Icons.music_note_outlined),
              title: const Text('音乐下载'),
              onTap: () => Navigator.of(context).pop('audio'),
            ),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;
    if (choice == 'video') {
      await BilibiliDownload.downloadVideo(
        context: context,
        song: widget.bili,
        quality: _quality,
        cid: _cid,
      );
    } else {
      await BilibiliDownload.downloadAudio(context: context, song: widget.bili);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        const SizedBox(height: 4),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Text(
            widget.song.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleMedium?.copyWith(
              color: Colors.white,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        const SizedBox(height: 8),
        _buildCoverOrVideo(),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Align(
            alignment: Alignment.centerRight,
            child: _buildPlayVideoButton(),
          ),
        ),
        Expanded(
          child: PageView(
            controller: _pageController,
            onPageChanged: (v) => setState(() => _page = v),
            children: [
              SingleChildScrollView(
                child: Column(
                  children: [
                    _buildProgress(),
                    _buildTransport(),
                    _buildActions(),
                  ],
                ),
              ),
              _buildComments(),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 2, 24, 6),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < 2; i++)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  margin: const EdgeInsets.symmetric(horizontal: 4),
                  width: _page == i ? 18 : 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: _page == i
                        ? Colors.white
                        : Colors.white.withValues(alpha: .38),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildComments() {
    if (_commentsLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_comments.isEmpty) {
      return const Center(
        child: Text(
          '暂无评论',
          style: TextStyle(color: Colors.white70, fontSize: 14),
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      itemCount: _comments.length,
      itemBuilder: (context, i) {
        final c = _comments[i];
        final member = c['member'];
        final uname = member is Map ? (member['uname'] ?? '') : '';
        final content = c['content'];
        final msg = content is Map ? (content['message'] ?? '') : '';
        final likes = c['like'] ?? 0;
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '$uname',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  Text(
                    '♥ $likes',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: .6),
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 3),
              Text(
                '$msg',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  height: 1.4,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildCoverOrVideo() {
    final video = _video;
    if (_showVideo && video != null) {
      return AspectRatio(
        aspectRatio: video.value.aspectRatio == 0
            ? 16 / 9
            : video.value.aspectRatio,
        child: Stack(
          fit: StackFit.expand,
          children: [
            VideoPlayer(video),
            if (_danmakuOn && _danmaku.isNotEmpty)
              Positioned.fill(
                child: IgnorePointer(child: _buildDanmakuLayer(video)),
              ),
            Positioned(
              right: 8,
              bottom: 8,
              child: IconButton.filled(
                style: IconButton.styleFrom(
                  backgroundColor: Colors.black45,
                  foregroundColor: Colors.white,
                ),
                onPressed: _openFullscreen,
                icon: const Icon(Icons.fullscreen_rounded),
              ),
            ),
            if (_busy)
              const Center(
                child: SizedBox(
                  width: 28,
                  height: 28,
                  child: CircularProgressIndicator(),
                ),
              ),
            if (_error != null)
              Center(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    '视频加载失败：$_error',
                    style: const TextStyle(color: Colors.white70),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
          ],
        ),
      );
    }
    return AspectRatio(
      aspectRatio: 16 / 9,
      child: widget.bili.coverUrl == null
          ? const ColoredBox(color: Colors.black26)
          : Image.network(
              widget.bili.coverUrl!,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) =>
                  const ColoredBox(color: Colors.black26),
            ),
    );
  }

  Widget _buildPlayVideoButton() {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _showVideo ? _exitVideo() : _enterVideo(),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: .16),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 26,
              height: 26,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: .26),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(
                _showVideo
                    ? Icons.music_note_rounded
                    : Icons.play_arrow_rounded,
                color: Colors.white,
                size: 18,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              _showVideo ? '返回封面' : '播放视频',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildProgress() {
    final video = _video;
    if (_showVideo && video != null) {
      return ValueListenableBuilder<VideoPlayerValue>(
        valueListenable: video,
        builder: (context, v, _) {
          final dur = v.duration.inMilliseconds;
          return _progressBar(
            position: v.position,
            duration: v.duration,
            onDrag: (d) => video.seekTo(d),
            sliderValue: dur <= 0
                ? 0
                : v.position.inMilliseconds.toDouble().clamp(0, dur.toDouble()),
            max: dur <= 0 ? 1 : dur.toDouble(),
          );
        },
      );
    }
    return ValueListenableBuilder<Duration>(
      valueListenable: widget.player.positionListenable,
      builder: (context, _, _) {
        final dur = widget.player.duration.inMilliseconds;
        return _progressBar(
          position: widget.player.smoothPosition,
          duration: widget.player.duration,
          onDrag: (d) => widget.player.seek(d),
          sliderValue: dur <= 0
              ? 0
              : widget.player.smoothPosition.inMilliseconds
                    .toDouble()
                    .clamp(0, dur.toDouble()),
          max: dur <= 0 ? 1 : dur.toDouble(),
        );
      },
    );
  }

  Widget _progressBar({
    required Duration position,
    required Duration duration,
    required ValueChanged<Duration> onDrag,
    required double sliderValue,
    required double max,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        children: [
          Text(
            _fmt(position),
            style: TextStyle(
              color: Colors.white.withValues(alpha: .7),
              fontSize: 11,
            ),
          ),
          Expanded(
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 2,
                thumbShape: const RoundSliderThumbShape(
                  enabledThumbRadius: 6,
                ),
              ),
              child: Slider(
                value: sliderValue,
                max: max,
                onChanged: (v) => setState(() {}),
                onChangeEnd: (v) =>
                    onDrag(Duration(milliseconds: v.round())),
              ),
            ),
          ),
          Text(
            _fmt(duration),
            style: TextStyle(
              color: Colors.white.withValues(alpha: .7),
              fontSize: 11,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTransport() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton(
          onPressed: () => widget.player.previous(),
          icon: const Icon(Icons.skip_previous_rounded, color: Colors.white),
          iconSize: 32,
        ),
        const SizedBox(width: 24),
        _buildPlayPause(),
        const SizedBox(width: 24),
        IconButton(
          onPressed: () => widget.player.next(),
          icon: const Icon(Icons.skip_next_rounded, color: Colors.white),
          iconSize: 32,
        ),
      ],
    );
  }

  Widget _buildPlayPause() {
    final video = _video;
    if (_showVideo && video != null) {
      return ValueListenableBuilder<VideoPlayerValue>(
        valueListenable: video,
        builder: (context, v, _) => IconButton(
          onPressed: () => setState(() {
            v.isPlaying ? video.pause() : video.play();
          }),
          icon: Icon(
            v.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
            color: Colors.white,
          ),
          iconSize: 44,
        ),
      );
    }
    return ListenableBuilder(
      listenable: widget.player,
      builder: (context, _) => IconButton(
        onPressed: () => widget.player.togglePlay(),
        icon: Icon(
          widget.player.isPlaying
              ? Icons.pause_rounded
              : Icons.play_arrow_rounded,
          color: Colors.white,
        ),
        iconSize: 44,
      ),
    );
  }

  Widget _buildActions() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          _actionButton('清晰度', Icons.high_quality_rounded, _pickQuality),
          _actionButton(
            '弹幕',
            _danmakuOn ? Icons.subtitles : Icons.subtitles_off_outlined,
            _toggleDanmaku,
          ),
          _actionButton('选集', Icons.format_list_numbered, _pickPage),
          _actionButton('下载', Icons.download_rounded, _downloadMenu),
        ],
      ),
    );
  }

  Widget _actionButton(String label, IconData icon, VoidCallback onTap) {
    return TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        foregroundColor: Colors.white.withValues(alpha: .9),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        minimumSize: const Size(0, 36),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 20),
          const SizedBox(height: 2),
          Text(label, style: const TextStyle(fontSize: 11)),
        ],
      ),
    );
  }

  Widget _buildDanmakuLayer(VideoPlayerController video) {
    final t = video.value.position.inMilliseconds / 1000.0;
    final items = _danmaku
        .where((d) => d.time <= t && d.time > t - 8)
        .take(20)
        .toList();
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final h = constraints.maxHeight;
        return Stack(
          children: [
            for (var i = 0; i < items.length; i++)
              Positioned(
                left: w - (t - items[i].time) * (w / 8),
                top: (i % 6) * (h / 7),
                child: Text(
                  items[i].text,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    shadows: [Shadow(color: Colors.black, blurRadius: 2)],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  void _openFullscreen() {
    final video = _video;
    if (video == null) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _BiliFullscreenVideo(controller: video),
      ),
    );
  }

  static String _fmt(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }
}

/// 全屏视频：简约，点击时显示右下角全屏/退出按钮。
class _BiliFullscreenVideo extends StatefulWidget {
  const _BiliFullscreenVideo({required this.controller});

  final VideoPlayerController controller;

  @override
  State<_BiliFullscreenVideo> createState() => _BiliFullscreenVideoState();
}

class _BiliFullscreenVideoState extends State<_BiliFullscreenVideo> {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        alignment: Alignment.center,
        children: [
          Center(
            child: AspectRatio(
              aspectRatio: widget.controller.value.aspectRatio == 0
                  ? 16 / 9
                  : widget.controller.value.aspectRatio,
              child: VideoPlayer(widget.controller),
            ),
          ),
          Positioned(
            right: 15,
            bottom: 15,
            child: IconButton.filled(
              style: IconButton.styleFrom(
                backgroundColor: Colors.black54,
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(Icons.fullscreen_rounded),
            ),
          ),
        ],
      ),
    );
  }
}
