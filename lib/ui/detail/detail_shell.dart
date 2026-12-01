import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart';

import 'package:m3_catvod/common/haptics.dart';
import 'package:m3_catvod/metadata/tmdb_models.dart';
import 'package:m3_catvod/ui/detail/detail_accent.dart';
import 'package:m3_catvod/ui/detail/detail_dynamic_colors.dart';
import 'package:m3_catvod/ui/motion.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/typography.dart';
import 'package:m3_catvod/ui/widgets/tmdb_picture.dart';

/// YXI-P1 详情页外壳（对齐目标设计稿的结构，不是 Material 卡片页）。
///
/// 五段：动态主题色背景 → 悬浮操作 → 主视觉 → 信息与快捷操作 → 胶囊分类 → 内容。
/// 所有颜色都来自 [DetailAccentScope]；缺图时它是主题 primary，页面不会变色失败。

/// 1) 整页动态主题色背景：上部作品色，向下过渡到 surface。
class DetailTintBackground extends StatelessWidget {
  const DetailTintBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = context.colorScheme;
    // P2J：整页底色直接读全局动态配色表——与 Hero 收口、玻璃染色同源，
    // 三处不再各自按不同浓度混色，横向色带与割裂线从根上消失。
    final DetailDynamicColors dyn =
        DetailDynamicScope.maybeOf(context) ??
        DetailDynamicColors.fallback(colorScheme);
    // P2H：整页氛围色必须由作品色驱动，而不是只在顶部窄带里染一层。
    // 三段：作品主色（顶部，Hero 收口处最浓）→ 辅助色（中段过渡）→ 暗部色（底部压暗）。
    final Color top = dyn.pageTop;
    final Color mid = dyn.pageMid;
    final Color bottom = dyn.pageBottom;
    return DecoratedBox(
      decoration: BoxDecoration(
        // P2J：前三成视口保持纯 pageTop —— Hero 收口、玻璃带末段与正文背景
        // 因此是同一个颜色，滚动到 Hero 底边不会再出现一条更浅的横带。
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[top, top, mid, bottom],
          stops: const <double>[0.0, 0.34, 0.66, 1.0],
        ),
      ),
      child: child,
    );
  }
}

/// 2) 顶部悬浮操作区：左返回，右搜索 / 分享。圆形浅色控件，没有 AppBar。
class DetailTopControls extends StatelessWidget {
  const DetailTopControls({
    super.key,
    required this.onBack,
    required this.favorite,
    this.onMore,
    this.onSearch,
    this.onShare,
    this.foreground,
  });

  final VoidCallback onBack;
  final Widget favorite;
  final VoidCallback? onMore;
  final VoidCallback? onSearch;
  final VoidCallback? onShare;
  final Color? foreground;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = context.colorScheme;
    // P2K.1：顶栏圆钮的图标用海报动态图标色，不再吃主题 onSurface。
    final Color fg =
        foreground ??
        DetailDynamicScope.maybeOf(context)?.iconPrimary ??
        colorScheme.onSurface;
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        child: Row(
          children: <Widget>[
            _CircleAction(
              icon: Icons.arrow_back_rounded,
              tooltip: '返回',
              foreground: fg,
              onTap: onBack,
            ),
            const Spacer(),
            favorite,
            if (onSearch != null) ...<Widget>[
              const SizedBox(width: 8),
              _CircleAction(
                icon: Icons.search_rounded,
                tooltip: '搜索',
                foreground: fg,
                onTap: onSearch!,
              ),
            ],
            if (onShare != null) ...<Widget>[
              const SizedBox(width: 8),
              _CircleAction(
                icon: Icons.ios_share_rounded,
                tooltip: '分享',
                foreground: fg,
                onTap: onShare!,
              ),
            ],
            if (onMore != null) ...<Widget>[
              const SizedBox(width: 8),
              _CircleAction(
                icon: Icons.more_horiz_rounded,
                tooltip: '更多操作',
                foreground: fg,
                onTap: onMore!,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 03) 搜索片源 + 两个图标按钮：一行三个控件，不拆行、不换位。
class DetailSearchSourceRow extends StatelessWidget {
  const DetailSearchSourceRow({
    super.key,
    required this.accent,
    required this.onSearch,
    required this.favoriteSlot,
    required this.onShare,
  });

  final Color accent;
  final VoidCallback onSearch;

  /// 收藏用真实控件（DetailFavoriteButton 自带状态），这里只留槽位。
  final Widget favoriteSlot;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final Brightness onAccent = ThemeData.estimateBrightnessForColor(accent);
    return Row(
      children: <Widget>[
        Expanded(
          child: Semantics(
            button: true,
            label: '搜索片源',
            child: GestureDetector(
              onTap: () {
                Haptics.tap();
                onSearch();
              },
              child: Container(
                height: 46,
                decoration: BoxDecoration(
                  color: accent,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    Icon(
                      Icons.search_rounded,
                      size: 20,
                      color: onAccent == Brightness.dark
                          ? Colors.black87
                          : Colors.white,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '搜索片源',
                      style: AppTextStyle.callout
                          .of(context, emphasized: true)
                          .copyWith(
                            color: onAccent == Brightness.dark
                                ? Colors.black87
                                : Colors.white,
                          ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        favoriteSlot,
        const SizedBox(width: 8),
        _CircleAction(
          icon: Icons.ios_share_rounded,
          tooltip: '分享',
          foreground: scheme.onSurface,
          onTap: onShare,
        ),
      ],
    );
  }
}

/// 07) 选集缩略图卡片：横向浏览，缩略图 + 集数 + 辅助信息，点按播放。
class DetailEpisodeCard extends StatelessWidget {
  const DetailEpisodeCard({
    super.key,
    required this.index,
    required this.title,
    required this.subtitle,
    required this.onPlay,
    this.thumbUrl = '',
    this.active = false,
    this.width = 150,
  });

  final int index;
  final String title;
  final String subtitle;
  final VoidCallback onPlay;
  final String thumbUrl;
  final bool active;
  final double width;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: '播放 $title',
      child: SizedBox(
        width: width,
        child: GestureDetector(
          onTap: () {
            Haptics.tap();
            onPlay();
          },
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: Stack(
                    fit: StackFit.expand,
                    children: <Widget>[
                      if (thumbUrl.isEmpty)
                        ColoredBox(
                          color:
                              DetailDynamicScope.maybeOf(context)
                                  ?.thumbnailPlaceholder ??
                              scheme.onSurface.withValues(alpha: 0.06),
                          child: Icon(
                            Icons.movie_outlined,
                            size: 20,
                            color:
                                DetailDynamicScope.maybeOf(context)?.iconPrimary ??
                                scheme.onSurfaceVariant,
                          ),
                        )
                      else
                        TmdbPicture.fromUrl(url: thumbUrl, label: '剧集缩略图'),
                      if (active)
                        ColoredBox(
                          color:
                              (DetailDynamicScope.maybeOf(context)
                                      ?.thumbnailSelected ??
                                  scheme.primary)
                              .withValues(alpha: 0.22),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyle.caption1.of(context).copyWith(
                  color:
                      DetailDynamicScope.maybeOf(context)?.textPrimary ??
                      scheme.onSurface,
                  height: 1.25,
                ),
              ),
              if (subtitle.isNotEmpty)
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyle.caption2.of(context).copyWith(
                    color:
                        DetailDynamicScope.maybeOf(context)?.textSecondary ??
                        scheme.onSurfaceVariant,
                    height: 1.2,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CircleAction extends StatelessWidget {
  const _CircleAction({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    required this.foreground,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: tooltip,
      child: Tooltip(
        message: tooltip,
        child: GestureDetector(
          onTap: () {
            Haptics.tap();
            onTap();
          },
          child: Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              // 浅色半透明胶囊，压在作品图上仍可读。
              color: Theme.of(context).colorScheme.surface
                  .withValues(alpha: 0.72),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 20, color: foreground),
          ),
        ),
      ),
    );
  }
}

/// 4) 核心快捷操作：播放/继续观看 + 收藏 +（可选）追更 + 更多。
///
/// 只放真实能力：没有播放回调就不显示播放按钮，没有追更能力就不显示追更。
class DetailQuickActions extends StatelessWidget {
  const DetailQuickActions({
    super.key,
    required this.onPlay,
    this.onFavorite,
    this.favorited = false,
    this.favoriteSlot,
    this.onFollow,
    this.followed = false,
    this.onMore,
    this.playLabel = '播放',
  });

  final VoidCallback onPlay;
  final VoidCallback? onFavorite;
  final bool favorited;

  /// 传入真实收藏控件（`DetailFavoriteButton`）时优先用它，
  /// 避免"快捷区收藏"与"顶栏收藏"两个入口各自记账。
  final Widget? favoriteSlot;
  final VoidCallback? onFollow;
  final bool followed;
  final VoidCallback? onMore;
  final String playLabel;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = context.colorScheme;
    final Color accent = DetailAccentScope.colorOf(context);
    final Color onAccent =
        ThemeData.estimateBrightnessForColor(accent) == Brightness.dark
        ? const Color(0xFFFFFFFF)
        : colorScheme.onSurface;
    return Row(
      children: <Widget>[
        Expanded(
          child: GestureDetector(
            onTap: () {
              Haptics.tap();
              onPlay();
            },
            child: Container(
              height: 46,
              decoration: BoxDecoration(
                color: accent,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Icon(Icons.play_arrow_rounded, size: 22, color: onAccent),
                  const SizedBox(width: 6),
                  Text(
                    playLabel,
                    style: AppTextStyle.callout
                        .of(context, emphasized: true)
                        .copyWith(color: onAccent),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (favoriteSlot != null) ...<Widget>[
          const SizedBox(width: 8),
          favoriteSlot!,
        ] else if (onFavorite != null) ...<Widget>[
          const SizedBox(width: 8),
          _SoftPill(
            icon: favorited
                ? Icons.favorite_rounded
                : Icons.favorite_border_rounded,
            label: favorited ? '已收藏' : '收藏',
            active: favorited,
            onTap: onFavorite!,
          ),
        ],
        if (onFollow != null) ...<Widget>[
          const SizedBox(width: 8),
          _SoftPill(
            icon: followed
                ? Icons.notifications_active_rounded
                : Icons.notifications_none_rounded,
            label: followed ? '追更中' : '追更',
            active: followed,
            onTap: onFollow!,
          ),
        ],
        if (onMore != null) ...<Widget>[
          const SizedBox(width: 8),
          _SoftPill(icon: Icons.more_horiz_rounded, onTap: onMore!),
        ],
      ],
    );
  }
}

class _SoftPill extends StatelessWidget {
  const _SoftPill({
    required this.icon,
    this.label,
    this.active = false,
    required this.onTap,
  });

  final IconData icon;
  final String? label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = context.colorScheme;
    // P2K.1：胶囊段用动态语义色（选中实底 / 未选中弱底 / 前景 / 描边）。
    final DetailDynamicColors? dyn = DetailDynamicScope.maybeOf(context);
    final Color accent = dyn?.accent ?? DetailAccentScope.colorOf(context);
    final Color bg = active
        ? (dyn?.accentFill ?? accent.withValues(alpha: 0.20))
        : (dyn?.chipBackground ??
              colorScheme.onSurface.withValues(alpha: 0.08));
    final Color fg = active
        ? accent
        : (dyn?.textPrimary ?? colorScheme.onSurface);
    return Semantics(
      button: true,
      label: label ?? '更多',
      child: GestureDetector(
        onTap: () {
          Haptics.tap();
          onTap();
        },
        child: Container(
          height: 46,
          padding: EdgeInsets.symmetric(horizontal: label == null ? 14 : 16),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            children: <Widget>[
              Icon(icon, size: 20, color: fg),
              if (label != null) ...<Widget>[
                const SizedBox(width: 6),
                Text(
                  label!,
                  style: AppTextStyle.callout.of(context).copyWith(color: fg),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 5) 内容分类胶囊栏：圆润胶囊、选中实心、未选中弱化。不是 TabBar。
class DetailCapsuleTabs extends StatelessWidget {
  const DetailCapsuleTabs({
    super.key,
    required this.tabs,
    required this.index,
    required this.onSelect,
  });

  final List<String> tabs;
  final int index;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    // P2K.1：分组胶囊用动态语义色（选中实底 + onAccent，未选中弱底 + 次文字）。
    final DetailDynamicColors dyn =
        DetailDynamicScope.maybeOf(context) ??
        DetailDynamicColors.fallback(context.colorScheme);
    return SizedBox(
      height: 40,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: tabs.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (BuildContext context, int i) {
          final bool selected = i == index;
          return GestureDetector(
            onTap: () {
              Haptics.tap();
              onSelect(i);
            },
            child: AnimatedContainer(
              duration: AppMotion.instant,
              curve: Curves.easeOutCubic,
              padding: const EdgeInsets.symmetric(horizontal: 18),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: selected ? dyn.accent : dyn.chipBackground,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                tabs[i],
                style: AppTextStyle.callout.of(context, emphasized: selected)
                    .copyWith(
                      color: selected ? dyn.onAccent : dyn.textSecondary,
                    ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// 6) 单集横向行：左缩略图、中间集数/标题/辅助信息、右侧播放与更多。
class DetailEpisodeRow extends StatelessWidget {
  const DetailEpisodeRow({
    super.key,
    required this.index,
    required this.title,
    required this.subtitle,
    required this.onPlay,
    required this.onMore,
    this.thumbUrl = '',
    this.active = false,
  });

  final int index;
  final String title;
  final String subtitle;
  final String thumbUrl;
  final bool active;
  final VoidCallback onPlay;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final DetailDynamicColors dyn =
        DetailDynamicScope.maybeOf(context) ??
        DetailDynamicColors.fallback(context.colorScheme);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: <Widget>[
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(
              width: 84,
              height: 48,
              child: thumbUrl.isEmpty
                  ? ColoredBox(
                      color: dyn.thumbnailPlaceholder,
                      child: Icon(
                        Icons.movie_outlined,
                        size: 18,
                        color: dyn.iconPrimary,
                      ),
                    )
                  : TmdbPicture.fromUrl(url: thumbUrl, label: '剧集缩略图'),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyle.callout
                      .of(context, emphasized: active)
                      .copyWith(
                        color: active ? dyn.thumbnailSelected : dyn.textPrimary,
                      ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyle.caption1
                      .of(context)
                      .copyWith(color: dyn.textSecondary),
                ),
              ],
            ),
          ),
          _CircleAction(
            icon: Icons.play_arrow_rounded,
            tooltip: '播放第 $index 集',
            foreground: dyn.iconPrimary,
            onTap: onPlay,
          ),
          const SizedBox(width: 8),
          _CircleAction(
            icon: Icons.more_horiz_rounded,
            tooltip: '第 $index 集更多操作',
            foreground: dyn.iconSecondary,
            onTap: onMore,
          ),
        ],
      ),
    );
  }
}

/// 3) 出品方/平台一行（参考图里的 "An Apple Original" 位置）。
class DetailStudioLine extends StatelessWidget {
  const DetailStudioLine({super.key, required this.studios});

  final List<TmdbRef> studios;

  @override
  Widget build(BuildContext context) {
    if (studios.isEmpty) return const SizedBox.shrink();
    final ColorScheme colorScheme = context.colorScheme;
    final String text = studios
        .take(2)
        .map((TmdbRef r) => r.name)
        .where((String n) => n.isNotEmpty)
        .join(' · ');
    if (text.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Text(
        text,
        textAlign: TextAlign.center,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AppTextStyle.caption1
            .of(context)
            .copyWith(color: colorScheme.onSurfaceVariant),
      ),
    );
  }
}
