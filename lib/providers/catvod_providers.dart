import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/catvod/aggregate_models.dart';
import 'package:m3_catvod/catvod/aggregate_search_coordinator.dart';
import 'package:m3_catvod/catvod/source_health.dart';
import 'package:m3_catvod/catvod/health_persistence.dart';
import 'package:m3_catvod/catvod/catvod_api.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/catvod/catvod_repository.dart';
import 'package:m3_catvod/catvod/cloud_drive_provider.dart';
import 'package:m3_catvod/catvod/kernel_route.dart';
import 'package:m3_catvod/catvod/pan_provider.dart';
import 'package:m3_catvod/catvod/pending_playback.dart';
import 'package:m3_catvod/config/config_fingerprint.dart';
import 'package:m3_catvod/config/tvbox_config.dart';
import 'package:m3_catvod/diag/diag_event.dart';
import 'package:m3_catvod/diag/diag_log.dart';
import 'package:m3_catvod/diag/perf_probe.dart';
import 'package:m3_catvod/data/subscription_ids.dart';
import 'package:m3_catvod/diag/playback_diag.dart';
import 'package:m3_catvod/providers/retry_policy.dart';
import 'package:m3_catvod/providers/single_file_sources.dart';
import 'package:m3_catvod/providers/subscription_providers.dart';
import 'package:m3_catvod/tvbox/config_source_manager.dart';
import 'package:m3_catvod/tvbox/tvbox_config_repository.dart';

/// 聚合结果的来源身份模型在这里定义，供搜索页 / 详情页共用。
export 'package:m3_catvod/catvod/aggregate_models.dart' show AggregateHit;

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

/// 当前订阅源的唯一状态（B2 全局隔离）。
///
/// 为什么需要它：MAZHA 只围绕「当前选中的那一条订阅」加载数据。启动时只恢复上次
/// 使用的源，切换时原子替换；**任何页面都不再读「全体订阅合并」的配置**。
/// 其它订阅源照旧保存在用户配置里，只是不参与当前数据上下文。
///
/// [generation] 是切换版本号：每次切换 +1。异步解析回来时若版本已变，结果**丢弃**，
/// 从而保证 A→B→C 快速连切时，A/B 的迟到响应不可能覆盖 C。
enum ActiveSourcePhase { idle, switching, loading, ready, failed }

/// 订阅源的稳定短标识（FNV-1a 32 位）。只用于日志/归属标记，不替代 url。
String sourceKeyOf(String url) {
  final String text = url.trim();
  if (text.isEmpty) {
    return '';
  }
  int hash = 0x811c9dc5;
  for (final int unit in text.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xFFFFFFFF;
  }
  return 'src_${hash.toRadixString(16).padLeft(8, '0')}';
}

@immutable
class ActiveSource {
  const ActiveSource({
    this.url = '',
    this.sourceKey = '',
    this.generation = 0,
    this.phase = ActiveSourcePhase.idle,
    this.config,
    this.siteCount = 0,
    this.elapsedMs = 0,
    this.error,
  });

  final String url;
  final String sourceKey;
  final int generation;
  final ActiveSourcePhase phase;
  final TvBoxConfig? config;
  final int siteCount;
  final int elapsedMs;
  final String? error;

  bool get hasSource => url.isNotEmpty;
  bool get ready => phase == ActiveSourcePhase.ready && config != null;
  bool get loading =>
      phase == ActiveSourcePhase.switching ||
      phase == ActiveSourcePhase.loading;

  ActiveSource copyWith({
    String? url,
    String? sourceKey,
    int? generation,
    ActiveSourcePhase? phase,
    TvBoxConfig? config,
    int? siteCount,
    int? elapsedMs,
    String? error,
    bool clearConfig = false,
    bool clearError = false,
  }) => ActiveSource(
    url: url ?? this.url,
    sourceKey: sourceKey ?? this.sourceKey,
    generation: generation ?? this.generation,
    phase: phase ?? this.phase,
    config: clearConfig ? null : (config ?? this.config),
    siteCount: siteCount ?? this.siteCount,
    elapsedMs: elapsedMs ?? this.elapsedMs,
    error: clearError ? null : (error ?? this.error),
  );
}

/// 当前源控制器：唯一写入点。
///
/// 切换流程（原子）：记目标 → 让旧结果失效（generation+1）→ 取消旧搜索 →
/// 解析目标 → applyConfig → 写回 activeUrl → 置 ready。任何一步失败停在 failed，
/// **不回退到合并配置**。
class ActiveSourceController extends AsyncNotifier<ActiveSource> {
  int _generation = 0;

  /// 订阅列表变更（增删/重新解析）时递增，用来判断 build 是否需要重跑。
  @override
  Future<ActiveSource> build() async {
    // 全局唯一 active 状态：页面切走 / 暂时没有监听者时也不该被回收，
    // 否则删源改绑这类「在页面之外发生的切换」会踩到已释放的 notifier，
    // 结果是站点归零、停在 idle（真机 2043 复现过）。
    ref.keepAlive();
    // 只 read 不 watch：避免 setActive 自己触发一次重解析（双解析、闪一下）。
    final SubscriptionState list = ref.read(subscriptionListProvider);
    final String url = list.activeUrl?.trim() ?? '';
    return _activate(url, generation: ++_generation, switching: false);
  }

  /// 切换到目标订阅源。
  Future<void> switchTo(String url) async {
    final String target = url.trim();
    final int generation = ++_generation;
    final ActiveSource current = state.value ?? const ActiveSource();
    sourceLog(
      'SOURCE_02_ACTIVE switch target=$target cur=${current.url} gen=$generation mounted=${ref.mounted}',
    );
    if (current.url == target && current.ready) {
      return;
    }
    // switching：先清 config，界面据此显示「切换中」，绝不混用两个源的站点。
    state = AsyncData(
      current.copyWith(
        url: target,
        sourceKey: sourceKeyOf(target),
        generation: generation,
        phase: ActiveSourcePhase.switching,
        clearConfig: true,
        clearError: true,
      ),
    );
    final ActiveSource next = await _activate(
      target,
      generation: generation,
      switching: true,
    );
    if (generation != _generation) {
      return; // 已被更新的切换取代，结果作废。
    }
    state = AsyncData(next);
  }

  /// 重新解析当前源（失败重试、订阅内容更新）。
  Future<void> reloadCurrent() async {
    final int generation = ++_generation;
    final ActiveSource current = state.value ?? const ActiveSource();
    final ActiveSource next = await _activate(
      current.url,
      generation: generation,
      switching: false,
    );
    if (generation != _generation) {
      return;
    }
    state = AsyncData(next);
  }

  /// P10-F F1: refresh the active source through the source manager
  /// (primary → backup → mirror, checksum/dependency verification, statuses)
  /// and then re-apply it through the normal single parse/apply pipeline.
  Future<bool> refreshConfigSource() async {
    final ActiveSource current = state.value ?? const ActiveSource();
    final String url = current.url.trim();
    if (url.isEmpty) return false;
    final repository = ref.read(catVodRepositoryProvider);
    final ConfigSourceManager manager = await repository.configSourceManager();
    final ConfigRefreshOutcome outcome = await manager.refresh(
      force: true,
      verifyDependencies: true,
      activeUrl: url,
    );
    if (outcome.stale) return false;
    await reloadCurrent();
    return true;
  }

  /// P10-F F1: switch back to the previous persisted config version without
  /// hitting the network again, applying it through the normal kernel path.
  Future<bool> rollbackConfigSource() async {
    final ActiveSource current = state.value ?? const ActiveSource();
    final String url = current.url.trim();
    if (url.isEmpty) return false;
    final repository = ref.read(catVodRepositoryProvider);
    final ConfigSourceManager manager = await repository.configSourceManager();
    final ConfigSnapshot? snapshot = await manager.rollback(url);
    if (snapshot == null) return false;
    await repository.applyConfig(snapshot.config);
    if (!ref.mounted) return true;
    state = AsyncData(
      current.copyWith(
        config: snapshot.config,
        siteCount: snapshot.config.sites.length,
        phase: ActiveSourcePhase.ready,
        elapsedMs: 0,
        clearError: true,
      ),
    );
    return true;
  }

  /// 清空当前源（订阅被删空时用）：回到 idle，而不是停在「悬空地址的失败」。
  Future<void> clear() async {
    _generation++; // 让还在跑的解析结果作废
    state = const AsyncData(ActiveSource(phase: ActiveSourcePhase.idle));
  }

  /// 删掉一条订阅并处理「删的正好是当前源」这件事（A0-1）。
  ///
  /// 单独抽出来而不是留在界面里，是因为它有三条必须成立的性质，单测要能直接
  /// 打得到：①立刻改绑到剩余第一条；②`generation` 自增，旧源在途解析/搜索的
  /// 迟到结果作废；③全部删光时回到 `idle`，而不是停在失败的悬空地址上。
  Future<void> forgetSource(String url) async {
    // 「当前源」有两个来源：①prefs 里的 activeUrl（只有解析成功才写回）；
    // ②provider 里正在显示的那一条（可能刚切过去、解析失败还没写回）。
    // 只认 ① 会漏掉「删掉正在显示但解析失败的源」，删完 provider 还指着
    // 一个已经不存在的地址，界面就停在 0 站点（真机 2045 复现）。
    final ActiveSource current = state.value ?? const ActiveSource();
    final bool wasActive =
        ref.read(subscriptionListProvider).activeUrl == url ||
        current.url.trim() == url.trim();
    await ref.read(subscriptionListProvider.notifier).remove(url);
    // remove() 只写 prefs，内存里的 urls/activeUrl 还是旧值；不 reload 就会
    // 拿「刚被删掉的地址」当 remaining.first 再切一次。
    await ref.read(subscriptionListProvider.notifier).load();
    final List<String> remaining = ref.read(subscriptionListProvider).urls;
    sourceLog(
      'SOURCE_02_ACTIVE forget url=$url active=$wasActive rest=${remaining.length} shown=${current.url}',
    );
    if (remaining.isEmpty) {
      await clear();
      return;
    }
    // 删的不是当前源、且正在显示的那条还在列表里：只是刷新状态。
    if (!wasActive && remaining.contains(current.url)) {
      await reloadCurrent();
      return;
    }
    await switchTo(remaining.first);
  }

  /// 改绑一条订阅的地址并处理「改的正好是当前源」（D-REPAIR-3 / A2）。
  ///
  /// 与 [forgetSource] 一样，这里有两条必须成立的性质：
  /// ①`subscriptionId` 不变（改的是地址，不是订阅）；
  /// ②正在显示这条订阅时，改完要真的按新地址重解析，而不是停在旧内容上。
  Future<SubscriptionReplaceResult> rebindSource(
    String oldUrl,
    String newUrl,
  ) async {
    final ActiveSource current = state.value ?? const ActiveSource();
    final SubscriptionReplaceResult result = await ref
        .read(subscriptionListProvider.notifier)
        .replaceUrl(oldUrl, newUrl);
    sourceLog(
      'SOURCE_02_ACTIVE rebind old=$oldUrl new=$newUrl status=${result.status.name} '
      'id=${result.subscriptionId} shown=${current.url}',
    );
    if (!result.ok) {
      return result;
    }
    final String target = result.url ?? newUrl.trim();
    // notifier 已经写过 prefs，但内存态是它自己更新的；这里只需决定要不要重解析。
    if (current.url.trim() == oldUrl.trim()) {
      await switchTo(target);
    }
    return result;
  }

  /// 单文件站源变化后把合并结果重新下发给内核（站点要在原生侧可见）。
  Future<void> reapplyKernel() async {
    final TvBoxConfig? config = ref.read(activeConfigProvider);
    if (config == null) {
      return;
    }
    await PerfProbe.instance.measure(
      'kernel.applyConfig.singlefile',
      () => ref.read(catVodRepositoryProvider).applyConfig(config),
    );
    sourceLog(
      'SOURCE_02_ACTIVE reapply singlefile sites=${config.sites.length}',
    );
  }

  Future<ActiveSource> _activate(
    String url, {
    required int generation,
    required bool switching,
  }) async {
    if (url.isEmpty) {
      return const ActiveSource(phase: ActiveSourcePhase.idle);
    }
    final String key = sourceKeyOf(url);
    if (switching) {
      state = AsyncData(
        (state.value ?? const ActiveSource()).copyWith(
          url: url,
          sourceKey: key,
          generation: generation,
          phase: ActiveSourcePhase.loading,
          clearConfig: true,
          clearError: true,
        ),
      );
    }
    final repository = ref.read(catVodRepositoryProvider);
    final Stopwatch watch = Stopwatch()..start();
    try {
      final ParsedConfig parsed = await PerfProbe.instance.measure(
        'parse.config',
        () => repository
            .parse(url, verifyDependencies: true)
            .timeout(const Duration(seconds: 45)),
      );
      if (!ref.mounted) {
        sourceLog(
          'SOURCE_02_ACTIVE guard-after-parse url=$url mounted=false gen=$generation',
        );
        return const ActiveSource();
      }
      if (generation != _generation) {
        return (state.value ?? const ActiveSource()).copyWith(
          generation: generation,
        );
      }
      // 单文件站源必须在下发内核前并进去：否则重启后内核里没有它，
      // 界面上有、站源列表里却调不起来（真机 2046 复现：sites=49）。
      final List<TvBoxSite> extras = ref.read(singleFileSitesProvider);
      final TvBoxConfig kernelConfig = extras.isEmpty
          ? parsed.config
          : _withSingleFileSites(parsed.config, extras);
      final int count = await PerfProbe.instance.measure(
        'kernel.applyConfig',
        () => repository.applyConfig(kernelConfig),
      );
      // 记下这条订阅的站点集合：旧收藏身份迁移要靠它判定归属（D-REPAIR-1 / P0）。
      // 只记录，不参与解析结果，也不改变「启动只加载当前源」。
      unawaited(
        ref
            .read(subscriptionIdsProvider.notifier)
            .rememberSiteKeys(
              url,
              kernelConfig.sites.map((TvBoxSite s) => s.key).toSet(),
            ),
      );
      watch.stop();
      final subscriptions = ref.read(subscriptionListProvider.notifier);
      await subscriptions.markHealth(url);
      // 只有真正就绪才写回 activeUrl：失败源不会被悄悄设成「当前使用」。
      if (!ref.mounted) {
        sourceLog(
          'SOURCE_02_ACTIVE guard-after-apply url=$url mounted=false gen=$generation',
        );
        return const ActiveSource();
      }
      if (generation != _generation) {
        return (state.value ?? const ActiveSource()).copyWith(
          generation: generation,
        );
      }
      if (ref.read(subscriptionListProvider).activeUrl != url) {
        await subscriptions.setActive(url);
      }
      ref
          .read(lastParseProvider.notifier)
          .set(
            ParseTiming(millis: watch.elapsedMilliseconds, siteCount: count),
          );
      sourceLog(
        'SOURCE_02_ACTIVE ready key=$key sites=$count '
        'gen=$generation parse=${parsed.elapsedMs}ms total=${watch.elapsedMilliseconds}ms',
      );
      return ActiveSource(
        url: url,
        sourceKey: key,
        generation: generation,
        phase: ActiveSourcePhase.ready,
        config: parsed.config,
        siteCount: count,
        elapsedMs: watch.elapsedMilliseconds,
      );
    } on Object catch (error) {
      watch.stop();
      if (!ref.mounted) {
        return const ActiveSource();
      }
      if (generation != _generation) {
        // provider 已经被换掉（删源/切源/测试里 invalidate）：迟到失败只作废，
        // 不去写健康状态和解析计时，避免踩到已释放的 Ref。
        return (state.value ?? const ActiveSource()).copyWith(
          generation: generation,
        );
      }
      ref
          .read(lastParseProvider.notifier)
          .set(ParseTiming(millis: watch.elapsedMilliseconds, error: '$error'));
      await ref
          .read(subscriptionListProvider.notifier)
          .markHealth(url, error: '$error');
      sourceLog(
        'SOURCE_02_ACTIVE failed key=$key gen=$generation err=${error.runtimeType}',
      );
      return ActiveSource(
        url: url,
        sourceKey: key,
        generation: generation,
        phase: ActiveSourcePhase.failed,
        elapsedMs: watch.elapsedMilliseconds,
        error: '$error',
      );
    }
  }
}

/// P10-F F1 configuration-source manager (shared cache with [CatVodRepository]).
final configSourceManagerProvider = FutureProvider<ConfigSourceManager>((
  ref,
) async {
  return ref.read(catVodRepositoryProvider).configSourceManager();
});

final activeSourceProvider =
    AsyncNotifierProvider<ActiveSourceController, ActiveSource>(
      ActiveSourceController.new,
    );

/// 当前源配置：站点、分类、搜索范围、详情、播放全部从这里派生。
///
/// A5 起这里拿到的是「当前源 + 单文件站源」的合并结果，所以页面、搜索、
/// 详情、播放都自动带上用户导入的 js 站点，不需要各自再拼一次。
final activeConfigProvider = Provider<TvBoxConfig?>((ref) {
  return ref.watch(parsedConfigProvider).value?.config;
});

/// 当前源的配置快照（兼容旧调用点）。
///
/// B2 起**不再合并其它订阅**：`sourceUrl` 永远是当前源。
final parsedConfigProvider = FutureProvider<ParsedConfig?>((ref) async {
  final ActiveSource active = await ref.watch(activeSourceProvider.future);
  final TvBoxConfig? config = active.config;
  if (config == null) {
    return null;
  }
  // 单文件站源挂在「当前源」下：只影响当前源的站点集合，不引入别的订阅，
  // 也不改变「启动只加载上次使用源」这条规则。
  final List<TvBoxSite> extras = ref.watch(singleFileSitesProvider);
  final TvBoxConfig merged = extras.isEmpty
      ? config
      : _withSingleFileSites(config, extras);
  return ParsedConfig(
    config: merged,
    sourceUrl: active.url,
    elapsedMs: active.elapsedMs,
  );
});

/// 把单文件站源并进配置：同 key 时以用户导入的为准（显式导入优先），
/// 其余站点顺序不变，避免影响首页顺序。
TvBoxConfig _withSingleFileSites(TvBoxConfig config, List<TvBoxSite> extras) {
  final Set<String> extraKeys = extras
      .map((TvBoxSite site) => site.key)
      .toSet();
  return config.withSites(<TvBoxSite>[
    ...config.sites.where((TvBoxSite site) => !extraKeys.contains(site.key)),
    ...extras,
  ]);
}

/// 组件层用的同义入口：语义与 [parsedConfigProvider] 完全一致（只含当前源）。
final activeSubscriptionConfigProvider = parsedConfigProvider;

/// 兼容旧调用点：只取配置本身。停用的站点在这里被摘掉——列表、搜索、首页
/// 都从这份配置派生，所以只过滤一次就够，不用每个调用点各判一遍。
final subscriptionProvider = FutureProvider<TvBoxConfig?>((ref) async {
  final parsed = await ref.watch(parsedConfigProvider.future);
  final config = parsed?.config;
  if (config == null) {
    return null;
  }
  final disabled = ref.watch(subscriptionListProvider).disabledSites;
  // 指纹与下面的有效配置同源：内容段看全量，启用段看过滤后的集合。
  final fingerprint = fingerprintOf(config, disabledSites: disabled);
  _logFingerprintIfChanged(fingerprint);
  // P2-08B1：诊断事件的 `cfg` 字段与本次生效指纹同源。
  PlaybackDiag.instance.configureConfig(fingerprint.version);
  if (disabled.isEmpty) {
    // 护栏 A：配置一加载就核对隔离名单（不是等用户点搜索才核对）。
    auditIsolationKeys(
      configVersion: fingerprint.version,
      siteKeys: config.sites.map((site) => site.key),
    );
    return config;
  }
  final kept = config.sites
      .where((site) => !disabled.contains(site.key))
      .toList(growable: false);
  final effective = kept.length == config.sites.length
      ? config
      : TvBoxConfig(
          spider: config.spider,
          wallpaper: config.wallpaper,
          logo: config.logo,
          sites: kept,
          parses: config.parses,
          lives: config.lives,
          hosts: config.hosts,
          flags: config.flags,
        );
  // 注意：核对用的是**当前有效配置**（已去掉被禁用的站点），与指纹的输入一致。
  auditIsolationKeys(
    configVersion: fingerprint.version,
    siteKeys: effective.sites.map((site) => site.key),
  );
  return effective;
});

/// 当前生效配置的指纹（SOURCE-P2-06-1）。
///
/// 与 [subscriptionProvider] 同源（`parsedConfigProvider` + 停用集合），但把
/// 「订阅内容」与「启用集合」拆成两段：`ext/type/api/...` 变了 → `content` 变；
/// 只是禁用/启用某个站点 → 只有 `enabled` 变。两者都进 `version`，所以都让旧结果失效。
final configFingerprintProvider = Provider<ConfigFingerprint?>((ref) {
  final config = ref.watch(parsedConfigProvider).value?.config;
  if (config == null) {
    return null;
  }
  final disabled = ref.watch(subscriptionListProvider).disabledSites;
  return fingerprintOf(config, disabledSites: disabled);
});

/// 聚合结果 stale 判定用的版本串（`AggregateHit.configVersion` 与它比较）。
final configVersionProvider = Provider<String>((ref) {
  return ref.watch(configFingerprintProvider)?.version ?? '';
});

ConfigFingerprint? _lastFingerprint;

/// 指纹变化时打一行（同一版本只打一次，避免刷屏但保留可追踪证据）。
void _logFingerprintIfChanged(ConfigFingerprint fingerprint) {
  if (_lastFingerprint?.version == fingerprint.version) {
    return;
  }
  final kind = fingerprint.changeKindFrom(_lastFingerprint);
  _lastFingerprint = fingerprint;
  debugPrint('AGG config ${fingerprint.describe()} changed=$kind');
}

/// 仅测试用：清掉指纹日志的去重状态。
@visibleForTesting
void resetFingerprintLogForTest() {
  _lastFingerprint = null;
}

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

final detailProvider = FutureProvider.family<Vod?, DetailQuery>((ref, query) {
  final health = ref.watch(sourceHealthProvider);
  return ref
      .watch(catVodRepositoryProvider)
      .detail(query.siteKey, query.vodId)
      .timeout(const Duration(seconds: 20))
      .then((vod) {
        // 详情能力独立记：成功才算 DETAIL_VERIFIED，失败只累加 detailFailureCount，
        // 不做"搜索成功就代表详情也行"的推断。
        final ok = vod != null;
        final changed = health.recordDetail(
          query.siteKey,
          success: ok,
          vodId: query.vodId,
        );
        if (changed || !ok) {
          final record = health.recordOf(query.siteKey);
          debugPrint(
            'AGG detail sid=${query.siteKey} vod=${query.vodId} ok=$ok '
            'detail_ok=${record.detailVerified} '
            'detail_fails=${record.detailFailureCount} '
            'state=${record.state.name} reason=${record.lastChangeReason}',
          );
        }
        return vod;
      });
}, retry: noProviderRetry);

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
/// 语义已与搜索页统一：走同一个协调器（并发 6、单源 9 s、整体 15 s），
/// 这里只取"跑完的那一帧"，给不需要增量 UI 的调用方（如同名推荐）用。
final aggregateSearchProvider =
    FutureProvider.family<List<AggregateHit>, String>((ref, keyword) async {
      final trimmed = keyword.trim();
      if (trimmed.isEmpty) {
        return const [];
      }
      final sources = ref.watch(aggregateSourcesProvider);
      if (sources.isEmpty) {
        return const [];
      }
      final coordinator = ref.watch(aggregateCoordinatorProvider);
      final version = ref.watch(configVersionProvider);
      final session = await coordinator
          .run(keyword: trimmed, configVersion: version, sources: sources)
          .lastWhere(
            (s) => s.done,
            orElse: () => throw StateError('search-cancelled'),
          );
      return session.hits;
    });

/// 历史首批名单（SOURCE-P2-01 的 A/B/C 证据挑选）。
///
/// **P3-1 起不再作为聚合搜索的过滤条件**：聚合范围改为「配置里 `searchable=1`
/// 的全部站源」，未测试/未验证的源也会真实发起搜索，结论按运行时状态记账。
/// 保留这份名单只供历史报告、诊断与对照使用。
const Set<String> kAggregateFirstBatch = {
  '玩偶', // 网盘点播专项（A/B）
  'Dm84', // 普通影视基准
  '海绵',
  '视界',
  '新6V',
  '多多',
  'MTV1',
  '吃瓜',
  'AiDj',
  '奶酪',
  '光影',
  'dr_兔小贝',
};

/// 质量隔离名单（SOURCE-P2-05-R1 结论，**P3-1 起不再参与聚合过滤**）。
///
/// 保留这份名单只用于审计与历史对照：P3-1 要求「未测试不等于不支持」，
/// 因此新6V / AiDj 这类曾有确定性异常的源也照常发起搜索，由运行时状态
/// （`busy`/`timeout`/`failed`/`unknown`）如实记账，而不是静态排除。
const Map<String, String> kAggregateQualityIsolated = {
  '新6V': 'E1 异常：搜索 ArrayIndexOutOfBoundsException',
  'AiDj': 'E1 异常：搜索空响应（deviceId/installId）',
};

/// 隔离核对日志的前缀（走 `flutter` tag，便于 `adb logcat -s flutter:V` 采集）。
const String kIsolationAuditTag = 'AGG isolate';

/// 隔离名单里、当前配置中**不存在**的 key（升序）。
///
/// 只按 `site.key` 比对：显示名会变（`AiDj` 的实际名称是「❤️AI剧┃弹幕」），
/// 按名匹配等于没有保护。返回空表示名单与配置完全对得上。
List<String> missingIsolatedKeys(Iterable<String> siteKeys) {
  final present = siteKeys.toSet();
  final missing = <String>[
    for (final key in kAggregateQualityIsolated.keys)
      if (!present.contains(key)) key,
  ];
  missing.sort();
  return missing;
}

/// 上一次已记录的核对签名，用来避免同一配置重复刷屏。
String? _isolationAuditSignature;

/// 核对隔离名单与当前配置，并把结论写进日志。
///
/// - 同一 `(configVersion, missing)` 只打一次；配置真的变了才会再打，保证可追踪。
/// - 缺失时打 `MISSING`（含缺失 key），**不会**自动改名单、也不会退化成按名称匹配。
///
/// 返回本次实际写出的日志行；被去重时返回 null（测试据此断言"不刷屏"）。
/// 测试可传 [sink] 捕获日志，不依赖 `debugPrint` 的输出通道。
String? auditIsolationKeys({
  required String configVersion,
  required Iterable<String> siteKeys,
  void Function(String line)? sink,
}) {
  final missing = missingIsolatedKeys(siteKeys);
  final signature = '$configVersion|${missing.join(",")}';
  if (_isolationAuditSignature == signature) {
    return null;
  }
  _isolationAuditSignature = signature;
  final known = kAggregateQualityIsolated.keys.join(',');
  final line = missing.isEmpty
      ? '$kIsolationAuditTag ok ver=$configVersion known=$known'
      : '$kIsolationAuditTag MISSING ver=$configVersion missing=${missing.join(',')} known=$known';
  (sink ?? debugPrint)(line);
  return line;
}

/// 仅测试用：清掉去重状态，让同一签名可以重新记录。
@visibleForTesting
void resetIsolationAuditForTest() {
  _isolationAuditSignature = null;
}

/// 参与聚合的站源描述（P3-1：配置里所有 `searchable=1` 的站源）。
///
/// 不再用首批白名单 / 静态质量隔离收窄范围：
/// - 未测试过的源同样真实发起搜索，结论按运行时状态记账（见 `SourceSearchStatus`）；
/// - 网盘类（`ext` 含 `Cloud-drive`）仍标 `requiresLogin`，空结果归为「需授权」而不是「无结果」；
/// - 配置里 `searchable=0` 的源不在这里 —— 它们由配置排除，并在 UI 的完成度里单独体现。
final aggregateSourcesProvider = Provider<List<SourceDescriptor>>((ref) {
  // 冷启动时指纹是异步算出来的：这里"看到"指纹的那一刻把待恢复的自动健康度
  // 补上（`restore()` 在 fingerprint 未知时会挂起自动段）。放在这里是因为
  // 任何一次聚合搜索都必然先读这个 provider —— 比依赖 ref.listen 的时序更硬。
  ref
      .read(sourceHealthProvider)
      .bindConfigVersion(ref.watch(configVersionProvider));
  final sites = ref.watch(searchableSitesProvider);
  return [
    for (final site in sites)
      SourceDescriptor(
        site: site,
        requiresLogin: (site.ext ?? '').contains('Cloud-drive'),
      ),
  ];
});

/// 健康度落盘通道（SOURCE-P2-06-2.2）。
///
/// 生产走 SharedPreferences 单键；测试可 override 成 [MemoryHealthPersistence]。
final healthPersistenceProvider = Provider<HealthPersistence>((ref) {
  return SharedPrefsHealthPersistence();
});

/// 站源健康度仓库（SOURCE-P2-06-2）。
///
/// 独立于 UI 与 Spider 内核：只决定「谁参与聚合、按什么顺序跑」。配置指纹一变
/// 就调用 [SourceHealthStore.bindConfigVersion] 把记录降级为 candidate，
/// 避免把旧配置下的结论（超时次数、verified）直接套到新配置上。
final sourceHealthProvider = Provider<SourceHealthStore>((ref) {
  // 单实例跨配置变化存活：记录要留着，只是在指纹变化时降级重算，
  // 不是整份丢掉（否则"连续超时"这种跨会话证据永远累积不起来）。
  //
  // 落盘（SOURCE-P2-06-2.2）：启动时由 main() 在 runApp 之前 `await restore()`，
  // 让首批聚合搜索就能用上"上次运行留下的 unhealthy"；之后每次变更节流写盘。
  final store = SourceHealthStore(
    persistence: ref.watch(healthPersistenceProvider),
  );
  ref.listen<String>(configVersionProvider, (previous, next) {
    final before = store.configVersion;
    store.bindConfigVersion(next);
    // 只有"Store 手上的指纹真的被换掉了"才是降级时刻；冷启动从 '' 到 fp2
    // 只是补上已知值，如果恢复时已采用磁盘指纹，这里其实什么都没变。
    if (next.isNotEmpty && before != next) {
      debugPrint(
        'AGG health rebind from=$before to=$next '
        'records=${store.recordCount} (degraded to candidate)',
      );
    }
  }, fireImmediately: true);
  return store;
});

/// 聚合协调器：注入真实的单站搜索函数，测试可整体替换。
final aggregateCoordinatorProvider = Provider<AggregateSearchCoordinator>((
  ref,
) {
  final repo = ref.watch(catVodRepositoryProvider);
  final api = CatVodApi.instance;
  final coordinator = AggregateSearchCoordinator(
    search: (siteKey, keyword) =>
        repo.search(siteKey: siteKey, keyword: keyword),
    // 带 taskId 的版本：让内核知道这条搜索是谁，超时/换词时才能精确取消。
    searchTask: (siteKey, keyword, taskId) =>
        repo.search(siteKey: siteKey, keyword: keyword, taskId: taskId),
    cancelSearch: (taskId, reason) =>
        api.cancelSearch(taskId: taskId, reason: reason),
    health: ref.watch(sourceHealthProvider),
  );
  // 切换订阅源 = 旧源的搜索结果一律作废：取消在途任务，避免旧源结果写回新源。
  ref.listen<int>(
    activeSourceProvider.select((state) => state.value?.generation ?? 0),
    (previous, next) {
      if (previous != null && next != previous) {
        coordinator.cancel();
      }
    },
  );
  return coordinator;
});

/// 搜索页用的增量会话流：新关键词 → 新 provider 实例 → 旧会话作废。
final searchSessionProvider = StreamProvider.autoDispose
    .family<SearchSession, String>((ref, keyword) {
      final sources = ref.watch(aggregateSourcesProvider);
      final version = ref.watch(configVersionProvider);
      final coordinator = ref.watch(aggregateCoordinatorProvider);
      final trimmed = keyword.trim();
      if (trimmed.isEmpty || sources.isEmpty) {
        return Stream<SearchSession>.value(
          SearchSession(
            sessionId: 0,
            keyword: trimmed,
            configVersion: version,
            sources: const [],
            hits: const [],
            done: true,
            elapsedMs: 0,
          ),
        );
      }
      return coordinator.run(
        keyword: trimmed,
        configVersion: version,
        sources: sources,
      );
    });

/// 聚合搜索的一条结果：来自哪个站源 + 该源的条目。
///
/// 定义搬到 `lib/catvod/aggregate_models.dart`（带 `sourceKey/vodId/configVersion`），
/// 顶部 re-export，旧调用方（`detail_view.dart` 等）无需改 import。

/// 播放地址解析结果。
typedef PlayerQuery = ({
  String siteKey,
  String flag,
  String id,
  bool forceProxy,
});

/// E-W1：待恢复的播放请求。
///
/// 只存「哪个站、哪条线路、哪一集、哪个网盘」，**不存凭据**。授权回来后由播放页
/// 显式重放同一条 query（`ref.invalidate(playerProvider(query))`），
/// 取消授权则不重放 —— 请求会自然过期，不会在后台复活。
class PendingPlaybackNotifier extends Notifier<PendingPlaybackStore> {
  @override
  PendingPlaybackStore build() => PendingPlaybackStore();

  PendingPlaybackContext stash({
    required PlayerQuery query,
    required PanProvider provider,
    String lineName = '',
    String episodeName = '',
    int? nowMs,
  }) {
    final PendingPlaybackContext ctx = state.stash(
      siteKey: query.siteKey,
      flag: query.flag,
      id: query.id,
      provider: provider,
      lineName: lineName,
      episodeName: episodeName,
      nowMs: nowMs,
    );
    debugPrint('SOURCE_03_C pending.stash $ctx');
    return ctx;
  }

  PendingPlaybackContext? take(PlayerQuery query, {int? nowMs}) =>
      state.takeIfMatches(
        siteKey: query.siteKey,
        flag: query.flag,
        id: query.id,
        nowMs: nowMs,
      );

  bool settle(PlayerQuery query) =>
      state.settle(siteKey: query.siteKey, flag: query.flag, id: query.id);

  void clear() {
    if (state.current == null) return;
    debugPrint('SOURCE_03_C pending.clear');
    state.clear();
  }
}

final pendingPlaybackProvider =
    NotifierProvider<PendingPlaybackNotifier, PendingPlaybackStore>(
      PendingPlaybackNotifier.new,
    );

PanProvider? _panProviderFromCloudAuthError(Object error) {
  final Object? cause = error is SourcePlayException ? error.cause : error;
  if (cause is CloudDriveException && cause.needsAuth) {
    return switch (cause.providerId) {
      'quark' => PanProvider.quark,
      'aliyun' => PanProvider.aliyun,
      'baidu' => PanProvider.baidu,
      'uc' => PanProvider.uc,
      'pan115' => PanProvider.pan115,
      _ => null,
    };
  }
  return null;
}

final playerProvider = FutureProvider.family<PlayerContent, PlayerQuery>((
  ref,
  query,
) {
  final health = ref.watch(sourceHealthProvider);
  // P2-08B1：只记耗时与 URL 摘要（scheme/host_domain/port/ext/长度/键名数）。
  final DateTime diagStartedAt = DateTime.now();
  final PlaybackDiag diag = PlaybackDiag.instance;
  return ref
      .watch(catVodRepositoryProvider)
      .player(
        siteKey: query.siteKey,
        flag: query.flag,
        id: query.id,
        forceProxy: query.forceProxy,
      )
      .timeout(const Duration(seconds: 25))
      .then((content) {
        debugPrint(
          'PLAYER flag=${query.flag} url.len=${content.url.length} '
          'jx=${content.jx} parse=${content.parse}',
        );
        final int diagMs = DateTime.now()
            .difference(diagStartedAt)
            .inMilliseconds;
        final String diagUrl = content.url.isEmpty
            ? content.playUrl
            : content.url;
        if (diagUrl.trim().isEmpty) {
          diag.emit(
            DiagEvent.playerUrlEmpty,
            stage: DiagStage.resolve,
            outcome: DiagOutcome.failed,
            site: query.siteKey,
            flag: query.flag,
            payload: <String, Object?>{
              'parse': content.parse,
              'jx': content.jx,
              'ms': diagMs,
              'error_cls': 'empty',
            },
          );
        } else {
          final DiagUrlSummary summary = DiagUrlSummary.of(diagUrl);
          final String kind = summary.ext == 'm3u8'
              ? 'hls'
              : (summary.ext == 'mp4' || summary.ext == 'mkv'
                    ? 'file'
                    : 'other');
          diag.emit(
            DiagEvent.playerUrlReturned,
            stage: DiagStage.resolve,
            outcome: DiagOutcome.success,
            site: query.siteKey,
            flag: query.flag,
            payload: <String, Object?>{
              'kind': kind,
              'parse': content.parse,
              'ms': diagMs,
              ...summary.payload,
            },
          );
        }
        // 只有"拿到了可用的播放地址"才记 PLAY_URL_RETURNED；
        // 真正的起播（PLAYER_PREPARED/PLAYBACK_STARTED）由播放器侧上报，
        // 这里绝不因为 URL 回来了就当成能播。
        if (content.url.trim().isNotEmpty) {
          health.recordPlayback(query.siteKey, PlaybackLevel.playUrlReturned);
          final record = health.recordOf(query.siteKey);
          debugPrint(
            'AGG playback sid=${query.siteKey} level=${record.playback.name} '
            'state=${record.state.name}',
          );
        }
        // E-W1：解析成功 → 这条待恢复请求已完成，清掉，避免下次误重放。
        ref.read(pendingPlaybackProvider.notifier).settle(query);
        return content;
      })
      .catchError((Object error, StackTrace stack) {
        // E-W1/P12：需要授权时把这次请求原样记下（只记标识），授权回来后由播放页重放。
        // 分享链路在 repo 内会生成临时 clouddrive 句柄，provider 以底层
        // CloudDriveException.providerId 为准，不能只靠 query.id 猜测。
        PanProvider? authProvider;
        if (error is QuarkAuthRequired) {
          final PanDetection pan = detectPanProvider(
            id: query.id,
            lineName: query.flag,
          );
          authProvider = pan.known ? pan.provider : PanProvider.quark;
        } else {
          authProvider = _panProviderFromCloudAuthError(error);
          if (authProvider == null &&
              error is SourcePlayException &&
              error.code == 'auth_required') {
            final PanDetection pan = detectPanProvider(
              id: query.id,
              lineName: query.flag,
            );
            authProvider = pan.known ? pan.provider : null;
          }
        }
        if (authProvider != null) {
          ref
              .read(pendingPlaybackProvider.notifier)
              .stash(
                query: query,
                provider: authProvider,
                lineName: query.flag,
              );
        }
        final DiagErrorSummary summary = DiagErrorSummary.of(error);
        diag.emit(
          DiagEvent.playbackError,
          stage: DiagStage.resolve,
          outcome: DiagOutcome.failed,
          site: query.siteKey,
          flag: query.flag,
          payload: <String, Object?>{
            'cls': summary.cls,
            'code': summary.code,
            'msg_digest': summary.digest,
            'stage_name': 'player',
          },
        );
        throw error;
      });
}, retry: noProviderRetry);
