import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../common/haptics.dart';
import '../../data/watchlist.dart';
import '../../metadata/tmdb_client.dart';
import '../../metadata/tmdb_models.dart';
import '../../providers/tmdb_providers.dart';
import '../motion.dart';
import '../typography.dart';
import '../widgets/tmdb_picture.dart';
import 'air_placeholder.dart';
import 'air_refresh_outcome.dart';
import 'package:m3_catvod/ui/expressive/expressive_refresh.dart';

/// 追剧列表内容区（P2D）。
///
/// 与 `WatchlistView` 的区别：这里**没有 Scaffold/AppBar**，只提供内容 + 一条
/// 刷新工具条，供「观看记录」页在第二个分区里直接嵌入，避免两套数据逻辑。
/// 数据仍然只来自 `WatchlistStore`（`watchlist.v1`），与观看历史互不读写。
class WatchlistPane extends ConsumerStatefulWidget {
  const WatchlistPane({super.key});

  @override
  ConsumerState<WatchlistPane> createState() => _WatchlistPaneState();
}

class _WatchlistPaneState extends ConsumerState<WatchlistPane> {
  bool _loading = true;
  bool _refreshing = false;
  bool _failed = false;
  String _error = '';

  @override
  void initState() {
    super.initState();
    Future<void>.microtask(_load);
  }

  Future<void> _load() async {
    await ref.read(watchlistStoreProvider.notifier).load();
    if (mounted) setState(() => _loading = false);
  }

  /// 逐条向 TMDB 查一次官方播出信息：真实请求，失败就标失败，不做假的成功。
  Future<void> _refreshAir() async {
    if (_refreshing) return;
    final List<FollowedShow> shows = ref.read(watchlistStoreProvider);
    if (shows.isEmpty) return;
    setState(() {
      _refreshing = true;
      _failed = false;
      _error = '';
    });
    final WatchlistStore store = ref.read(watchlistStoreProvider.notifier);
    // 冷启动时凭据还在异步加载：先等它落地，否则客户端是未配置态，不发请求。
    await ref.read(tmdbCredentialsProvider.future);
    final TmdbClient client = ref.read(tmdbClientProvider);
    if (!client.configured) {
      if (!mounted) return;
      setState(() {
        _refreshing = false;
        _failed = true;
        _error = 'TMDB 未配置，先到「影视资料来源」填 API Key';
      });
      return;
    }
    int failures = 0;
    for (final FollowedShow show in shows) {
      final TmdbInfo? info = await client.info(show.tmdbId, TmdbKind.tv);
      if (info == null) {
        failures++;
        continue;
      }
      await store.applyAir(show.tmdbId, info.nextEpisode);
    }
    if (!mounted) return;
    // 部分失败也要说：以前只有「全灭」才提示，三部没查成功时页面一声不响。
    final AirRefreshOutcome outcome = airRefreshOutcome(
      refreshed: shows.length - failures,
      failures: failures,
    );
    setState(() {
      _refreshing = false;
      _failed = outcome.failed;
      _error = outcome.detail;
    });
  }

  @override
  Widget build(BuildContext context) {
    final List<FollowedShow> shows = sortedFollowedShows(
      ref.watch(watchlistStoreProvider),
    );
    final ColorScheme scheme = Theme.of(context).colorScheme;
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
          child: Row(
            children: <Widget>[
              Text(
                shows.isEmpty ? '追剧' : '追剧 · ${shows.length} 部',
                style: AppTextStyle.caption1
                    .of(context)
                    .copyWith(color: scheme.onSurfaceVariant),
              ),
              const Spacer(),
              IconButton(
                tooltip: '刷新官方播出信息',
                visualDensity: VisualDensity.compact,
                onPressed: _refreshing ? null : _refreshAir,
                icon: _refreshing
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh_rounded, size: 20),
              ),
            ],
          ),
        ),
        Expanded(
          child: shows.isEmpty
              ? _emptyState(scheme)
              : ExpressiveRefresh(
                  onRefresh: _refreshAir,
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
                    itemCount: shows.length + (_failed ? 1 : 0),
                    separatorBuilder: (BuildContext _, int _) =>
                        const SizedBox(height: 10),
                    itemBuilder: (BuildContext context, int index) {
                      if (_failed && index == 0) {
                        return _failureNote(scheme);
                      }
                      final FollowedShow show =
                          shows[_failed ? index - 1 : index];
                      return _FollowRow(
                        show: show,
                        onRemove: () async {
                          unawaited(Haptics.tap());
                          await ref
                              .read(watchlistStoreProvider.notifier)
                              .remove(show.tmdbId);
                        },
                      );
                    },
                  ),
                ),
        ),
      ],
    );
  }

  Widget _emptyState(ColorScheme scheme) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              Icons.notifications_none_rounded,
              size: 40,
              color: scheme.onSurfaceVariant,
            ),
            const SizedBox(height: 12),
            Text('还没有追剧', style: AppTextStyle.title3.of(context)),
            const SizedBox(height: 6),
            Text(
              '在剧集详情页点「追剧」，这里会显示 TMDB 官方下一集播出信息。',
              textAlign: TextAlign.center,
              style: AppTextStyle.caption1
                  .of(context)
                  .copyWith(color: scheme.onSurfaceVariant, height: 1.5),
            ),
          ],
        ),
      ),
    );
  }

  Widget _failureNote(ColorScheme scheme) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: scheme.errorContainer.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        '播出信息没能全部更新${_error.isEmpty ? '' : '：$_error'}',
        style: AppTextStyle.caption1
            .of(context)
            .copyWith(color: scheme.onErrorContainer, height: 1.4),
      ),
    );
  }
}

class _FollowRow extends StatelessWidget {
  const _FollowRow({required this.show, required this.onRemove});

  final FollowedShow show;
  final Future<void> Function() onRemove;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final TmdbEpisodeAir episode = TmdbEpisodeAir(
      season: show.nextSeason,
      episode: show.nextEpisode,
      airDate: show.nextAirDate,
      name: show.nextName,
    );
    final String schedule = show.hasAir
        ? '${episode.code} · ${show.nextAirDate}'
        // 同 watchlist_view.dart：区分「还没查」与「查过但没有」。
        : airPlaceholder(airCheckedAt: show.airCheckedAt);
    return Material(
      color: scheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 10, 6, 10),
        child: Row(
          children: <Widget>[
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                width: 52,
                height: 78,
                child: show.posterUrl.isEmpty
                    ? ColoredBox(
                        color: scheme.surfaceContainerHighest,
                        child: Icon(
                          Icons.live_tv_rounded,
                          size: 20,
                          color: scheme.onSurfaceVariant,
                        ),
                      )
                    : TmdbPicture.fromUrl(url: show.posterUrl, label: '追剧海报'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    show.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyle.title3.of(context),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    schedule,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyle.caption1
                        .of(context)
                        .copyWith(
                          color: show.hasAir
                              ? scheme.primary
                              : scheme.onSurfaceVariant,
                          height: 1.3,
                        ),
                  ),
                  if (show.nextName.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 2),
                    Text(
                      show.nextName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyle.caption1
                          .of(context)
                          .copyWith(
                            color: scheme.onSurfaceVariant,
                            height: 1.3,
                          ),
                    ),
                  ],
                ],
              ),
            ),
            IconButton(
              tooltip: '取消追剧',
              onPressed: () => onRemove(),
              icon: const Icon(Icons.notifications_off_outlined, size: 20),
            ),
          ],
        ),
      ),
    );
  }
}
