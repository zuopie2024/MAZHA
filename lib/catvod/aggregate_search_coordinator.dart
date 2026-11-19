import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/config/tvbox_config.dart';
import 'package:m3_catvod/catvod/aggregate_models.dart';
import 'package:m3_catvod/catvod/source_health.dart';
import 'package:m3_catvod/catvod/spider_failure.dart';
import 'package:m3_catvod/diag/diag_log.dart';
import 'package:m3_catvod/diag/perf_probe.dart';

/// 一个站源在一次搜索里的状态。
///
/// 关键约束：**未参与 ≠ 无结果**。没被选进首批批次的站源必须是
/// [notParticipating]，绝不能显示成"没有搜到"。
enum SourceSearchStatus {
  notParticipating,
  searching,
  hasResults,
  empty,
  timeout,
  failed,

  /// 站点自己要求登录/授权（网盘类），不是协调器故障。
  needsAuth,

  /// 同源上一次调用还没真正结束（Java 侧 abandoned 占用），本次请求被立即拒绝。
  ///
  /// 与 [timeout]/[failed] 区分开：这不是"没搜到"，也不是普通异常。
  busy,

  /// 质量隔离：配置里仍启用，但按 P2-05-R1 的质量结论**不参与**普通聚合搜索。
  ///
  /// 与 [notParticipating] 区分开：未参与是"没进本批"，质量隔离是"被明确排除"。
  qualityIsolated,

  /// 健康度自动降级：连续真实故障后被暂时排除，本次不发请求。
  ///
  /// 与 [qualityIsolated] 区分开：质量隔离是**静态**结论（名单写死），
  /// 这里是**运行期**结论（最近连续超时/异常），会随半开试探自动恢复。
  unhealthy,

  /// 明确的网络错误（连接被拒、域名解析失败、断网、连接重置）。
  ///
  /// 与 [failed] 分开：它更像环境问题，且必须计入真实故障统计。
  networkError,

  /// 无法判定：内核把异常吞成了空结果，Dart 侧只看到"空"。
  ///
  /// 与 [empty] 分开：不能拿它冒充"站点说没这部片"，也不冒充 [failed]。
  unknown,
}

/// 单个站源的搜索状态快照。
@immutable
class SourceSearchState {
  const SourceSearchState({
    required this.sourceKey,
    required this.sourceName,
    required this.status,
    this.resultCount = 0,
    this.errorType = '',
    this.durationMs = 0,
  });

  final String sourceKey;
  final String sourceName;
  final SourceSearchStatus status;
  final int resultCount;
  final String errorType;
  final int durationMs;

  SourceSearchState copyWith({
    SourceSearchStatus? status,
    int? resultCount,
    String? errorType,
    int? durationMs,
  }) {
    return SourceSearchState(
      sourceKey: sourceKey,
      sourceName: sourceName,
      status: status ?? this.status,
      resultCount: resultCount ?? this.resultCount,
      errorType: errorType ?? this.errorType,
      durationMs: durationMs ?? this.durationMs,
    );
  }
}

/// 一次搜索会话的完整快照（可增量更新）。
@immutable
class SearchSession {
  const SearchSession({
    required this.sessionId,
    required this.keyword,
    required this.configVersion,
    required this.sources,
    required this.hits,
    required this.done,
    required this.elapsedMs,
  });

  final int sessionId;
  final String keyword;
  final String configVersion;
  final List<SourceSearchState> sources;
  final List<AggregateHit> hits;
  final bool done;
  final int elapsedMs;

  SearchSession copyWith({
    List<SourceSearchState>? sources,
    List<AggregateHit>? hits,
    bool? done,
    int? elapsedMs,
  }) {
    return SearchSession(
      sessionId: sessionId,
      keyword: keyword,
      configVersion: configVersion,
      sources: sources ?? this.sources,
      hits: hits ?? this.hits,
      done: done ?? this.done,
      elapsedMs: elapsedMs ?? this.elapsedMs,
    );
  }

  int count(SourceSearchStatus status) =>
      sources.where((s) => s.status == status).length;

  /// 有结果的站源，按条数降序（与既有搜索页的默认选中顺序一致）。
  List<SourceSearchState> get ranked {
    final list = sources
        .where((s) => s.status == SourceSearchStatus.hasResults)
        .toList();
    list.sort((a, b) => b.resultCount.compareTo(a.resultCount));
    return list;
  }

  List<AggregateHit> hitsOf(String sourceKey) =>
      hits.where((h) => h.sourceKey == sourceKey).toList(growable: false);

  /// 已给出结论的站源数（不含仍在搜索的）。用于「已完成 12/31」进度。
  int get settledCount =>
      sources.where((s) => s.status != SourceSearchStatus.searching).length;

  /// 给人看的一行状态，例如「已完成 12/31 · 2 源有结果 · 1 超时 · 1 失败」。
  String get statusSummary {
    final parts = <String>[];
    if (count(SourceSearchStatus.searching) > 0) {
      parts.add('已完成 $settledCount/${sources.length}');
    }
    if (count(SourceSearchStatus.searching) > 0) {
      parts.add('${count(SourceSearchStatus.searching)} 搜索中');
    }
    if (count(SourceSearchStatus.hasResults) > 0) {
      parts.add('${count(SourceSearchStatus.hasResults)} 源有结果');
    }
    if (count(SourceSearchStatus.empty) > 0) {
      parts.add('${count(SourceSearchStatus.empty)} 无结果');
    }
    if (count(SourceSearchStatus.timeout) > 0) {
      parts.add('${count(SourceSearchStatus.timeout)} 超时');
    }
    if (count(SourceSearchStatus.failed) > 0) {
      parts.add('${count(SourceSearchStatus.failed)} 失败');
    }
    if (count(SourceSearchStatus.networkError) > 0) {
      parts.add('${count(SourceSearchStatus.networkError)} 网络异常');
    }
    if (count(SourceSearchStatus.unknown) > 0) {
      parts.add('${count(SourceSearchStatus.unknown)} 原因未知');
    }
    if (count(SourceSearchStatus.needsAuth) > 0) {
      parts.add('${count(SourceSearchStatus.needsAuth)} 需授权');
    }
    if (count(SourceSearchStatus.busy) > 0) {
      parts.add('${count(SourceSearchStatus.busy)} 源忙');
    }
    if (count(SourceSearchStatus.qualityIsolated) > 0) {
      parts.add('${count(SourceSearchStatus.qualityIsolated)} 质量隔离');
    }
    if (count(SourceSearchStatus.unhealthy) > 0) {
      parts.add('${count(SourceSearchStatus.unhealthy)} 暂时不可用');
    }
    if (count(SourceSearchStatus.notParticipating) > 0) {
      parts.add('${count(SourceSearchStatus.notParticipating)} 未参与');
    }
    return parts.join(' · ');
  }
}

/// 展示层去重后的分组：同一部片子来自多个站源时保留全部来源。
@immutable
class SearchGroup {
  const SearchGroup({
    required this.titleKey,
    required this.title,
    required this.year,
    required this.hits,
  });

  final String titleKey;
  final String title;
  final String year;
  final List<AggregateHit> hits;

  AggregateHit get primary => hits.first;
  List<String> get sourceKeys =>
      hits.map((h) => h.sourceKey).toList(growable: false);
  int get sourceCount => hits.length;
}

/// 参与聚合搜索的站源描述。带上原始 [TvBoxSite]，结果才能自证来源。
@immutable
class SourceDescriptor {
  const SourceDescriptor({
    required this.site,
    required this.requiresLogin,
    this.isolatedReason,
  });

  final TvBoxSite site;
  final bool requiresLogin;

  /// 非空表示"质量隔离"：配置里启用、但不参与普通聚合搜索。
  ///
  /// 白名单（配置层）与质量准入（质量层）是两件事，这里只表达质量层结论。
  final String? isolatedReason;

  bool get isolated => isolatedReason != null;

  String get key => site.key;
  String get name => site.name;

  /// 站源类型（0 xml / 1 json / 3 csp 内置 / 4 js）。
  ///
  /// 只用于**结果分类**：JS 源的内核会把异常吞成 `"{}"`，
  /// 因此它的"空结果"只能算 [SourceSearchStatus.unknown]，不能冒充 empty。
  int get type => site.type;
}

/// 日志回调。默认走 `debugPrint`，测试可注入内存收集器。
typedef AggregateLogger = void Function(String line);

/// 归一化标题：去空白、去书名号、统一小写，只用于**展示层**归并。
String normalizeTitleKey(String title) {
  var t = title.trim().toLowerCase();
  t = t.replaceAll(RegExp(r'[\s\u3000]+'), '');
  t = t.replaceAll(RegExp(r'[《》〈〉「」【】\[\]()（）]'), '');
  return t;
}

/// 保守归并：只按「归一化标题 + 年份」分组。
///
/// - 同名不同年份 → 不同组；
/// - 缺年份的条目**不会**和已知年份合并，也不会跨站源合并（无法确认是同一部片时
///   宁可保留独立结果，符合 P3-1「不确定就保留」）；
/// - 组内保留**全部**来源，不做覆盖。
/// 粗粒度类型桶：只用于**避免把同名同年的电影和剧集合成一条**。
///
/// 站源给的 `typeName` 是中文分类（动作片/国产剧/动漫…），这里只归到
/// `movie` / `tv` / `anime` / `variety` / `unknown`，宁可少合并也不误并。
String typeBucketOf(String typeName) {
  final text = typeName.trim();
  if (text.isEmpty) {
    return 'unknown';
  }
  if (text.contains('动漫') || text.contains('动画')) {
    return 'anime';
  }
  if (text.contains('综艺') || text.contains('真人秀') || text.contains('脱口秀')) {
    return 'variety';
  }
  if (text.contains('剧') ||
      text.contains('电视') ||
      text.contains('连续') ||
      text.contains('美剧') ||
      text.contains('韩剧') ||
      text.contains('日剧')) {
    return 'tv';
  }
  if (text.contains('电影') ||
      text.contains('片') ||
      text.contains('剧场版') ||
      text.contains('纪录片')) {
    return 'movie';
  }
  return 'unknown';
}

List<SearchGroup> groupAggregateHits(List<AggregateHit> hits) {
  // Dart 的 Map 字面量保持插入顺序，等价于 LinkedHashMap（结果顺序稳定）。
  final map = <String, List<AggregateHit>>{};
  for (final hit in hits) {
    final titleKey = normalizeTitleKey(hit.vod.vodName);
    final year = hit.vod.vodYear.trim();
    final type = typeBucketOf(hit.vod.typeName);
    // 有年份：同名 + 同年 + 同类型桶视为同一作品，跨源合并；
    // 无年份：只在本源内合并，跨源一律保留，避免把不同版本误并成一部。
    final key = year.isEmpty
        ? '$titleKey|$type|\u0000${hit.sourceKey}'
        : '$titleKey|$year|$type';
    map.putIfAbsent(key, () => <AggregateHit>[]).add(hit);
  }
  return [
    for (final entry in map.entries)
      SearchGroup(
        titleKey: normalizeTitleKey(entry.value.first.vod.vodName),
        title: entry.value.first.vod.vodName.trim(),
        year: entry.value.first.vod.vodYear.trim(),
        hits: List<AggregateHit>.unmodifiable(entry.value),
      ),
  ];
}

/// 一个结果是否还属于当前订阅版本。
///
/// 订阅更新后 `siteKey` 可能指向完全不同的站源，靠版本号拦住"静默串源"。
bool isHitStale(AggregateHit hit, String currentConfigVersion) {
  if (hit.configVersion.isEmpty || currentConfigVersion.isEmpty) {
    return false;
  }
  return hit.configVersion != currentConfigVersion;
}

/// 进入详情所需的参数：**只从结果自身**取，不读全局当前站源。
({String siteKey, String vodId, String vodName}) detailArgsOf(AggregateHit hit) =>
    (siteKey: hit.sourceKey, vodId: hit.vodId, vodName: hit.vod.vodName);

/// 会话被作废时用来打断 worker 的等待（内部信号，不外泄）。
class _SessionAbandoned implements Exception {
  const _SessionAbandoned();
}

/// 多站并发搜索协调器。
///
/// - 单源超时 [perSourceTimeout]，整体预算 [overallBudget]；
/// - 并发上限 [concurrency]（默认 6，与 Java 侧 `SpiderTaskScheduler(6, …)` 对齐，
///   不再额外加压，避免运行时同 key 争用与串数据）；
/// - 每个站源独立 try/catch，失败/超时/空结果分别记账；
/// - 新关键词调用 [run] 会作废旧会话，旧会话的迟到结果直接丢弃。
///
/// P3-1 起默认预算放宽：单源 20 s（Java 前台预算 10 s，`search()` 空结果时还会
/// 用 `quick=false` 再要一次，两段都可能各耗 10 s），整体 45 s（覆盖 30+ 源在
/// 6 并发下的多轮排队）；预算只决定"什么时候收口"，不改变增量返回。
class AggregateSearchCoordinator {
  AggregateSearchCoordinator({
    required this.search,
    this.searchTask,
    this.cancelSearch,
    this.concurrency = 6,
    this.perSourceTimeout = const Duration(seconds: 20),
    this.overallBudget = const Duration(seconds: 45),
    this.busyRetryBackoff = const Duration(milliseconds: 1500),
    this.health,
    DateTime Function()? clock,
    AggregateLogger? logger,
  }) : _log = logger ?? _defaultLog,
       _clock = clock ?? DateTime.now;

  final Future<List<Vod>> Function(String siteKey, String keyword) search;

  /// 带 taskId 的搜索：给了它才会把句柄交给内核，[cancelSearch] 才有意义。
  /// 测试里不传，行为与旧版完全一致（纯 Dart 超时）。
  final Future<List<Vod>> Function(
    String siteKey,
    String keyword,
    String taskId,
  )?
  searchTask;

  /// 把取消下传给内核。返回 false 表示任务已真正结束（幂等，不报错）。
  final Future<bool> Function(String taskId, String reason)? cancelSearch;

  final int concurrency;
  final Duration perSourceTimeout;
  final Duration overallBudget;

  /// SourceBusy 的一次性重试退避（受控：只重试一次，且不越过整体预算）。
  final Duration busyRetryBackoff;

  /// 站源健康度仓库。为 null 时行为与 P2-06-1 完全一致（不参与健康度判定）。
  ///
  /// 健康度只影响「谁参与」和「排序」，不改变并发、单源预算、整体预算，
  /// 也不改变 Java 侧 BUSY 快速返回。
  final SourceHealthStore? health;
  final AggregateLogger _log;

  /// 可注入时钟：默认 [DateTime.now]，测试用它把"24 小时半开"压缩成一次赋值。
  final DateTime Function() _clock;

  int _sequence = 0;
  int? _active;

  /// sessionId → (siteKey → taskId)：用于 cancel()/新会话/预算到点时下传取消。
  final Map<int, Map<String, String>> _inflight = <int, Map<String, String>>{};

  /// B-1：同源历史成功率（进程内）。只用于**解释与排序**，不改变并发上限，
  /// 也不静默跳过任何源——低期望的源照样会被请求，只是日志里标出来。
  final Map<String, int> _attempts = <String, int>{};
  final Map<String, int> _hits = <String, int>{};

  /// 会话级取消信号：一旦 complete，worker 立刻停止等待底层 Future
  /// （否则它还会傻等到自己的 perSourceTimeout 才收口，等于取消没生效）。
  final Map<int, Completer<void>> _sessionCancel = <int, Completer<void>>{};

  static void _defaultLog(String line) => debugPrint(line);

  /// 作废当前会话（例如用户清空了搜索框），并把取消真正下传到底层任务。
  void cancel() {
    final int? session = _active;
    _active = null;
    if (session != null) {
      unawaited(_cancelSession(session, 'session-cancel'));
    }
  }

  /// 把一个会话里所有还在跑的任务取消掉（best-effort，逐个幂等）。
  Future<void> _cancelSession(int sessionId, String reason) async {
    final tasks = _inflight.remove(sessionId);
    // 先唤醒 worker：不管底层有没有取消通道，这一轮都不该再等下去了。
    _signalCancel(sessionId);
    if (tasks == null || tasks.isEmpty) {
      return;
    }
    final cancel = cancelSearch;
    if (cancel == null) {
      _log('AGG life sid=$sessionId state=cancel-skipped '
          'reason=$reason tasks=${tasks.length} (no cancel channel)');
      return;
    }
    _log('AGG life sid=$sessionId state=cancel reason=$reason '
        'tasks=${tasks.length}');
    for (final entry in tasks.entries) {
      try {
        final bool stopped = await cancel(entry.value, reason);
        _log('AGG life sid=$sessionId src=${entry.key} task=${entry.value} '
            'state=cancel-result stopped=$stopped reason=$reason');
      } on Object catch (error) {
        _log('AGG life sid=$sessionId src=${entry.key} task=${entry.value} '
            'state=cancel-failed err=${error.runtimeType}');
      }
    }
  }

  /// 唤醒 worker，让它们不再等底层 Future。
  void _signalCancel(int sessionId) {
    final completer = _sessionCancel.remove(sessionId);
    if (completer != null && !completer.isCompleted) {
      completer.complete();
    }
  }

  Stream<SearchSession> run({
    required String keyword,
    required String configVersion,
    required List<SourceDescriptor> sources,
  }) {
    final int? previous = _active;
    final sessionId = ++_sequence;
    _active = sessionId;
    _sessionCancel[sessionId] = Completer<void>();
    if (previous != null && previous != sessionId) {
      // 新关键词＝作废旧会话：旧任务的底层调用必须被告知，否则它们会继续
      // 占着 6 个槽位，把新会话挤成"全超时"。
      unawaited(_cancelSession(previous, 'superseded'));
    }
    final controller = StreamController<SearchSession>();
    controller.onCancel = () {
      // 离开搜索页时 StreamProvider 会 dispose 这个流：这里必须把取消下传到内核，
      // 否则用户一走，底层 6 个线程还在替一轮没人要的搜索跑。
      if (_active == sessionId) {
        _active = null;
      }
      unawaited(_cancelSession(sessionId, 'stream-cancelled'));
    };
    unawaited(
      _execute(
        sessionId: sessionId,
        keyword: keyword,
        configVersion: configVersion,
        sources: sources,
        controller: controller,
      ),
    );
    return controller.stream;
  }

  Future<void> _execute({
    required int sessionId,
    required String keyword,
    required String configVersion,
    required List<SourceDescriptor> sources,
    required StreamController<SearchSession> controller,
  }) async {
    final watch = Stopwatch()..start();
    bool alive() => _active == sessionId && !controller.isClosed;

    final now = _clock();
    final blockedByHealth = <String, String>{};
    if (health != null) {
      for (final d in sources) {
        if (d.isolated) {
          continue;
        }
        // half-open 准入：冷却到期的源只放一个探测名额，并发会话不会重复打它。
        if (health!.isHalfOpenAt(d.key, now: now) &&
            !health!.claimHalfOpenProbe(d.key, now: now)) {
          // 已冷却到期但名额被别的会话领走：这一轮不请求它，状态照实标成 unhealthy。
          blockedByHealth[d.key] = '另一个搜索正在探测该站源';
          _log('AGG halfopen_busy src=${d.key} kw=${_clip(keyword)}');
          continue;
        }
        if (!health!.canParticipateAt(d.key, now: now)) {
          blockedByHealth[d.key] = health!.recordOf(d.key).displayReason;
        }
      }
    }

    // 配置里同一个 site.key 可能重复出现（多仓合并、单文件覆盖、订阅里重复条目）。
    // 按 key 去重：不去重时 planned 与 states 的数量永远对不上，看日志像是
    // 「150 个源只跑了 147 个、丢了 3 个」，实际是 3 个重复键被 map 合并掉了。
    final Set<String> seenKeys = <String>{};
    final List<SourceDescriptor> uniqueSources = <SourceDescriptor>[];
    for (final SourceDescriptor d in sources) {
      if (seenKeys.add(d.key)) {
        uniqueSources.add(d);
      }
    }
    final int duplicateCount = sources.length - uniqueSources.length;

    final states = <String, SourceSearchState>{
      for (final d in uniqueSources)
        d.key: SourceSearchState(
          sourceKey: d.key,
          sourceName: d.name,
          status: d.isolated
              ? SourceSearchStatus.qualityIsolated
              : blockedByHealth.containsKey(d.key)
              ? SourceSearchStatus.unhealthy
              : SourceSearchStatus.searching,
          errorType: d.isolated
              ? (d.isolatedReason ?? '')
              : (blockedByHealth[d.key] ?? ''),
        ),
    };
    final hits = <AggregateHit>[];
    // 失败归因的**全量**计数：class-missing 之外还有 runtime/unknown，
    // 只看单行日志会把「没有类名可抠」的失败漏掉。
    final Map<String, int> failureKinds = <String, int>{};

    SearchSession snapshot({required bool done}) => SearchSession(
      sessionId: sessionId,
      keyword: keyword,
      configVersion: configVersion,
      sources: states.values.toList(growable: false),
      hits: List<AggregateHit>.unmodifiable(hits),
      done: done,
      elapsedMs: watch.elapsedMilliseconds,
    );

    void emit({bool done = false}) {
      if (!alive()) {
        return;
      }
      controller.add(snapshot(done: done));
    }

    emit();

    // 计划行：把「这次到底向多少个源发请求」写清楚，便于核对覆盖率
    // （P3-1 要求报告实际发起搜索的站源数量，不能只看 UI 结果数）。
    // 动态单源预算：只按「这一轮要打多少个源」收缩单源等待上限，并发仍是 6，
    // 覆盖的源一个都不少（数量多时先让快的源回来，整体预算不变）。
    final int basePerSourceMs = perSourceTimeout.inMilliseconds;
    final int dynCapMs = uniqueSources.length >= 120
        ? 12000
        : uniqueSources.length >= 60
            ? 15000
            : basePerSourceMs;
    final int perSourceMs =
        dynCapMs < basePerSourceMs ? dynCapMs : basePerSourceMs;
    final Map<String, int> runtimeHistogram = _runtimeHistogram(uniqueSources);
    final int lowExpectation = uniqueSources
        .where((d) => (_attempts[d.key] ?? 0) >= 3 && (_hits[d.key] ?? 0) == 0)
        .length;
    _log(
      'AGG plan sid=$sessionId kw=${_clip(keyword)} '
      'src=${uniqueSources.length} dups=$duplicateCount '
      'conc=$concurrency per_src_ms=$perSourceMs '
      'overall_ms=${overallBudget.inMilliseconds} ver=$configVersion '
      'dyn=${perSourceMs == perSourceTimeout.inMilliseconds ? 'off' : 'on'} '
      'by_runtime=${_histogramText(runtimeHistogram)} '
      'expect=known:${_attempts.length},low:$lowExpectation',
    );

    var budgetExpired = false;
    // 真正发出过请求的源 key：预算到点时只有这些源算「超时」，
    // 还在队列里没轮到的源必须记成「未参与」，不能被算成站点超时。
    final Set<String> dispatched = <String>{};
    final budgetTimer = Timer(overallBudget, () {
      budgetExpired = true;
      if (!alive()) {
        return;
      }
      // 预算到点：把还在跑的源标超时，先把已完成的结果交给 UI，再收尾。
      for (final entry in states.entries.toList()) {
        if (entry.value.status == SourceSearchStatus.searching) {
          final bool ran = dispatched.contains(entry.key);
          states[entry.key] = entry.value.copyWith(
            status: ran
                ? SourceSearchStatus.timeout
                : SourceSearchStatus.notParticipating,
            errorType: 'BudgetExceeded',
            durationMs: watch.elapsedMilliseconds,
          );
        }
      }
      _log(
        'AGG budget sid=$sessionId kw=${_clip(keyword)} '
        'ms=${watch.elapsedMilliseconds} timeout=BudgetExceeded',
      );
      // 预算到点：连同底层一起收口，不然旧任务会一直占着 6 个槽位。
      unawaited(_cancelSession(sessionId, 'budget-expired'));
      if (alive()) {
        controller.add(snapshot(done: true));
      }
      // 不等慢源：直接关流，晚到的结果一律丢弃。
      unawaited(controller.close());
    });

    var eligible = uniqueSources
        .where((d) => !d.isolated && !blockedByHealth.containsKey(d.key))
        .toList(growable: false);
    if (health != null) {
      // 只调顺序：verified 先跑，candidate 次之，不改变并发与预算。
      final ranked = health!.rank(eligible.map((d) => d.key));
      final byKey = {for (final d in eligible) d.key: d};
      eligible = [for (final key in ranked) byKey[key]!];
    }
    // eligibleCount 与 sources.length 的差就是「未参与」的来源数：
    // 被质量隔离（isolated）或被健康度挡掉（blockedByHealth）的源不进队列，
    // 但它们仍然要出现在汇总里，否则「100 站只跑了 74 站」永远说不清原因。
    final eligibleCount = eligible.length;
    final queue = Queue<SourceDescriptor>.of(eligible);
    Future<void> worker() async {
      while (queue.isNotEmpty) {
        if (!alive() || budgetExpired) {
          return;
        }
        final d = queue.removeFirst();
        dispatched.add(d.key);
        final t0 = watch.elapsedMilliseconds;
        _log(
          'AGG request sid=$sessionId src=${d.key} kw=${_clip(keyword)} '
          'budget_ms=${perSourceTimeout.inMilliseconds}',
        );
        final String taskId = 's$sessionId-${d.key}';
        (_inflight[sessionId] ??= <String, String>{})[d.key] = taskId;
        try {
          final vods = await _searchWithBusyRetry(
            () => Future.any(<Future<List<Vod>>>[
              (searchTask ?? (k, w, _) => search(k, w))(
                d.key,
                keyword,
                taskId,
              ).timeout(Duration(milliseconds: perSourceMs)),
              (_sessionCancel[sessionId]?.future ?? Completer<void>().future)
                  .then<List<Vod>>((_) => throw const _SessionAbandoned()),
            ]),
            siteKey: d.key,
            keyword: keyword,
            sessionId: sessionId,
            alive: alive,
            elapsed: () => watch.elapsedMilliseconds,
          );
          if (!alive()) {
            return;
          }
          final cost = watch.elapsedMilliseconds - t0;
          if (vods.isEmpty) {
            states[d.key] = states[d.key]!.copyWith(
              status: _emptyStatusOf(d),
              durationMs: cost,
            );
          } else {
            hits.addAll(
              vods.map(
                (vod) => AggregateHit(
                  site: d.site,
                  vod: vod,
                  configVersion: configVersion,
                ),
              ),
            );
            states[d.key] = states[d.key]!.copyWith(
              status: SourceSearchStatus.hasResults,
              resultCount: vods.length,
              durationMs: cost,
            );
          }
        } on _SessionAbandoned {
          _inflight[sessionId]?.remove(d.key);
          return;
        } on TimeoutException {
          // 我们自己不等了，但底层可能还在跑：立刻下传取消，让内核把线程
          // interrupt 掉、把实例退休，别让它继续占着槽位。
          final cancel = cancelSearch;
          if (cancel != null) {
            try {
              await cancel(taskId, 'dart-timeout');
            } on Object catch (_) {
              // 取消失败不影响本轮结论，内核侧仍会按自己的预算收口。
            }
          }
          if (!alive()) {
            return;
          }
          final waited = watch.elapsedMilliseconds - t0;
          _log(
            'AGG fg_wait sid=$sessionId src=${d.key} waited=${waited}ms '
            'budget_ms=$perSourceMs result=timeout',
          );
          // kinds 要覆盖**每一个**非成功终态：Dart 侧预算到点也算 timeout，
          // 否则 `kinds=` 的计数和会小于 fail+timeout+busy+net，结论没法对账。
          failureKinds['timeout'] = (failureKinds['timeout'] ?? 0) + 1;
          // P3-2 / N2：这条超时是**我们自己**的前台预算到点，不是站源的回答。
          // 6 并发的调度器里，一个源可能整段时间都在排队（Java 侧还要 quick
          // 失败后再试一次），把排队时长算成「源站连续超时」会让健康度在几轮
          // 搜索后把 30 个源砍到 20 个。
          //
          // UI 仍然显示 timeout（用户看到的就是"这轮没等到"），但健康度只留痕
          // （unknown），不推进故障计数；真正的站源超时由 Java 侧抛
          // `源站 N 秒没有响应`，走下面的 [PlatformException] 分支计为 timeout。
          states[d.key] = states[d.key]!.copyWith(
            status: SourceSearchStatus.timeout,
            errorType: 'ForegroundBudget',
            durationMs: watch.elapsedMilliseconds - t0,
          );
        } on Object catch (error) {
          if (!alive()) {
            return;
          }
          final busy = _isBusyError(error);
          final network = !busy && _isNetworkError(error);
          final siteTimeout = !busy && !network && _isSiteTimeoutError(error);
          // 公共归因：把 `IllegalStateException("…Didn't find class…")` 这类
          // 笼统异常细分成 spider-class-missing / spider-md5-mismatch 等，
          // 让统计能分清「缺类」「下载失败」「加固壳」而不是一律 PlatformException。
          final SpiderFailure spiderFailure = busy || network || siteTimeout
              ? const SpiderFailure(kind: SpiderFailureKind.unknown)
              : SpiderFailure.fromError(error, sourceKey: d.key, siteName: d.name);
          states[d.key] = states[d.key]!.copyWith(
            status: busy
                ? SourceSearchStatus.busy
                : network
                ? SourceSearchStatus.networkError
                : siteTimeout
                ? SourceSearchStatus.timeout
                : SourceSearchStatus.failed,
            errorType: busy
                ? 'SourceBusy'
                : network
                ? 'NetworkError'
                : siteTimeout
                ? 'SiteTimeout'
                : spiderFailure.kind == SpiderFailureKind.runtimeFailed
                ? error.runtimeType.toString()
                : spiderFailure.kind.code,
            durationMs: watch.elapsedMilliseconds - t0,
          );
          final String effectiveKind = busy
              ? 'busy'
              : network
              ? 'network'
              : siteTimeout
              ? 'timeout'
              : spiderFailure.kind.code;
          failureKinds[effectiveKind] = (failureKinds[effectiveKind] ?? 0) + 1;
          if (spiderFailure.kind != SpiderFailureKind.unknown &&
              spiderFailure.kind != SpiderFailureKind.runtimeFailed) {
            _log(
              'AGG spider_failure sid=$sessionId src=${d.key} '
              'kind=${spiderFailure.kind.code} class=${_clip(spiderFailure.className)} '
              'packed=${spiderFailure.needsPackedRuntime}',
            );
          }
        }
        _inflight[sessionId]?.remove(d.key);
        _recordHealth(
          sessionId,
          d.key,
          states[d.key]!.status,
          keyword: keyword,
          errorType: states[d.key]!.errorType,
        );
        final state = states[d.key]!;
        _log(
          'AGG search sid=$sessionId src=${d.key}(${d.name}) '
          'kw=${_clip(keyword)} ver=$configVersion '
          'dur=${state.durationMs}ms status=${state.status.name} n=${state.resultCount}'
          '${state.errorType.isEmpty ? '' : ' err=${state.errorType}'}',
        );
        emit();
      }
    }

    final workerCount =
        concurrency < 1 ? 1 : (concurrency > queue.length ? queue.length : concurrency);
    if (workerCount == 0) {
      budgetTimer.cancel();
      emit(done: true);
      await controller.close();
      return;
    }

    await Future.wait([for (var i = 0; i < workerCount; i++) worker()]);
    budgetTimer.cancel();

    if (budgetExpired && alive()) {
      for (final entry in states.entries.toList()) {
        if (entry.value.status == SourceSearchStatus.searching) {
          states[entry.key] = entry.value.copyWith(
            status: dispatched.contains(entry.key)
                ? SourceSearchStatus.timeout
                : SourceSearchStatus.notParticipating,
            errorType: 'BudgetExceeded',
          );
        }
      }
    }

    // 收尾兜底：任何还停在 searching 的源（预算定时器没来得及跑、worker 提前
    // return）都必须落到明确终态。**没发出过请求的源记 notParticipating**，
    // 不能拿「站点超时」冒充——否则 hit+empty+timeout+fail+busy+auth+
    // isolated+notpart 永远小于 planned，「100 站只跑了 74 站、剩下 26 站
    // 去哪了」就说不清（B-1 的可解释性要求）。
    for (final entry in states.entries.toList()) {
      if (entry.value.status != SourceSearchStatus.searching) {
        continue;
      }
      states[entry.key] = entry.value.copyWith(
        status: dispatched.contains(entry.key)
            ? SourceSearchStatus.timeout
            : SourceSearchStatus.notParticipating,
        errorType: 'NotSettled',
      );
    }

    // 汇总行必须**无条件**打：预算到点后 `alive()` 已为 false，旧写法会把
    // 「这一轮到底跑了多少源、多少超时」的唯一汇总吞掉，只剩零散行。
    final s = states.values;
    for (final SourceSearchState st in s) {
      _attempts[st.sourceKey] = (_attempts[st.sourceKey] ?? 0) + 1;
      if (st.status == SourceSearchStatus.hasResults) {
        _hits[st.sourceKey] = (_hits[st.sourceKey] ?? 0) + 1;
      }
    }
    final int accounted = s.length;
    // 会计恒等式：每个唯一源必须且只能落进一个桶，且会话收口时没有在途请求。
    // 只比 accounted 与 eligibleCount 会把「健康度挡掉的源」误判成丢源。
    int bucket(SourceSearchStatus st) => s.where((x) => x.status == st).length;
    final int bucketSum = bucket(SourceSearchStatus.hasResults) +
        bucket(SourceSearchStatus.empty) +
        bucket(SourceSearchStatus.timeout) +
        bucket(SourceSearchStatus.failed) +
        bucket(SourceSearchStatus.busy) +
        bucket(SourceSearchStatus.networkError) +
        bucket(SourceSearchStatus.unknown) +
        bucket(SourceSearchStatus.needsAuth) +
        bucket(SourceSearchStatus.qualityIsolated) +
        bucket(SourceSearchStatus.unhealthy) +
        bucket(SourceSearchStatus.notParticipating);
    final bool accountingOk =
        bucketSum == accounted && ((_inflight[sessionId]?.length ?? 0) == 0);
    final int maxDur = s.fold<int>(
      0,
      (m, x) => x.durationMs > m ? x.durationMs : m,
    );
    _log(
      'AGG summary sid=$sessionId kw=${_clip(keyword)} ver=$configVersion '
      'src=${s.length} planned=$eligibleCount dups=$duplicateCount '
      'hit=${s.where((x) => x.status == SourceSearchStatus.hasResults).length} '
      'empty=${s.where((x) => x.status == SourceSearchStatus.empty).length} '
      'timeout=${s.where((x) => x.status == SourceSearchStatus.timeout).length} '
      'fail=${s.where((x) => x.status == SourceSearchStatus.failed).length} '
      'busy=${s.where((x) => x.status == SourceSearchStatus.busy).length} '
      'net=${s.where((x) => x.status == SourceSearchStatus.networkError).length} '
      'unknown=${s.where((x) => x.status == SourceSearchStatus.unknown).length} '
      'auth=${s.where((x) => x.status == SourceSearchStatus.needsAuth).length} '
      'isolated=${s.where((x) => x.status == SourceSearchStatus.qualityIsolated).length} '
      'unhealthy=${s.where((x) => x.status == SourceSearchStatus.unhealthy).length} '
      'notpart=${s.where((x) => x.status == SourceSearchStatus.notParticipating).length} '
      'budget=${budgetExpired ? 'expired' : 'ok'} max_dur=${maxDur}ms '
      'kinds=${_kindSummary(failureKinds)} '
      'inflight=${_inflight[sessionId]?.length ?? 0} '
      'n=${hits.length} ms=${watch.elapsedMilliseconds} '
      'total=$accounted buckets=$bucketSum '
      'accounted=$accounted ok=$accountingOk',
    );
      // B2：会话收口时打一行主 Isolate 度量（事件循环滞后 + 各段耗时）。
      PerfProbe.instance.flush('agg sid=$sessionId');

    _inflight.remove(sessionId);
    _sessionCancel.remove(sessionId);
    if (alive()) {
      controller.add(snapshot(done: true));
      await controller.close();
    } else if (!controller.isClosed) {
      await controller.close();
    }
  }

  /// 把一次搜索结论喂给健康度状态机，并在状态发生变化时留痕。
  ///
  /// 口径与 P2-05-R2 的状态语义一一对应：EMPTY/BUSY/未参与/质量隔离不算失败，
  /// NEEDS_AUTH 进认证态，只有 TIMEOUT/FAILED 计入真实故障。
  void _recordHealth(
    int sessionId,
    String siteKey,
    SourceSearchStatus status, {
    String? keyword,
    String? errorType,
  }) {
    final store = health;
    if (store == null) {
      return;
    }
    var outcome = switch (status) {
      SourceSearchStatus.hasResults => HealthOutcome.hasResults,
      SourceSearchStatus.empty => HealthOutcome.empty,
      SourceSearchStatus.timeout => HealthOutcome.timeout,
      SourceSearchStatus.failed => HealthOutcome.failed,
      SourceSearchStatus.networkError => HealthOutcome.networkError,
      SourceSearchStatus.unknown => HealthOutcome.unknown,
      SourceSearchStatus.busy => HealthOutcome.busy,
      SourceSearchStatus.needsAuth => HealthOutcome.needsAuth,
      SourceSearchStatus.qualityIsolated => HealthOutcome.qualityIsolated,
      SourceSearchStatus.notParticipating => HealthOutcome.notParticipating,
      SourceSearchStatus.searching => null,
      SourceSearchStatus.unhealthy => null,
    };
    // P3-2 / N2：前台预算到点只能证明「这一轮没等到」，证明不了站源坏了。
    // 记成 unknown（只留痕、不推进故障计数），避免运行时争用把源打成长期 unhealthy。
    if (errorType == 'ForegroundBudget') {
      outcome = HealthOutcome.unknown;
    }
    if (outcome == null) {
      return;
    }
    final changed = store.recordSearch(
      siteKey,
      outcome,
      now: _clock(),
      keyword: keyword,
    );
    if (!changed) {
      return;
    }
    final record = store.recordOf(siteKey);
    _log(
      'AGG health sid=$sessionId src=$siteKey state=${record.state.name} '
      'reason=${record.lastChangeReason} timeouts=${record.consecutiveTimeouts} '
      'fails=${record.consecutiveFailures} faults=${record.consecutiveFaults} '
      'search_ok=${record.searchVerified} detail_ok=${record.detailVerified} '
      'unknown=${record.unknownCount} net=${record.networkErrorCount}',
    );
  }

  /// 空结果该怎么归类。
  ///
  /// - 网盘类（`ext` 带 `Cloud-drive`）：空列表通常意味着"我的云盘没内容/没登录"，
  ///   沿用既有口径记 [SourceSearchStatus.needsAuth]；
  /// - JS 源（`type == 4`）：内核 `JsSpider.onJsThread(..., "{}")` 会把任何异常
  ///   吞成 `{}`，Dart 侧只看到空 —— 只能记 [SourceSearchStatus.unknown]；
  /// - 其余（Java `csp_*`）：内核正常返回空列表，记 [SourceSearchStatus.empty]。
  static SourceSearchStatus _emptyStatusOf(SourceDescriptor d) {
    if (d.requiresLogin) {
      return SourceSearchStatus.needsAuth;
    }
    if (d.type == 4) {
      return SourceSearchStatus.unknown;
    }
    return SourceSearchStatus.empty;
  }

  static String _clip(String value) =>
      value.length <= 40 ? value : '${value.substring(0, 40)}…';

  /// 是否为"源站忙"（Java 调度器在 abandoned 同 key 上直接拒绝的新请求）。
  ///
  /// 原生侧抛的是 `IllegalStateException`/`PlatformException`，消息以
  /// `源站忙：上一次请求仍在执行` 开头（见 `SpiderTaskScheduler.BUSY_MESSAGE`）。
  /// SourceBusy 的一次性受控重试：退避后再打一次，仍忙则按 busy 记账。
  ///
  /// 约束：只重试一次；退避 + 剩余预算不足时直接放弃；会话被取消/alive() 为假就停。
  Future<List<Vod>> _searchWithBusyRetry(
    Future<List<Vod>> Function() attempt, {
    required String siteKey,
    required String keyword,
    required int sessionId,
    required bool Function() alive,
    required int Function() elapsed,
  }) async {
    try {
      return await attempt();
    } on Object catch (error) {
      if (!_isBusyError(error) || !alive()) {
        rethrow;
      }
      final int remaining =
          overallBudget.inMilliseconds - elapsed() - busyRetryBackoff.inMilliseconds;
      if (remaining <= 0) {
        rethrow;
      }
      _log(
        'AGG busy_retry sid=$sessionId src=$siteKey kw=${_clip(keyword)} '
        'backoff_ms=${busyRetryBackoff.inMilliseconds} remaining_ms=$remaining',
      );
      await Future<void>.delayed(busyRetryBackoff);
      if (!alive()) {
        rethrow;
      }
      return attempt();
    }
  }

  static bool _isBusyError(Object error) {
    final String text = error.toString();
    // ① 内核自定义文案「源站忙」；② 平台通道上的 BusyException；
    // ③ PlatformException(code: 'busy', …) 的 toString 形状。
    return text.contains('源站忙') ||
        text.contains('BusyException') ||
        text.contains('code: busy') ||
        text.contains("code: 'busy'");
  }

  /// 是否为**站源自己**的超时（Java 侧前台预算跑完抛出的异常）。
  ///
  /// `CatVodEngine` 抛的是 `IllegalStateException("源站 8 秒没有响应…")`，
  /// 经平台通道变成 `PlatformException`。只有这类才计入站源超时；
  /// 调度器排队导致的 Dart 侧 `TimeoutException` 走 `ForegroundBudget`，不计故障。
  static bool _isSiteTimeoutError(Object error) {
    final text = error.toString();
    return text.contains('没有响应') || text.contains('SiteTimeout');
  }

  /// 是否为**明确**的网络错误。
  ///
  /// 只认这些可判定的信号；判不出来就落到 [SourceSearchStatus.failed]，
  /// 绝不为了好看把它说成 empty。
  static bool _isNetworkError(Object error) {
    final text = error.toString();
    const markers = <String>[
      'SocketException',
      'ClientException',
      'Connection refused',
      'Connection reset',
      'Failed host lookup',
      'Network is unreachable',
      'No route to host',
      'HandshakeException',
      'NetworkException',
      'ENETUNREACH',
      'EHOSTUNREACH',
    ];
    for (final marker in markers) {
      if (text.contains(marker)) {
        return true;
      }
    }
    return false;
  }
}

/// `kind=a:162,b:3` 形式的一行归因，按键名排序，空表给 `none`。
  /// 按 api 形态分组的直方图（只用于日志解释，不做能力判定）。
  Map<String, int> _runtimeHistogram(List<SourceDescriptor> list) {
    final Map<String, int> out = <String, int>{};
    for (final SourceDescriptor d in list) {
      final String api = (d.site.api ?? '').toLowerCase();
      final String kind = api.startsWith('csp_')
          ? 'java'
          : (api.startsWith('js_') || api.endsWith('.js'))
              ? 'js'
              : api.endsWith('.py')
                  ? 'py'
                  : api.startsWith('http')
                      ? 'cms'
                      : 'other';
      out[kind] = (out[kind] ?? 0) + 1;
    }
    return out;
  }

  String _histogramText(Map<String, int> histogram) {
    if (histogram.isEmpty) {
      return 'none';
    }
    final List<String> keys = histogram.keys.toList()..sort();
    return keys.map((k) => '$k:${histogram[k]}').join(',');
  }

String _kindSummary(Map<String, int> kinds) {
  if (kinds.isEmpty) {
    return 'none';
  }
  final List<String> keys = kinds.keys.toList()..sort();
  return keys.map((k) => '$k:${kinds[k]}').join(',');
}
