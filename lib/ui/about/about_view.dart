import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

import 'package:m3_catvod/common/haptics.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/icons/glyph_icon.dart';
import 'package:m3_catvod/l10n/app_strings.dart';
import 'package:m3_catvod/ui/typography.dart';
import 'package:m3_catvod/ui/widgets/glass.dart';

/// MAZHA「关于」页（SOURCE-P3-2 页面职责调整）。
///
/// 影视详情已经独立成 `UnifiedDetailView`；这一页只介绍产品本身：
/// 顶部主视觉（Logo 预留位）+「简介」文案 +「支持」按钮。
///
/// 本轮刻意**不**做：真实 Logo、版本更新、用户协议、隐私政策、支付/捐赠跳转。
AppStrings _s(BuildContext context) => AppStrings.of(context);

class AboutView extends StatelessWidget {
  const AboutView({super.key, this.embedded = false, this.controller});

  /// 抽屉（`openAboutSheet`）内嵌时置 true：不再自带 Scaffold 与返回按钮。
  final bool embedded;

  /// 由 `DraggableScrollableSheet` 提供的滚动控制器。
  final ScrollController? controller;

  static String _introOf(AppStrings strings) =>
      "\${strings.id('about.intro1')}\n\n"
      "\${strings.id('about.intro3')}\n\n"
      "\${strings.id('about.intro2')}\n\n"
      "\${strings.id('about.intro4')}";

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final Widget body = ListView(
      controller: controller,
      padding: EdgeInsets.zero,
      children: <Widget>[
        _Hero(colorScheme: colorScheme, compact: embedded),
        _AboutContent(intro: _introOf(AppStrings.of(context))),
      ],
    );
    if (embedded) return body;
    return Scaffold(
      backgroundColor: colorScheme.surface,
      body: Stack(
        children: <Widget>[
          body,
          Positioned(
            top: 8,
            left: 8,
            child: SafeArea(
              child: GlassIconButton(
                glyph: AppGlyphs.arrowBack,
                tooltip: _s(context).id('common.back'),
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 以历史版本的抽屉交互打开「关于」（SOURCE-P3-3 §6）：
/// 非透明路由 + 背景模糊 + `DraggableScrollableSheet` + 顶部圆角 + 上滑入场 + 彩纸。
Future<void> openAboutSheet(BuildContext context) {
  Haptics.tap();
  return Navigator.of(context, rootNavigator: true).push<void>(
    PageRouteBuilder<void>(
      opaque: false,
      barrierDismissible: true,
      barrierColor: Colors.black.withValues(alpha: 0.18),
      transitionDuration: const Duration(milliseconds: 300),
      reverseTransitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (BuildContext context, _, _) => const _AboutSheet(),
      transitionsBuilder:
          (BuildContext context, Animation<double> animation, _, Widget child) {
            final CurvedAnimation curved = CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
              reverseCurve: Curves.easeInCubic,
            );
            return SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 1),
                end: Offset.zero,
              ).animate(curved),
              child: FadeTransition(opacity: curved, child: child),
            );
          },
    ),
  );
}

class _AboutSheet extends StatefulWidget {
  const _AboutSheet();

  @override
  State<_AboutSheet> createState() => _AboutSheetState();
}

class _AboutSheetState extends State<_AboutSheet> {
  static const BorderRadius _radius = BorderRadius.vertical(
    top: Radius.circular(28),
  );

  double _drag = 0;

  void _onDragUpdate(DragUpdateDetails details) {
    _drag += details.delta.dy;
  }

  void _onDragEnd(DragEndDetails details) {
    final bool farEnough = _drag > 80;
    final bool fast = details.primaryVelocity != null && details.primaryVelocity! > 600;
    if (farEnough || fast) Navigator.of(context).maybePop();
    _drag = 0;
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = context.colorScheme;
    return Stack(
      children: <Widget>[
        // 背景模糊：路由本身透明，Blur 直接作用在下层页面上。
        Positioned.fill(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
            child: ColoredBox(
              color: colorScheme.scrim.withValues(alpha: 0.12),
            ),
          ),
        ),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onVerticalDragUpdate: _onDragUpdate,
          onVerticalDragEnd: _onDragEnd,
          child: DraggableScrollableSheet(
          initialChildSize: 0.78,
          minChildSize: 0.55,
          maxChildSize: 0.98,
          snap: true,
          snapSizes: const <double>[0.78, 0.98],
          builder: (BuildContext context, ScrollController controller) {
            return ClipRRect(
              borderRadius: _radius,
              child: Material(
                color: colorScheme.surface,
                child: Stack(
                  children: <Widget>[
                    AboutView(embedded: true, controller: controller),
                    const Positioned.fill(
                      child: IgnorePointer(child: _Confetti()),
                    ),
                    Positioned(
                      top: 10,
                      left: 0,
                      right: 0,
                      child: Center(
                        child: Container(
                          width: 36,
                          height: 4,
                          decoration: BoxDecoration(
                            color: colorScheme.outlineVariant,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
        ),
        Positioned(
          top: 2,
          right: 6,
          child: IconButton(
            icon: const Icon(Icons.close_rounded),
            tooltip: _s(context).id('about.close'),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
        ),
      ],
    );
  }
}

/// 轻量节日彩纸：一次播放、约 1.2 s、从上沿散落，不循环、不吃事件。
class _Confetti extends StatefulWidget {
  const _Confetti();

  @override
  State<_Confetti> createState() => _ConfettiState();
}

class _ConfettiState extends State<_Confetti>
    with SingleTickerProviderStateMixin {
  // 打开期间循环飘落；关闭（dispose）即停并释放，不残留 Ticker。
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 6000),
  )..repeat();
  late final List<_Piece> _pieces = _buildPieces();

  static List<_Piece> _buildPieces() {
    final math.Random random = math.Random(20261112);
    return List<_Piece>.generate(26, (int i) {
      return _Piece(
        x: random.nextDouble(),
        delay: random.nextDouble() * 0.35,
        drift: (random.nextDouble() - 0.5) * 0.12,
        size: 4 + random.nextDouble() * 5,
        hue: random.nextDouble(),
        spin: (random.nextDouble() - 0.5) * 6,
      );
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = context.colorScheme;
    return AnimatedBuilder(
      animation: _controller,
      builder: (BuildContext context, _) {
        return CustomPaint(
          painter: _ConfettiPainter(
            progress: Curves.easeOut.transform(_controller.value),
            pieces: _pieces,
            colors: <Color>[
              colorScheme.primary,
              colorScheme.tertiary,
              colorScheme.secondary,
              colorScheme.primaryContainer,
            ],
          ),
        );
      },
    );
  }
}

class _Piece {
  const _Piece({
    required this.x,
    required this.delay,
    required this.drift,
    required this.size,
    required this.hue,
    required this.spin,
  });

  final double x;
  final double delay;
  final double drift;
  final double size;
  final double hue;
  final double spin;
}

class _ConfettiPainter extends CustomPainter {
  const _ConfettiPainter({
    required this.progress,
    required this.pieces,
    required this.colors,
  });

  final double progress;
  final List<_Piece> pieces;
  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint();
    for (final _Piece piece in pieces) {
      final double t = ((progress - piece.delay) / (1 - piece.delay)).clamp(
        0.0,
        1.0,
      );
      if (t <= 0 || t >= 1) continue;
      final double y = -12 + t * (size.height * 0.45);
      final double x = (piece.x + piece.drift * t) * size.width;
      paint.color = colors[(piece.hue * colors.length).floor() % colors.length]
          .withValues(alpha: (1 - t) * 0.9);
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(piece.spin * t);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset.zero,
            width: piece.size,
            height: piece.size * 0.55,
          ),
          const Radius.circular(1.5),
        ),
        paint,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _ConfettiPainter oldDelegate) =>
      oldDelegate.progress != progress;
}

/// 简介正文 + 「支持」按钮（页面与抽屉共用同一份内容）。
class _AboutContent extends StatelessWidget {
  const _AboutContent({required this.intro});

  final String intro;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = context.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 40),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(_s(context).id('about.intro'), style: AppTextStyle.title1.of(context, emphasized: true)),
          const SizedBox(height: 10),
          Text(
            intro,
            style: AppTextStyle.body.of(context).copyWith(
              color: colorScheme.onSurfaceVariant,
              height: 1.6,
            ),
          ),
          const SizedBox(height: 28),
          Text(
            _s(context).id('about.metadataLegacy'),
            style: AppTextStyle.caption1.of(context).copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            height: 52,
            child: FilledButton.icon(
              onPressed: () {
                Haptics.tap();
                // 本轮只保留按钮视觉与位置：不接支付、捐赠或外链。
                ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                  SnackBar(content: Text(_s(context).id('about.supportLocked'))),
                );
              },
              icon: const GlyphIcon(AppGlyphs.check, size: 18),
              label: Text(_s(context).id('about.support')),
            ),
          ),
        ],
      ),
    );
  }
}

/// 顶部主视觉：品牌色渐变 + Logo 预留框。
///
/// 这里**不放**任何临时 Logo 图形或文字标志，只留一个中性的圆角框，
/// 等正式 Logo 定稿后替换 `_LogoSlot` 内部即可。
class _Hero extends StatelessWidget {
  const _Hero({required this.colorScheme, this.compact = false});

  final ColorScheme colorScheme;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: compact ? 236 : 300,
      decoration: BoxDecoration(
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(28)),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            colorScheme.primaryContainer,
            colorScheme.primary.withValues(alpha: 0.24),
            colorScheme.surface,
          ],
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const _LogoSlot(),
              const SizedBox(height: 14),
              Text(
                'MAZHA',
                style: AppTextStyle.title2.of(context, emphasized: true),
              ),
              const SizedBox(height: 4),
              Text(
                _s(context).id('about.tagline'),
                style: AppTextStyle.caption1.of(
                  context,
                ).copyWith(color: colorScheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Logo 预留位：虚线框 + 说明文字，明确"尚未定稿"。
class _LogoSlot extends StatelessWidget {
  const _LogoSlot();

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return CustomPaint(
      painter: _DashedBorderPainter(
        color: colorScheme.outline.withValues(alpha: 0.6),
        radius: 26,
      ),
      child: SizedBox(
        width: 104,
        height: 104,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              GlyphIcon(
                AppGlyphs.add,
                size: 20,
                color: colorScheme.onSurfaceVariant,
              ),
              const SizedBox(height: 4),
              Text(
                _s(context).id('about.logoPreview'),
                style: AppTextStyle.caption2.of(
                  context,
                ).copyWith(color: colorScheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DashedBorderPainter extends CustomPainter {
  const _DashedBorderPainter({required this.color, required this.radius});

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(radius),
    );
    final path = Path()..addRRect(rrect);
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      const dash = 7.0;
      const gap = 6.0;
      while (distance < metric.length) {
        final next = (distance + dash).clamp(0.0, metric.length);
        canvas.drawPath(metric.extractPath(distance, next), paint);
        distance = next + gap;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedBorderPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.radius != radius;
}
