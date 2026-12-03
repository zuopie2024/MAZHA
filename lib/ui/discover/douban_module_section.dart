import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:m3_catvod/common/haptics.dart';
import 'package:m3_catvod/diag/diag_log.dart';
import 'package:m3_catvod/ui/widgets/douban_cover_image.dart';
import 'package:m3_catvod/l10n/app_strings.dart';
import 'package:m3_catvod/metadata/douban_client.dart';
import 'package:m3_catvod/providers/douban_providers.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/typography.dart';
import 'package:m3_catvod/metadata/tmdb_module.dart';

/// 发现页的豆瓣榜单一栏（热门电影 / 热门剧集）。
///
/// 数据来自豆瓣网页自己用的免登接口 `j/search_subjects`：
/// 只有片名、评分、海报与条目 id，没有线路——点一张卡是拿片名去**站源搜索**，
/// 线路仍来自订阅里的站点，不在豆瓣数据上编造剧集。
///
/// 失败与空表都显示「暂无」，不生成榜单、不用 TMDB 顶替。
class DoubanModuleSection extends ConsumerWidget {
  const DoubanModuleSection({
    super.key,
    required this.kind,
    required this.titleKey,
    required this.onOpen,
    this.onMore,
  });

  /// `movie` 或 `tv`。
  final String kind;
  final String titleKey;
  final ValueChanged<DoubanHot> onOpen;

  /// 点标题右侧「更多」进榜单页继续翻页；为空时不显示这个入口
  /// （没有榜单页可去时不要摆一个点了没反应的按钮）。
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ColorScheme scheme = context.colorScheme;
    final AsyncValue<DoubanHotFeed> async = ref.watch(
      doubanHotProvider(kind),
    );
    final DoubanHotFeed? feed = async.value;
    final List<DoubanHot>? items = feed?.items;
    final bool loading = async.isLoading && feed == null;
    // 失败 ≠ 没有条目：前者是上游不给（不可达/限流/熔断），后者是它真的空。
    final bool unavailable = feed?.failed ?? false;

    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 12, 10),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    AppStrings.of(context).id(titleKey),
                    style: discoverModuleTitle(context),
                  ),
                ),
                if (loading)
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 1.8),
                  )
                else if (items == null || items.isEmpty)
                  TextButton(
                    onPressed: () {
                      Haptics.tap();
                      ref.invalidate(doubanHotProvider(kind));
                    },
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                    ),
                    child: Text(AppStrings.of(context).id('discover.retry')),
                  )
                else if (onMore != null)
                  // 栏里只有一页 20 条；想看后面的进榜单页翻页。
                  TextButton(
                    onPressed: () {
                      Haptics.tap();
                      onMore!();
                    },
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                    ),
                    child: Text(AppStrings.of(context).id('discover.more')),
                  ),
              ],
            ),
          ),
          if (loading)
            const _DoubanLoading()
          else if (items == null || items.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text(
                AppStrings.of(context).id(
                  unavailable
                      ? 'discover.doubanUnavailable'
                      : 'discover.doubanEmpty',
                ),
                style: AppTextStyle.caption1
                    .of(context)
                    .copyWith(color: scheme.onSurfaceVariant, height: 1.5),
              ),
            )
          else
            SizedBox(
              height: 196,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                itemCount: items.length,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (BuildContext context, int index) {
                  final DoubanHot item = items[index];
                  return _DoubanCard(item: item, onTap: () => onOpen(item));
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _DoubanCard extends StatelessWidget {
  const _DoubanCard({required this.item, required this.onTap});

  final DoubanHot item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = context.colorScheme;
    return GestureDetector(
      onTap: () {
        Haptics.tap();
        onTap();
      },
      child: SizedBox(
        width: 108,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: AspectRatio(
                aspectRatio: 2 / 3,
                child: item.coverUrl.isEmpty
                    ? ColoredBox(color: scheme.surfaceContainerHighest)
                    : Image(
                        image: DoubanCoverImage(item.coverUrl),
                        fit: BoxFit.cover,
                        errorBuilder: (
                          BuildContext _,
                          Object error,
                          StackTrace? __,
                        ) => ColoredBox(color: scheme.surfaceContainerHighest),
                      ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              item.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(height: 1.25, fontWeight: FontWeight.w600),
            ),
            if (item.hasScore)
              // 榜单接口不返回评价人数，`RatingBadgeRow` 的豆瓣徽标要求
              // votes ≥ 10 才渲染；这里用纯文本标注，宁可朴素也不编人数。
              Text(
                '豆瓣 ${double.parse(item.rate).toStringAsFixed(1)}',
                style: AppTextStyle.caption2
                    .of(context)
                    .copyWith(
                      color: scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
              ),
          ],
        ),
      ),
    );
  }
}

class _DoubanLoading extends StatelessWidget {
  const _DoubanLoading();

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = context.colorScheme;
    return SizedBox(
      height: 196,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: 4,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (_, _) => Container(
          width: 108,
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
    );
  }
}
