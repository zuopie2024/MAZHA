import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'package:m3_catvod/common/haptics.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/icons/glyph_icon.dart';
import 'package:m3_catvod/ui/loading.dart';
import 'package:m3_catvod/ui/widgets/glass.dart';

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
  static const MethodChannel _ch = MethodChannel('m3catvod/quark');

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
  void initState() {
    super.initState();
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
      final Map<dynamic, dynamic>? res =
          await _ch.invokeMapMethod<dynamic, dynamic>('startAuth');
      final String b64 = (res?['qrBase64'] as String?) ?? '';
      _queryToken = (res?['queryToken'] as String?) ?? '';
      if (b64.isEmpty || _queryToken.isEmpty) {
        setState(() {
          _busy = false;
          _error = '服务端没有返回二维码';
        });
        return;
      }
      setState(() {
        _qr = base64Decode(b64);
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
    } on PlatformException catch (e) {
      setState(() {
        _busy = false;
        _error = e.message ?? '取码失败';
      });
    }
  }

  Future<void> _tick() async {
    if (_finished || _queryToken.isEmpty) return;
    _sinceRenew += 2;
    try {
      final Map<dynamic, dynamic>? res =
          await _ch.invokeMapMethod<dynamic, dynamic>('poll', <String, dynamic>{
        'queryToken': _queryToken,
      });
      final String state = (res?['state'] as String?) ?? 'waiting';
      if (_finished || !mounted) return;
      switch (state) {
        case 'confirmed':
          await _exchange((res?['code'] as String?) ?? '');
          break;
        case 'expired':
          _poll?.cancel();
          setState(() => _status = '二维码已过期，正在换新码…');
          unawaited(_start());
          break;
        case 'waiting':
          if (_status.startsWith('正在换') || _sinceRenew % 30 == 0) {
            setState(() => _status = '用夸克 App 扫一扫，手机上点确认');
          }
          break;
        default:
          break;
      }
    } on PlatformException catch (e) {
      if (mounted) setState(() => _status = '轮询异常：${e.message}');
    }
  }

  Future<void> _exchange(String code) async {
    _poll?.cancel();
    _ttl?.cancel();
    setState(() {
      _busy = true;
      _status = '已扫码，正在换取登录凭据…';
    });
    try {
      final Map<dynamic, dynamic>? res =
          await _ch.invokeMapMethod<dynamic, dynamic>('exchange', <String, dynamic>{
        'code': code,
      });
      final bool ok = (res?['ok'] as bool?) ?? false;
      if (!ok) {
        setState(() {
          _busy = false;
          _error = (res?['message'] as String?) ?? '换取凭据失败';
          _status = '登录失败';
        });
        return;
      }
      _finished = true;
      Haptics.success();
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = '登录成功';
      });
      await Future<void>.delayed(const Duration(milliseconds: 420));
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on PlatformException catch (e) {
      setState(() {
        _busy = false;
        _error = e.message ?? '换取凭据失败';
      });
    }
  }

  void _cancel() {
    _poll?.cancel();
    _ttl?.cancel();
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
    final ColorScheme cs = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: cs.surface,
      appBar: AppBar(
        backgroundColor: cs.surface,
        title: const Text('夸克网盘登录'),
        leading: GlassIconButton(
          glyph: AppGlyphs.arrowBack,
          tooltip: '返回',
          onPressed: _cancel,
        ),
        actions: <Widget>[
          TextButton(
            onPressed: _busy ? null : _refresh,
            child: const Text('刷新二维码'),
          ),
        ],
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 20),
          child: _body(cs, qrSize: 260, dense: false),
        ),
      ),
    );
  }

  // ── 竖屏 / 合盖：底部面板 ──

  Widget _buildSheet(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final Size size = MediaQuery.sizeOf(context);
    final double maxH = size.height * 0.92;
    return _Entrance(
      fromBottom: true,
      child: Align(
        alignment: Alignment.bottomCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: math.min(size.width, 520), maxHeight: maxH),
          child: Material(
            color: cs.surfaceContainerHigh,
            elevation: 3,
            shadowColor: cs.shadow.withValues(alpha: 0.35),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            clipBehavior: Clip.antiAlias,
            child: SafeArea(
              top: false,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 10, 24, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    _dragHandle(cs),
                    const SizedBox(height: 6),
                    _header(cs, onClose: _cancel),
                    const SizedBox(height: 14),
                    _body(cs, qrSize: math.min(size.width - 96, 260), dense: true),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ── 展开屏：右下角锚定卡片 ──

  Widget _buildCard(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final Size size = MediaQuery.sizeOf(context);
    final double w = (size.width * 0.34).clamp(360.0, 420.0);
    final double h = math.min((size.height * 0.72).clamp(500.0, 620.0), size.height - 96);
    final double edge = size.width >= 1200 ? 32 : 24;
    return _Entrance(
      fromBottom: true,
      child: Padding(
        padding: EdgeInsets.only(right: edge, bottom: edge),
        child: Align(
          alignment: Alignment.bottomRight,
          child: SizedBox(
            width: w,
            height: h,
            child: Material(
              color: cs.surfaceContainerHigh,
              elevation: 6,
              shadowColor: cs.shadow.withValues(alpha: 0.42),
              borderRadius: BorderRadius.circular(28),
              clipBehavior: Clip.antiAlias,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(22, 18, 22, 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    _header(cs, onClose: _cancel),
                    const SizedBox(height: 10),
                    Expanded(
                      child: Center(
                        child: SingleChildScrollView(
                          child: _body(cs, qrSize: math.min(w - 116, 224), dense: true),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _dragHandle(ColorScheme cs) {
    return Container(
      width: 36,
      height: 4,
      decoration: BoxDecoration(
        color: cs.onSurfaceVariant.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(2),
      ),
    );
  }

  Widget _header(ColorScheme cs, {required VoidCallback onClose}) {
    return Row(
      children: <Widget>[
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: cs.primaryContainer,
            borderRadius: BorderRadius.circular(11),
          ),
          child: Icon(Icons.cloud_outlined, size: 19, color: cs.onPrimaryContainer),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                '夸克网盘授权',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: cs.onSurface,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '扫码后在本机完成授权',
                style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
              ),
            ],
          ),
        ),
        IconButton(
          onPressed: onClose,
          icon: Icon(Icons.close_rounded, size: 20, color: cs.onSurfaceVariant),
          tooltip: '关闭',
        ),
      ],
    );
  }

  Widget _body(ColorScheme cs, {required double qrSize, required bool dense}) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        _QrStage(
          qr: _qr,
          busy: _busy,
          size: qrSize,
          status: _status,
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

/// 二维码舞台：光晕 → 二维码缩放淡入 → 一次扫描光线。尊重「减少动态效果」。
class _QrStage extends StatefulWidget {
  const _QrStage({
    required this.qr,
    required this.busy,
    required this.size,
    required this.status,
    required this.finished,
  });

  final Uint8List? qr;
  final bool busy;
  final double size;
  final String status;
  final bool finished;

  @override
  State<_QrStage> createState() => _QrStageState();
}

class _QrStageState extends State<_QrStage> with TickerProviderStateMixin {
  late final AnimationController _enter = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 640),
  );
  late final AnimationController _scan = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final bool reduce = MediaQuery.disableAnimationsOf(context);
    if (reduce) {
      _enter.value = 1;
    } else {
      unawaited(_enter.forward().then((_) => _runScan()));
    }
  }

  Future<void> _runScan() async {
    if (!mounted || MediaQuery.disableAnimationsOf(context)) return;
    if (widget.qr == null) return;
    await _scan.forward(from: 0);
    if (mounted) _scan.value = 0;
  }

  @override
  void didUpdateWidget(covariant _QrStage old) {
    super.didUpdateWidget(old);
    final bool qrChanged = old.qr != widget.qr;
    if (qrChanged && widget.qr != null) {
      if (MediaQuery.disableAnimationsOf(context)) {
        _enter.value = 1;
      } else {
        unawaited(_enter.forward(from: 0.45).then((_) => _runScan()));
      }
    }
  }

  @override
  void dispose() {
    _enter.dispose();
    _scan.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final bool ready = widget.qr != null;
    final double halo = widget.finished ? 0.10 : 0.18;
    return AnimatedBuilder(
      animation: _enter,
      builder: (BuildContext ctx, Widget? child) {
        final double t = Curves.easeOutCubic.transform(_enter.value.clamp(0.0, 1.0));
        final double glowT = Interval(0.15, 0.95, curve: Curves.easeOut).transform(_enter.value);
        final double qrT = Interval(0.35, 1.0, curve: Curves.easeOutBack).transform(_enter.value);
        return Container(
          width: widget.size + 26,
          height: widget.size + 26,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(30),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: cs.primary.withValues(alpha: halo * glowT),
                blurRadius: 26 * glowT,
                spreadRadius: 4 * glowT,
              ),
            ],
          ),
          child: Center(
            child: Opacity(
              opacity: t,
              child: Transform.scale(
                scale: 0.94 + 0.06 * t,
                child: Container(
                  width: widget.size,
                  height: widget.size,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.45)),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Stack(
                    fit: StackFit.expand,
                    children: <Widget>[
                      if (!ready)
                        Center(child: CommonCircleLoading.page())
                      else
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 320),
                          switchInCurve: Curves.easeOut,
                          switchOutCurve: Curves.easeIn,
                          child: Padding(
                            key: ValueKey<int>(widget.qr!.length),
                            padding: const EdgeInsets.all(10),
                            child: Transform.scale(
                              scale: 0.92 + 0.08 * qrT.clamp(0.0, 1.0),
                              child: Image.memory(
                                widget.qr!,
                                gaplessPlayback: true,
                                filterQuality: FilterQuality.none,
                              ),
                            ),
                          ),
                        ),
                      if (ready)
                        AnimatedBuilder(
                          animation: _scan,
                          builder: (BuildContext ctx, _) {
                            final double v = _scan.value;
                            if (v <= 0 || v >= 1) return const SizedBox.shrink();
                            return IgnorePointer(
                              child: Align(
                                alignment: Alignment(0, -1 + 2 * v),
                                child: Opacity(
                                  opacity: (1 - (v - 0.75).clamp(0.0, 1.0) * 4) * 0.5,
                                  child: Container(
                                    height: 2,
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        colors: <Color>[
                                          cs.primary.withValues(alpha: 0),
                                          cs.primary.withValues(alpha: 0.85),
                                          cs.primary.withValues(alpha: 0),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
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
