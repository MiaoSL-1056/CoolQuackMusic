import 'dart:async';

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
import 'player_controls.dart';
import '../theme/coolquack_ui.dart';
import '../widgets/cover_download.dart';
import 'package:shiyin_music/ui/theme/squircle.dart';

import '../cool/cool_sheet.dart';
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
  /// 离开 B站页时仍在播放的视频：保留控制器继续播放，重新打开时复用；
  /// 播放器切歌时自动停止（不切换成音乐模式）。
  static VideoPlayerController? _detachedVideo;
  static String? _detachedBvid;
  static int? _detachedCid;
  static int? _detachedQuality;
  static PlayerController? _detachedPlayer;
  static VoidCallback? _detachedListener;

  static void _stopDetachedVideo() {
    final v = _detachedVideo;
    _detachedVideo = null;
    _detachedBvid = null;
    _detachedCid = null;
    _detachedQuality = null;
    final player = _detachedPlayer;
    final listener = _detachedListener;
    if (player != null && listener != null) {
      player.removeListener(listener);
    }
    _detachedPlayer = null;
    _detachedListener = null;
    unawaited(() async {
      try {
        await v?.pause();
      } catch (_) {}
      try {
        await v?.dispose();
      } catch (_) {}
    }());
  }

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
  bool _videoCompletionHandled = false;
  /// 音频播放器当前加载的选集 cid（用于视频切集后回音乐时判断是否重载）。
  int? _audioCid;
  int _videoToken = 0;
  final PageController _pager = PageController();
  int _pagerIndex = 0;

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
    widget.player.biliCompletionHandler = _handleBiliCompletion;
    // 若上次离开时视频还在播：复用控制器，继续视频模式。
    if (_detachedVideo != null && _detachedBvid == widget.bili.id) {
      final v = _detachedVideo!;
      _detachedVideo = null;
      _detachedBvid = null;
      _video = v;
      _showVideo = true;
      _cid = _detachedCid;
      _videoCid = _detachedCid;
      _videoQuality = _detachedQuality;
      _detachedCid = null;
      _detachedQuality = null;
      final player = _detachedPlayer;
      final listener = _detachedListener;
      if (player != null && listener != null) player.removeListener(listener);
      _detachedPlayer = null;
      _detachedListener = null;
      v.addListener(_onVideoValueChanged);
      _videoCompletionHandled = v.value.isCompleted;
    }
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
    _videoCompletionHandled = false;
    _audioCid = null;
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
      oldVideo.removeListener(_onVideoValueChanged);
      unawaited(() async {
        try {
          await oldVideo.pause();
        } catch (_) {}
        try {
          await oldVideo.dispose();
        } catch (_) {}
      }());
    }
    _pagerIndex = 0;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _pager.hasClients) _pager.jumpToPage(0);
    });
    _bootstrap();
  }

  @override
  void dispose() {
    _videoToken++;
    if (widget.player.biliCompletionHandler == _handleBiliCompletion) {
      widget.player.biliCompletionHandler = null;
    }
    _video?.removeListener(_onVideoValueChanged);
    final leavingVideo = _video;
    if (_showVideo &&
        leavingVideo != null &&
        leavingVideo.value.isInitialized &&
        leavingVideo.value.isPlaying) {
      // 保持视频播放，不暂停也不切音乐模式；重新打开页面时复用。
      _video = null;
      _detachedVideo = leavingVideo;
      _detachedBvid = widget.bili.id;
      _detachedCid = _cid;
      _detachedQuality = _videoQuality;
      final player = widget.player;
      final songHash = widget.song.hash;
      void listener() {
        if (player.currentSong?.hash != songHash) _stopDetachedVideo();
      }

      _detachedPlayer = player;
      _detachedListener = listener;
      player.addListener(listener);
    }
    BilibiliSource.selectCid(widget.bili.id, null);
    _pager.dispose();
    _handoffAudioOnDispose();
    _source.dispose();
    super.dispose();
  }

  /// 离开 B站样式（切回传统音乐样式、退出播放页）时把视频进度交还给音频播放器，
  /// 视频在播则继续从同一位置放音乐，避免「切个样式音乐就停了」。
  void _handoffAudioOnDispose() {
    final video = _video;
    _video = null;
    video?.removeListener(_onVideoValueChanged);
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
    // 换歌/重进页面时回到默认第一 P，避免沿用上次选集的 cid。
    BilibiliSource.selectCid(widget.bili.id, null);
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
      // 只保留实际可拿到的画质：后端 qualities 可能包含 1080P/4K 等，
      // 但实际流可能降级（combinedQuality 更低）。高于实际档位的选项不显示。
      final actualQn = data.combinedQuality;
      final qualities = actualQn == null
          ? data.qualities
          : data.qualities.where((e) {
              final q = _asInt(e['quality']) ?? 0;
              return q > 0 && q <= actualQn;
            }).toList();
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
        _videoCompletionHandled = false;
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
      if (_cid == _audioCid) {
        await widget.player.seek(pos);
        if ((wasPlaying || _audioWasPlaying) && !widget.player.isPlaying) {
          await widget.player.togglePlay();
        }
      } else {
        final shouldPlay = wasPlaying || _audioWasPlaying;
        await _playAudioAtCid(pos);
        if (!shouldPlay && widget.player.isPlaying) {
          await widget.player.togglePlay();
        }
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
      created.addListener(_onVideoValueChanged);
      _videoCompletionHandled = false;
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
        old.removeListener(_onVideoValueChanged);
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
    final picked = await showCoolBottomSheet<Map<String, dynamic>>(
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

  // ---------------------------------------------------------------------------
  // 曲末接管（B站源）：列表播放=选集；单曲循环；播完停止。
  // ---------------------------------------------------------------------------

  // ---------------------------------------------------------------------------
  // 曲末接管（B站源）：默认播完暂停，不自动切歌/不弹出无播放源错误。
  // ---------------------------------------------------------------------------

  Future<bool> _handleBiliCompletion() async => true;

  /// 以当前选集 cid 重新加载音频并从指定位置起播（视频切集后回音乐用）。
  Future<void> _playAudioAtCid(Duration pos) async {
    try {
      final media = await _source.resolveMediaUrl(widget.bili, cid: _cid);
      if (!mounted) return;
      widget.player.registerExternalUrl(widget.song, media);
      await widget.player.playSong(
        widget.song,
        queue: List<Song>.of(widget.player.queue),
        initialPosition: pos,
      );
      _audioCid = _cid;
    } catch (_) {}
  }

  void _onVideoValueChanged() {
    final video = _video;
    if (video == null) return;
    final v = video.value;
    if (!v.isInitialized) return;
    if (!v.isCompleted) {
      _videoCompletionHandled = false;
      return;
    }
    if (_videoCompletionHandled) return;
    _videoCompletionHandled = true;
    unawaited(_handleVideoCompletion());
  }

  Future<void> _handleVideoCompletion() async {
    // 默认播完暂停，不自动切集/切歌。
    try {
      await _video?.pause();
    } catch (_) {}
    if (mounted) setState(() {});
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
    final picked = await showCoolBottomSheet<Map<String, dynamic>>(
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
                    '选集  共 ${_pages.length} 集',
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
    BilibiliSource.selectCid(widget.bili.id, _cid);
    if (wasShowing) {
      Toast.info('正在切换到选集：$name…');
      await _startVideo(
        position: Duration.zero,
        play: wasPlaying,
        entering: false,
      );
    } else {
      // 音乐/封面态切换选集：必须重新解析所选 cid 的音频并重载播放器，
      // 否则播放器仍拿着第一 P 的外部 URL（旧版“切了仍播第一集”的根因）。
      try {
        Toast.info('正在切换选集：$name…');
        final media = await _source.resolveMediaUrl(widget.bili, cid: _cid);
        if (!mounted) return;
        widget.player.registerExternalUrl(widget.song, media);
        await widget.player.playSong(
          widget.song,
          queue: List<Song>.of(widget.player.queue),
          initialPosition: Duration.zero,
        );
        _audioCid = _cid;
        if (mounted) Toast.success('已切换选集：$name');
      } catch (e) {
        if (mounted) Toast.error('切换选集失败：${_friendlyError(e)}');
      }
    }
  }

  Future<List<Map<String, dynamic>>> _loadDownloadAudioOptions() async {
    final source = BilibiliSource();
    try {
      return await source.audioOptions(widget.bili);
    } catch (_) {
      return const [];
    } finally {
      await source.dispose();
    }
  }

  Future<void> _downloadMenu() async {
    // B 站播放界面：下载选项全部展示——视频（当前清晰度）与所有音频音质
    // 在同一个底部弹层里直接列出，不再「先选视频/音频 → 再选音质」两级。
    final audioFuture = _loadDownloadAudioOptions();
    final choice = await showCoolBottomSheet<_BiliDownloadChoice>(
      context: context,
      showDragHandle: true,
      backgroundColor: Theme.of(context).colorScheme.surfaceContainerHigh,
      builder: (sheetContext) {
        final scheme = Theme.of(sheetContext).colorScheme;
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(10, 4, 10, 8),
                  child: Text(
                    '下载',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.video_file_outlined),
                  title: const Text('视频下载'),
                  subtitle: Text('当前清晰度：${_shownQualityLabel ?? '默认'}'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => Navigator.of(
                    sheetContext,
                  ).pop(const _BiliDownloadChoice.video()),
                ),
                Divider(
                  height: 10,
                  color: scheme.outlineVariant.withValues(alpha: .3),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 2, 16, 4),
                  child: Text(
                    '音频',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                FutureBuilder<List<Map<String, dynamic>>>(
                  future: audioFuture,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState != ConnectionState.done) {
                      return const ListTile(
                        dense: true,
                        leading: SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2.4),
                        ),
                        title: Text('正在加载音频音质…'),
                      );
                    }
                    final options = snapshot.data ?? const [];
                    if (options.isEmpty) {
                      return const ListTile(
                        dense: true,
                        leading: Icon(Icons.music_off_outlined),
                        title: Text('该视频没有可下载的音频'),
                      );
                    }
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final option in options)
                          ListTile(
                            leading: const Icon(Icons.music_note_outlined),
                            title: Text(BilibiliDownload.optionLabel(option)),
                            subtitle: Text(
                              BilibiliDownload.optionBandwidthText(option),
                            ),
                            trailing: const Icon(Icons.chevron_right_rounded),
                            onTap: () => Navigator.of(
                              sheetContext,
                            ).pop(_BiliDownloadChoice.audio(option)),
                          ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 4),
              ],
            ),
          ),
        );
      },
    );
    if (choice == null || !mounted) return;
    if (choice.video) {
      await BilibiliDownload.downloadVideo(
        context: context,
        song: widget.bili,
        quality: _quality,
        cid: _cid,
      );
    } else if (choice.option != null) {
      await BilibiliDownload.downloadAudioOption(
        context: context,
        song: widget.bili,
        option: choice.option!,
      );
    }
  }


  void _toggleVideoPlay() {
    final video = _video;
    if (video == null || !video.value.isInitialized) return;
    if (video.value.isPlaying) {
      unawaited(video.pause());
    } else {
      if (video.value.isCompleted) {
        unawaited(video.seekTo(Duration.zero).then((_) => video.play()));
      } else {
        unawaited(video.play());
      }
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
          onDanmakuChanged: (v) {
            if (mounted) setState(() => _danmakuOn = v);
          },
          loadDanmaku: () async {
            if (_danmaku.isEmpty) await _loadDanmaku();
            return _danmaku;
          },
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        PageView(
          controller: _pager,
          onPageChanged: (v) => setState(() => _pagerIndex = v),
          children: [
            _buildPlayerPage(context),
            _buildCommentsPage(context),
          ],
        ),
        // 底部翻页圆点：提示左右滑动（第一页播放 / 第二页评论）。
        Positioned(
          left: 0,
          right: 0,
          bottom: 4,
          child: IgnorePointer(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _pagerDot(0),
                const SizedBox(width: 6),
                _pagerDot(1),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _pagerDot(int index) {
    final active = _pagerIndex == index;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      width: active ? 16 : 6,
      height: 5,
      decoration: CqSquircleDecoration(
        color: active ? Colors.white : Colors.white.withValues(alpha: 0.36),
        borderRadius: BorderRadius.circular(3),
      ),
    );
  }

  /// 第一页：音乐模式风格的播放界面。
  /// 封面/视频 → 标题信息 → 音乐模式进度条 → 上一首/播放/下一首/全屏 →
  /// 显眼的看视频/听音乐按钮 → 清晰度/弹幕/选集/下载。
  Widget _buildPlayerPage(BuildContext context) {
    final ratio = _stageRatio;
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth > constraints.maxHeight &&
            constraints.maxHeight < 560;
        final stage = GestureDetector(
          behavior: HitTestBehavior.opaque,
          onLongPress: () => downloadCoverToDownloads(
            coverUrl: widget.bili.coverUrl,
            title: widget.song.title,
          ),
          child: Center(
            child: AspectRatio(
              aspectRatio: ratio,
              child: _buildStageSurface(context),
            ),
          ),
        );
        if (wide) {
          return Row(
            children: [
              Expanded(flex: 5, child: stage),
              Expanded(
                flex: 4,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.only(bottom: 18),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _buildMeta(),
                      _buildProgressSection(),
                      _buildTransport(),
                      _buildVideoSwitch(),
                      _buildActionBar(),
                    ],
                  ),
                ),
              ),
            ],
          );
        }
        return Column(
          children: [
            Expanded(child: stage),
            _buildMeta(),
            _buildProgressSection(),
            _buildTransport(),
            _buildVideoSwitch(),
            _buildActionBar(),
            const SizedBox(height: 14),
          ],
        );
      },
    );
  }

  Widget _buildCommentsPage(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 20),
      child: BilibiliCommentsView(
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
      ),
    );
  }

  double get _stageRatio {
    final video = _video;
    if (_showVideo &&
        video != null &&
        video.value.isInitialized &&
        video.value.aspectRatio > 0) {
      return video.value.aspectRatio;
    }
    return 16 / 9;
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
              parts.join('  '),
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
          ValueListenableBuilder<VideoPlayerValue>(
            valueListenable: video,
            builder: (context, v, _) {
              final ratio = v.isInitialized && v.aspectRatio > 0
                  ? v.aspectRatio
                  : 16 / 9;
              return Center(
                child: AspectRatio(
                  aspectRatio: ratio,
                  child: VideoPlayer(video),
                ),
              );
            },
          ),
          // 弹幕层保留在画面上（非按钮、不接收点击）。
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
        // 加载中遮罩：淡入淡出，仅状态提示，无按钮。
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              child: _busy
                  ? ColoredBox(
                      key: const ValueKey('bili-busy'),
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
                    )
                  : const SizedBox.shrink(key: ValueKey('bili-idle')),
            ),
          ),
        ),
        // 加载失败：只提示，重试走下方显眼的「看视频」按钮。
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
                      const SizedBox(height: 4),
                      const Text(
                        '点下方「看视频」重试',
                        style: TextStyle(
                          color: Color(0x99FFFFFF),
                          fontSize: 11,
                        ),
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

  /// 音乐模式风格的进度条，位于播放/暂停控件上方。
  Widget _buildProgressSection() {
    final video = _video;
    if (_showVideo && video != null && video.value.isInitialized) {
      final activeVideo = video;
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: ValueListenableBuilder<VideoPlayerValue>(
          valueListenable: activeVideo,
          builder: (context, v, _) {
            final buffered = v.buffered.isEmpty ? null : v.buffered.last.end;
            return _BiliMusicProgress(
              position: v.position,
              duration: v.duration,
              buffered: buffered,
              onSeek: (d) => unawaited(activeVideo.seekTo(d)),
            );
          },
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Progress(player: widget.player, bright: true),
    );
  }

  /// 音乐模式尺寸的播放控制：上一首 64 / 播放 80 / 下一首 64；
  /// 全屏按钮放在同一排右侧（只在视频模式出现）。
  Widget _buildTransport() {
    final video = _video;
    final showingVideo = _showVideo && video != null && video.value.isInitialized;

    Widget previousButton() => SizedBox.square(
          dimension: 64,
          child: IconButton(
            tooltip: '上一首',
            padding: EdgeInsets.zero,
            iconSize: 46,
            color: Colors.white,
            onPressed: _busy ? null : () => _skip(-1),
            icon: CqIcon(
              CqIconKind.prev,
              icon: Icons.skip_previous_rounded,
              size: 46,
              color: Colors.white,
            ),
          ),
        );

    Widget nextButton() => SizedBox.square(
          dimension: 64,
          child: IconButton(
            tooltip: '下一首',
            padding: EdgeInsets.zero,
            iconSize: 46,
            color: Colors.white,
            onPressed: _busy ? null : () => _skip(1),
            icon: CqIcon(
              CqIconKind.next,
              icon: Icons.skip_next_rounded,
              size: 46,
              color: Colors.white,
            ),
          ),
        );

    Widget playButton;
    if (showingVideo) {
      final activeVideo = video;
      playButton = ValueListenableBuilder<VideoPlayerValue>(
        valueListenable: activeVideo,
        builder: (context, v, _) => SizedBox.square(
          key: ValueKey('vplay-${v.isPlaying}'),
          dimension: 80,
          child: IconButton(
            tooltip: v.isPlaying ? '暂停' : '播放',
            padding: EdgeInsets.zero,
            iconSize: 64,
            color: Colors.white,
            onPressed: _toggleVideoPlay,
            icon: CqIcon(
              v.isPlaying ? CqIconKind.pause : CqIconKind.play,
              icon: v.isPlaying
                  ? Icons.pause_rounded
                  : Icons.play_arrow_rounded,
              size: 64,
              color: Colors.white,
            ),
          ),
        ),
      );
    } else {
      playButton = ListenableBuilder(
        listenable: widget.player,
        builder: (context, _) => SizedBox.square(
          key: ValueKey('mplay-${widget.player.isPlaying}'),
          dimension: 80,
          child: IconButton(
            tooltip: widget.player.isPlaying ? '暂停' : '播放',
            padding: EdgeInsets.zero,
            iconSize: 64,
            color: Colors.white,
            onPressed: widget.player.isPreparing
                ? null
                : () => unawaited(widget.player.togglePlay()),
            icon: CqIcon(
              widget.player.isPlaying ? CqIconKind.pause : CqIconKind.play,
              icon: widget.player.isPlaying
                  ? Icons.pause_rounded
                  : Icons.play_arrow_rounded,
              size: 64,
              color: Colors.white,
            ),
          ),
        ),
      );
    }

    playButton = AnimatedSwitcher(
      duration: const Duration(milliseconds: 160),
      transitionBuilder: (child, animation) =>
          FadeTransition(opacity: animation, child: child),
      child: playButton,
    );
    final fullscreenButton = showingVideo
        ? Padding(
            padding: const EdgeInsets.only(right: 12),
            child: SizedBox.square(
              dimension: 48,
              child: IconButton(
                tooltip: '全屏',
                padding: EdgeInsets.zero,
                iconSize: 27,
                color: Colors.white,
                onPressed: _openFullscreen,
                icon: const Icon(Icons.fullscreen_rounded),
              ),
            ),
          )
        : null;

    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 4),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              previousButton(),
              const SizedBox(width: 9),
              playButton,
              const SizedBox(width: 9),
              nextButton(),
            ],
          ),
          if (fullscreenButton != null)
            Align(alignment: Alignment.centerRight, child: fullscreenButton),
        ],
      ),
    );
  }

  /// 显眼的视频/音乐切换按钮：白底黑字大胶囊，第一页视觉主操作之一。
  Widget _buildVideoSwitch() {
    final showing = _showVideo && _video != null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 2, 24, 8),
      child: SizedBox(
        height: 46,
        width: double.infinity,
        child: FilledButton.icon(
          onPressed: _busy ? null : (showing ? _exitVideo : _enterVideo),
          icon: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: Colors.black,
                  ),
                )
              : Icon(
                  showing
                      ? Icons.music_note_rounded
                      : Icons.smart_display_rounded,
                  size: 20,
                ),
          label: Text(
            showing ? '听音乐' : '看视频',
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
          ),
          style: FilledButton.styleFrom(
            backgroundColor: Colors.white,
            foregroundColor: Colors.black,
            disabledBackgroundColor: Colors.white24,
            disabledForegroundColor: Colors.white70,
            elevation: 0,
            padding: const EdgeInsets.symmetric(horizontal: 18),
            shape: const StadiumBorder(),
          ),
        ),
      ),
    );
  }

  Widget _buildActionBar() {
    final danmakuValue = _danmakuLoading
        ? '加载中'
        : (_danmakuOn && _danmakuError != null && _danmaku.isEmpty
              ? '重试'
              : (_danmakuOn && _danmaku.isNotEmpty
                    ? _formatCount(_danmaku.length)
                    : (_danmakuOn ? '已开' : null)));
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: BiliActionButton(
              icon: Icons.high_quality_rounded,
              label: '清晰度',
              value: _shownQualityLabel,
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

  /// 播放界面显示的实际画质：优先用播放流返回的画质文案（如 720P），
  /// 还没起播时退回所选档位。
  String? get _shownQualityLabel {
    final actual = _actualQualityLabel;
    if (actual != null && actual.isNotEmpty) return actual.split(' ').first;
    return _qualityLabel;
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

/// 视频模式的音乐风格进度条：与音乐模式 `Progress` 同样的无圆点 Slider +
/// 时间行，只是数据源绑定 video 控制器（视频/音频切换时保持同一版式）。
class _BiliMusicProgress extends StatefulWidget {
  const _BiliMusicProgress({
    required this.position,
    required this.duration,
    required this.onSeek,
    this.buffered,
  });

  final Duration position;
  final Duration duration;
  final ValueChanged<Duration> onSeek;
  final Duration? buffered;

  @override
  State<_BiliMusicProgress> createState() => _BiliMusicProgressState();
}

class _BiliMusicProgressState extends State<_BiliMusicProgress> {
  double? _dragValue;

  @override
  Widget build(BuildContext context) {
    final max = widget.duration.inMilliseconds <= 0
        ? 1.0
        : widget.duration.inMilliseconds.toDouble();
    final value = (_dragValue ?? widget.position.inMilliseconds.toDouble())
        .clamp(0.0, max)
        .toDouble();
    final shownPosition = _dragValue != null
        ? Duration(milliseconds: _dragValue!.round())
        : widget.position;
    final textColor = Colors.white.withValues(alpha: .64);
    return Column(
      children: [
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 6,
            thumbShape: const RoundSliderThumbShape(
              enabledThumbRadius: 0,
              disabledThumbRadius: 0,
              elevation: 0,
              pressedElevation: 0,
            ),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
            activeTrackColor: Colors.white.withValues(alpha: .86),
            inactiveTrackColor: Colors.white.withValues(alpha: .25),
            thumbColor: Colors.transparent,
            disabledThumbColor: Colors.transparent,
            overlayColor: Colors.transparent,
            activeTickMarkColor: Colors.transparent,
            inactiveTickMarkColor: Colors.transparent,
          ),
          child: Slider(
            value: value,
            max: max,
            onChanged: (v) => setState(() => _dragValue = v),
            onChangeEnd: (v) async {
              final target = Duration(milliseconds: v.round());
              if (mounted) setState(() => _dragValue = null);
              widget.onSeek(target);
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            children: [
              Text(
                formatDuration(shownPosition),
                style: TextStyle(color: textColor),
              ),
              const Spacer(),
              Text(
                formatDuration(widget.duration),
                style: TextStyle(color: textColor),
              ),
            ],
          ),
        ),
      ],
    );
  }
}


/// B 站下载弹层的选中结果：视频（当前清晰度）或某个具体音频轨道。
class _BiliDownloadChoice {
  const _BiliDownloadChoice.video() : video = true, option = null;

  const _BiliDownloadChoice.audio(this.option) : video = false;

  final bool video;
  final Map<String, dynamic>? option;
}
