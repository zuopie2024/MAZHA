import 'package:flutter/widgets.dart';
import 'package:m3_catvod/common/haptics.dart';
import 'package:m3_catvod/ui/color.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/icons/glyph_icon.dart';
import 'package:m3_catvod/ui/liquid_glass.dart';
import 'package:m3_catvod/ui/shape.dart';
import 'package:m3_catvod/ui/surface.dart';
import 'package:m3_catvod/ui/typography.dart';
import 'package:m3_catvod/ui/widgets/confetti.dart';
import 'package:material_ui/material_ui.dart';

/// 订阅解析成功后的 Bottom Sheet：彩带 + 大勾 + 「已订阅 N 条」+「我知道了」。
///
/// 返回 true 表示用户点了「我知道了」——调用方据此直接回首页看效果，
/// 不再把人留在订阅页。
Future<bool?> showSubscribeSuccessSheet(
  BuildContext context, {
  required int siteCount,
  required int elapsedMs,
  required String sourceUrl,
}) {
  Haptics.success();
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    isDismissible: false,
    enableDrag: false,
    backgroundColor: Colors.transparent,
    builder: (_) => _SuccessSheet(
      siteCount: siteCount,
      elapsedMs: elapsedMs,
      sourceUrl: sourceUrl,
    ),
  );
}

class _SuccessSheet extends StatelessWidget {
  const _SuccessSheet({
    required this.siteCount,
    required this.elapsedMs,
    required this.sourceUrl,
  });

  final int siteCount;
  final int elapsedMs;
  final String sourceUrl;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final glass = LiquidGlassScope.of(context);
    final content = Stack(
        children: [
          const Positioned.fill(child: Confetti()),
          Padding(
            padding: EdgeInsets.fromLTRB(
              24,
              28,
              24,
              24 + MediaQuery.paddingOf(context).bottom,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 96,
                  height: 96,
                  decoration: ShapeDecoration(
                    color: colorScheme.primaryContainer,
                    shape: AppShape.all(28),
                  ),
                  child: Center(
                    child: GlyphIcon(
                      AppGlyphs.checkDouble,
                      size: 44,
                      color: colorScheme.onPrimaryContainer,
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  '已订阅 $siteCount 条',
                  style: AppTextStyle.title1.of(context, emphasized: true),
                ),
                const SizedBox(height: 8),
                Text(
                  '解析耗时 $elapsedMs ms · 现在回首页看效果',
                  textAlign: TextAlign.center,
                  style: AppTextStyle.subheadline.of(context).copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  sourceUrl,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyle.caption2.of(context).copyWith(
                    color: colorScheme.onSurfaceVariant.opacity60,
                  ),
                ),
                const SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: FilledButton(
                    onPressed: () {
                      Haptics.tap();
                      Navigator.of(context).pop(true);
                    },
                    child: Text(
                      '我知道了',
                      style: AppTextStyle.callout.of(context, emphasized: true),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    return glass
        ? LiquidGlass(
            style: LiquidGlassStyle.regular(colorScheme),
            borderRadius: AppRadius.top(28),
            child: content,
          )
        : Material(
            color: SurfaceLevel.page.colorOf(colorScheme),
            borderRadius: AppRadius.top(28),
            clipBehavior: Clip.antiAlias,
            child: content,
          );
  }
}
