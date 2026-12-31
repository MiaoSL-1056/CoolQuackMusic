import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../controllers/auth_controller.dart';
import '../../controllers/player_controller.dart';
import '../../core/rust_api_client.dart';
import '../../models/music_models.dart';
import '../../services/identify_service.dart';
import '../../services/music_api.dart';
import '../form_factor.dart';
import '../widgets/mini_player.dart';
import '../widgets/song_action_sheets.dart' show toggleLikeWithFeedback;
import '../widgets/toast.dart';
import 'artist_detail_page.dart';
import 'search_song_results.dart';
import 'package:coolquack_music/ui/theme/squircle.dart';

enum _IdentifySource { mic, system }

extension on _IdentifySource {
  String get value => this == _IdentifySource.mic ? 'mic' : 'system';
}

enum _IdentifyPhase { listening, matching, done, empty, error }

class IdentifyPage extends StatefulWidget {
  const IdentifyPage({
    super.key,
    required this.player,
    this.auth,
    this.musicApi,
    this.onViewArtist,
    this.api,
    this.captureBackend,
    this.onIdentify,
  });

  final PlayerController player;

  final AuthController? auth;

  final MusicApi? musicApi;

  final void Function(Song song)? onViewArtist;

  final RustApiClient? api;

  final IdentifyCaptureBackend? captureBackend;

  final Future<List<({Song song, double confidence})>> Function(Uint8List pcm)?
  onIdentify;

  @override
  State<IdentifyPage> createState() => _IdentifyPageState();
}

class _IdentifyPageState extends State<IdentifyPage>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  static const _autoSubmitDelay = Duration(seconds: 10);

  static const _minManualSeconds = 3;

  static const _collectDurationMs = 10000;

  static const _minPcmBytes = 8000;

  late final IdentifyCaptureBackend _backend;
  late final AnimationController _pulse;
  late final AuthController _auth = widget.auth ?? _FallbackAuthController();

  _IdentifyPhase _phase = _IdentifyPhase.listening;
  _IdentifySource _source = _IdentifySource.mic;
  List<({Song song, double confidence})> _results = const [];
  var _elapsedSeconds = 0;
  var _lastPcmBytes = 0;
  Timer? _autoSubmitTimer;
  Timer? _elapsedTimer;

  Future<void>? _startFuture;

  Future<void> _captureTeardown = Future.value();

  bool get _showSourceSwitch =>
      !kIsWeb &&
      isDesktopFormFactor &&
      (Platform.isWindows || Platform.isLinux);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _backend = widget.captureBackend ?? IdentifyService.platformDefault();

    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );
    _beginListening();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _autoSubmitTimer?.cancel();
    _elapsedTimer?.cancel();
    _pulse.dispose();

    _cancelCapture();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      if (_phase == _IdentifyPhase.listening) {
        _autoSubmitTimer?.cancel();
        _elapsedTimer?.cancel();
        _cancelCapture();
      }
    } else if (state == AppLifecycleState.resumed) {
      if (mounted && _phase == _IdentifyPhase.listening) {
        _beginListening();
      }
    }
  }

  void _cancelCapture() {
    final pendingStart = _startFuture;
    _startFuture = null;
    _captureTeardown = _captureTeardown.then((_) async {
      if (pendingStart != null) {
        try {
          await pendingStart;
        } catch (_) {}
      }
      try {
        await _backend.cancel();
      } catch (_) {}
    });
  }

  void _beginListening() {
    _autoSubmitTimer?.cancel();
    _elapsedTimer?.cancel();
    _elapsedSeconds = 0;
    _autoSubmitTimer = Timer(_autoSubmitDelay, _submit);
    _elapsedTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _phase == _IdentifyPhase.listening) {
        setState(() => _elapsedSeconds++);
      }
    });
    _pulse.repeat();
    debugPrint('[IdentifyPage] 开始采集: source=${_source.value}');

    unawaited(
      _captureTeardown.then((_) async {
        if (!mounted || _phase != _IdentifyPhase.listening) return;
        final start = _backend.start(source: _source.value);
        _startFuture = start;
        try {
          await start;
        } catch (error) {
          if (mounted) _showError(error);
        }
      }),
    );
  }

  Future<void> _submit() async {
    if (_phase != _IdentifyPhase.listening) return;
    _autoSubmitTimer?.cancel();
    _elapsedTimer?.cancel();
    _pulse.stop();
    setState(() => _phase = _IdentifyPhase.matching);
    debugPrint(
      '[IdentifyPage] 提交识别: 采集时长=$_elapsedSeconds 秒, source=${_source.value}',
    );
    try {
      final pcm = await _backend.stopAndCollect(durationMs: _collectDurationMs);
      _lastPcmBytes = pcm?.length ?? 0;
      debugPrint(
        '[IdentifyPage] 采集到的 PCM 大小: $_lastPcmBytes 字节 (判定阈值: $_minPcmBytes 字节)',
      );

      if (pcm == null || pcm.isEmpty || pcm.length < _minPcmBytes) {
        debugPrint('[IdentifyPage] 采集字节数不足，直接进入空态');
        if (mounted) setState(() => _phase = _IdentifyPhase.empty);
        return;
      }
      debugPrint('[IdentifyPage] 上传 PCM 请求识别中...');
      final matches = await (widget.onIdentify ?? _defaultIdentify)(pcm);
      if (!mounted) return;
      debugPrint('[IdentifyPage] 识别成功，候选歌曲数: ${matches.length}');
      setState(() {
        if (matches.isEmpty) {
          _phase = _IdentifyPhase.empty;
        } else {
          _results = matches;
          _phase = _IdentifyPhase.done;
        }
      });
    } catch (error) {
      debugPrint('[IdentifyPage] 识别异常: $error');
      if (mounted) _showError(error);
    }
  }

  Future<List<({Song song, double confidence})>> _defaultIdentify(
    Uint8List pcm,
  ) async {
    final api = widget.api ?? await RustApiClient.getInstance();
    return IdentifyService.identify(api, pcm);
  }

  void _showError(Object error) {
    _pulse.stop();

    debugPrint('[IdentifyPage] 识别异常: $error');
    setState(() => _phase = _IdentifyPhase.error);
  }

  void _retry() {
    setState(() {
      _phase = _IdentifyPhase.listening;
      _results = const [];
    });
    _beginListening();
  }

  Future<void> _switchSource(_IdentifySource source) async {
    if (_source == source || _phase != _IdentifyPhase.listening) return;
    debugPrint('[IdentifyPage] 切换采集源: 从 ${_source.value} 切换到 ${source.value}');

    _autoSubmitTimer?.cancel();
    _elapsedTimer?.cancel();
    setState(() => _source = source);
    _cancelCapture();
    await _captureTeardown;
    if (mounted && _phase == _IdentifyPhase.listening) _beginListening();
  }

  void _playSong(Song song) {
    final queue = _results.map((m) => m.song).toList();
    unawaited(widget.player.playSongKeepingQueue(song, fallbackQueue: queue));
  }

  void _openArtist(Song song) {
    if (widget.onViewArtist != null) {
      widget.onViewArtist!(song);
      return;
    }
    if (song.source != SongSource.kugou) {
      Toast.info('其他平台歌曲暂不支持查看歌手');
      return;
    }
    final artist = song.artists.firstWhere(
      (a) => a.name.isNotEmpty,
      orElse: () => ArtistRef(id: '', name: song.artist),
    );
    if (artist.name.isEmpty) {
      Toast.info('未找到该歌手信息');
      return;
    }
    if (widget.musicApi == null) {
      Toast.info('暂无法查看歌手主页');
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ArtistDetailPage(
          api: widget.musicApi!,
          auth: _auth,
          artist: artist,
          player: widget.player,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('听歌识曲'),
        centerTitle: !isDesktopFormFactor,
        leading: IconButton(
          tooltip: '返回',
          icon: Icon(
            isDesktopFormFactor
                ? Icons.arrow_back_rounded
                : Icons.arrow_back_ios_new_rounded,
            size: 20,
          ),
          onPressed: () {
            unawaited(_backend.cancel());
            Navigator.of(context).maybePop();
          },
        ),
        actions: [
          if (_showSourceSwitch && _phase == _IdentifyPhase.listening) ...[
            IconButton(
              tooltip: '使用麦克风 (听周围声音)',
              visualDensity: VisualDensity.compact,
              icon: Icon(
                Icons.mic_rounded,
                color: _source == _IdentifySource.mic
                    ? colorScheme.primary
                    : colorScheme.onSurfaceVariant,
              ),
              onPressed: () => _switchSource(_IdentifySource.mic),
            ),
            IconButton(
              tooltip: '使用电脑声音 (系统内录)',
              visualDensity: VisualDensity.compact,
              icon: Icon(
                Icons.speaker_rounded,
                color: _source == _IdentifySource.system
                    ? colorScheme.primary
                    : colorScheme.onSurfaceVariant,
              ),
              onPressed: () => _switchSource(_IdentifySource.system),
            ),
          ],
          const SizedBox(width: 4),
        ],
      ),
      body: Stack(
        children: [
          Positioned.fill(
            child: switch (_phase) {
              _IdentifyPhase.listening => _buildListeningBody(context),
              _IdentifyPhase.matching => _buildMatchingBody(context),
              _IdentifyPhase.done => _buildResultsBody(context),
              _IdentifyPhase.empty => _buildEmptyBody(context),
              _IdentifyPhase.error => _buildErrorBody(context),
            },
          ),
          if (!isDesktopFormFactor && _phase == _IdentifyPhase.done)
            Positioned(
              left: 0,
              right: 0,
              bottom: MediaQuery.paddingOf(context).bottom + 10,
              child: MiniPlayerSlot(player: widget.player, auth: _auth),
            ),
        ],
      ),
    );
  }

  Widget _buildRipple(double phaseOffset, Color color) {
    return AnimatedBuilder(
      animation: _pulse,
      builder: (context, _) {
        final t = (_pulse.value + phaseOffset) % 1.0;
        final curveValue = Curves.easeOutCubic.transform(t);
        final scale = 0.65 + curveValue * 0.75;
        final opacity = ((1.0 - curveValue) * 0.35).clamp(0.0, 1.0);
        return Opacity(
          opacity: opacity,
          child: Transform.scale(
            scale: scale,
            child: Container(
              width: 170,
              height: 170,
              decoration: CqSquircleDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: color, width: 2.0),
                color: color.withValues(alpha: 0.08),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildListeningBody(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (_showSourceSwitch) ...[
              SegmentedButton<_IdentifySource>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: _IdentifySource.mic,
                    icon: Icon(Icons.mic_rounded),
                    label: Text('麦克风声音 (听环境音)'),
                  ),
                  ButtonSegment(
                    value: _IdentifySource.system,
                    icon: Icon(Icons.speaker_rounded),
                    label: Text('电脑声音 (系统内录)'),
                  ),
                ],
                selected: {_source},
                onSelectionChanged: (selected) {
                  if (selected.isNotEmpty) {
                    _switchSource(selected.first);
                  }
                },
              ),
              const SizedBox(height: 36),
            ],
            SizedBox(
              width: 220,
              height: 220,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  _buildRipple(0.0, colorScheme.primary),
                  _buildRipple(0.33, colorScheme.primary),
                  _buildRipple(0.66, colorScheme.primary),

                  AnimatedBuilder(
                    animation: _pulse,
                    builder: (context, child) => Transform.scale(
                      scale: 1.0 + math.sin(_pulse.value * math.pi) * 0.04,
                      child: child,
                    ),
                    child: Container(
                      width: 124,
                      height: 124,
                      decoration: CqSquircleDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            colorScheme.primary,
                            colorScheme.primary.withValues(alpha: 0.82),
                          ],
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: colorScheme.primary.withValues(
                              alpha: isDark ? 0.45 : 0.3,
                            ),
                            blurRadius: 28,
                            spreadRadius: 2,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: Center(
                        child: Icon(
                          _source == _IdentifySource.mic
                              ? Icons.graphic_eq_rounded
                              : Icons.speaker_rounded,
                          size: 54,
                          color: colorScheme.onPrimary,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 32),
            Text(
              _source == _IdentifySource.mic ? '正在识别音乐…' : '正在捕获电脑当前播放的声音…',
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w800,
                letterSpacing: -0.3,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              _elapsedSeconds < _minManualSeconds
                  ? (_source == _IdentifySource.system
                        ? '请确保电脑正在播放音乐…'
                        : '请靠近音源并保持安静…')
                  : '已聆听 $_elapsedSeconds 秒，随时可点击“立即识别”',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant.withValues(alpha: 0.85),
              ),
            ),
            const SizedBox(height: 32),
            AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              height: 48,
              child: _elapsedSeconds >= _minManualSeconds
                  ? FilledButton.icon(
                      onPressed: _submit,
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 32),
                        shape: const StadiumBorder(),
                        elevation: 2,
                      ),
                      icon: const Icon(Icons.auto_awesome_rounded, size: 20),
                      label: const Text(
                        '立即识别',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.5,
                        ),
                      ),
                    )
                  : FilledButton.tonalIcon(
                      onPressed: _submit,
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        shape: const StadiumBorder(),
                      ),
                      icon: SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          value: _elapsedSeconds / _minManualSeconds,
                          color: colorScheme.primary,
                        ),
                      ),
                      label: Text(
                        '正在聆听 ($_elapsedSeconds 秒)',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
            ),
            const SizedBox(height: 12),
            Text(
              _elapsedSeconds >= _minManualSeconds
                  ? '已录制 $_elapsedSeconds 秒音频，随时可提交'
                  : '建议录制 3 秒以上以获得更准确的匹配结果',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMatchingBody(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const CircularProgressIndicator(),
          const SizedBox(height: 16),
          Text(
            '正在识别…',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildResultsBody(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final songs = _results.map((m) => m.song).toList();
    final topConfidence = _results.isNotEmpty ? _results.first.confidence : 0.0;
    final hasHighConfidence = topConfidence >= 0.4;
    final confidencePct = (topConfidence * 100).toStringAsFixed(0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    Text(
                      '识别结果 (为你找到 ${_results.length} 首)',
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (hasHighConfidence)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2.5,
                        ),
                        decoration: CqSquircleDecoration(
                          color: colorScheme.primaryContainer,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '最佳匹配 $confidencePct%',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: colorScheme.onPrimaryContainer,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              TextButton.icon(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                ),
                onPressed: _retry,
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: const Text('重新识别', style: TextStyle(fontSize: 13)),
              ),
            ],
          ),
        ),
        Expanded(
          child: SearchSongResults(
            songs: songs,
            onPlay: _playSong,
            isLiked: (song) => _auth.isLiked(song),
            onLikeTap: (song) => toggleLikeWithFeedback(_auth, song),
            auth: _auth,
            player: widget.player,
            onViewArtist: _openArtist,
          ),
        ),
      ],
    );
  }

  Widget _buildFriendlyStatusBody(
    BuildContext context, {
    required IconData icon,
    required Color iconColor,
    required Color circleColor,
    required String title,
    required String hint,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 96,
              height: 96,
              decoration: CqSquircleDecoration(
                shape: BoxShape.circle,
                color: circleColor,
              ),
              child: Icon(icon, size: 44, color: iconColor),
            ),
            const SizedBox(height: 20),
            Text(
              title,
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Text(
              hint,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _retry,
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 28),
                shape: const StadiumBorder(),
              ),
              child: const Text('再试一次'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyBody(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isSystem = _source == _IdentifySource.system;
    final isTooShort = _lastPcmBytes < _minPcmBytes;

    final String hint;
    if (isSystem) {
      hint = isTooShort
          ? '没有听到电脑正在播放的声音\n请确认电脑正在播放音乐后再试'
          : '没有认出这首歌\n换一段更清晰的歌曲片段试试吧';
    } else {
      hint = isTooShort
          ? '周围好像没什么声音\n请靠近音源，多听几秒再试'
          : '这首歌没有听出来\n离音源近一点，避开嘈杂环境再试试';
    }

    return _buildFriendlyStatusBody(
      context,
      icon: Icons.music_off_rounded,
      iconColor: colorScheme.onSurfaceVariant,
      circleColor: colorScheme.surfaceContainerHighest.withValues(alpha: .6),
      title: '没听出这首歌',
      hint: hint,
    );
  }

  Widget _buildErrorBody(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return _buildFriendlyStatusBody(
      context,
      icon: Icons.cloud_off_rounded,
      iconColor: colorScheme.error.withValues(alpha: .85),
      circleColor: colorScheme.errorContainer.withValues(alpha: .45),
      title: '识别失败了',
      hint: '可能是网络不太顺畅\n请稍后再试一次',
    );
  }
}

class _FallbackAuthController extends ChangeNotifier implements AuthController {
  @override
  bool isLiked(Song song) => false;

  @override
  Future<void> toggleLike(Song song) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
