import 'package:material_ui/material_ui.dart';

import '../../metadata/tmdb_models.dart';
import '../motion.dart';
import '../typography.dart';
import '../widgets/tmdb_picture.dart';

/// 详情页 05 段：官方播出信息横条 + 追剧开关（YXI-P2）。
///
/// 数据只来自 TMDB 的 `next_episode_to_air`：
/// * 有官方下一集 → 显示季集、官方日期、集名、缩略图（有则显示）；
/// * 没有下一集但已查询过 → 明确写「暂无官方播出安排」，不预测；
/// * 查询失败 → 写「暂时取不到」，同样不猜；
/// * 加载中 → 写「正在查询」。
///
/// 电影不渲染本组件（由调用方判断）。
class DetailAirBar extends StatelessWidget {
  const DetailAirBar({
    super.key,
    required this.next,
    required this.following,
    required this.onToggleFollow,
    this.loading = false,
    this.failed = false,
    this.checked = false,
    this.showFollowAction = true,
  });

  /// TMDB 官方下一集；null 表示没有（或还没拿到）。
  final TmdbEpisodeAir? next;

  /// 是否已追剧。
  final bool following;
  final VoidCallback onToggleFollow;

  /// 正在向 TMDB 查询（详情还没回来）。
  final bool loading;

  /// 查询失败（网络/鉴权）。
  final bool failed;

  /// 已经拿到过 TMDB 响应（用于区分「还没查」与「确实没有」）。
  final bool checked;

  /// 为 false 时只显示播出信息，不渲染右侧追剧胶囊（关注入口在顶部操作区）。
  final bool showFollowAction;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final TextTheme text = Theme.of(context).textTheme;
    final TmdbEpisodeAir? episode = next;

    final String headline;
    final String detail;
    if (episode != null && episode.hasAirDate) {
      headline = <String>[
        if (episode.code.isNotEmpty) episode.code,
        episode.airDate,
      ].join(' · ');
      detail = episode.name.isEmpty ? '官方播出日期' : episode.name;
    } else if (failed) {
      headline = '播出信息暂时取不到';
      detail = 'TMDB 没有返回数据，稍后再试';
    } else if (loading) {
      headline = '正在查询官方播出信息';
      detail = '只使用 TMDB 官方数据';
    } else if (checked) {
      headline = '暂无官方播出安排';
      detail = 'TMDB 没有给出下一集日期';
    } else {
      headline = '官方播出信息';
      detail = '关注后再确认下一集';
    }

    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
      decoration: BoxDecoration(
        color: scheme.onSurface.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: <Widget>[
          if (episode != null && episode.stillUrl.isNotEmpty)
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                width: 72,
                height: 40,
                child: TmdbPicture.fromUrl(
                  url: episode.stillUrl,
                  label: '下一集剧照',
                ),
              ),
            )
          else
            Icon(
              Icons.event_available_rounded,
              size: 20,
              color: scheme.onSurfaceVariant,
            ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  headline,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyle.caption1
                      .of(context, emphasized: true)
                      .copyWith(height: 1.2),
                ),
                const SizedBox(height: 2),
                Text(
                  detail,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyle.caption2
                      .of(context)
                      .copyWith(color: scheme.onSurfaceVariant, height: 1.2),
                ),
              ],
            ),
          ),
          if (showFollowAction) ...<Widget>[
            const SizedBox(width: 8),
            Semantics(
              button: true,
              label: following ? '取消追剧' : '追剧',
              child: InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: onToggleFollow,
                child: AnimatedContainer(
                  duration: AppMotion.instant,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: following
                        ? scheme.primary.withValues(alpha: 0.16)
                        : scheme.onSurface.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(
                        following
                            ? Icons.notifications_active_rounded
                            : Icons.add_alert_rounded,
                        size: 16,
                        color: following
                            ? scheme.primary
                            : scheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        following ? '已追剧' : '追剧',
                        style: text.labelMedium?.copyWith(
                          color: following
                              ? scheme.primary
                              : scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
