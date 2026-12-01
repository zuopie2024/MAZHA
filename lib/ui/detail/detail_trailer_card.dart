import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'package:m3_catvod/common/haptics.dart';
import 'package:m3_catvod/metadata/tmdb_models.dart';
import 'package:m3_catvod/ui/detail/detail_accent.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/feedback/message_capsule.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/icons/glyph_icon.dart';
import 'package:m3_catvod/ui/surface.dart';
import 'package:m3_catvod/ui/typography.dart';

import 'detail_dynamic_colors.dart';

/// 预告片入口（P2F 调整）。
///
/// 规则：
/// - **不再唤起任何第三方播放器/浏览器**，避免把用户甩出应用；
/// - TMDB 的预告片是 YouTube 页面地址，不是可直连的媒体流，应用内播放器播不了，
///   因此点击后只在应用内展示「不可在应用内播放」的说明，并允许复制原始链接；
/// - 数据本身完整保留（名称、平台、官方标记、原始链接）；
/// - 没有有效预告片时由调用方整块不渲染（本组件只负责「有就画」）。
class DetailTrailerCard extends StatelessWidget {
  const DetailTrailerCard({super.key, required this.video});

  final TmdbVideo video;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = context.colorScheme;
    // 预告片入口跟随作品主题色（缺图/低饱和时即主题 primary）。
    final Color accent = DetailAccentScope.colorOf(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Material(
        color: SurfaceLevel.block.colorOf(colorScheme),
        borderRadius: BorderRadius.circular(22),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _open(context),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
            child: Row(
              children: <Widget>[
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                  ),
                  child: GlyphIcon(
                    AppGlyphs.playPause(0),
                    size: 20,
                    color: accent,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        video.name.isEmpty ? '预告片' : video.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyle.callout.of(
                          context,
                          emphasized: true,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${video.site}${video.official ? ' · 官方' : ''} · 应用内暂不支持播放',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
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
      ),
    );
  }

  Future<void> _open(BuildContext context) async {
    unawaited(Haptics.tap());
    final ColorScheme scheme = Theme.of(context).colorScheme;
    await showModalBottomSheet<void>(
        context: context,
      showDragHandle: true,
      backgroundColor: DetailDynamicScope.of(context).surfaceElevated,
      builder: (BuildContext sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                video.name.isEmpty ? '预告片' : video.name,
                style: AppTextStyle.headline.of(sheetContext),
              ),
              const SizedBox(height: 6),
              Text(
                '来源 ${video.site}${video.official ? ' · 官方' : ''}',
                style: AppTextStyle.caption1
                    .of(sheetContext)
                    .copyWith(color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 12),
              Text(
                '这条预告片是 ${video.site} 的页面地址，'
                '应用内播放器只能播放站源给出的直连媒体流，所以这里没法直接播。'
                '原始链接会完整保留，可以复制后自行处理。',
                style: AppTextStyle.caption1
                    .of(sheetContext)
                    .copyWith(color: scheme.onSurfaceVariant, height: 1.6),
              ),
              const SizedBox(height: 16),
              Row(
                children: <Widget>[
                  Expanded(
                    child: FilledButton.tonal(
                      onPressed: () async {
                        await Clipboard.setData(
                          ClipboardData(text: video.watchUrl),
                        );
                        if (!sheetContext.mounted) {
                          return;
                        }
                        AppFeedback.success(context, '已复制预告片链接');
                        Navigator.of(sheetContext).pop();
                      },
                      child: const Text('复制链接'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(sheetContext).pop(),
                      child: const Text('关闭'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
