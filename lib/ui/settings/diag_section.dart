import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/icons/glyph_icon.dart';
import 'package:m3_catvod/ui/shape.dart';
import 'package:m3_catvod/ui/surface.dart';
import 'package:m3_catvod/ui/typography.dart';
import 'package:m3_catvod/ui/settings/diag_view.dart';
import 'package:material_ui/material_ui.dart';

/// SOURCE-P2-08B2-2：设置页里的「播放诊断」入口。
///
/// 与主题页其它卡片同构（Material 3 圆角卡片 + glyph 标题 + 一行说明），
/// 点进去才是管理页 —— 不在主导航里增加入口。
class DiagSection extends StatelessWidget {
  const DiagSection({super.key});

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = context.colorScheme;
    return Material(
      color: SurfaceLevel.card.colorOf(colorScheme),
      borderRadius: AppRadius.all(18),
      child: InkWell(
        borderRadius: AppRadius.all(18),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const DiagView()),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
          child: Row(
            children: <Widget>[
              GlyphIcon(
                AppGlyphs.logs,
                size: 18,
                color: colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '播放诊断',
                      style: AppTextStyle.headline.of(context, emphasized: true),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '本地记录 · 开关 · 导出 · 清空',
                      style: AppTextStyle.caption1
                          .of(context)
                          .copyWith(color: colorScheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              GlyphIcon(
                AppGlyphs.chevronForward,
                size: 18,
                color: colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
