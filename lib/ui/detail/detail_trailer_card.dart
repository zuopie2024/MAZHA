import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:m3_catvod/common/haptics.dart';
import 'package:m3_catvod/metadata/tmdb_models.dart';
import 'package:m3_catvod/ui/detail/detail_accent.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/icons/glyph_icon.dart';
import 'package:m3_catvod/ui/surface.dart';
import 'package:m3_catvod/ui/typography.dart';

/// 预告片入口（P1-D2）。
///
/// 决策二：
/// - **只做系统外链**，不内嵌播放、不占播放器；
/// - 必须显示有效预告片的来源与平台（`YouTube`）与官方标记；
/// - 没有有效预告片时由调用方整块不渲染（本组件只负责「有就画」）；
/// - 打开失败要给出可理解的反馈，而不是静默失败。
class DetailTrailerCard extends StatelessWidget {
  const DetailTrailerCard({super.key, required this.video});

  final TmdbVideo video;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = context.colorScheme;
    // P1-V1：预告片入口跟随作品主题色（缺图/低饱和时即主题 primary）。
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
                        '${video.site}${video.official ? ' · 官方' : ''} · 在系统浏览器打开',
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
    final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(
      context,
    );
    void fail() {
      messenger?.showSnackBar(
        const SnackBar(content: Text('没能打开系统浏览器，可以复制链接手动打开')),
      );
    }

    try {
      final bool opened = await launchUrl(
        Uri.parse(video.watchUrl),
        mode: LaunchMode.externalApplication,
      );
      if (!opened) {
        fail();
      }
    } catch (_) {
      fail();
    }
  }
}
