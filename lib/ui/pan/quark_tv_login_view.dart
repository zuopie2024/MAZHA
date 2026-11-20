import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:m3_catvod/common/haptics.dart';
import 'package:m3_catvod/data/native_quark_qr_backend.dart';
import 'package:m3_catvod/data/pan_qr_provider.dart';
import 'package:m3_catvod/data/pan_qr_wiring.dart';
import 'package:m3_catvod/ui/pan/pan_qr_login_drawer.dart';
import 'package:m3_catvod/ui/pan/pan_qr_login_shell.dart';

/// 授权界面的承载形态。[page] 仅用于旧的全屏路由调用点，[sheet] 为竖屏底部面板，
/// [card] 为展开屏右下角锚定卡片。
enum QuarkTvSurface { page, sheet, card }

/// 夸克 TV（设备码）原生扫码登录。
///
/// 全程走原生：Kotlin 侧取码 / 轮询 / HTTPS 换 token / Keystore 加密落盘，
/// Dart 只负责把二维码画出来和把状态文案讲清楚。没有 WebView、没有浏览器。
class QuarkTvLoginView extends StatefulWidget {
  const QuarkTvLoginView({
    super.key,
    this.embedded = true,
    this.surface = QuarkTvSurface.page,
  });

  final bool embedded;
  final QuarkTvSurface surface;

  @override
  State<QuarkTvLoginView> createState() => _QuarkTvLoginViewState();
}

class _QuarkTvLoginViewState extends State<QuarkTvLoginView> {
  /// 扫码状态机一律走 [PanQrProvider]（生产实现是 [NativeQuarkQrBackend]，
  /// 底层仍是原生 `m3catvod/quark` 的 `startAuth / poll / exchange`）。
  PanQrProvider? _provider;
  PanQrChallenge? _challenge;
  bool _started = false;

  String _queryToken = '';
  Uint8List? _qr;
  String _status = '正在获取二维码…';
  String _error = '';
  bool _busy = true;
  bool _finished = false;
  Timer? _poll;
  Timer? _ttl;
  int _sinceRenew = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _provider ??= ProviderScope.containerOf(
      context,
      listen: false,
    ).read(quarkQrProviderProvider);
    if (_started) return;
    _started = true;
    unawaited(_start());
  }

  @override
  void dispose() {
    _poll?.cancel();
    _ttl?.cancel();
    super.dispose();
  }

  // ── OAuth 业务：本轮未改动（startAuth / poll / exchange / 取消 / 防重） ──

  Future<void> _start({bool keepOldQr = false}) async {
    _poll?.cancel();
    _ttl?.cancel();
    setState(() {
      _busy = true;
      _error = '';
      _status = '正在获取二维码…';
      if (!keepOldQr) _qr = null;
      _sinceRenew = 0;
    });
    try {
      final PanQrProvider? provider = _provider;
      if (provider == null) {
        setState(() {
          _busy = false;
          _error = '扫码能力还没就绪';
        });
        return;
      }
      final PanQrChallenge challenge = await provider.request();
      final Uint8List? bytes = _decodePayload(challenge.payload);
      _queryToken = challenge.token;
      _challenge = challenge;
      if (bytes == null || _queryToken.isEmpty) {
        setState(() {
          _busy = false;
          _error = '服务端没有返回二维码';
        });
        return;
      }
      setState(() {
        _qr = bytes;
        _busy = false;
        _status = '用夸克 App 扫一扫，手机上点确认';
      });
      _poll = Timer.periodic(const Duration(seconds: 2), (_) => unawaited(_tick()));
      // 二维码约 160 秒有效：只提示，不自己换码（换码会让正在扫的那张失效）。
      _ttl = Timer(const Duration(seconds: 150), () {
        if (mounted && !_finished) {
          setState(() => _status = '二维码快过期了，扫不动就点刷新');
        }
      });
    } on NativeQuarkQrException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.message;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '取码失败：$e';
      });
    }
  }

  /// 二维码载荷：原生给的是裸 base64；也兼容 `data:image/png;base64,` 前缀。
  static Uint8List? _decodePayload(String? payload) {
    String raw = (payload ?? '').trim();
    if (raw.isEmpty) return null;
    final int comma = raw.indexOf(',');
    if (raw.startsWith('data:') && comma > 0) {
      raw = raw.substring(comma + 1);
    }
    try {
      return base64Decode(raw);
    } on FormatException {
      return null;
    }
  }

  Future<void> _tick() async {
    final PanQrProvider? provider = _provider;
    final PanQrChallenge? challenge = _challenge;
    if (_finished || _queryToken.isEmpty || provider == null || challenge == null) {
      return;
    }
    _sinceRenew += 2;
    try {
      final PanQrUpdate update = await provider.poll(challenge);
      if (_finished || !mounted) return;
      switch (update.state) {
        case PanQrState.authorized:
          await _finishSuccess();
          break;
        case PanQrState.scanned:
          setState(() => _status = '已扫码，请在手机上确认');
          break;
        case PanQrState.expired:
          _poll?.cancel();
          setState(() => _status = '二维码已过期，正在换新码…');
          unawaited(_start());
          break;
        case PanQrState.cancelled:
          _poll?.cancel();
          break;
        case PanQrState.failed:
          _poll?.cancel();
          setState(() {
            _busy = false;
            _status = '登录失败';
            _error = update.message.isEmpty ? '授权失败或被取消' : update.message;
          });
          break;
        case PanQrState.pending:
          if (_status.startsWith('正在换') || _sinceRenew % 30 == 0) {
            setState(() => _status = '用夸克 App 扫一扫，手机上点确认');
          }
          break;
      }
    } on NativeQuarkQrException catch (e) {
      if (mounted) setState(() => _status = '轮询异常：${e.message}');
    } on Object catch (e) {
      if (mounted) setState(() => _status = '轮询异常：$e');
    }
  }

  /// 授权成功：凭据已在 `QuarkQrProvider.poll` 的 confirmed 分支里交给原生/落库，
  /// 视图只负责把状态讲清楚再关抽屉。
  Future<void> _finishSuccess() async {
    _poll?.cancel();
    _ttl?.cancel();
    _finished = true;
    unawaited(Haptics.success());
    if (!mounted) return;
    setState(() {
      _busy = false;
      _status = '登录成功';
    });
    await Future<void>.delayed(const Duration(milliseconds: 420));
    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  void _cancel() {
    _poll?.cancel();
    _ttl?.cancel();
    final PanQrChallenge? challenge = _challenge;
    final PanQrProvider? provider = _provider;
    if (provider != null && challenge != null) {
      // 取消后 Provider 侧立刻终止：之后不会再有一次 poll 发出去。
      unawaited(provider.cancel(challenge));
    }
    Navigator.of(context).pop(false);
  }

  void _refresh() {
    if (_busy) return;
    unawaited(Haptics.tap());
    // 旧码保留到新码到位，避免中途空白或把旧码当新码。
    unawaited(_start(keepOldQr: true));
  }

  @override
  Widget build(BuildContext context) {
    switch (widget.surface) {
      case QuarkTvSurface.sheet:
        return _buildSheet(context);
      case QuarkTvSurface.card:
        return _buildCard(context);
      case QuarkTvSurface.page:
        return _buildPage(context);
    }
  }

  // ── 页面形态（旧调用点兼容） ──

  Widget _buildPage(BuildContext context) {
    return PanQrLoginShell(
      title: '夸克网盘登录',
      status: _status,
      error: _error,
      finished: _finished,
      busy: _busy,
      qr: _qr,
      onRefresh: _refresh,
      onClose: _cancel,
      footnote: '凭据用 Android Keystore 加密保存在设备上，可随时退出。',
    );
  }

  // ── 竖屏 / 合盖：底部面板 ──

  Widget _buildSheet(BuildContext context) {
    final Size size = MediaQuery.sizeOf(context);
    return _Entrance(
      fromBottom: true,
      child: PanQrDrawerSheet(
        title: '夸克网盘授权',
        subtitle: '扫码后在本机完成授权',
        icon: Icons.cloud_outlined,
        child: _body(
          Theme.of(context).colorScheme,
          qrSize: math.min(size.width - 96, 260),
          dense: true,
        ),
      ),
    );
  }

  // ── 展开屏：右下角锚定卡片 ──

  Widget _buildCard(BuildContext context) {
    final Size size = MediaQuery.sizeOf(context);
    final double w = (size.width * 0.34).clamp(360.0, 420.0);
    return _Entrance(
      fromBottom: true,
      child: PanQrDrawerCard(
        title: '夸克网盘授权',
        subtitle: '扫码后在本机完成授权',
        icon: Icons.cloud_outlined,
        child: _body(
          Theme.of(context).colorScheme,
          qrSize: math.min(w - 116, 224),
          dense: true,
        ),
      ),
    );
  }

  Widget _body(ColorScheme cs, {required double qrSize, required bool dense}) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        PanQrStage(
          qr: _qr,
          busy: _busy,
          size: qrSize,
          finished: _finished,
        ),
        SizedBox(height: dense ? 14 : 18),
        Text(
          _status,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 14.5,
            color: _finished ? cs.primary : cs.onSurfaceVariant,
            fontWeight: _finished ? FontWeight.w600 : FontWeight.w400,
            height: 1.4,
          ),
        ),
        if (_error.isNotEmpty) ...<Widget>[
          const SizedBox(height: 8),
          Text(
            _error,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: cs.error),
          ),
        ],
        SizedBox(height: dense ? 12 : 20),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            TextButton.icon(
              onPressed: _busy ? null : _refresh,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('刷新二维码'),
            ),
          ],
        ),
        if (!dense) ...<Widget>[
          const SizedBox(height: 14),
          Text(
            '凭据用 Android Keystore 加密保存在设备上，可随时退出。',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: cs.outline),
          ),
        ],
      ],
    );
  }
}

/// 面板/卡片的入场：轻微位移 + 缩放 + 淡入，遵循系统减少动态效果。
class _Entrance extends StatefulWidget {
  const _Entrance({required this.child, this.fromBottom = true});

  final Widget child;
  final bool fromBottom;

  @override
  State<_Entrance> createState() => _EntranceState();
}

class _EntranceState extends State<_Entrance> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.value = 1;
    } else {
      unawaited(_c.forward());
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (BuildContext ctx, Widget? child) {
        final double t = Curves.easeOutCubic.transform(_c.value);
        return Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, widget.fromBottom ? 18 * (1 - t) : 0),
            child: Transform.scale(scale: 0.97 + 0.03 * t, child: child),
          ),
        );
      },
      child: widget.child,
    );
  }
}

/// 统一入口：竖屏/合盖走底部面板，展开屏走右下角卡片。
Future<bool?> showQuarkTvLogin(BuildContext context) {
  final Size size = MediaQuery.sizeOf(context);
  final bool expanded = size.shortestSide >= 600;
  if (!expanded) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.42),
      builder: (BuildContext ctx) => const QuarkTvLoginView(surface: QuarkTvSurface.sheet),
    );
  }
  return showGeneralDialog<bool>(
    context: context,
    barrierDismissible: true,
    barrierLabel: '关闭授权',
    barrierColor: Colors.black.withValues(alpha: 0.28),
    transitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (BuildContext ctx, Animation<double> a, Animation<double> b) =>
        const QuarkTvLoginView(surface: QuarkTvSurface.card),
    transitionBuilder: (BuildContext ctx, Animation<double> a, Animation<double> b, Widget child) {
      final double t = Curves.easeOutCubic.transform(a.value);
      return Opacity(opacity: t, child: child);
    },
  );
}
