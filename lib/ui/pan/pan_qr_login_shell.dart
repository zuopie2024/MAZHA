import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/widgets/glass.dart';
import 'package:m3_catvod/ui/expressive/expressive_buttons.dart';
import 'package:m3_catvod/ui/expressive/expressive_progress.dart';
import 'package:m3_catvod/ui/typography.dart';
import 'package:m3_catvod/ui/expressive/expressive_loading.dart';

/// 网盘扫码登录的统一外壳。
///
/// 视觉基准取自现有夸克扫码页（`quark_tv_login_view.dart` 的 `_buildPage` 与
/// `_QrStage`）：同一个光晕舞台、同一个白色圆角码区、同一套状态行与刷新按钮。
/// 各网盘只负责往码区里塞自己的二维码内容（图片，或官方 WebView 的裁剪视口）。
class PanQrLoginShell extends StatelessWidget {
  const PanQrLoginShell({
    super.key,
    required this.title,
    required this.status,
    this.error = '',
    this.footnote = '',
    this.finished = false,
    this.busy = false,
    this.refreshLabel = '刷新二维码',
    this.closeTooltip = '关闭',
    this.onRefresh,
    this.onClose,
    this.qr,
    this.qrChild,
    this.qrSize = 260,
  });

  final String title;
  final String status;
  final String error;
  final String footnote;
  final bool finished;
  final bool busy;
  final String refreshLabel;
  final String closeTooltip;
  final VoidCallback? onRefresh;
  final VoidCallback? onClose;

  /// 图片形式的二维码（自有协议，如夸克）。
  final Uint8List? qr;

  /// 自定义二维码内容（阿里云盘用官方 WebView 的裁剪视口）。
  final Widget? qrChild;

  final double qrSize;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: cs.surface,
      appBar: AppBar(
        backgroundColor: cs.surface,
        title: Text(title),
        leading: GlassIconButton(
          glyph: AppGlyphs.arrowBack,
          tooltip: closeTooltip,
          onPressed: onClose ?? () => Navigator.of(context).maybePop(),
        ),
        actions: <Widget>[
          if (onRefresh != null)
            ExpressiveButton(
              variant: ExpressiveButtonVariant.text,
              onPressed: busy ? null : onRefresh,
              label: refreshLabel,
            ),
        ],
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 20),
          child: PanQrLoginBody(
            status: status,
            error: error,
            footnote: footnote,
            finished: finished,
            busy: busy,
            refreshLabel: refreshLabel,
            onRefresh: onRefresh,
            qr: qr,
            qrChild: qrChild,
            qrSize: qrSize,
          ),
        ),
      ),
    );
  }
}

/// 外壳正文：码区 → 状态 → 错误 → 刷新 → 脚注，间距与夸克页完全一致。
/// 底部面板 / 右下角卡片形态也复用它，避免出现第二套间距。
class PanQrLoginBody extends StatelessWidget {
  const PanQrLoginBody({
    super.key,
    required this.status,
    this.error = '',
    this.footnote = '',
    this.finished = false,
    this.busy = false,
    this.refreshLabel = '刷新二维码',
    this.onRefresh,
    this.qr,
    this.qrChild,
    this.qrSize = 260,
    this.dense = false,
  });

  final String status;
  final String error;
  final String footnote;
  final bool finished;
  final bool busy;
  final String refreshLabel;
  final VoidCallback? onRefresh;
  final Uint8List? qr;
  final Widget? qrChild;
  final double qrSize;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        PanQrStage(
          qr: qr,
          child: qrChild,
          busy: busy,
          size: qrSize,
          finished: finished,
        ),
        SizedBox(height: dense ? 14 : 18),
        Text(
          status,
          textAlign: TextAlign.center,
          style: AppTextStyle.subheadline
              .of(context)
              .copyWith(
                color: finished ? cs.primary : cs.onSurfaceVariant,
                height: 1.4,
                fontWeight: finished ? FontWeight.w600 : FontWeight.w400,
              ),
        ),
        if (error.isNotEmpty) ...<Widget>[
          const SizedBox(height: 8),
          Text(
            error,
            textAlign: TextAlign.center,
            style: AppTextStyle.footnote.of(context).copyWith(color: cs.error),
          ),
        ],
        if (onRefresh != null) ...<Widget>[
          SizedBox(height: dense ? 12 : 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              ExpressiveButton(
                variant: ExpressiveButtonVariant.text,
                onPressed: busy ? null : onRefresh,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: refreshLabel,
              ),
            ],
          ),
        ],
        if (footnote.isNotEmpty) ...<Widget>[
          const SizedBox(height: 14),
          Text(
            footnote,
            textAlign: TextAlign.center,
            style: AppTextStyle.caption1
                .of(context)
                .copyWith(color: cs.outline),
          ),
        ],
      ],
    );
  }
}

/// 二维码舞台：光晕 → 内容缩放淡入 → 一次扫描光线。尊重「减少动态效果」。
class PanQrStage extends StatefulWidget {
  const PanQrStage({
    super.key,
    required this.size,
    this.qr,
    this.child,
    this.busy = false,
    this.finished = false,
  });

  final double size;
  final Uint8List? qr;
  final Widget? child;
  final bool busy;
  final bool finished;

  @override
  State<PanQrStage> createState() => _PanQrStageState();
}

class _PanQrStageState extends State<PanQrStage> with TickerProviderStateMixin {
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
    if (MediaQuery.disableAnimationsOf(context)) {
      _enter.value = 1;
    } else {
      unawaited(_enter.forward().then((_) => _runScan()));
    }
  }

  Future<void> _runScan() async {
    if (!mounted || MediaQuery.disableAnimationsOf(context)) return;
    if (widget.qr == null && widget.child == null) return;
    await _scan.forward(from: 0);
    if (mounted) _scan.value = 0;
  }

  @override
  void didUpdateWidget(covariant PanQrStage old) {
    super.didUpdateWidget(old);
    final bool changed = old.qr != widget.qr || old.child != widget.child;
    if (changed && (widget.qr != null || widget.child != null)) {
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
    final bool ready = widget.qr != null || widget.child != null;
    final double halo = widget.finished ? 0.10 : 0.18;
    return AnimatedBuilder(
      animation: _enter,
      builder: (BuildContext ctx, Widget? _) {
        final double t = Curves.easeOutCubic.transform(
          _enter.value.clamp(0.0, 1.0),
        );
        final double glowT = Interval(
          0.15,
          0.95,
          curve: Curves.easeOut,
        ).transform(_enter.value);
        final double qrT = Interval(
          0.35,
          1.0,
          curve: Curves.easeOutBack,
        ).transform(_enter.value);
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
                    border: Border.all(
                      color: cs.outlineVariant.withValues(alpha: 0.45),
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Stack(
                    fit: StackFit.expand,
                    children: <Widget>[
                      if (!ready)
                        const ExpressivePageLoading()
                      else if (widget.child != null)
                        widget.child!
                      else
                        Padding(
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
                      if (ready)
                        AnimatedBuilder(
                          animation: _scan,
                          builder: (BuildContext ctx, _) {
                            final double v = _scan.value;
                            if (v <= 0 || v >= 1)
                              return const SizedBox.shrink();
                            return IgnorePointer(
                              child: Align(
                                alignment: Alignment(0, -1 + 2 * v),
                                child: Opacity(
                                  opacity:
                                      (1 - (v - 0.75).clamp(0.0, 1.0) * 4) *
                                      0.5,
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
