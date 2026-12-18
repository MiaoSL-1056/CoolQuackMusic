import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../../audio_source/bilibili/bilibili_source.dart';
import '../../audio_source/models.dart';
import '../../controllers/auth_controller.dart';
import '../../controllers/player_controller.dart';
import '../../models/music_models.dart';
import '../widgets/toast.dart';
import 'bilibili_comments.dart';
import 'bilibili_controls.dart';
import 'bilibili_danmaku_overlay.dart';
import 'bilibili_download.dart';
import 'bilibili_fullscreen.dart';

/// B站源的播放页（视频样式）。
///
/// 版式（对齐成熟 B站客户端）：
///  - 顶部 16:9 视频/封面舞台（全宽贴边，视频点击暂停/继续、右下角全屏）；
///  - 标题 + UP 主/分 P 信息；
///  - B站专用进度条（缓冲条 + 拖动时间轴）与圆形播放键/上一首/下一首；
///  - B站专用操作栏：看视频/返回封面、清晰度、弹幕、选集、下载；
///  - 评论区占满剩余高度（分页加载、失败重试、空态、下拉刷新），不再留大片空白。
///
/// 性能/稳定性要点见 [BilibiliSource]：一次 `/play` 同时取画质与地址并缓存，
/// 进入视频不再二次解析；直连 CDN 失败自动回退代理；返回封面不销毁播放器；
/// 弹幕交给 `canvas_danmaku` 自绘（不整页 setState）；评论/弹幕修复 gzip 双重解压。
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

  // —— 视频状态 ——
  VideoPlayerController? _video;
  int? _videoQuality;
  int? _videoCid;
  bool _showVideo = false;
  bool _busy = false;
  String? _error;
  String? _actualQualityLabel;
  bool _audioWasPlaying = false;
  int _videoToken = 0;

  // —— 元信息 ——
  /// 默认清晰度：1080P（qn=80），不默认 4K。B站 playurl 的合流流一般封顶
  /// 720P，默认 4K 只会让操作栏显示与实际不符；用户仍可在清晰度面板手动选 4K。
  static const _preferredQuality = 80;

  List<Map<String, dynamic>> _qualities = const [];
  int _quality = _preferredQuality;
  List<Map<String, dynamic>> _pages = const [];
  int? _cid; // null = 默认第一P（与 /play 缓存 key 对齐）
  int? _defaultCid;
  bool _pagesLoading = false;
  bool _metaLoading = true;

  // —— 弹幕 ——
  bool _danmakuOn = false;
  bool _danmakuLoading = false;
  String? _danmakuError;
  List<BiliDanmakuItem> _danmaku = const [];

  // —— 评论 ——
  List<Map<String, dynamic>> _comments = const [];
  bool _commentsLoading = true;
  bool _commentsLoadingMore = false;
  bool _commentsHasMore = true;
  bool _commentsLimited = false;
  String? _commentsError;
  String? _commentsMoreError;
  int _commentsTotal = 0;
  int _commentsPage = 0;

  /// 当前歌曲的代际号：切歌后旧请求的响应一律丢弃，避免串台。
  int _generation = 0;

  Duration get _audioPosition => widget.player.smoothPosition;

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  @override
  void didUpdateWidget(covariant BilibiliPlayerBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.bili.id == widget.bili.id) return;
    // 切歌/切视频：释放旧播放器与旧数据，重新按新 bvid 拉取。
    _videoToken++;
    final oldVideo = _video;
    _video = null;
    _videoQuality = null;
    _videoCid = null;
    _showVideo = false;
    _busy = false;
    _error = null;
    _audioWasPlaying = false;
    _actualQualityLabel = null;
    _qualities = const [];
    _quality = _preferredQuality;
    _pages = const [];
    _cid = null;
    _defaultCid = null;
    _pagesLoading = false;
    _danmaku = const [];
    _danmakuLoading = false;
    _danmakuError = null;
    _metaLoading = true;
    if (oldVideo != null) {
      unawaited(() async {
        try {
          await oldVideo.pause();
        } catch (_) {}
        try {
          await oldVideo.dispose();
        } catch (_) {}
      }());
    }
    _bootstrap();
  }

  @override
  void dispose() {
    _videoToken++;
    _handoffAudioOnDispose();
    _source.dispose();
    super.dispose();
  }

  /// 离开 B站样式（切回传统音乐样式、退出播放页）时把视频进度交还给音频播放器，
  /// 视频在播则继续从同一位置放音乐，避免「切个样式音乐就停了」。
  void _handoffAudioOnDispose() {
    final video = _video;
    _video = null;
    if (video == null) return;
    final wasShowing = _showVideo;
    final wasPlaying = video.value.isPlaying;
    final pos = wasShowing ? video.value.position : _audioPosition;
    final player = widget.player;
    final songHash = widget.song.hash;
    unawaited(() async {
      try {
        await video.pause();
      } catch (_) {}
      try {
        await video.dispose();
      } catch (_) {}
      if (!wasShowing) return;
      try {
        if (player.currentSong?.hash != songHash) return;
        await player.seek(pos);
        if (wasPlaying && !player.isPlaying) await player.togglePlay();
      } catch (_) {}
    }());
  }

  void _bootstrap() {
    final token = ++_generation;
    _metaLoading = true;
    _comments = const [];
    _commentsLoading = true;
    _commentsLoadingMore = false;
    _commentsHasMore = true;
    _commentsLimited = false;
    _commentsError = null;
    _commentsMoreError = null;
    _commentsPage = 0;
    _commentsTotal = 0;
    _danmaku = const [];
    _danmakuLoading = false;
    _danmakuError = null;
    unawaited(_loadPlayInfo(token));
    unawaited(_loadPages(token));
    unawaited(_loadComments(token, reset: true));
    if (_danmakuOn) unawaited(_loadDanmaku());
  }

  // ---------------------------------------------------------------------------
  // 元信息加载
  // ---------------------------------------------------------------------------

  /// 画质列表 + 默认画质（1080P，qn=80）视频地址预热：
  /// 一次 `/play?qn=80` 同时拿到 qualities 与合流地址，点「看视频」时直接命中缓存。
  Future<void> _loadPlayInfo(int token) async {
    try {
      final data = await _source.playData(widget.bili, qn: _preferredQuality);
      if (!mounted || token != _generation) return;
      final qualities = data.qualities;
      final available = qualities
          .map((e) => _asInt(e['quality']) ?? 0)
          .where((q) => q > 0)
          .toList();
      // 优先 1080P；没有 80 时选不超过 80 的最高档，再不行取最低可用档。
      var chosen = _preferredQuality;
      if (available.isNotEmpty && !available.contains(_preferredQuality)) {
        final below = available.where((q) => q < _preferredQuality).toList()
          ..sort();
        chosen = below.isNotEmpty ? below.last : (available..sort()).first;
      }
      setState(() {
        _qualities = qualities;
        _quality = chosen;
        _metaLoading = false;
        if (data.actualQualityLabel != null) {
          _actualQualityLabel = data.actualQualityLabel;
        }
      });
      // 实际选中档与预热档不一致时，后台再预热一次所选画质。
      if (chosen != _preferredQuality) {
        unawaited(
          _source
              .playData(widget.bili, qn: chosen)
              .then((_) {}, onError: (_) {}),
        );
      }
    } catch (e) {
      if (!mounted || token != _generation) return;
      setState(() => _metaLoading = false);
      if (_qualities.isEmpty) {
        Toast.error('清晰度加载失败：${_friendlyError(e)}');
      }
    }
  }

  /// 分 P / 选集（view 接口；直连 B站，失败回退代理）。
  Future<bool> _loadPages(int token) async {
    try {
      final info = await _source.videoInfo(widget.bili);
      if (!mounted || token != _generation) return false;
      final raw = info['pages'];
      final pages = raw is List
          ? raw.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList()
          : <Map<String, dynamic>>[];
      setState(() {
        _pages = pages;
        final cid = _asInt(info['cid']);
        if (cid != null) _defaultCid = cid;
        _pagesLoading = false;
      });
      return true;
    } catch (_) {
      if (!mounted || token != _generation) return false;
      if (_pagesLoading) setState(() => _pagesLoading = false);
      return false;
    }
  }

  // ---------------------------------------------------------------------------
  // 评论
  // ---------------------------------------------------------------------------

  Future<bool> _loadComments(int token, {bool reset = false}) async {
    if (!mounted || token != _generation) return false;
    final page = reset ? 1 : _commentsPage + 1;
    if (!reset) {
      setState(() {
        _commentsLoadingMore = true;
        _commentsMoreError = null;
      });
    }
    try {
      final result = await _source.commentsPage(widget.bili, page: page);
      if (!mounted || token != _generation) return false;
      setState(() {
        if (reset) {
          _comments = result.items;
          _commentsPage = 1;
        } else {
          _comments = [..._comments, ...result.items];
          _commentsPage = page;
        }
        _commentsHasMore = result.hasMore;
        _commentsLimited = reset
            ? result.limited
            : (_commentsLimited || result.limited);
        if (result.total != null) _commentsTotal = result.total!;
        _commentsLoading = false;
        _commentsLoadingMore = false;
        _commentsError = null;
        _commentsMoreError = null;
      });
      return true;
    } catch (e) {
      if (!mounted || token != _generation) return false;
      final msg = _friendlyError(e);
      setState(() {
        _commentsLoading = false;
        _commentsLoadingMore = false;
        if (reset) {
          if (_comments.isEmpty) _commentsError = msg;
        } else {
          _commentsMoreError = msg;
        }
      });
      if (reset) {
        if (_comments.isEmpty) {
          Toast.error('评论加载失败：$msg');
        }
      } else {
        Toast.error('加载更多评论失败：$msg');
      }
      return false;
    }
  }

  Future<void> _refreshComments() async {
    if (!mounted || _commentsLoading || _commentsLoadingMore) return;
    setState(() {
      _commentsLoading = true;
      _commentsError = null;
      _commentsMoreError = null;
    });
    final ok = await _loadComments(_generation, reset: true);
    if (!mounted) return;
    if (ok) Toast.success('评论已刷新');
  }

  void _retryComments() {
    if (!mounted || _commentsLoading) return;
    setState(() {
      _commentsLoading = true;
      _commentsError = null;
    });
    unawaited(_loadComments(_generation, reset: true));
  }

  void _loadMoreComments() {
    if (!mounted ||
        _commentsLoading ||
        _commentsLoadingMore ||
        !_commentsHasMore) {
      return;
    }
    unawaited(_loadComments(_generation, reset: false));
  }

  // ---------------------------------------------------------------------------
  // 弹幕
  // ---------------------------------------------------------------------------

  Future<void> _loadDanmaku() async {
    final token = _generation;
    try {
      final list = await _source.danmaku(widget.bili, cid: _cid);
      if (!mounted || token != _generation) return;
      setState(() {
        _danmaku = list;
        _danmakuLoading = false;
        _danmakuError = null;
      });
      if (list.isEmpty) Toast.info('该视频暂无可显示的弹幕');
    } catch (e) {
      if (!mounted || token != _generation) return;
      final msg = _friendlyError(e);
      setState(() {
        _danmakuLoading = false;
        _danmakuError = msg;
      });
      Toast.error('弹幕加载失败：$msg');
    }
  }

  void _toggleDanmaku() {
    final next = !_danmakuOn;
    final needLoad = next && _danmaku.isEmpty && !_danmakuLoading;
    setState(() {
      _danmakuOn = next;
      if (needLoad) _danmakuLoading = true;
    });
    Toast.info(next ? (_showVideo ? '弹幕已开启' : '弹幕已开启，播放视频时显示') : '弹幕已关闭');
    if (needLoad) unawaited(_loadDanmaku());
  }

  // ---------------------------------------------------------------------------
  // 视频进入/退出/切换
  // ---------------------------------------------------------------------------

  Future<void> _enterVideo() async {
    if (_busy) return;
    final audioPos = _audioPosition;
    _audioWasPlaying = widget.player.isPlaying;
    if (_audioWasPlaying) {
      try {
        await widget.player.togglePlay();
      } catch (_) {}
    }
    if (!mounted) return;
    final video = _video;
    // 返回过封面但播放器还在：直接复用，seek 到音频当前位置即可，无需重新解析/初始化。
    if (video != null &&
        video.value.isInitialized &&
        _videoQuality == _quality &&
        _videoCid == _cid) {
      try {
        await video.seekTo(audioPos);
        await video.play();
        if (!mounted) return;
        setState(() {
          _showVideo = true;
          _error = null;
          _busy = false;
        });
        Toast.success('已切换到视频播放');
        if (_danmakuOn && _danmaku.isEmpty) unawaited(_loadDanmaku());
        return;
      } catch (_) {
        // 复用失败：走下面完整重建流程。
      }
    }
    await _startVideo(position: audioPos, play: true, entering: true);
  }

  Future<void> _exitVideo() async {
    final video = _video;
    if (video == null) {
      if (mounted) setState(() => _showVideo = false);
      return;
    }
    final pos = video.value.position;
    final wasPlaying = video.value.isPlaying;
    // 播放器保留（暂停），下次点「看视频」可秒开。
    unawaited(video.pause());
    if (mounted) {
      setState(() {
        _showVideo = false;
        _error = null;
        _busy = false;
      });
    }
    try {
      await widget.player.seek(pos);
      if ((wasPlaying || _audioWasPlaying) && !widget.player.isPlaying) {
        await widget.player.togglePlay();
      }
    } catch (_) {}
    if (mounted) Toast.info('已切换回音乐播放');
  }

  /// 真正解析 + 创建/初始化播放器。返回是否成功；失败提示由这里统一给出。
  Future<bool> _startVideo({
    required Duration position,
    required bool play,
    required bool entering,
  }) async {
    if (_busy) return false;
    final token = ++_videoToken;
    final songId = widget.bili.id;
    final qn = _quality;
    final cid = _cid;
    setState(() {
      _busy = true;
      _error = null;
    });
    VideoPlayerController? created;
    String? actualLabel;
    try {
      final sources = await _source.resolveVideoSources(
        widget.bili,
        qn: qn,
        cid: cid,
      );
      final data = await _source.playData(widget.bili, qn: qn, cid: cid);
      actualLabel = data.actualQualityLabel;
      // 只有 DASH 视频轨（无合流流）时会无声；播放成功要明确提示，不能静默播。
      final silentVideo = !data.hasCombined && data.hasVideo;
      Object? lastError;
      // 直连 CDN 优先；初始化失败再走第二个（服务端代理）候选，网络环境差异都能覆盖。
      for (final media in sources) {
        final controller = VideoPlayerController.networkUrl(
          Uri.parse(media.url),
          httpHeaders: media.headers,
        );
        try {
          await controller.initialize().timeout(const Duration(seconds: 12));
          created = controller;
          break;
        } catch (e) {
          lastError = e;
          try {
            await controller.dispose();
          } catch (_) {}
        }
      }
      if (created == null) {
        throw lastError ?? SourceException(SourceId.bilibili, '视频初始化失败');
      }
      if (!mounted || token != _videoToken || widget.bili.id != songId) {
        await created.dispose();
        return false;
      }
      await created.seekTo(position);
      if (play) await created.play();
      if (!mounted || token != _videoToken || widget.bili.id != songId) {
        await created.dispose();
        return false;
      }
      final old = _video;
      setState(() {
        _video = created;
        _videoQuality = qn;
        _videoCid = cid;
        if (actualLabel != null) _actualQualityLabel = actualLabel;
        _showVideo = true;
        _busy = false;
        _error = null;
      });
      if (old != null && old != created) {
        try {
          await old.pause();
        } catch (_) {}
        try {
          await old.dispose();
        } catch (_) {}
      }
      if (_danmakuOn && _danmaku.isEmpty) unawaited(_loadDanmaku());
      if (entering) {
        if (silentVideo) {
          Toast.info('该视频没有合流音轨，将无声播放');
        } else {
          Toast.success('已切换到视频播放');
        }
      }
      return true;
    } catch (e) {
      if (created != null) {
        try {
          await created.dispose();
        } catch (_) {}
      }
      if (!mounted || token != _videoToken || widget.bili.id != songId) {
        return false;
      }
      setState(() => _busy = false);
      final msg = _friendlyError(e);
      if (_showVideo && _video != null) {
        // 已有视频在播（切清晰度/选集失败）：保留旧视频，不打断播放。
        Toast.error('切换失败：$msg');
      } else {
        setState(() => _error = msg);
        Toast.error('视频加载失败：$msg');
        if (entering && _audioWasPlaying) {
          try {
            await widget.player.togglePlay();
          } catch (_) {}
        }
      }
      return false;
    }
  }

  Future<void> _pickQuality() async {
    if (_busy) {
      Toast.info('视频正在切换，请稍候');
      return;
    }
    if (_qualities.isEmpty) {
      Toast.info('正在获取清晰度…');
      await _loadPlayInfo(_generation);
      if (!mounted || _qualities.isEmpty) {
        Toast.error('暂未获取到可用清晰度，请稍后重试');
        return;
      }
    }
    final picked = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      showDragHandle: true,
      backgroundColor: Theme.of(context).colorScheme.surfaceContainerHigh,
      builder: (sheetContext) {
        final current = _quality;
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 4, 20, 8),
                child: Text(
                  '清晰度',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Column(
                    children: [
                      for (final q in _qualities)
                        ListTile(
                          leading: Icon(
                            _asInt(q['quality']) == current
                                ? Icons.radio_button_checked_rounded
                                : Icons.radio_button_off_rounded,
                            size: 22,
                          ),
                          title: Text('${q['label'] ?? q['quality']}'),
                          subtitle:
                              _asInt(q['quality']) == current &&
                                  _actualQualityLabel != null &&
                                  _actualQualityLabel!.isNotEmpty
                              ? Text('实际播放画质：$_actualQualityLabel')
                              : null,
                          onTap: () => Navigator.of(sheetContext).pop(q),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
    if (picked == null || !mounted) return;
    final qn = _asInt(picked['quality']) ?? _quality;
    final label = (picked['label'] ?? '$qn').toString();
    if (qn == _quality) {
      Toast.info('当前已是 $label');
      return;
    }
    setState(() => _quality = qn);
    final video = _video;
    if (_showVideo && video != null && video.value.isInitialized) {
      final pos = video.value.position;
      final wasPlaying = video.value.isPlaying;
      Toast.info('正在切换清晰度：$label…');
      final ok = await _startVideo(
        position: pos,
        play: wasPlaying,
        entering: false,
      );
      if (ok && mounted) {
        final actual = _actualQualityLabel;
        Toast.success(
          '清晰度已切换：${(actual != null && actual.isNotEmpty) ? actual : label}',
        );
      }
    } else {
      // 封面/音频态：后台预热所选清晰度，点「看视频」时更快。
      unawaited(
        _source
            .playData(widget.bili, qn: qn, cid: _cid)
            .then((_) {}, onError: (_) {}),
      );
      Toast.success('已选择清晰度：$label');
    }
  }

  Future<void> _pickPage() async {
    if (_busy) {
      Toast.info('视频正在切换，请稍候');
      return;
    }
    if (_pagesLoading) return;
    if (_pages.isEmpty) {
      setState(() => _pagesLoading = true);
      final ok = await _loadPages(_generation);
      if (!mounted) return;
      if (!ok) {
        Toast.error('选集加载失败，请重试');
        return;
      }
    }
    if (!mounted) return;
    if (_pages.isEmpty) {
      Toast.info('该视频没有选集');
      return;
    }
    final activeCid = _cid ?? _defaultCid;
    final picked = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surfaceContainerHigh,
      builder: (sheetContext) {
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.62,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                  child: Text(
                    '选集 · 共 ${_pages.length} 集',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: _pages.length,
                    itemBuilder: (context, i) {
                      final p = _pages[i];
                      final cid = _asInt(p['cid']);
                      final selected = cid == activeCid;
                      final part = '${p['part'] ?? cid ?? '第${i + 1}集'}';
                      return ListTile(
                        leading: SizedBox(
                          width: 28,
                          child: Text(
                            '${i + 1}',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: selected
                                  ? Theme.of(context).colorScheme.primary
                                  : null,
                            ),
                          ),
                        ),
                        title: Text(
                          part,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: selected
                                ? FontWeight.w800
                                : FontWeight.w500,
                          ),
                        ),
                        trailing: selected
                            ? const Icon(Icons.check_rounded)
                            : null,
                        onTap: () => Navigator.of(sheetContext).pop(p),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (picked == null || !mounted) return;
    final pickedCid = _asInt(picked['cid']);
    final part = (picked['part'] ?? '').toString();
    if (pickedCid != null && pickedCid == activeCid) {
      Toast.info('当前已是该选集');
      return;
    }
    final wasShowing =
        _showVideo && _video != null && _video!.value.isInitialized;
    final wasPlaying = wasShowing && _video!.value.isPlaying;
    setState(() {
      _cid = pickedCid == _defaultCid ? null : pickedCid;
      _danmaku = const [];
      _danmakuError = null;
    });
    if (_danmakuOn) unawaited(_loadDanmaku());
    final name = part.isEmpty
        ? '第${_pages.indexWhere((p) => _asInt(p['cid']) == pickedCid) + 1}集'
        : part;
    if (wasShowing) {
      Toast.info('正在切换到选集：$name…');
      await _startVideo(
        position: Duration.zero,
        play: wasPlaying,
        entering: false,
      );
    } else {
      Toast.success('已切换选集：$name（播放视频时生效）');
    }
  }

  Future<void> _downloadMenu() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      backgroundColor: Theme.of(context).colorScheme.surfaceContainerHigh,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: Text(
                '下载',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.video_file_outlined),
              title: const Text('下载视频'),
              subtitle: Text('当前清晰度：${_qualityLabel ?? '默认'}'),
              onTap: () => Navigator.of(sheetContext).pop('video'),
            ),
            ListTile(
              leading: const Icon(Icons.music_note_outlined),
              title: const Text('下载音频'),
              subtitle: const Text('可选音质，保存到下载目录'),
              onTap: () => Navigator.of(sheetContext).pop('audio'),
            ),
            const SizedBox(height: 8),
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

  void _toggleVideoPlay() {
    final video = _video;
    if (video == null || !video.value.isInitialized) return;
    if (video.value.isPlaying) {
      unawaited(video.pause());
    } else {
      unawaited(video.play());
    }
  }

  void _skip(int delta) {
    if (_busy) return;
    // 视频在播时音频处于暂停态：队列只有这一首时 next/previous 可能重启同一首
    // 音频，和视频叠成双声道；直接提示而不是冒险切歌。
    if (_showVideo && widget.player.queue.length <= 1) {
      Toast.info('播放列表里只有当前视频');
      return;
    }
    if (delta < 0) {
      unawaited(widget.player.previous());
    } else {
      unawaited(widget.player.next());
    }
  }

  void _openFullscreen() {
    final video = _video;
    if (video == null || !video.value.isInitialized) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => BilibiliFullscreenPage(
          video: video,
          title: widget.song.title,
          danmaku: _danmaku,
          danmakuOn: _danmakuOn,
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide =
            constraints.maxWidth > constraints.maxHeight &&
            constraints.maxHeight < 560;
        // 视频模式跟随视频实际宽高比（竖屏/4:3 视频不再被硬塞进 16:9 小黑框）；
        // 封面模式保持 16:9。
        final video = _video;
        final stageRatio =
            _showVideo &&
                video != null &&
                video.value.isInitialized &&
                video.value.aspectRatio > 0
            ? video.value.aspectRatio
            : 16 / 9;
        Widget stage;
        if (wide) {
          stage = Expanded(
            child: Center(
              child: AspectRatio(
                aspectRatio: stageRatio,
                child: _buildStageSurface(context),
              ),
            ),
          );
        } else {
          final stageHeight = math.min(
            constraints.maxWidth / stageRatio,
            constraints.maxHeight * 0.46,
          );
          stage = SizedBox(
            height: stageHeight,
            width: double.infinity,
            child: Center(
              child: AspectRatio(
                aspectRatio: stageRatio,
                child: _buildStageSurface(context),
              ),
            ),
          );
        }

        if (wide) {
          return Row(
            children: [
              Expanded(
                flex: 5,
                child: Column(
                  children: [stage, _buildMeta(), _buildControls(context)],
                ),
              ),
              Expanded(flex: 4, child: _buildComments()),
            ],
          );
        }
        return Column(
          children: [
            stage,
            _buildMeta(),
            _buildControls(context),
            Expanded(child: _buildComments()),
          ],
        );
      },
    );
  }

  Widget _buildComments() {
    return BilibiliCommentsView(
      items: _comments,
      isLoading: _commentsLoading,
      isLoadingMore: _commentsLoadingMore,
      hasMore: _commentsHasMore,
      limited: _commentsLimited,
      error: _commentsError,
      loadMoreError: _commentsMoreError,
      total: _commentsTotal,
      onRefresh: _refreshComments,
      onRetry: _retryComments,
      onLoadMore: _loadMoreComments,
    );
  }

  Widget _buildMeta() {
    final owner = (widget.bili.upName ?? widget.bili.artist).trim();
    final parts = <String>[
      if (owner.isNotEmpty) 'UP $owner',
      if (widget.bili.playCount != null)
        '播放 ${_formatCount(widget.bili.playCount!)}',
      if (_pages.length > 1)
        'P${_pageIndex + 1}/${_pages.length} ${_pageTitle ?? ''}'.trim(),
      if (_danmakuOn && _danmaku.isNotEmpty)
        '弹幕 ${_formatCount(_danmaku.length)}',
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.song.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 15.5,
              height: 1.3,
              fontWeight: FontWeight.w800,
            ),
          ),
          if (parts.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              parts.join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Color(0xA6FFFFFF), fontSize: 11.5),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildStageSurface(BuildContext context) {
    final video = _video;
    final cover = widget.bili.coverUrl ?? '';
    return Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: Colors.black),
        if (_showVideo && video != null) ...[
          Center(
            child: ValueListenableBuilder<VideoPlayerValue>(
              valueListenable: video,
              builder: (context, v, _) {
                final ratio = v.isInitialized && v.aspectRatio > 0
                    ? v.aspectRatio
                    : 16 / 9;
                return AspectRatio(
                  aspectRatio: ratio,
                  child: VideoPlayer(video),
                );
              },
            ),
          ),
          // 整块视频区域点击暂停/继续（全屏按钮等叠在上层不冲突）。
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _toggleVideoPlay,
              child: const SizedBox.expand(),
            ),
          ),
          // 开关弹幕只切 enabled（组件保持挂载，内部 clear/pause），不重建弹幕层。
          if (_danmaku.isNotEmpty)
            Positioned.fill(
              child: IgnorePointer(
                child: BiliDanmakuOverlay(
                  video: video,
                  items: _danmaku,
                  enabled: _danmakuOn,
                ),
              ),
            ),
          // 暂停时的中央播放图标（仅视觉，点击由整块区域接管）。
          Positioned.fill(
            child: IgnorePointer(
              child: ValueListenableBuilder<VideoPlayerValue>(
                valueListenable: video,
                builder: (_, v, _) {
                  if (v.isPlaying) return const SizedBox.shrink();
                  return Center(
                    child: Container(
                      width: 58,
                      height: 58,
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.42),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.play_arrow_rounded,
                        color: Colors.white,
                        size: 38,
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          Positioned(
            top: 6,
            right: 6,
            child: IconButton.filledTonal(
              tooltip: '全屏',
              style: IconButton.styleFrom(
                backgroundColor: Colors.black.withValues(alpha: 0.42),
                foregroundColor: Colors.white,
                minimumSize: const Size(40, 40),
                padding: const EdgeInsets.all(6),
              ),
              onPressed: _openFullscreen,
              icon: const Icon(Icons.fullscreen_rounded, size: 24),
            ),
          ),
        ] else ...[
          if (cover.isNotEmpty)
            Image.network(
              cover,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) =>
                  const ColoredBox(color: Colors.black26),
            )
          else
            const ColoredBox(color: Colors.black26),
        ],
        // B站式进度条：贴在视频/封面底部渐变上，不额外占一行高度，
        // 把空间留给评论区（解决页面大片空白/内容被挤到顶端的问题）。
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: DecoratedBox(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0x00000000), Color(0xCC000000)],
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 16, 8, 2),
              child: _buildProgressBar(),
            ),
          ),
        ),
        if (_busy)
          Positioned.fill(
            child: ColoredBox(
              color: Colors.black.withValues(alpha: 0.5),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(
                      width: 28,
                      height: 28,
                      child: CircularProgressIndicator(strokeWidth: 2.6),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      _showVideo ? '正在切换清晰度…' : '正在加载视频…',
                      style: const TextStyle(
                        color: Color(0xCCFFFFFF),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        if (_error != null && !_showVideo)
          Positioned.fill(
            child: ColoredBox(
              color: Colors.black.withValues(alpha: 0.62),
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.error_outline_rounded,
                        color: Color(0xCCFFFFFF),
                        size: 30,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '视频加载失败：$_error',
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Color(0xD9FFFFFF),
                          fontSize: 12.5,
                          height: 1.35,
                        ),
                      ),
                      const SizedBox(height: 10),
                      FilledButton.tonalIcon(
                        onPressed: _busy ? null : _enterVideo,
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        label: const Text('重试'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// 视频/音频共用进度条（贴在视频/封面舞台底部）。
  Widget _buildProgressBar() {
    final video = _video;
    if (_showVideo && video != null && video.value.isInitialized) {
      final activeVideo = video;
      return ValueListenableBuilder<VideoPlayerValue>(
        valueListenable: activeVideo,
        builder: (context, v, _) {
          final buffered = v.buffered.isEmpty ? null : v.buffered.last.end;
          return BiliProgressBar(
            position: v.position,
            duration: v.duration,
            buffered: buffered,
            onSeek: (d) => unawaited(activeVideo.seekTo(d)),
          );
        },
      );
    }
    return ValueListenableBuilder<Duration>(
      valueListenable: widget.player.positionListenable,
      builder: (context, _, _) {
        return BiliProgressBar(
          position: widget.player.smoothPosition,
          duration: widget.player.duration,
          onSeek: (d) => unawaited(widget.player.seek(d)),
        );
      },
    );
  }

  Widget _buildControls(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [_buildTransport(), _buildActionBar()],
    );
  }

  Widget _buildTransport() {
    final video = _video;
    Widget playButton;
    if (_showVideo && video != null && video.value.isInitialized) {
      final activeVideo = video;
      playButton = ValueListenableBuilder<VideoPlayerValue>(
        valueListenable: activeVideo,
        builder: (context, v, _) => BiliPlayButton(
          playing: v.isPlaying,
          loading: v.isBuffering && v.isPlaying,
          onPressed: _toggleVideoPlay,
        ),
      );
    } else {
      playButton = ListenableBuilder(
        listenable: widget.player,
        builder: (context, _) => BiliPlayButton(
          playing: widget.player.isPlaying,
          onPressed: () => unawaited(widget.player.togglePlay()),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          IconButton(
            tooltip: '上一首',
            onPressed: _busy ? null : () => _skip(-1),
            icon: const Icon(Icons.skip_previous_rounded),
            iconSize: 32,
            color: Colors.white,
          ),
          const SizedBox(width: 20),
          playButton,
          const SizedBox(width: 20),
          IconButton(
            tooltip: '下一首',
            onPressed: _busy ? null : () => _skip(1),
            icon: const Icon(Icons.skip_next_rounded),
            iconSize: 32,
            color: Colors.white,
          ),
        ],
      ),
    );
  }

  Widget _buildActionBar() {
    final showing = _showVideo && _video != null;
    final danmakuValue = _danmakuLoading
        ? '加载中'
        : (_danmakuOn && _danmakuError != null && _danmaku.isEmpty
              ? '重试'
              : (_danmakuOn && _danmaku.isNotEmpty
                    ? _formatCount(_danmaku.length)
                    : (_danmakuOn ? '已开' : null)));
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: BiliActionButton(
              icon: showing
                  ? Icons.music_note_rounded
                  : Icons.play_circle_outline_rounded,
              label: showing ? '返回封面' : '看视频',
              active: showing,
              emphasized: !showing,
              onTap: _busy ? null : (showing ? _exitVideo : _enterVideo),
            ),
          ),
          Expanded(
            child: BiliActionButton(
              icon: Icons.high_quality_rounded,
              label: '清晰度',
              value: _qualityLabel,
              onTap: _pickQuality,
            ),
          ),
          Expanded(
            child: BiliActionButton(
              icon: _danmakuOn
                  ? Icons.subtitles_rounded
                  : Icons.subtitles_off_outlined,
              label: '弹幕',
              value: danmakuValue,
              active: _danmakuOn,
              onTap: _toggleDanmaku,
            ),
          ),
          Expanded(
            child: BiliActionButton(
              icon: Icons.format_list_numbered_rounded,
              label: '选集',
              value: _pageLabel,
              onTap: _pagesLoading ? null : _pickPage,
            ),
          ),
          Expanded(
            child: BiliActionButton(
              icon: Icons.download_rounded,
              label: '下载',
              onTap: _downloadMenu,
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 小工具
  // ---------------------------------------------------------------------------

  int get _pageIndex {
    if (_pages.isEmpty) return 0;
    final active = _cid ?? _defaultCid;
    final idx = _pages.indexWhere((p) => _asInt(p['cid']) == active);
    return idx < 0 ? 0 : idx;
  }

  String? get _pageTitle {
    if (_pages.isEmpty) return null;
    final part = (_pages[_pageIndex]['part'] ?? '').toString().trim();
    return part.isEmpty ? null : part;
  }

  String? get _pageLabel {
    if (_pages.length <= 1) return null;
    return '${_pageIndex + 1}/${_pages.length}';
  }

  String? get _qualityLabel {
    if (_metaLoading) return null;
    for (final q in _qualities) {
      if (_asInt(q['quality']) == _quality) {
        final label = (q['label'] ?? '').toString();
        if (label.isEmpty) return null;
        // “1080P 高清” → “1080P”，“4K 超高清” → “4K”；操作栏空间有限。
        return label.split(' ').first;
      }
    }
    return null;
  }

  static int? _asInt(Object? raw) {
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    return int.tryParse('${raw ?? ''}');
  }

  static String _formatCount(int value) {
    if (value >= 100000000) {
      return '${(value / 100000000).toStringAsFixed(1)}亿';
    }
    if (value >= 10000) {
      return '${(value / 10000).toStringAsFixed(1)}万';
    }
    return '$value';
  }

  static String _friendlyError(Object e) {
    var text = e.toString();
    if (text.startsWith('Exception: ')) {
      text = text.substring('Exception: '.length);
    }
    text = text.replaceFirst(RegExp(r'^\[bilibili\]\s*'), '');
    text = text.replaceAll('\n', ' ');
    if (text.length > 72) text = '${text.substring(0, 72)}…';
    return text;
  }
}
