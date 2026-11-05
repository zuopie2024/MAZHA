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
/// 多订阅：**全部已保存的订阅都参与解析并合并**（当前使用的那条优先，`key` 冲突先到者胜），
/// 单条失败只记日志、不影响其它订阅；只有全部失败才抛错。
/// 「秒解析」的关键没变：合并后的 JSON 直接给内核，站点数立刻出来，
/// spider jar 的下载/加载在内核里异步进行。
final parsedConfigProvider = FutureProvider<ParsedConfig?>((ref) async {
  // 只盯「有哪些订阅 + 当前用哪条」，健康状态变化不该触发重新解析（会死循环）。
  final (urls, activeUrl) = ref.watch(
    subscriptionListProvider.select(
      (state) => (state.urls, state.activeUrl),
    ),
  );
  final active = activeUrl?.trim();
  final ordered = <String>[
    if (active != null && active.isNotEmpty) active,
    ...urls
        .map((url) => url.trim())
        .where((url) => url.isNotEmpty && url != active),
  ].take(8).toList(growable: false);
  if (ordered.isEmpty) {
    return null;
  }
  final repository = ref.watch(catVodRepositoryProvider);
  final watch = Stopwatch()..start();

  final failures = <String, String>{};
  TvBoxConfig? merged;
  String? firstSource;
  try {
    for (final url in ordered) {
      try {
        final parsed = await repository
            .parse(url)
            .timeout(const Duration(seconds: 30));
        if (parsed.siteCount == 0) {
          failures[url] = '解析出 0 个站点';
          continue;
        }
        merged = merged == null ? parsed.config : merged.merge(parsed.config);
        firstSource ??= url;
      } on Object catch (error) {
        failures[url] = '$error';
        debugPrint('SUB merge skip $url -> $error');
      }
    }
    if (merged == null) {
      throw FormatException(
        '所有订阅源都解析失败：${failures.entries.map((e) => '${e.key} → ${e.value}').join('；')}',
      );
    }
    if (failures.isNotEmpty) {
      debugPrint(
        'SUB merge partial ${ordered.length - failures.length}/${ordered.length} '
        '失败=${failures.keys.join(',')}',
      );
    }
    // 健康状态写回：列表里每条订阅据此标成功/失败（失败项不显示「当前使用」）。
    final subscriptions = ref.read(subscriptionListProvider.notifier);
    for (final url in ordered) {
      await subscriptions.markHealth(url, error: failures[url]);
    }
    // 当前使用的那条挂了、别的能解析 → 把 active 挪到可用的那条，避免首页一直空。
    if (active != null &&
        active.isNotEmpty &&
        failures.containsKey(active) &&
        firstSource != null &&
        firstSource != active) {
      await subscriptions.setActive(firstSource);
    }
    final result = ParsedConfig(
      config: merged,
      sourceUrl: firstSource ?? ordered.first,
      elapsedMs: watch.elapsedMilliseconds,
    );
    final count = await repository.applyConfig(result.config);
    watch.stop();
    ref.read(lastParseProvider.notifier).set(ParseTiming(
      millis: watch.elapsedMilliseconds,
      siteCount: count,
    ));
    return result;
  } on Object catch (error) {
    watch.stop();
    ref.read(lastParseProvider.notifier).set(ParseTiming(
      millis: watch.elapsedMilliseconds,
      error: '$error',
    ));
    rethrow;
  }
});

/// 兼容旧调用点：只取配置本身。停用的站点在这里被摘掉——列表、搜索、首页
/// 都从这份配置派生，所以只过滤一次就够，不用每个调用点各判一遍。
final subscriptionProvider = FutureProvider<TvBoxConfig?>((ref) async {
  final parsed = await ref.watch(parsedConfigProvider.future);
  final config = parsed?.config;
  if (config == null) {
    return null;
  }
  final disabled = ref.watch(subscriptionListProvider).disabledSites;
  if (disabled.isEmpty) {
    return config;
  }
  final kept = config.sites
      .where((site) => !disabled.contains(site.key))
      .toList(growable: false);
  return kept.length == config.sites.length
      ? config
      : TvBoxConfig(
          spider: config.spider,
          wallpaper: config.wallpaper,
          logo: config.logo,
          sites: kept,
          parses: config.parses,
          lives: config.lives,
          hosts: config.hosts,
        );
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
