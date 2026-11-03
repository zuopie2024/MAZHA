import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/catvod/catvod_api.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/catvod/catvod_repository.dart';
import 'package:m3_catvod/catvod/kernel_route.dart';
import 'package:m3_catvod/config/tvbox_config.dart';
import 'package:m3_catvod/providers/subscription_providers.dart';

final catVodRepositoryProvider = Provider<CatVodRepository>((ref) {
  final repository = CatVodRepository(api: CatVodApi.instance);
  // P2 S8/S9：真会话生命周期。页面退出不算关闭；只有 App 退后台/销毁与换站才关。
  final listener = AppLifecycleListener(
    onDetach: () => unawaited(repository.closeSession('detach')),
    onHide: () => unawaited(repository.closeSession('hide')),
    onShow: () => unawaited(repository.openSession('show')),
    onResume: () => unawaited(repository.openSession('resume')),
  );
  ref.onDispose(() {
    listener.dispose();
    unawaited(repository.closeRouting());
  });
  return repository;
});

/// 站点 → 路由判定（来自原生 RouteCore，applyConfig 时算好并缓存）。
///
/// 页面只读这里，**不猜轨道**：没探过的站点返回 null，调用方落 UNKNOWN。
final siteRouteOfProvider = Provider.family<SiteRouteInfo?, String>((ref, key) {
  final repository = ref.watch(catVodRepositoryProvider);
  return repository.routeOf(key);
});

/// 当前选中订阅源的解析结果。没填源时是 null（界面走“去添加订阅”引导）。
///
/// 「秒解析」的关键：只解析**一个**源，JSON 直接给内核，站点数立刻出来；
/// spider jar 的下载/加载在内核里异步进行，失败也只影响需要 jar 的那些站点。
final parsedConfigProvider = FutureProvider<ParsedConfig?>((ref) async {
  final active = ref.watch(
    subscriptionListProvider.select((state) => state.activeUrl),
  );
  if (active == null || active.trim().isEmpty) {
    return null;
  }
  final repository = ref.watch(catVodRepositoryProvider);
  final watch = Stopwatch()..start();
  // 当前源挂了就自动试别的已保存源（订阅级兜底），成功后把 active 切过去
  final candidates = <String>[
    active,
    ...ref.read(subscriptionListProvider).urls.where((url) => url != active),
  ].take(4).toList();
  try {
    ParsedConfig? parsed;
    Object? lastError;
    for (final url in candidates) {
      try {
        parsed = await repository
            .parse(url)
            .timeout(const Duration(seconds: 30));
        if (parsed.siteCount > 0) {
          if (url != active) {
            await ref
                .read(subscriptionListProvider.notifier)
                .setActive(url);
          }
          break;
        }
      } on Object catch (error) {
        lastError = error;
      }
    }
    if (parsed == null) {
      throw lastError ?? const FormatException('所有订阅源都解析失败');
    }
    final count = await repository.applyConfig(parsed.config);
    watch.stop();
    ref.read(lastParseProvider.notifier).set(ParseTiming(
      millis: watch.elapsedMilliseconds,
      siteCount: count,
    ));
    return parsed;
  } on Object catch (error) {
    watch.stop();
    ref.read(lastParseProvider.notifier).set(ParseTiming(
      millis: watch.elapsedMilliseconds,
      error: '$error',
    ));
    rethrow;
  }
});

/// 兼容旧调用点：只取配置本身。
final subscriptionProvider = FutureProvider<TvBoxConfig?>((ref) async {
  final parsed = await ref.watch(parsedConfigProvider.future);
  return parsed?.config;
});

/// 可搜索的站点（搜索页只挑 `searchable=1` 的源）。
final searchableSitesProvider = Provider<List<TvBoxSite>>((ref) {
  final config = ref.watch(subscriptionProvider).value;
  if (config == null) {
    return const [];
  }
  return config.sites.where((site) => site.canSearch).toList(growable: false);
});

/// 首页：某个源的分类 + 推荐位。慢源 20s 超时，不让界面无限转圈。
final homeContentProvider = FutureProvider.family<HomeContent, String>(
  (ref, siteKey) => ref
      .watch(catVodRepositoryProvider)
      .home(siteKey)
      .timeout(const Duration(seconds: 20)),
);

/// 分类列表页（无限滚动，page 从 1 开始）。
typedef CategoryQuery = ({String siteKey, String tid, int page});

final categoryProvider = FutureProvider.family<CategoryContent, CategoryQuery>(
  (ref, query) => ref
      .watch(catVodRepositoryProvider)
      .category(siteKey: query.siteKey, tid: query.tid, page: query.page)
      .timeout(const Duration(seconds: 20)),
);

/// 详情（封面/简介/集数）。
typedef DetailQuery = ({String siteKey, String vodId});

final detailProvider = FutureProvider.family<Vod?, DetailQuery>(
  (ref, query) => ref
      .watch(catVodRepositoryProvider)
      .detail(query.siteKey, query.vodId)
      .timeout(const Duration(seconds: 20)),
);

/// 搜索。
typedef SearchQuery = ({String keyword, String siteKey});

final searchProvider = FutureProvider.family<List<Vod>, SearchQuery>(
  (ref, query) => ref
      .watch(catVodRepositoryProvider)
      .search(siteKey: query.siteKey, keyword: query.keyword)
      .timeout(const Duration(seconds: 20)),
);

/// 全订阅源聚合搜索：片单类站源（`msearch:###片名###海报`）点开就是走这条。
///
/// 并发打所有可搜索站源，谁先出结果谁先上，单源超时/报错不影响整体。
final aggregateSearchProvider =
    FutureProvider.family<List<AggregateHit>, String>((ref, keyword) async {
      final repo = ref.watch(catVodRepositoryProvider);
      final sites = ref.watch(searchableSitesProvider);
      final trimmed = keyword.trim();
      if (trimmed.isEmpty || sites.isEmpty) {
        return const [];
      }
      final hits = <AggregateHit>[];
      final tasks = sites.take(24).map((site) async {
        try {
          final vods = await repo
              .search(siteKey: site.key, keyword: trimmed)
              .timeout(const Duration(seconds: 12));
          if (vods.isEmpty) {
            return;
          }
          hits.addAll(vods.map((vod) => AggregateHit(site: site, vod: vod)));
        } on Object {
          // 单个源失败直接忽略
        }
      });
      await Future.wait(tasks);
      return hits;
    });

/// 聚合搜索的一条结果：来自哪个站源 + 该源的条目。
class AggregateHit {
  const AggregateHit({required this.site, required this.vod});

  final TvBoxSite site;
  final Vod vod;
}

/// 播放地址解析结果。
typedef PlayerQuery = ({String siteKey, String flag, String id});

final playerProvider = FutureProvider.family<PlayerContent, PlayerQuery>(
  (ref, query) => ref
      .watch(catVodRepositoryProvider)
      .player(siteKey: query.siteKey, flag: query.flag, id: query.id)
      .timeout(const Duration(seconds: 25))
      .then((content) {
        debugPrint(
          'PLAYER flag=${query.flag} url.len=${content.url.length} '
          'jx=${content.jx} parse=${content.parse}',
        );
        return content;
      }),
);
