import 'package:material_ui/material_ui.dart';

import 'package:m3_catvod/common/haptics.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/icons/glyph_icon.dart';
import 'package:m3_catvod/ui/typography.dart';
import 'package:m3_catvod/ui/widgets/glass.dart';

/// MAZHA「关于」页（SOURCE-P3-2 页面职责调整）。
///
/// 影视详情已经独立成 `UnifiedDetailView`；这一页只介绍产品本身：
/// 顶部主视觉（Logo 预留位）+「简介」文案 +「支持」按钮。
///
/// 本轮刻意**不**做：真实 Logo、版本更新、用户协议、隐私政策、支付/捐赠跳转。
class AboutView extends StatelessWidget {
  const AboutView({super.key});

  static const String _intro =
      'MAZHA 是一个本地优先的影视聚合客户端。\n\n'
      '把多个站源的片源汇总到一处：一次搜索拿到全部结果，'
      '在一张统一的详情页里挑选来源、切换线路、选集播放。\n\n'
      '订阅解析、搜索与播放都在本机完成，不经过我们的服务器。';

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return Scaffold(
      backgroundColor: colorScheme.surface,
      body: Stack(
        children: <Widget>[
          ListView(
            padding: EdgeInsets.zero,
            children: <Widget>[
              _Hero(colorScheme: colorScheme),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 40),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '简介',
                      style: AppTextStyle.title1.of(context, emphasized: true),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      _intro,
                      style: AppTextStyle.body.of(context).copyWith(
                        color: colorScheme.onSurfaceVariant,
                        height: 1.6,
                      ),
                    ),
                    const SizedBox(height: 28),
                    SizedBox(
                      width: double.infinity,
                      height: 52,
                      child: FilledButton.icon(
                        onPressed: () {
                          Haptics.tap();
                          // 本轮只保留按钮视觉与位置：不接支付、捐赠或外链。
                          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                            const SnackBar(content: Text('支持入口尚未开放')),
                          );
                        },
                        icon: const GlyphIcon(AppGlyphs.check, size: 18),
                        label: const Text('支持'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          Positioned(
            top: 8,
            left: 8,
            child: SafeArea(
              child: GlassIconButton(
                glyph: AppGlyphs.arrowBack,
                tooltip: '返回',
                onPressed: () => Navigator.of(context).maybePop(),
              ),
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
  const _Hero({required this.colorScheme});

  final ColorScheme colorScheme;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 300,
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
                '影视聚合客户端',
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
                'Logo 预留',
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
