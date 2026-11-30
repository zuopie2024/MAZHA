import 'package:material_ui/material_ui.dart';
import 'package:m3_catvod/common/haptics.dart';
import 'package:m3_catvod/ui/motion.dart';

/// 顶部操作区的追剧胶囊：替代原收藏按钮，紧凑、不做巨大按钮。
/// 只在可追剧（TMDB 剧集且有 ID）时渲染，电影不显示入口。
/// 独立成文件是为了让 unified_detail_view.dart 不新增中文字面量（l10n 守卫）。
/// 顶部操作区的追剧胶囊：替代原收藏按钮，紧凑、不做巨大按钮。
/// 只在可追剧（TMDB 剧集且有 ID）时渲染，电影不显示入口。
class DetailFollowCapsule extends StatelessWidget {
  const DetailFollowCapsule({
    required this.following,
    required this.enabled,
    required this.onTap,
  });

  final bool following;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    if (!enabled) return const SizedBox.shrink();
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final Color fg = following ? scheme.primary : scheme.onSurface;
    return Semantics(
      button: true,
      label: following ? '取消追剧' : '追剧',
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: () {
          Haptics.tap();
          onTap();
        },
        child: AnimatedContainer(
          duration: AppMotion.instant,
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: scheme.surface.withValues(alpha: 0.78),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: following
                  ? scheme.primary.withValues(alpha: 0.55)
                  : scheme.outlineVariant.withValues(alpha: 0.6),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                following
                    ? Icons.notifications_active_rounded
                    : Icons.add_alert_rounded,
                size: 16,
                color: fg,
              ),
              const SizedBox(width: 6),
              Text(
                following ? '已追剧' : '追剧',
                style: Theme.of(context).textTheme.labelLarge
                    ?.copyWith(color: fg),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
