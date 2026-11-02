import 'package:flutter/widgets.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/icons/glyph.dart';
import 'package:m3_catvod/ui/icons/glyph_icon.dart';
import 'package:m3_catvod/ui/shape.dart';
import 'package:m3_catvod/ui/typography.dart';
import 'package:m3_catvod/ui/widgets/flowing_background.dart';
import 'package:material_ui/material_ui.dart';

/// FlClash「仪表盘 → 状态块」同款：主色→三级色的**动态渐变**大卡片。
///
/// - 渐变会缓慢流动（12s 一轮，来回缓动，不抢视线）；
/// - 左上角状态胶囊的圆点：运行中是常亮绿灯（带光晕），未运行就熄灭成暗点；
/// - 底部三格指标，右侧一个图标。
class StatusBlock extends StatefulWidget {
  const StatusBlock({
    super.key,
    required this.title,
    required this.value,
    required this.unit,
    required this.statusText,
    required this.running,
    required this.glyph,
    this.metrics = const [],
    this.onTap,
  });

  final String title;
  final String value;
  final String unit;

  /// 「运行中 / 未订阅 / 解析失败」
  final String statusText;
  final bool running;
  final Glyph glyph;
  final List<StatusMetric> metrics;
  final VoidCallback? onTap;

  @override
  State<StatusBlock> createState() => _StatusBlockState();
}

class _StatusBlockState extends State<StatusBlock> {

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final foreground = colorScheme.onPrimary;

    final content = Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _StatusPill(
                text: widget.statusText,
                running: widget.running,
                color: foreground,
              ),
              const Spacer(),
              GlyphIcon(
                widget.glyph,
                size: 22,
                color: foreground.withValues(alpha: 0.9),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            widget.title,
            style: AppTextStyle.subheadline
                .of(context)
                .copyWith(color: foreground.withValues(alpha: 0.82)),
          ),
          const SizedBox(height: 2),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                widget.value,
                style: AppTextStyle.display
                    .of(context, emphasized: true)
                    .copyWith(color: foreground),
              ),
              const SizedBox(width: 6),
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  widget.unit,
                  style: AppTextStyle.subheadline
                      .of(context)
                      .copyWith(color: foreground.withValues(alpha: 0.8)),
                ),
              ),
            ],
          ),
          if (widget.metrics.isNotEmpty) ...[
            const SizedBox(height: 16),
            Row(
              children: [
                for (final (index, metric) in widget.metrics.indexed) ...[
                  if (index > 0)
                    Container(
                      width: 1,
                      height: 26,
                      color: foreground.withValues(alpha: 0.25),
                    ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            metric.value,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyle.callout
                                .of(context, emphasized: true)
                                .copyWith(color: foreground),
                          ),
                          Text(
                            metric.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyle.caption2
                                .of(context)
                                .copyWith(
                                  color: foreground.withValues(alpha: 0.7),
                                ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );

    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: AppRadius.all(26),
        onTap: widget.onTap,
        child: FlowingBackground(
          radius: 26,
          breathing: true,
          colors: [
            colorScheme.primary,
            colorScheme.tertiary,
            colorScheme.secondary,
          ],
          child: content,
        ),
      ),
    );
  }
}

class StatusMetric {
  const StatusMetric({required this.label, required this.value});

  final String label;
  final String value;
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({
    required this.text,
    required this.running,
    required this.color,
  });

  final String text;
  final bool running;
  final Color color;

  @override
  Widget build(BuildContext context) {
    // 运行中：实心绿灯 + 光晕；未运行：熄灭的暗点
    final led = running
        ? const Color(0xFF31E07B)
        : color.withValues(alpha: 0.35);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: ShapeDecoration(
        color: color.withValues(alpha: 0.18),
        shape: AppShape.full,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: ShapeDecoration(
              color: led,
              shape: AppShape.full,
              shadows: running
                  ? [
                      BoxShadow(
                        color: led.withValues(alpha: 0.85),
                        blurRadius: 8,
                        spreadRadius: 1,
                      ),
                    ]
                  : null,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            text,
            style: AppTextStyle.caption1
                .of(context, emphasized: true)
                .copyWith(color: color),
          ),
        ],
      ),
    );
  }
}
