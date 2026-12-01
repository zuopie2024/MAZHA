import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

import 'package:m3_catvod/metadata/tmdb_image_base.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/shape.dart';
import 'package:m3_catvod/ui/typography.dart';
import 'package:m3_catvod/ui/widgets/tmdb_picture.dart';

import 'detail_dynamic_colors.dart';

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
    this.accent,
    this.fadeColor,
    this.glassTint,
    this.compact = false,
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

  /// 作品主题色（P1-V1）。为 null 时用主题 primary，不猜。
  final Color? accent;

  /// Hero 收口色：与 Hero 底边处页面底色一致，毛玻璃才不会留横向接缝。
  final Color? fadeColor;

  /// P2J：玻璃带染色，由详情页动态配色表给出（与整页底色同源）。
  final Color? glassTint;

  /// 目标图形态（P1-V2）：只保留背景 + Logo + 片名，不单独摆海报卡。
  final bool compact;

  /// 显式传入的作品色（Theme 取不到时的兜底不影响语义）。
  Color? get accentColor => accent;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = context.colorScheme;
    // P1-V1：色源由详情页统一解析后传入；缺失就回落到主题色。
    final Color accent = accentColor ?? colorScheme.primary;
    final Color surfaceBase = fadeColor ?? colorScheme.surface;
    // P2I：毛玻璃本身也吃海报主色——只把页面底色当基底，混入一层 accent，
    // 让模糊带在暖/冷海报下呈现不同的渗色，而不是永远一块灰白玻璃。
    // 优先用详情页下发的玻璃染色，保证与整页底色、Hero 收口是同一块画布。
    final Color glass =
        glassTint ??
        Color.alphaBlend(accent.withValues(alpha: 0.10), surfaceBase);
    final String backdrop = backdropUrl.trim();
    final String logo = logoUrl.trim();
    final double parallax = (scrollOffset * 0.35).clamp(0.0, height * 0.5);

    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          if (backdrop.isNotEmpty)
            // P2G-B1：视差只改"绘制位置"，不改可见范围。
            // top 拉高 parallax、bottom 贴 0，图片实际高度 = height + parallax，
            // 所以在任何滚动进度下都不会在 Hero 底部露出图片边界。
            Positioned(
              top: -parallax,
              left: 0,
              right: 0,
              bottom: 0,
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
                    DetailDynamicScope.maybeOf(context)?.heroBackground ??
                        colorScheme.primaryContainer,
                    surfaceBase,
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
                  accent.withValues(alpha: 0.10),
                  accent.withValues(alpha: 0.03),
                  surfaceBase,
                ],
                stops: const <double>[0.0, 0.58, 1.0],
              ),
            ),
          ),
          // 轻毛玻璃融合带（P1-V4）：不再是一条 96dp 的固定贴片。
          // 三件事同时做，才没有矩形边缘：
          //   1) 模糊区自身用 ShaderMask 淡入淡出（上缘无边界，下缘收进页面底色）；
          //   2) 覆盖层纵向渐变从透明到接近不透明，延伸 200dp，跨过 Hero 底边；
          //   3) 底色 scrim 在底部已经收到 surface，毛玻璃底部与页面同色，接缝不可见。
          Positioned(
            left: 0,
            right: 0,
            bottom: -1,
            height: (height * 0.47).clamp(120.0, 280.0),
            child: ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (Rect bounds) {
                return const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: <Color>[
                    Color(0x00FFFFFF),
                    Color(0x66FFFFFF),
                    Color(0xFFFFFFFF),
                    Color(0xFFFFFFFF),
                  ],
                  stops: <double>[0.0, 0.34, 0.72, 1.0],
                ).createShader(bounds);
              },
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: <Color>[
                        glass.withValues(alpha: 0.0),
                        glass.withValues(alpha: 0.26),
                        glass.withValues(alpha: 0.52),
                        surfaceBase.withValues(alpha: 0.88),
                        surfaceBase,
                      ],
                      stops: const <double>[0.0, 0.28, 0.58, 0.82, 1.0],
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (compact)
            // 目标图（P1-V3）：Logo 是主视觉核心，水平居中并等比放大；
            // 有 Logo 就不再重复堆片名，只有没 Logo 时才用文字兜底。
            Positioned(
              left: 24,
              right: 24,
              bottom: 26,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  if (logo.isNotEmpty)
                    SizedBox(
                      height: 96,
                      width: width < 420 ? width - 96 : 360,
                      child: TmdbPicture(
                        urls: <String>[withTmdbSize(logo, heroLogoSize(width))],
                        label: '标志',
                        fit: BoxFit.contain,
                        alignment: Alignment.center,
                        showErrorLabel: false,
                      ),
                    )
                  else
                    Text(
                      title,
                      maxLines: 3,
                      textAlign: TextAlign.center,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyle.title1.of(context, emphasized: true),
                    ),
                  if (tagline.trim().isNotEmpty) ...<Widget>[
                    const SizedBox(height: 8),
                    Text(
                      tagline.trim(),
                      maxLines: 2,
                      textAlign: TextAlign.center,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyle.callout
                          .of(context)
                          .copyWith(color: colorScheme.onSurfaceVariant),
                    ),
                  ],
                ],
              ),
            )
          else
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
                                urls: <String>[
                                  withTmdbSize(logo, heroLogoSize(width)),
                                ],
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
                            style: AppTextStyle.caption1
                                .of(context)
                                .copyWith(
                                  color: accent.withValues(alpha: 0.95),
                                ),
                          ),
                        ],
                      ],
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
