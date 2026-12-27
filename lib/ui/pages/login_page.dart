import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../config/app_config.dart';
import '../../controllers/auth_controller.dart';
import '../../controllers/theme_controller.dart';
import '../../core/utils/app_haptics.dart';
import '../../models/music_models.dart';
import '../../services/music_api.dart';
import '../form_factor.dart';
import '../widgets/app_dialog.dart';
import '../widgets/saved_accounts_quick_login.dart';
import '../widgets/toast.dart';
import 'package:shiyin_music/ui/theme/squircle.dart';

import '../cool/cool_sheet.dart';

/// CoolQuack 登录页配色：跟随应用当前 brightness，白天用浅色胶囊/深色字，
/// 夜间保持参考图的纯黑背景/深灰胶囊。
class _CqPalette {
  const _CqPalette({
    required this.background,
    required this.inputBackground,
    required this.topBarButton,
    required this.accent,
    required this.textPrimary,
    required this.hint,
    required this.secondaryText,
    required this.divider,
    required this.error,
    required this.skipBackground,
    required this.skipForeground,
    required this.isDark,
  });

  static const dark = _CqPalette(
    background: Color(0xFF000000),
    inputBackground: Color(0xFF1C1C1E),
    topBarButton: Color(0xFF2C2C2E),
    accent: Color(0xFF2F7DF6),
    textPrimary: Color(0xFFFFFFFF),
    hint: Color(0xFF8E8E93),
    secondaryText: Color(0xFFAEAEB2),
    divider: Color(0x29FFFFFF),
    error: Color(0xFFFF453A),
    skipBackground: Color(0xFF2C2C2E),
    skipForeground: Color(0xFFFFFFFF),
    isDark: true,
  );

  static const light = _CqPalette(
    background: Color(0xFFFFFFFF),
    inputBackground: Color(0xFFF2F2F7),
    topBarButton: Color(0xFFE5E5EA),
    accent: Color(0xFF2F7DF6),
    textPrimary: Color(0xFF1C1C1E),
    hint: Color(0xFF8E8E93),
    secondaryText: Color(0xFF6C6C70),
    divider: Color(0x1F000000),
    error: Color(0xFFFF3B30),
    skipBackground: Color(0xFFE9EFFB),
    skipForeground: Color(0xFF1C1C1E),
    isDark: false,
  );

  final Color background;
  final Color inputBackground;
  final Color topBarButton;
  final Color accent;
  final Color textPrimary;
  final Color hint;
  final Color secondaryText;
  final Color divider;
  final Color error;
  final Color skipBackground;
  final Color skipForeground;
  final bool isDark;

  static _CqPalette of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? dark : light;
}

class LoginPage extends StatefulWidget {
  const LoginPage({
    super.key,
    required this.auth,
    required this.api,
    this.isAddAccount = false,
    this.onSkipLogin,
  });

  final AuthController auth;
  final MusicApi api;

  /// 根登录页的 CQ 提供「但我并不需要」跳过登录入口；为 null 时不显示。
  /// MD3 登录页忽略该回调。
  final VoidCallback? onSkipLogin;

  /// 「添加账号」模式：本页由账号切换面板 push 出来（当前账号仍在线）。
  ///
  /// 该模式下：页面提供关闭入口；登录成功后（活动 userId 变化）自动 pop 回
  /// 上一页，由上一页继续后续交互（切换面板已关闭，用户直接看到新账号）。
  final bool isAddAccount;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> with WidgetsBindingObserver {
  final _mobileController = TextEditingController();
  final _codeController = TextEditingController();
  final _mobileFocus = FocusNode();
  final _codeFocus = FocusNode();
  final _mobilePattern = RegExp(r'^\d{11}$');

  Timer? _codeTimer;
  String? _localError;
  int _codeSeconds = 0;

  var _tabIndex = 0;
  QrCodeInfo? _qrCode;
  String _qrStatusText = '';
  bool _qrLoading = false;
  bool _qrExpired = false;
  Timer? _qrPollTimer;
  // 上一次轮询请求尚未返回时跳过本次 tick，避免弱网下请求堆积
  bool _qrPollInFlight = false;
  // 已扫码等待手机确认：期间不自动轮换二维码（换了 key 会使待确认的
  // 扫码作废，用户需要重扫）
  bool _qrScanned = false;
  // 二维码自动轮换：固定 30 秒换一张新码（未扫码时）。换码瞬间才有
  // 加载过渡（“闪”），平时轮询状态不再触发任何重建闪烁。
  Timer? _qrRotateTimer;
  static const _qrRotateInterval = Duration(seconds: 30);

  /// 进入本页时的活动账号 id（仅添加账号模式使用）。
  String? _userIdAtEntry;

  /// 自动 pop 只做一次：登录成功后控制器可能连发多次 notify。
  bool _popAfterAddDone = false;

  /// 同账号重登的成功反馈只给一次（控制器会连发 notify）。
  bool _sameAccountToastShown = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.isAddAccount) {
      // 记录进入时的活动 userId：之后它发生变化即代表新账号登录被采纳。
      // 用 userId 而不是 session 对象身份——refreshSession 等也会替换对象。
      _userIdAtEntry = widget.auth.session?.userId;
      widget.auth.addListener(_onAuthChangedForPop);
    }
  }

  /// 添加账号模式：新账号登录被采纳后自动返回。
  void _onAuthChangedForPop() {
    if (!widget.isAddAccount || !mounted || _popAfterAddDone) return;
    final current = widget.auth.session;
    if (current == null || !current.isValid) return;
    final currentId = current.userId;
    if (currentId == null || currentId.isEmpty) return;
    // 同账号重登不自动退：用户可能只是想刷新凭据，可手动关闭本页。
    // 但要给一次成功反馈，否则点了登录像是没反应。
    if (currentId == _userIdAtEntry) {
      if (!_sameAccountToastShown) {
        _sameAccountToastShown = true;
        Toast.success('账号信息已更新');
      }
      return;
    }
    _popAfterAddDone = true;
    Toast.success('已添加账号');
    // 只在栈顶是自己时才 pop：否则会关掉压在上面的错误弹窗/账号选择弹层，
    // 而本页再也不会自动返回（_popAfterAddDone 已置位）。
    if (ModalRoute.of(context)?.isCurrent ?? true) {
      Navigator.of(context).pop(true);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    // 验证码输入框持有焦点时切屏，回来后 IME 连接可能处于半开状态导致
    // 输入卡死：先失焦、下一帧重新聚焦，强制重建输入连接。
    if (state == AppLifecycleState.resumed && _codeFocus.hasFocus) {
      _codeFocus.unfocus();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _codeFocus.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (widget.isAddAccount) {
      widget.auth.removeListener(_onAuthChangedForPop);
    }
    _codeTimer?.cancel();
    _qrPollTimer?.cancel();
    _qrRotateTimer?.cancel();
    _mobileController.dispose();
    _codeController.dispose();
    _mobileFocus.dispose();
    _codeFocus.dispose();
    super.dispose();
  }

  Future<void> _showErrorDialog(String message) async {
    if (!mounted || message.trim().isEmpty) return;
    // 关闭守卫：退出动画期间再点「确定」会把登录页路由顺带 pop 掉；
    // 在 builder 外持有，防路由重建（键盘 inset 变化）时被重置。
    var resolved = false;
    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierColor: AppDialogStyle.barrierColor(),
      builder: (dialogContext) {
        final colorScheme = Theme.of(dialogContext).colorScheme;
        final isDark = Theme.of(dialogContext).brightness == Brightness.dark;
        void close() {
          if (resolved) return;
          resolved = true;
          Navigator.of(dialogContext).pop();
        }

        final cancelBg = isDark
            ? colorScheme.surfaceContainerHighest
            : const Color(0xFFF4F5F7);
        final cancelFg = isDark
            ? colorScheme.onSurface
            : const Color(0xFF1A1D24);
        // 与确认类弹窗同一套壳（18 圆角 + 双药丸），错误详情框保留可选中
        // 复制；「复制错误信息」不关弹窗（可复制后继续查看），「确定」关闭。
        return AppDialogShell(
          maxWidth: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.error_outline_rounded,
                color: colorScheme.error,
                size: 38,
              ),
              const SizedBox(height: 10),
              const AppDialogTitle('登录失败'),
              const SizedBox(height: 8),
              Text(
                '登录或服务请求失败，详细错误信息如下：',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              Container(
                width: double.maxFinite,
                constraints: const BoxConstraints(maxHeight: 220),
                padding: const EdgeInsets.all(12),
                decoration: CqSquircleDecoration(
                  color: colorScheme.errorContainer.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: colorScheme.error.withValues(alpha: 0.3),
                  ),
                ),
                child: SingleChildScrollView(
                  child: SelectableText(
                    message,
                    style: TextStyle(
                      fontSize: 13,
                      fontFamily: 'monospace',
                      color: colorScheme.onSurface,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 22),
              Row(
                children: [
                  Expanded(
                    child: AppPillButton(
                      label: '复制错误信息',
                      foreground: cancelFg,
                      background: cancelBg,
                      onTap: () {
                        Clipboard.setData(ClipboardData(text: message));
                        Toast.success('已复制错误信息到剪贴板');
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: AppPillButton(
                      label: '确定',
                      foreground: colorScheme.onPrimary,
                      gradient: AppDialogStyle.confirmGradient(colorScheme),
                      onTap: close,
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _sendCode() async {
    if (_codeSeconds > 0) return;

    final mobile = _mobileController.text.replaceAll(RegExp(r'\D'), '');
    if (!_mobilePattern.hasMatch(mobile)) {
      setState(() => _localError = '请输入正确的手机号');
      _mobileFocus.requestFocus();
      return;
    }

    setState(() => _localError = null);
    await widget.auth.sendCode(mobile);
    if (!mounted) return;

    if (widget.auth.errorMessage == null || widget.auth.errorMessage!.isEmpty) {
      _startCodeCountdown();
      _codeFocus.requestFocus();
    }
  }

  void _startCodeCountdown() {
    _codeTimer?.cancel();
    setState(() => _codeSeconds = 60);
    _codeTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }

      if (_codeSeconds <= 1) {
        timer.cancel();
        setState(() => _codeSeconds = 0);
        return;
      }

      setState(() => _codeSeconds--);
    });
  }

  Future<void> _login() async {
    final mobile = _mobileController.text.replaceAll(RegExp(r'\D'), '');
    final code = _codeController.text.replaceAll(RegExp(r'\D'), '');
    if (!_mobilePattern.hasMatch(mobile)) {
      setState(() => _localError = '请输入正确的手机号');
      _mobileFocus.requestFocus();
      return;
    }
    if (code.isEmpty) {
      setState(() => _localError = '请输入验证码');
      _codeFocus.requestFocus();
      return;
    }

    setState(() => _localError = null);
    final result = await widget.auth.login(mobile, code);
    if (!mounted) return;

    if (widget.auth.errorMessage != null &&
        widget.auth.errorMessage!.isNotEmpty) {
      return;
    }

    if (result?.requiresUserSelection == true) {
      await _showAccountSelection(
        result!.accounts,
        mobile,
        code,
        result.message,
      );
    }
  }

  Future<void> _showAccountSelection(
    List<MobileLoginAccount> accounts,
    String mobile,
    String code,
    String? message,
  ) async {
    if (accounts.isEmpty) {
      return;
    }

    final selected = await showCoolBottomSheet<MobileLoginAccount>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) =>
          _AccountSelectionSheet(accounts: accounts, message: message),
    );
    if (!mounted || selected == null) {
      return;
    }
    // 选定账号后的二次登录失败（验证码过期 / 账号不可用等）必须给出反馈，
    // 否则弹层关闭后用户看不到任何结果。对齐上游行为。
    try {
      final result = await widget.auth.login(
        mobile,
        code,
        userId: selected.userId,
      );
      if (!mounted) return;
      final error = widget.auth.errorMessage;
      if (error != null && error.isNotEmpty) {
        _showErrorDialog(error);
        return;
      }
      if (result?.requiresUserSelection == true) {
        // 选了账号仍要求再选：本次验证码多半已失效 / 所选账号不可用。
        // 不能静默返回，否则用户没有任何反馈。
        _showErrorDialog('账号选择未生效，请重新获取验证码后再试');
      }
    } catch (e) {
      if (!mounted) return;
      _showErrorDialog(e.toString());
    }
  }

  Future<void> _loadQrCode() async {
    _qrPollTimer?.cancel();
    _qrRotateTimer?.cancel();
    setState(() {
      _qrCode = null;
      _qrStatusText = '获取二维码中...';
      _qrLoading = true;
      _qrExpired = false;
    });
    try {
      final qr = await widget.api.getQrCode();
      if (!mounted) return;
      _qrScanned = false;
      setState(() {
        _qrCode = qr;
        _qrLoading = false;
        _qrStatusText = '请使用酷狗音乐App扫码';
      });
      _startQrPolling(qr.key);
      _startQrRotateTimer();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _qrLoading = false;
        _qrStatusText = '获取二维码失败，点击重试';
        _qrExpired = true;
      });
      _showErrorDialog('获取二维码失败：$e');
    }
  }

  /// 30 秒自动换码：到期时未扫码则拉新码（连同轮询一起重启）；已扫码
  /// 等待确认 / 已过期（等用户手动点刷新）则跳过。
  void _startQrRotateTimer() {
    _qrRotateTimer?.cancel();
    _qrRotateTimer = Timer(_qrRotateInterval, () {
      if (!mounted || _tabIndex != 1 || _qrScanned || _qrExpired) return;
      _loadQrCode();
    });
  }

  void _startQrPolling(String key) {
    _qrPollTimer?.cancel();
    _qrPollTimer = Timer.periodic(const Duration(seconds: 2), (_) async {
      // 上一次检查还在进行中，跳过本次 tick
      if (_qrPollInFlight) return;
      _qrPollInFlight = true;
      try {
        final result = await widget.api.checkQrStatus(key);
        if (!mounted) return;
        if (result.isSuccess) {
          _qrPollTimer?.cancel();
          final session = LoginSession(
            userId: result.userId ?? '',
            token: result.token ?? '',
            nickname: result.nickname,
            avatarUrl: result.avatar,
          );
          await widget.auth.loginWithSession(session);
          if (!mounted) return;
          if (widget.auth.errorMessage != null &&
              widget.auth.errorMessage!.isNotEmpty) {
            _showErrorDialog(widget.auth.errorMessage!);
          }
          return;
        }
        // 换码竞态：请求在途时 30s 自动换码拉了新码，旧 key 的响应属于
        // 已作废的码——过期态会误杀新码的轮询与自动换码（新码被标成
        // 已过期），等待确认态会永久禁用新码的自动换码，直接丢弃。
        // 成功态在上：旧码上真实完成的扫码登录不作废。
        if (_qrCode?.key != key) return;
        if (result.isExpired) {
          _qrPollTimer?.cancel();
          _qrRotateTimer?.cancel();
          setState(() {
            _qrStatusText = '二维码已过期，点击刷新';
            _qrExpired = true;
          });
          return;
        }
        if (result.isWaitingForConfirm) {
          // 已扫码：停止 30 秒自动换码，避免作废用户待确认的扫码。
          _qrScanned = true;
        }
        // 文案没变化就不 setState：避免每 2 秒无谓重建整页（旧实现里
        // 这正是二维码持续闪烁的触发源之一）。
        final text = result.isWaitingForConfirm
            ? '扫码成功，请在手机上确认'
            : '请使用酷狗音乐App扫码';
        if (_qrStatusText != text) {
          setState(() => _qrStatusText = text);
        }
      } catch (_) {
        if (!mounted) return;
      } finally {
        _qrPollInFlight = false;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    // CQ：紧凑手机登录页——无 Logo/大卡片，配色跟随应用当前 brightness。
    // 根页不留 top bar；仅添加账号模式在左上角显示关闭按钮。
    if (ThemeController.instance.isCoolQuack) {
      return _buildCoolQuackPage(context);
    }

    // —— Material 3 登录页 ——
    //
    // 旧实现：全屏渐变 + 自绘装饰画 + 顶部左对齐标题堆叠。
    // 新实现按 M3「single-pane / compact 的 main-content 布局」重建：
    // 顶部大标题区（display/headline 档）+ 居中最大 480dp 的表单卡片 +
    // 分段选择（M3 SegmentedButton）切换登录方式，背景只用
    // surfaceContainer 色阶（无渐变、无装饰画）。
    final scheme = colorScheme;
    return Scaffold(
      resizeToAvoidBottomInset: true,
      backgroundColor: scheme.surface,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 840;
            final form = _buildLoginForm(context, scheme);
            return Center(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  24,
                  isDesktopFormFactor ? 56 : 24,
                  24,
                  24 + MediaQuery.viewInsetsOf(context).bottom,
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    // compact 占满；medium/expanded 限宽 480（M3 表单推荐值）。
                    maxWidth: wide ? 480 : double.infinity,
                    minHeight: math.max(0, constraints.maxHeight - 200),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (wide) const SizedBox(height: 40),
                      _LoginHeader(colorScheme: scheme),
                      const SizedBox(height: 32),
                      form,
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  /// CoolQuack 登录页：居中标题、胶囊输入、通栏蓝色按钮。
  ///
  /// 配色跟随应用当前 brightness（白天浅色、夜间深色），保持参考图的紧凑
  /// 布局；不渲染 Logo、大卡片和副标题。
  Widget _buildCoolQuackPage(BuildContext context) {
    return Theme(
      data: _cqTheme(context),
      child: Builder(
        builder: (context) {
          final palette = _CqPalette.of(context);
          final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: SystemUiOverlayStyle(
              statusBarColor: Colors.transparent,
              statusBarIconBrightness: palette.isDark
                  ? Brightness.light
                  : Brightness.dark,
              statusBarBrightness: palette.isDark
                  ? Brightness.dark
                  : Brightness.light,
              systemNavigationBarColor: palette.background,
              systemNavigationBarIconBrightness: palette.isDark
                  ? Brightness.light
                  : Brightness.dark,
              systemNavigationBarDividerColor: Colors.transparent,
            ),
            child: Scaffold(
              backgroundColor: palette.background,
              resizeToAvoidBottomInset: true,
              body: SafeArea(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    return SingleChildScrollView(
                      padding: EdgeInsets.fromLTRB(
                        20,
                        8,
                        20,
                        24 + bottomInset,
                      ),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: math.max(0, constraints.maxHeight - 32),
                        ),
                        child: Align(
                          alignment: Alignment.topCenter,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 440),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _buildCqTopBar(),
                                const SizedBox(height: 28),
                                Text(
                                  _tabIndex == 0 ? '验证码登录' : '扫码登录',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: palette.textPrimary,
                                    fontSize: 28,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: .2,
                                    height: 1.2,
                                  ),
                                ),
                                const SizedBox(height: 38),
                                AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 220),
                                  switchInCurve: Curves.easeOutCubic,
                                  switchOutCurve: Curves.easeInCubic,
                                  child: _tabIndex == 0
                                      ? _buildCqSmsForm()
                                      : _QrLoginForm(
                                          key: const ValueKey('cq-qr'),
                                          qrCode: _qrCode,
                                          isLoading: _qrLoading,
                                          statusText: _qrStatusText,
                                          isExpired: _qrExpired,
                                          onRefresh: _handleCqRefreshQr,
                                        ),
                                ),
                                const SizedBox(height: 8),
                                if (!widget.isAddAccount &&
                                    widget.onSkipLogin != null) ...[
                                  _CqSkipButton(onTap: _handleCqSkipLogin),
                                  const SizedBox(height: 4),
                                ],
                                _CqModeSwitchButton(
                                  label: _tabIndex == 0 ? '扫码登录' : '手机号登录',
                                  onTap: _handleCqModeToggle,
                                ),
                                // 已保存账号是原先登录页的能力，保留在轻量切换
                                // 按钮下方；没有已保存账号时整块不渲染。
                                if (!widget.isAddAccount)
                                  SavedAccountsQuickLogin(auth: widget.auth),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildCqTopBar() {
    final palette = _CqPalette.of(context);
    final isAddAccount = widget.isAddAccount;
    return Row(
      children: [
        IconButton(
          tooltip: isAddAccount ? '关闭' : '返回',
          onPressed: isAddAccount ? _handleCqClose : _handleCqBack,
          style: IconButton.styleFrom(
            backgroundColor: palette.topBarButton,
            foregroundColor: palette.textPrimary,
            fixedSize: const Size(44, 44),
            minimumSize: const Size(44, 44),
            padding: EdgeInsets.zero,
            shape: const CircleBorder(),
          ),
          icon: Icon(
            isAddAccount
                ? Icons.close_rounded
                : Icons.arrow_back_ios_new_rounded,
            size: isAddAccount ? 20 : 18,
          ),
        ),
        const Spacer(),
        TextButton(
          onPressed: _handleCqHelp,
          style: TextButton.styleFrom(
            foregroundColor: palette.textPrimary,
            minimumSize: const Size(44, 44),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            textStyle: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
          child: const Text('帮助'),
        ),
      ],
    );
  }

  Widget _buildCqSmsForm() {
    final auth = widget.auth;
    final isBusy = auth.isLoading;
    final canSendCode = !isBusy && _codeSeconds == 0;
    final errorText = _localError ?? auth.errorMessage;
    final palette = _CqPalette.of(context);

    return Column(
      key: const ValueKey('cq-sms'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        _CqInputPill(
          key: const ValueKey('cq-mobile-pill'),
          controller: _mobileController,
          focusNode: _mobileFocus,
          hintText: '手机号',
          prefixText: '+86',
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.next,
          enabled: !isBusy,
          maxLength: 11,
          onSubmitted: (_) => _codeFocus.requestFocus(),
        ),
        const SizedBox(height: 14),
        _CqInputPill(
          key: const ValueKey('cq-code-pill'),
          controller: _codeController,
          focusNode: _codeFocus,
          hintText: '验证码',
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.done,
          enabled: !isBusy,
          maxLength: 8,
          onSubmitted: (_) => _handleCqLogin(),
          trailing: _CqSendCodeButton(
            enabled: canSendCode,
            label: _codeSeconds > 0 ? '${_codeSeconds}s' : '发送验证码',
            onTap: _handleCqSendCode,
          ),
        ),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 160),
          child: errorText == null
              ? const SizedBox.shrink()
              : Padding(
                  key: ValueKey(errorText),
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    errorText,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: palette.error,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
        ),
        const SizedBox(height: 22),
        _CqPrimaryButton(isLoading: isBusy, onTap: _handleCqLogin),
      ],
    );
  }

  void _handleCqClose() {
    AppHaptics.click(HapticCategory.navigation);
    Navigator.of(context).maybePop();
  }

  void _handleCqBack() {
    AppHaptics.click(HapticCategory.navigation);
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
    } else {
      // 根登录页没有上一页：返回键与系统返回一致，退出应用。
      SystemNavigator.pop();
    }
  }

  void _handleCqHelp() {
    AppHaptics.click(HapticCategory.navigation);
    _showCqHelp();
  }

  Future<void> _showCqHelp() async {
    if (!mounted) return;
    final palette = _CqPalette.of(context);
    final theme = _cqTheme(context);
    await showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: .65),
      builder: (dialogContext) {
        return Theme(
          data: theme,
          child: AppDialogShell(
            maxWidth: 360,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(dialogContext).height * .68,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.help_outline_rounded,
                      color: palette.accent,
                      size: 34,
                    ),
                    const SizedBox(height: 10),
                    const AppDialogTitle('登录帮助'),
                    const SizedBox(height: 16),
                    const _CqHelpSection(
                      title: '如何获取验证码',
                      text:
                          '输入手机号后点「发送验证码」，酷狗会向该号码发送短信验证码；'
                          '倒计时结束后可以重新发送。验证码填好后点「登录」。',
                    ),
                    const SizedBox(height: 14),
                    const _CqHelpSection(
                      title: '扫码登录',
                      text:
                          '点登录按钮下方的「扫码登录」，再用酷狗音乐 App 扫描二维码，'
                          '并在手机上确认即可登录。',
                    ),
                    const SizedBox(height: 14),
                    const _CqHelpSection(
                      title: '收不到验证码？',
                      text:
                          '请检查手机号是否正确、信号是否正常，稍等后重试；'
                          '也可以改用扫码登录。',
                    ),
                    const SizedBox(height: 22),
                    SizedBox(
                      width: double.infinity,
                      child: AppPillButton(
                        label: '知道了',
                        foreground: Colors.white,
                        background: palette.accent,
                        onTap: () {
                          AppHaptics.click(HapticCategory.control);
                          Navigator.of(dialogContext).pop();
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  void _handleCqSkipLogin() {
    final callback = widget.onSkipLogin;
    if (callback == null) return;
    AppHaptics.click(HapticCategory.control);
    callback();
  }

  void _handleCqModeToggle() {
    AppHaptics.click(HapticCategory.navigation);
    final next = _tabIndex == 0 ? 1 : 0;
    setState(() => _tabIndex = next);
    if (next == 1) {
      _loadQrCode();
    } else {
      _qrPollTimer?.cancel();
      _qrRotateTimer?.cancel();
    }
  }

  void _handleCqSendCode() {
    if (widget.auth.isLoading || _codeSeconds > 0) return;
    AppHaptics.click(HapticCategory.control);
    _sendCode();
  }

  void _handleCqLogin() {
    if (widget.auth.isLoading) return;
    AppHaptics.click(HapticCategory.control);
    _login();
  }

  void _handleCqRefreshQr() {
    AppHaptics.click(HapticCategory.control);
    _loadQrCode();
  }

  /// 表单区：已保存账号 → 登录方式分段选择 → 对应表单。
  Widget _buildLoginForm(BuildContext context, ColorScheme scheme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.isAddAccount)
          Align(
            alignment: Alignment.centerRight,
            child: IconButton(
              tooltip: '关闭',
              onPressed: () => Navigator.of(context).maybePop(),
              icon: const Icon(Icons.close_rounded),
            ),
          ),
        if (!widget.isAddAccount) SavedAccountsQuickLogin(auth: widget.auth),
        const SizedBox(height: 20),
        SegmentedButton<int>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(
              value: 0,
              icon: Icon(Icons.sms_outlined),
              label: Text('手机号登录'),
            ),
            ButtonSegment(
              value: 1,
              icon: Icon(Icons.qr_code_2),
              label: Text('扫码登录'),
            ),
          ],
          selected: {_tabIndex},
          onSelectionChanged: (values) {
            final i = values.first;
            setState(() => _tabIndex = i);
            if (i == 1) {
              _loadQrCode();
            } else {
              _qrPollTimer?.cancel();
              _qrRotateTimer?.cancel();
            }
          },
        ),
        const SizedBox(height: 20),
        // 表单区：MD3 使用 outlined card。
        Builder(
          builder: (context) {
            final formChild = AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              child: _tabIndex == 0
                  ? _LoginForm(
                      key: const ValueKey('sms'),
                      auth: widget.auth,
                      codeController: _codeController,
                      codeFocus: _codeFocus,
                      codeSeconds: _codeSeconds,
                      errorText: _localError ?? widget.auth.errorMessage,
                      mobileController: _mobileController,
                      mobileFocus: _mobileFocus,
                      onLogin: _login,
                      onSendCode: _sendCode,
                    )
                  : _QrLoginForm(
                      key: const ValueKey('qr'),
                      qrCode: _qrCode,
                      isLoading: _qrLoading,
                      statusText: _qrStatusText,
                      isExpired: _qrExpired,
                      onRefresh: _loadQrCode,
                    ),
            );
            return Card(
              color: scheme.surfaceContainerLow,
              shape: const RoundedSuperellipseBorder(
                borderRadius: BorderRadius.all(Radius.circular(16)),
                side: BorderSide.none,
              ),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: formChild,
              ),
            );
          },
        ),
      ],
    );
  }
}

/// CQ 局部主题：跟随应用当前 brightness，只包住登录页自身，不污染 MD3 页面。
ThemeData _cqTheme(BuildContext context) {
  final base = Theme.of(context);
  final palette = _CqPalette.of(context);
  final scheme =
      ColorScheme.fromSeed(
        seedColor: palette.accent,
        brightness: palette.isDark ? Brightness.dark : Brightness.light,
      ).copyWith(
        primary: palette.accent,
        onPrimary: Colors.white,
        surface: palette.background,
        onSurface: palette.textPrimary,
        onSurfaceVariant: palette.secondaryText,
        surfaceContainerLow: palette.inputBackground,
        surfaceContainer: palette.inputBackground,
        surfaceContainerHigh: palette.topBarButton,
        surfaceContainerHighest: palette.topBarButton,
        outlineVariant: palette.divider,
        error: palette.error,
      );
  return base.copyWith(
    brightness: palette.isDark ? Brightness.dark : Brightness.light,
    colorScheme: scheme,
    scaffoldBackgroundColor: palette.background,
    canvasColor: palette.background,
    textTheme: base.textTheme.apply(
      bodyColor: palette.textPrimary,
      displayColor: palette.textPrimary,
    ),
  );
}

/// CQ 大号圆角输入胶囊；[prefixText] 用于左侧「+86」，[trailing] 用于
/// 验证码输入框内的发送验证码按钮（其前面会加一条竖线分隔）。
class _CqInputPill extends StatelessWidget {
  const _CqInputPill({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.hintText,
    required this.keyboardType,
    required this.textInputAction,
    required this.enabled,
    required this.maxLength,
    required this.onSubmitted,
    this.prefixText,
    this.trailing,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final String hintText;
  final TextInputType keyboardType;
  final TextInputAction textInputAction;
  final bool enabled;
  final int maxLength;
  final ValueChanged<String> onSubmitted;
  final String? prefixText;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final palette = _CqPalette.of(context);
    return AnimatedBuilder(
      animation: focusNode,
      builder: (context, _) {
        final focused = focusNode.hasFocus;
        final field = Row(
          children: [
            if (prefixText != null)
              Padding(
                padding: const EdgeInsets.only(left: 20, right: 12),
                child: Text(
                  prefixText!,
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(
                  left: prefixText == null ? 20 : 0,
                  right: trailing == null ? 20 : 4,
                ),
                child: TextField(
                  controller: controller,
                  focusNode: focusNode,
                  enabled: enabled,
                  keyboardType: keyboardType,
                  textInputAction: textInputAction,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(maxLength),
                  ],
                  cursorColor: palette.accent,
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                  decoration: InputDecoration(
                    filled: false,
                    fillColor: Colors.transparent,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    disabledBorder: InputBorder.none,
                    errorBorder: InputBorder.none,
                    focusedErrorBorder: InputBorder.none,
                    isDense: true,
                    contentPadding: EdgeInsets.zero,
                    hintText: hintText,
                    hintStyle: TextStyle(
                      color: palette.hint,
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  onSubmitted: onSubmitted,
                ),
              ),
            ),
            if (trailing != null)
              Container(
                width: 1,
                height: 22,
                color: palette.divider,
              ),
          ],
        );
        return AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          height: 60,
          decoration: ShapeDecoration(
            color: palette.inputBackground,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(30),
              side: BorderSide(
                color: focused ? palette.accent : Colors.transparent,
                width: 1.2,
              ),
            ),
          ),
          child: Row(
            children: [
              // 整个左侧（含 +86 前缀与左侧留白）都可点聚焦；发送验证码
              // 位于 trailing 内、不在这个手势区域，避免点击它时抢焦点。
              // 整个左侧（含 +86 前缀与左侧留白）都可点聚焦；用原始
              // Listener 而不是 GestureDetector，避免和 TextField 的 tap
              // 竞争手势；发送验证码在 trailing 内，不会触发这里。
              Expanded(
                child: Listener(
                  behavior: HitTestBehavior.translucent,
                  onPointerDown: enabled
                      ? (_) => focusNode.requestFocus()
                      : null,
                  child: SizedBox(height: 60, child: field),
                ),
              ),
              ?trailing,
            ],
          ),
        );
      },
    );
  }
}

class _CqSendCodeButton extends StatelessWidget {
  const _CqSendCodeButton({
    required this.enabled,
    required this.label,
    required this.onTap,
  });

  final bool enabled;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = _CqPalette.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: enabled ? onTap : null,
      child: SizedBox(
        height: 60,
        child: Padding(
          padding: const EdgeInsets.only(left: 14, right: 20),
          child: Center(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: enabled ? palette.accent : palette.hint,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CqPrimaryButton extends StatelessWidget {
  const _CqPrimaryButton({required this.isLoading, required this.onTap});

  final bool isLoading;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = _CqPalette.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: isLoading ? null : onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        height: 56,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: isLoading
              ? palette.accent.withValues(alpha: .6)
              : palette.accent,
          borderRadius: BorderRadius.circular(28),
        ),
        child: isLoading
            ? const SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2.2,
                  color: Colors.white,
                ),
              )
            : const Text(
                '登录',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1,
                ),
              ),
      ),
    );
  }
}

/// 轻量文字按钮：在极简页面里切换「扫码登录 / 手机号登录」。
class _CqModeSwitchButton extends StatelessWidget {
  const _CqModeSwitchButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = _CqPalette.of(context);
    return Center(
      child: TextButton(
        onPressed: onTap,
        style: TextButton.styleFrom(
          foregroundColor: palette.secondaryText,
          minimumSize: const Size(44, 44),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
        child: Text(label),
      ),
    );
  }
}


class _CqHelpSection extends StatelessWidget {
  const _CqHelpSection({required this.title, required this.text});

  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final palette = _CqPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            color: palette.textPrimary,
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          text,
          style: TextStyle(
            color: palette.secondaryText,
            fontSize: 13,
            height: 1.55,
          ),
        ),
      ],
    );
  }
}

/// 根登录页的跳过入口：全宽圆角，字号和对比度足够，但不与主登录按钮争抢。
class _CqSkipButton extends StatelessWidget {
  const _CqSkipButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = _CqPalette.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        height: 52,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: palette.skipBackground,
          borderRadius: BorderRadius.circular(26),
        ),
        child: Text(
          '但我并不需要',
          style: TextStyle(
            color: palette.skipForeground,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _LoginHeader extends StatelessWidget {
  const _LoginHeader({required this.colorScheme});

  final ColorScheme colorScheme;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          AppConfig.appName,
          style: textTheme.headlineMedium?.copyWith(
            color: colorScheme.onSurface,
            fontWeight: FontWeight.w900,
            height: 1.08,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          '请先登录后继续使用',
          style: textTheme.bodyLarge?.copyWith(
            color: colorScheme.onSurfaceVariant,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _LoginForm extends StatelessWidget {
  const _LoginForm({
    super.key,
    required this.auth,
    required this.codeController,
    required this.codeFocus,
    required this.codeSeconds,
    required this.errorText,
    required this.mobileController,
    required this.mobileFocus,
    required this.onLogin,
    required this.onSendCode,
  });

  final AuthController auth;
  final TextEditingController codeController;
  final FocusNode codeFocus;
  final int codeSeconds;
  final String? errorText;
  final TextEditingController mobileController;
  final FocusNode mobileFocus;
  final VoidCallback onLogin;
  final VoidCallback onSendCode;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final isBusy = auth.isLoading;
    final canSendCode = !isBusy && codeSeconds == 0;
    final cool = ThemeController.instance.isCoolQuack;

    return Container(
      decoration: cool
          ? null
          : CqSquircleDecoration(
              color: colorScheme.surface.withValues(alpha: .92),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: colorScheme.outlineVariant),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: .06),
                  blurRadius: 24,
                  offset: const Offset(0, 14),
                ),
              ],
            ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(18, cool ? 6 : 20, 18, cool ? 6 : 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!cool) ...[
              Text(
                '手机号登录',
                style: textTheme.titleLarge?.copyWith(
                  color: colorScheme.onSurface,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 18),
            ],
            _LoginTextField(
              controller: mobileController,
              focusNode: mobileFocus,
              icon: Icons.phone_iphone_rounded,
              hintText: '手机号',
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.next,
              enabled: !isBusy,
              maxLength: 11,
              onSubmitted: (_) => codeFocus.requestFocus(),
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _LoginTextField(
                    controller: codeController,
                    focusNode: codeFocus,
                    icon: Icons.password_rounded,
                    hintText: '验证码',
                    keyboardType: TextInputType.number,
                    textInputAction: TextInputAction.done,
                    enabled: !isBusy,
                    maxLength: 8,
                    onSubmitted: (_) => onLogin(),
                  ),
                ),
                const SizedBox(width: 10),
                _CodeButton(
                  enabled: canSendCode,
                  label: codeSeconds > 0 ? '${codeSeconds}s' : '获取验证码',
                  onTap: onSendCode,
                ),
              ],
            ),
            const SizedBox(height: 18),
            _PrimaryLoginButton(isLoading: isBusy, onTap: onLogin),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              child: errorText == null
                  ? const SizedBox.shrink()
                  : Padding(
                      key: ValueKey(errorText),
                      padding: const EdgeInsets.only(top: 14),
                      child: Text(
                        errorText!,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodySmall?.copyWith(
                          color: colorScheme.error,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AccountSelectionSheet extends StatelessWidget {
  const _AccountSelectionSheet({required this.accounts, this.message});

  final List<MobileLoginAccount> accounts;
  final String? message;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '选择登录账号',
              style: textTheme.titleLarge?.copyWith(
                color: colorScheme.onSurface,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              message ?? '该手机号绑定了多个账号，请选择要登录的账号',
              style: textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 16),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: accounts.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  final account = accounts[index];
                  return _AccountOptionTile(account: account);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AccountOptionTile extends StatelessWidget {
  const _AccountOptionTile({required this.account});

  final MobileLoginAccount account;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Material(
      color: colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => Navigator.of(context).pop(account),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              CircleAvatar(
                radius: 24,
                backgroundColor: colorScheme.primary.withValues(alpha: .12),
                backgroundImage: account.avatarUrl != null
                    ? ResizeImage(
                        NetworkImage(account.avatarUrl!),
                        width: 96,
                        height: 96,
                      )
                    : null,
                child: account.avatarUrl == null
                    ? Text(
                        account.displayName.substring(0, 1),
                        style: TextStyle(
                          color: colorScheme.primary,
                          fontWeight: FontWeight.w900,
                        ),
                      )
                    : null,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      account.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.titleMedium?.copyWith(
                        color: colorScheme.onSurface,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (account.subtitle != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        account.subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                    const SizedBox(height: 4),
                    Text(
                      'UID ${account.userId}',
                      style: textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Icon(
                Icons.arrow_forward_ios_rounded,
                size: 16,
                color: colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LoginTextField extends StatelessWidget {
  const _LoginTextField({
    required this.controller,
    required this.focusNode,
    required this.icon,
    required this.hintText,
    required this.keyboardType,
    required this.textInputAction,
    required this.enabled,
    required this.maxLength,
    required this.onSubmitted,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final IconData icon;
  final String hintText;
  final TextInputType keyboardType;
  final TextInputAction textInputAction;
  final bool enabled;
  final int maxLength;
  final ValueChanged<String> onSubmitted;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return AnimatedBuilder(
      animation: focusNode,
      builder: (context, _) {
        final focused = focusNode.hasFocus;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          height: 64,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: CqSquircleDecoration(
            color: focused
                ? colorScheme.primary.withValues(alpha: .08)
                : colorScheme.surfaceContainer,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: focused ? colorScheme.primary : colorScheme.outlineVariant,
              width: focused ? 1.4 : 1,
            ),
          ),
          child: Row(
            children: [
              Icon(
                icon,
                color: focused
                    ? colorScheme.primary
                    : colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: controller,
                  focusNode: focusNode,
                  enabled: enabled,
                  keyboardType: keyboardType,
                  textInputAction: textInputAction,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(maxLength),
                  ],
                  cursorColor: colorScheme.primary,
                  style: TextStyle(
                    color: colorScheme.onSurface,
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                  ),
                  decoration: InputDecoration(
                    // 主题的 inputDecorationTheme 给了 filled + 14px 圆角
                    // 的 enabledBorder/focusedBorder；本输入框嵌在自绘胶囊里，
                    // 只覆盖 border 不够——聚焦时会在胶囊内浮出一圈主题色描边
                    // 和深色填充块。故把各状态边框一并关掉。
                    filled: false,
                    fillColor: Colors.transparent,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    disabledBorder: InputBorder.none,
                    errorBorder: InputBorder.none,
                    focusedErrorBorder: InputBorder.none,
                    isDense: true,
                    contentPadding: EdgeInsets.zero,
                    hintText: hintText,
                    hintStyle: TextStyle(
                      color: colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                    ),
                  ),
                  onSubmitted: onSubmitted,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _CodeButton extends StatelessWidget {
  const _CodeButton({
    required this.enabled,
    required this.label,
    required this.onTap,
  });

  final bool enabled;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: enabled ? onTap : null,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        width: 104,
        height: 58,
        alignment: Alignment.center,
        decoration: CqSquircleDecoration(
          color: enabled
              ? colorScheme.primary.withValues(alpha: .12)
              : colorScheme.surfaceContainerHighest.withValues(alpha: .68),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: enabled
                ? colorScheme.primary.withValues(alpha: .28)
                : colorScheme.outlineVariant,
          ),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: enabled ? colorScheme.primary : colorScheme.onSurfaceVariant,
            fontWeight: FontWeight.w900,
            fontSize: 12,
          ),
        ),
      ),
    );
  }
}

class _PrimaryLoginButton extends StatelessWidget {
  const _PrimaryLoginButton({required this.isLoading, required this.onTap});

  final bool isLoading;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: isLoading ? null : onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        height: 52,
        alignment: Alignment.center,
        decoration: CqSquircleDecoration(
          color: isLoading
              ? colorScheme.primary.withValues(alpha: .58)
              : colorScheme.primary,
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: colorScheme.primary.withValues(alpha: .24),
              blurRadius: 18,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: isLoading
            ? SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: colorScheme.onPrimary,
                ),
              )
            : Text(
                '登录',
                style: TextStyle(
                  color: colorScheme.onPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                ),
              ),
      ),
    );
  }
}

class _QrLoginForm extends StatelessWidget {
  const _QrLoginForm({
    super.key,
    required this.qrCode,
    required this.isLoading,
    required this.statusText,
    required this.isExpired,
    required this.onRefresh,
  });

  final QrCodeInfo? qrCode;
  final bool isLoading;
  final String statusText;
  final bool isExpired;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final cool = ThemeController.instance.isCoolQuack;

    // 不套框：与手机号登录一致的「左上角标题 + 内容」结构。
    return Padding(
      padding: EdgeInsets.only(top: cool ? 2 : 4),
      child: Column(
        crossAxisAlignment: cool
            ? CrossAxisAlignment.center
            : CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!cool) ...[
            Text(
              '酷狗概念版APP扫码登录',
              style: textTheme.titleLarge?.copyWith(
                color: colorScheme.onSurface,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 18),
          ],
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (isLoading)
                  Padding(
                    padding: const EdgeInsets.all(60),
                    child: CircularProgressIndicator(
                      color: colorScheme.primary,
                    ),
                  )
                else if (qrCode != null && qrCode!.imageUrl.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.rectangle,
                      border: Border.all(
                        color: colorScheme.outlineVariant.withValues(
                          alpha: .45,
                        ),
                      ),
                    ),
                    child: _QrImage(
                      imageUrl: qrCode!.imageUrl,
                      size: 200,
                      fallbackColor: colorScheme.surfaceContainerHighest,
                      iconColor: colorScheme.onSurfaceVariant,
                      borderRadius: 0,
                    ),
                  )
                else
                  Container(
                    width: 200,
                    height: 200,
                    decoration: CqSquircleDecoration(
                      color: colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.zero,
                    ),
                    child: Icon(
                      Icons.qr_code_2_rounded,
                      size: 80,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                if (!statusText.startsWith('请使用酷狗')) ...[
                  const SizedBox(height: 24),
                  Text(
                    statusText,
                    style: textTheme.bodyMedium?.copyWith(
                      color: isExpired
                          ? colorScheme.error
                          : colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
                if (isExpired) ...[
                  const SizedBox(height: 20),
                  GestureDetector(
                    onTap: onRefresh,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 12,
                      ),
                      decoration: CqSquircleDecoration(
                        color: colorScheme.primary,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text(
                        '刷新二维码',
                        style: TextStyle(
                          color: colorScheme.onPrimary,
                          fontWeight: FontWeight.w800,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 渲染二维码图片。
///
/// 后端 `/login/qr/key` 返回的 `qrcode_img` 是 `data:image/png;base64,...`
/// 形式的 data URI，[Image.network] 无法直接加载，会触发 "Width is zero"
/// 渲染警告并导致二维码不显示。这里自动识别 data URI 并走 [Image.memory]，
/// 普通 http(s) URL 仍走 [Image.network]。
class _QrImage extends StatefulWidget {
  const _QrImage({
    required this.imageUrl,
    required this.size,
    required this.fallbackColor,
    required this.iconColor,
    this.borderRadius = 16,
  });

  final String imageUrl;
  final double size;
  final Color fallbackColor;
  final Color iconColor;
  final double borderRadius;

  @override
  State<_QrImage> createState() => _QrImageState();
}

class _QrImageState extends State<_QrImage> {
  /// 已检测过的图片地址，避免重复解码检测。
  String? _detectedUrl;
  bool _inverted = false;

  // data URI 的解析/解码结果按 URL 缓存，同一 URL 重建时复用同一个
  // Uint8List 对象：MemoryImage 按 bytes 的对象身份判等，每次 build
  // 重新 contentAsBytes() 会产生新对象，Image 就当成“换了新图”重新
  // 解析图片流；gaplessPlayback 默认 false 时旧帧先被丢弃，二维码随
  // 状态轮询的 setState 每 2 秒白闪一次。
  String? _dataUrl;
  UriData? _uriData;
  Uint8List? _uriBytes;

  void _refreshDataCache(String url) {
    if (_dataUrl == url) return;
    _dataUrl = url;
    final uri = Uri.tryParse(url);
    _uriData = uri?.data;
    _uriBytes = null;
    final data = _uriData;
    if (data != null) {
      final bytes = data.contentAsBytes();
      _uriBytes = bytes.isEmpty ? null : bytes;
    }
  }

  void _ensureDetected(String url, Uint8List bytes) {
    if (_detectedUrl == url) return;
    _detectedUrl = url;
    _isInvertedQrImage(bytes).then((inverted) {
      if (!mounted || _detectedUrl != url) return;
      setState(() => _inverted = inverted);
    });
  }

  @override
  Widget build(BuildContext context) {
    Widget fallback() => Container(
      width: widget.size,
      height: widget.size,
      decoration: CqSquircleDecoration(
        color: widget.fallbackColor,
        borderRadius: BorderRadius.circular(widget.borderRadius),
      ),
      child: Icon(Icons.qr_code_2_rounded, size: 80, color: widget.iconColor),
    );

    // 二维码的"白色"区域在 PNG 里通常是透明的。深色模式下，透明的"白"
    // 区域会透出底层近黑的 surface，使二维码变成黑底黑码，手机无法识别。
    // 因此这里始终垫一层纯白背景，保证高对比度，与主题无关。
    Widget withWhiteBackground(Widget image) => Container(
      width: widget.size,
      height: widget.size,
      decoration: CqSquircleDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(widget.borderRadius),
      ),
      child: image,
    );

    final uri = Uri.tryParse(widget.imageUrl);
    if (uri == null) return fallback();

    // data:image/png;base64,... -> 解码字节后用 Image.memory 渲染
    // （解码结果按 URL 缓存，见 _refreshDataCache 注释）
    _refreshDataCache(widget.imageUrl);
    final data = _uriData;
    final bytes = _uriBytes;
    if (data != null) {
      if (bytes == null) return fallback();
      _ensureDetected(widget.imageUrl, bytes);
      Widget image = Image.memory(
        bytes,
        width: widget.size,
        height: widget.size,
        fit: BoxFit.contain,
        cacheWidth: (widget.size * 2).ceil().clamp(1, 512),
        cacheHeight: (widget.size * 2).ceil().clamp(1, 512),
        // 换码时旧帧保留到新帧解码完成，无空白闪烁
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => fallback(),
      );
      if (_inverted) {
        image = ColorFiltered(colorFilter: _invertQrFilter, child: image);
      }
      return withWhiteBackground(image);
    }

    return withWhiteBackground(
      Image.network(
        widget.imageUrl,
        width: widget.size,
        height: widget.size,
        fit: BoxFit.contain,
        cacheWidth: (widget.size * 2).ceil().clamp(1, 512),
        cacheHeight: (widget.size * 2).ceil().clamp(1, 512),
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => fallback(),
      ),
    );
  }
}

/// RGB 取反、alpha 保持不变，把"黑底白码"转回标准"黑码白底"。
final _invertQrFilter = ColorFilter.matrix(<double>[
  -1, 0, 0, 0, 255, //
  0, -1, 0, 0, 255, //
  0, 0, -1, 0, 255, //
  0, 0, 0, 1, 0, //
]);

/// 判断二维码图片是否为"黑底白码"的反色图。
///
/// 实测酷狗 `/v2/qrcode` 返回的 PNG 是不透明的反色图（调色板仅纯黑/纯白
/// 两色，白色模块排在黑色背景上）。浅色模式下黑底在浅色页面上轮廓清晰，
/// 扫描器可以识别反色码；深色模式下黑底与页面近黑 surface 融为一体，只剩
/// 白色模块漂浮在暗背景上，扫描器无法定位。检测方法：解码后采样四角像素
/// 的平均亮度，偏暗即为反色图。透明背景的图四角无有效像素，返回 false。
Future<bool> _isInvertedQrImage(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  try {
    final frame = await codec.getNextFrame();
    final image = frame.image;
    try {
      final w = image.width;
      final h = image.height;
      if (w < 10 || h < 10) return false;
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (data == null) return false;
      var sum = 0;
      var n = 0;
      for (final (x0, y0) in [(0, 0), (w - 5, 0), (0, h - 5), (w - 5, h - 5)]) {
        for (var y = y0; y < y0 + 5; y++) {
          for (var x = x0; x < x0 + 5; x++) {
            final i = (y * w + x) * 4;
            // 跳过透明像素：四角全透明的图不视为反色，由白底容器兜底
            if (data.getUint8(i + 3) < 128) continue;
            sum +=
                data.getUint8(i) + data.getUint8(i + 1) + data.getUint8(i + 2);
            n += 3;
          }
        }
      }
      if (n == 0) return false;
      return sum / n < 128;
    } finally {
      image.dispose();
    }
  } finally {
    codec.dispose();
  }
}
