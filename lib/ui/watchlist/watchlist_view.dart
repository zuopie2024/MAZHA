import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/watchlist.dart';
import '../../metadata/tmdb_client.dart';
import '../../metadata/tmdb_models.dart';
import '../../providers/tmdb_providers.dart';
import '../motion.dart';
import '../typography.dart';
import '../../common/haptics.dart';
import '../widgets/tmdb_picture.dart';
import '../../providers/catvod_providers.dart';
import '../detail/unified_detail_view.dart';
import '../navigation/soft_fade_route.dart';
import 'air_placeholder.dart';
import 'package:m3_catvod/ui/expressive/expressive_refresh.dart';

/// 追剧列表（YXI-P2 的第二入口）。
///
/// 只显示 TMDB 官方数据：有官方下一集就按日期升序排前，没有就排后面并写明
/// 「暂无官方播出安排」。不轮询、不推送、不预测日期。
class WatchlistView extends ConsumerStatefulWidget {
  const WatchlistView({super.key});

  @override
  ConsumerState<WatchlistView> createState() => _WatchlistViewState();
}

class _WatchlistViewState extends ConsumerState<WatchlistView> {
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
    final WatchlistStore store = ref.read(watchlistStoreProvider.notifier);
    await store.load();
    if (mounted) setState(() => _loading = false);
  }

  /// 逐条向 TMDB 查一次官方播出信息（真实请求，失败就标失败，不做假的成功）。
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
    // 冷启动时凭据还在异步加载：先等它落地，否则拿到的客户端是未配置态，
    // 会直接返回 null（不发请求），看起来像「全部更新失败」。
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
    String firstError = '';
    for (final FollowedShow show in shows) {
      final TmdbInfo? info = await client.info(show.tmdbId, TmdbKind.tv);
      if (info == null) {
        failures++;
        continue;
      }
      await store.applyAir(show.tmdbId, info.nextEpisode);
    }
    if (!mounted) return;
    setState(() {
      _refreshing = false;
      _failed = failures > 0 && failures == shows.length;
      _error = firstError;
    });
  }

  @override
  Widget build(BuildContext context) {
    final List<FollowedShow> shows = sortedFollowedShows(
      ref.watch(watchlistStoreProvider),
    );
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: scheme.surface,
      appBar: AppBar(
        title: const Text('追剧'),
        actions: <Widget>[
          IconButton(
            tooltip: '刷新官方播出信息',
            onPressed: _refreshing ? null : _refreshAir,
            icon: _refreshing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : shows.isEmpty
          ? _emptyState(scheme)
          : ExpressiveRefresh(
              onRefresh: _refreshAir,
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                itemCount: shows.length + (_failed ? 1 : 0),
                separatorBuilder: (BuildContext _, int _) =>
                    const SizedBox(height: 10),
                itemBuilder: (BuildContext context, int index) {
                  if (_failed && index == 0) {
                    return _failureNote(scheme);
                  }
                  final FollowedShow show = shows[_failed ? index - 1 : index];
                  return _FollowRow(
                    show: show,
                    onOpen: () => unawaited(_openShow(show)),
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
    );
  }

  /// P10：点这条追剧 → 用片名在订阅里搜一次，进统一详情页。
  /// 搜不到就进「没有命中」的详情页（页面自己会给空态），不伪造结果。
  Future<void> _openShow(FollowedShow show) async {
    unawaited(Haptics.tap());
    List<AggregateHit> hits;
    try {
      hits = await ref.read(aggregateSearchProvider(show.title).future);
    } catch (_) {
      hits = const <AggregateHit>[];
    }
    if (!mounted) return;
    await Navigator.of(context).push<void>(
      SoftFadeRoute<void>(
        builder: (_) =>
            UnifiedDetailView(title: show.title, year: '', hits: hits),
      ),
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
  const _FollowRow({
    required this.show,
    required this.onRemove,
    required this.onOpen,
  });

  final FollowedShow show;
  final Future<void> Function() onRemove;

  /// P10：点行进搜索结果（追剧列表过去只能取消关注，不能回到作品）。
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final TmdbEpisodeAir episode = TmdbEpisodeAir(
      season: show.nextSeason,
      episode: show.nextEpisode,
      airDate: show.nextAirDate,
      name: show.nextName,
    );
    final String when = show.hasAir
        ? <String>[
            if (episode.code.isNotEmpty) episode.code,
            show.nextAirDate,
          ].join(' · ')
        // 「还没查过」与「查过但没有」不是一回事，别用同一句话糊过去。
        : airPlaceholder(airCheckedAt: show.airCheckedAt);
    return InkWell(
      onTap: onOpen,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                width: 52,
                height: 78,
                child: show.posterUrl.isEmpty
                    ? ColoredBox(
                        color: scheme.onSurface.withValues(alpha: 0.06),
                        child: Icon(
                          Icons.movie_outlined,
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
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyle.callout.of(context, emphasized: true),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    when,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyle.caption1
                        .of(context)
                        .copyWith(
                          color: show.hasAir
                              ? scheme.primary
                              : scheme.onSurfaceVariant,
                        ),
                  ),
                  if (show.hasAir && show.nextName.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 2),
                    Text(
                      show.nextName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyle.caption2
                          .of(context)
                          .copyWith(color: scheme.onSurfaceVariant),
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
