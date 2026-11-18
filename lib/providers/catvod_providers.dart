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
import 'package:m3_catvod/catvod/kernel_route.dart';
import 'package:m3_catvod/config/config_fingerprint.dart';
import 'package:m3_catvod/config/tvbox_config.dart';
import 'package:m3_catvod/diag/diag_event.dart';
import 'package:m3_catvod/diag/playback_diag.dart';
import 'package:m3_catvod/providers/subscription_providers.dart';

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
            .timeout(const Duration(seconds: 45));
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

/// 当前选中订阅源**自己**的解析结果（不合并其它订阅源）。
///
/// 站点列表、换源面板按它取数：选中谁就只显示谁的站点。它和
/// [parsedConfigProvider]（全体合并，供首页/搜索）并存——合并结果照旧
/// 保留在后台，这里只决定「展示范围」。
///
/// 解析失败/未完成时由调用方按 AsyncValue 的 loading/error 呈现，
/// **不允许回退到其它订阅源的站点**。
final activeSubscriptionConfigProvider = FutureProvider<ParsedConfig?>((
  ref,
) async {
  final active = ref.watch(
    subscriptionListProvider.select((state) => state.activeUrl),
  );
  final url = active?.trim() ?? '';
  if (url.isEmpty) {
    return null;
  }
  final repository = ref.watch(catVodRepositoryProvider);
  return repository.parse(url).timeout(const Duration(seconds: 45));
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
});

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
          .lastWhere((s) => s.done, orElse: () => throw StateError('search-cancelled'));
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
  ref.read(sourceHealthProvider).bindConfigVersion(ref.watch(configVersionProvider));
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
final aggregateCoordinatorProvider = Provider<AggregateSearchCoordinator>((ref) {
  final repo = ref.watch(catVodRepositoryProvider);
  final api = CatVodApi.instance;
  return AggregateSearchCoordinator(
    search: (siteKey, keyword) =>
        repo.search(siteKey: siteKey, keyword: keyword),
    // 带 taskId 的版本：让内核知道这条搜索是谁，超时/换词时才能精确取消。
    searchTask: (siteKey, keyword, taskId) => repo.search(
      siteKey: siteKey,
      keyword: keyword,
      taskId: taskId,
    ),
    cancelSearch: (taskId, reason) =>
        api.cancelSearch(taskId: taskId, reason: reason),
    health: ref.watch(sourceHealthProvider),
  );
});

/// 搜索页用的增量会话流：新关键词 → 新 provider 实例 → 旧会话作废。
final searchSessionProvider =
    StreamProvider.autoDispose.family<SearchSession, String>((ref, keyword) {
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
typedef PlayerQuery = ({String siteKey, String flag, String id});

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
      .player(siteKey: query.siteKey, flag: query.flag, id: query.id)
      .timeout(const Duration(seconds: 25))
      .then((content) {
        debugPrint(
          'PLAYER flag=${query.flag} url.len=${content.url.length} '
          'jx=${content.jx} parse=${content.parse}',
        );
        final int diagMs = DateTime.now().difference(diagStartedAt).inMilliseconds;
        final String diagUrl = content.url.isEmpty ? content.playUrl : content.url;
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
              : (summary.ext == 'mp4' || summary.ext == 'mkv' ? 'file' : 'other');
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
          health.recordPlayback(
            query.siteKey,
            PlaybackLevel.playUrlReturned,
          );
          final record = health.recordOf(query.siteKey);
          debugPrint(
            'AGG playback sid=${query.siteKey} level=${record.playback.name} '
            'state=${record.state.name}',
          );
        }
        return content;
      }).catchError((Object error, StackTrace stack) {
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
});
