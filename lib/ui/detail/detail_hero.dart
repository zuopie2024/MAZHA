import 'package:material_ui/material_ui.dart';

import 'package:m3_catvod/metadata/tmdb_image_base.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/shape.dart';
import 'package:m3_catvod/ui/typography.dart';
import 'package:m3_catvod/ui/widgets/tmdb_picture.dart';

/// Hero 图片的尺寸档按**实际可用宽度**选择（P1-B5）。
///
/// 只改 TMDB 的尺寸段，不改域名与路径：自定义图片基址/代理/CDN 仍然透明可用。
/// 窄屏要 `w342`、常规要 `w500`、宽窗才要 `w1280`/`original`，
/// 避免在手机上请求 4K 背景图。
String heroBackdropSize(double width) {
  if (width >= 1100) return 'original';
  if (width >= 720) return 'w1280';
  return 'w780';
}

String heroPosterSize(double width) => width >= 720 ? 'w500' : 'w342';

String heroLogoSize(double width) => width >= 720 ? 'w500' : 'w300';

/// 沉浸式 Hero：背景图 + 海报 + Logo/标题，带滚动视差。
///
/// P1-B1/B2：
/// - 背景图按视口挑尺寸档，失败退回站源海报（`TmdbPicture` 的既有回退链）；
/// - 背景随滚动做小幅位移（视差），缩放与位移都在 `ClipRect` 内，不溢出;
/// - Logo 有则显示 Logo（`BoxFit.contain`），没有则用片名兜底；
/// - 片名始终可读（Logo 场景下用小字副标题，避免只剩图形无法识别）。
class DetailHero extends StatelessWidget {
  const DetailHero({
    super.key,
    required this.title,
    required this.tagline,
    required this.posterUrl,
    required this.backdropUrl,
    required this.logoUrl,
    required this.sourcePoster,
    required this.scrollOffset,
    required this.height,
    required this.width,
  });

  final String title;
  final String tagline;
  final String posterUrl;
  final String backdropUrl;
  final String logoUrl;
  final String sourcePoster;

  /// 当前滚动偏移（`SliverAppBar` 收起量为正），用于视差。
  final double scrollOffset;

  final double height;
  final double width;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = context.colorScheme;
    final String backdrop = backdropUrl.trim();
    final String logo = logoUrl.trim();
    final double parallax = (scrollOffset * 0.35).clamp(0.0, height * 0.5);

    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          if (backdrop.isNotEmpty)
            Transform.translate(
              offset: Offset(0, -parallax),
              child: TmdbPicture.fromUrl(
                url: withTmdbSize(backdrop, heroBackdropSize(width)),
                fallbackUrl: sourcePoster,
                label: '背景图',
              ),
            )
          else
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: <Color>[
                    colorScheme.primaryContainer,
                    colorScheme.surface,
                  ],
                ),
              ),
            ),
          // 保证标题/Logo 在任何背景上都可读。
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[
                  colorScheme.surface.withValues(alpha: 0.10),
                  colorScheme.surface.withValues(alpha: 0.92),
                ],
              ),
            ),
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 12,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                ClipRRect(
                  borderRadius: AppRadius.all(14),
                  child: SizedBox(
                    width: 96,
                    height: 140,
                    child: TmdbPicture.fromUrl(
                      url: withTmdbSize(posterUrl, heroPosterSize(width)),
                      fallbackUrl: sourcePoster,
                      label: '海报',
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        if (logo.isNotEmpty) ...<Widget>[
                          SizedBox(
                            height: 40,
                            width: double.infinity,
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: TmdbPicture(
                                urls: <String>[withTmdbSize(logo, heroLogoSize(width))],
                                label: '标志',
                                fit: BoxFit.contain,
                                showErrorLabel: false,
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyle.callout
                                .of(context)
                                .copyWith(color: colorScheme.onSurfaceVariant),
                          ),
                        ] else
                          Text(
                            title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyle.title1.of(
                              context,
                              emphasized: true,
                            ),
                          ),
                        if (tagline.trim().isNotEmpty) ...<Widget>[
                          const SizedBox(height: 4),
                          Text(
                            tagline.trim(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyle.caption1.of(context).copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
