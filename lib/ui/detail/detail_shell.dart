import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart';

import 'package:m3_catvod/common/haptics.dart';
import 'package:m3_catvod/metadata/tmdb_models.dart';
import 'package:m3_catvod/ui/detail/detail_accent.dart';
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
    final Color accent = DetailAccentScope.colorOf(context);
    final bool dark = colorScheme.brightness == Brightness.dark;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            // P1-V4：顶部不再压重色 —— Hero 自带作品色并靠毛玻璃收口；
            // 这里若仍是 0.85 的浓色，Hero 底边就会出现明显横向断层。
            // 改为低浓度过渡：只让下方页面带一点作品色，不制造接缝。
            Color.alphaBlend(
              accent.withValues(alpha: dark ? 0.16 : 0.20),
              colorScheme.surface,
            ),
            Color.alphaBlend(
              accent.withValues(alpha: dark ? 0.10 : 0.12),
              colorScheme.surface,
            ),
            colorScheme.surface,
          ],
          stops: const <double>[0.0, 0.46, 0.86],
        ),
      ),
      child: child,
    );
  }
}

/// 2) 顶部悬浮操作区：左返回，右收藏 + 更多。圆形浅色控件，没有 AppBar。
class DetailTopControls extends StatelessWidget {
  const DetailTopControls({
    super.key,
    required this.onBack,
    required this.favorite,
    this.onMore,
    this.foreground,
  });

  final VoidCallback onBack;
  final Widget favorite;
  final VoidCallback? onMore;
  final Color? foreground;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = context.colorScheme;
    final Color fg = foreground ?? colorScheme.onSurface;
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
    final Color accent = DetailAccentScope.colorOf(context);
    final Color bg = active
        ? accent.withValues(alpha: 0.20)
        : colorScheme.onSurface.withValues(alpha: 0.08);
    final Color fg = active ? accent : colorScheme.onSurface;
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
    final ColorScheme colorScheme = context.colorScheme;
    final Color accent = DetailAccentScope.colorOf(context);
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
                color: selected
                    ? colorScheme.onSurface.withValues(alpha: 0.92)
                    : colorScheme.onSurface.withValues(alpha: 0.07),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                tabs[i],
                style: AppTextStyle.callout
                    .of(context, emphasized: selected)
                    .copyWith(
                      color: selected
                          ? colorScheme.surface
                          : colorScheme.onSurface,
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
    final ColorScheme colorScheme = context.colorScheme;
    final Color accent = DetailAccentScope.colorOf(context);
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
                      color: colorScheme.onSurface.withValues(alpha: 0.08),
                      child: Icon(
                        Icons.movie_outlined,
                        size: 18,
                        color: colorScheme.onSurfaceVariant,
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
                      .copyWith(color: active ? accent : colorScheme.onSurface),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyle.caption1
                      .of(context)
                      .copyWith(color: colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          _CircleAction(
            icon: Icons.play_arrow_rounded,
            tooltip: '播放第 $index 集',
            foreground: colorScheme.onSurface,
            onTap: onPlay,
          ),
          const SizedBox(width: 8),
          _CircleAction(
            icon: Icons.more_horiz_rounded,
            tooltip: '第 $index 集更多操作',
            foreground: colorScheme.onSurface,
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
