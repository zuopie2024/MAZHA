import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/ui/expressive/expressive_loading.dart';
import 'package:material_ui/material_ui.dart';

import 'package:m3_catvod/catvod/catvod_repository.dart';
import 'package:m3_catvod/catvod/js/js_script_cache.dart';
import 'package:m3_catvod/catvod/js/js_site_probe.dart';
import 'package:m3_catvod/catvod/kernel_route.dart';
import 'package:m3_catvod/catvod/live/live_probe.dart';
import 'package:m3_catvod/config/tvbox_config.dart';
import 'package:m3_catvod/diag/diag_log.dart';
import 'package:m3_catvod/catvod/runtime_capability.dart';
import 'package:m3_catvod/providers/catvod_providers.dart';
import 'package:m3_catvod/ui/typography.dart';

/// 站源运行时诊断页。
///
/// 存在的理由：JS / Python / jar 三类站源在当前内核里能不能跑，取决于运行时是否就位
/// （QuickJS 需要外部 runtime 模块 APK，Python 根本没有通道）。以前这些结论只写在
/// 日志里，用户看到的只是一个「首页加载失败」。这一页把每个站源需要什么、缺什么直接
/// 摆出来，用的是 `lib/catvod/runtime_capability.dart` 的真实判定，不额外猜测。
class SiteRuntimeView extends ConsumerStatefulWidget {
  const SiteRuntimeView({
    super.key,
    this.routeProbe,
    this.jsProbe,
    this.liveProbe,
  });

  /// 路由结论的来源。缺省走原生通道；测试可注入假实现（平台通道在 widget 测试里
  /// 不会真正应答，注入是唯一能验证「内核回话」这条分支的办法）。
  final Future<List<SiteRouteInfo>> Function()? routeProbe;

  /// Dart 侧 JS 引擎探针：内核不接管 JS 时（真机实测 KERNEL 0/51），
  /// 只有进程内 QuickJS 能回答「这个 JS 源到底跑不跑得起来」。
  final Future<JsSiteProbeResult?> Function()? jsProbe;

  /// 直播源探针：订阅里的第一条直播源会被真的取回来解析一遍。
  /// 订阅若写了直播源却一条频道都解析不出来，问题出在解析或网络，不在播放器。
  final Future<LiveProbeSummary?> Function()? liveProbe;

  @override
  ConsumerState<SiteRuntimeView> createState() => _SiteRuntimeViewState();
}

class _SiteRuntimeViewState extends ConsumerState<SiteRuntimeView> {
  /// 原生内核的路由结论（通道 com.m3catvod/kernel 的 routes 方法）。
  /// 这是**唯一**能回答「这个 JS 源到底能不能跑」的事实来源：Dart 侧只能按 api 形态猜。
  List<SiteRouteInfo>? _routes;
  String? _probeError;

  /// 内核探针的回执（probeAll 的返回值），用来解释「为什么是 0 条」。
  String? _probeNote;

  /// Dart JS 引擎的探针结论（null = 这份订阅里没有 JS 站源）。
  JsSiteProbeResult? _jsResult;
  String? _jsError;

  /// JS 探针是否正在跑。内核探针先返回、JS 探针后跑，这一小段时间里
  /// `_jsResult` 仍是 null；不区分「还在跑」与「没有 JS 源」会把
  /// 「正在执行」写成「这份订阅里没有 JS 站源」，是真机上真骗过人的那种错。
  bool _jsProbing = false;

  /// 直播源解析结论（null = 这份订阅里没写直播源）。
  LiveProbeSummary? _liveResult;
  String? _liveError;

  /// 直播探针是否正在跑（同一个坑：null 既可能是「没有直播源」也可能是「还没跑完」）。
  bool _liveProbing = false;
  bool _probing = true;

  @override
  void initState() {
    super.initState();
    _probe();
  }

  Future<List<SiteRouteInfo>> _nativeProbe() async {
    await KernelRouteClient.instance.setMode(RouteMode.probe);
    // 内核是空进程：必须先把当前订阅下发过去，否则 probeAll 只会回 {"sites":0}。
    // 这条链路上「0 站点」不是失败，而是「还没喂配置」。
    final TvBoxConfig? config = ref.read(subscriptionProvider).value;
    final List<String> steps = <String>[];
    if (config != null) {
      final String applied = await KernelRouteClient.instance.applyConfig(
        kernelConfigJson(config),
      );
      steps.add('applyConfig=$applied');
    }
    final String summary = await KernelRouteClient.instance.probeAll();
    steps.add('probeAll=$summary');
    if (mounted) {
      setState(() {
        _probeNote = steps.join(' · ');
      });
    }
    return KernelRouteClient.instance.routes();
  }

  /// 默认实现：把订阅里的 JS 站源逐个跑一遍（最多 8 个），
  /// 走 6h 脚本缓存 + 进程内 QuickJS，`req()` 缺响应时由 Dart 侧补取后重放。
  Future<JsSiteProbeResult?> _nativeJsProbe() async {
    final TvBoxConfig? config = ref.read(subscriptionProvider).value;
    if (config == null) {
      return null;
    }
    final List<TvBoxSite> sites = jsSites(config);
    if (sites.isEmpty) {
      return null;
    }
    final JsProbeBatch batch = await probeJsSites(
      sites: sites,
      cache: JsScriptCache(fetcher: HttpJsScriptFetcher()),
    );
    for (final JsSiteProbeResult r in batch.results) {
      // 每个站源的结论都落一行日志：真机上据此判断谁跑通、谁取过网络。
      sourceLog(
        'JS_PROBE site=${r.siteKey} ok=${r.ok} fetches=${r.httpFetches} '
        'action=${r.action} detail=${r.detail}',
      );
    }
    return batch.best;
  }

  /// 默认实现：取订阅里的第一条直播源，走仓库真实拉取 + 解析（M3U / TXT 都认）。
  /// 订阅里没有直播源时返回 null，页面上说明「无需探针」而不是报错。
  Future<LiveProbeSummary?> _nativeLiveProbe() async {
    final TvBoxConfig? config = ref.read(subscriptionProvider).value;
    if (config == null || config.lives.isEmpty) {
      return null;
    }
    final TvBoxLive live = config.lives.first;
    final CatVodRepository repository = ref.read(catVodRepositoryProvider);
    final LiveProbeSummary summary = await probeLive(live, repository.loadLive);
    sourceLog('LIVE_PROBE ${summary.summaryLine}');
    return summary;
  }

  Future<void> _probe() async {
    // 三条探针是顺序跑的：后面的还没开始，卡片上却是 null。先把「进行中」全部
    // 打开，每条自己跑完再关，避免中途把「还没跑」写成「没有这类站源」。
    setState(() {
      _probing = true;
      _jsProbing = true;
      _liveProbing = true;
    });
    try {
      final List<SiteRouteInfo> routes =
          await (widget.routeProbe ?? _nativeProbe)();
      if (!mounted) {
        return;
      }
      setState(() {
        _routes = routes;
        _probing = false;
      });
      // 内核探针有结论之后再跑一次 Dart JS 探针：两条结论并排才有意义。
      try {
        final JsSiteProbeResult? js =
            await (widget.jsProbe ?? _nativeJsProbe)();
        if (!mounted) {
          return;
        }
        setState(() {
          _jsResult = js;
          _jsProbing = false;
        });
      } on Object catch (error) {
        if (!mounted) {
          return;
        }
        setState(() {
          _jsError = error.toString();
          _jsProbing = false;
        });
      }
      // 直播源与站源是两条独立能力：JS 探针失败也不该跳过它。
      try {
        final LiveProbeSummary? live =
            await (widget.liveProbe ?? _nativeLiveProbe)();
        if (!mounted) {
          return;
        }
        setState(() {
          _liveResult = live;
          _liveProbing = false;
        });
      } on Object catch (error) {
        if (!mounted) {
          return;
        }
        setState(() {
          _liveError = error.toString();
          _liveProbing = false;
        });
      }
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _probeError = error.toString();
        _probing = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AsyncValue<dynamic> subscription = ref.watch(subscriptionProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('站源运行时诊断')),
      body: subscription.when(
        loading: () => const Center(child: ExpressiveLoadingIndicator(size: 36)),
        error: (Object error, StackTrace _) => Padding(
          padding: const EdgeInsets.all(20),
          child: Text('读不到订阅配置：$error'),
        ),
        data: (dynamic config) {
          if (config == null) {
            return const Padding(
              padding: EdgeInsets.all(20),
              child: Text('还没有订阅。先到「订阅」里加一份配置，再回来看诊断。'),
            );
          }
          final RuntimeMatrix matrix = runtimeMatrixOf(config);
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            children: <Widget>[
              _SummaryCard(matrix: matrix, theme: theme),
              const SizedBox(height: 12),
              _ProbeCard(
                theme: theme,
                probing: _probing,
                error: _probeError,
                routes: _routes,
                note: _probeNote,
              ),
              const SizedBox(height: 12),
              _JsProbeCard(
                theme: theme,
                result: _jsResult,
                error: _jsError,
                probing: _jsProbing,
              ),
              const SizedBox(height: 12),
              _LiveProbeCard(
                theme: theme,
                result: _liveResult,
                error: _liveError,
                probing: _liveProbing,
              ),
              const SizedBox(height: 12),
              _RuntimeNotes(theme: theme),
              const SizedBox(height: 16),
              Text('逐个站源', style: AppTextStyle.title3.of(context)),
              const SizedBox(height: 8),
              for (final RuntimeCapability item in matrix.items)
                _SiteRow(
                  item: item,
                  theme: theme,
                  route: _routeOf(item.siteKey),
                ),
              if (matrix.items.isEmpty)
                Text(
                  '这份订阅里没有站源条目。',
                  style: AppTextStyle.caption1
                      .of(context)
                      .copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
            ],
          );
        },
      ),
    );
  }

  /// 原生返回的轨道结论里找这条站源（key 可能带后缀，做包含匹配兜底）。
  SiteRouteInfo? _routeOf(String siteKey) {
    final List<SiteRouteInfo>? routes = _routes;
    if (routes == null || routes.isEmpty) {
      return null;
    }
    for (final SiteRouteInfo route in routes) {
      if (route.key == siteKey) {
        return route;
      }
    }
    for (final SiteRouteInfo route in routes) {
      if (route.key.contains(siteKey) || siteKey.contains(route.key)) {
        return route;
      }
    }
    return null;
  }
}

/// Dart JS 引擎探针结论卡（P4 收口第二片）。
///
/// 内核那一条轨道是空的（真机 51 个站源 KERNEL 0 条），所以「JS 源能不能跑」
/// 只能由进程内 QuickJS 回答：这一卡显示它是真的执行成功，还是卡在哪一步。
class _JsProbeCard extends StatelessWidget {
  const _JsProbeCard({
    required this.theme,
    this.result,
    this.error,
    this.probing = false,
  });

  final ThemeData theme;
  final JsSiteProbeResult? result;
  final String? error;

  /// 探针还在跑。此时 [result] 必为空，不能据此断言「这份订阅里没有 JS 站源」。
  final bool probing;

  @override
  Widget build(BuildContext context) {
    final String body;
    final JsSiteProbeResult? r = result;
    if (error != null) {
      body = 'Dart JS 引擎探针异常：$error';
    } else if (r == null && probing) {
      body = '正在用 Dart 侧 QuickJS 跑站源脚本（req() 缺响应会自动补取后重放）…';
    } else if (r == null) {
      body = '这份订阅里没有 JS 站源（api 不是 .js / js: 形态），无需探针。';
    } else if (r.ok) {
      // 取回次数 > 0 说明脚本真的发过网络请求，且是 Dart 侧补取后重放成功的。
      final String http = r.httpFetches > 0
          ? '（Dart 侧补取并重放 ${r.httpFetches} 次）'
          : '';
      body =
          '${r.siteKey} 已由 Dart 侧 QuickJS 执行成功：${r.action} 返回${r.preview.isEmpty ? '空' : '：${r.preview}'}$http';
    } else {
      body = '${r.siteKey} 在 Dart 侧跑不起来：${r.detail}';
    }
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('Dart JS 引擎探针', style: AppTextStyle.title3.of(context)),
          const SizedBox(height: 6),
          Text(
            body,
            style: AppTextStyle.caption1
                .of(context)
                .copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.45,
                ),
          ),
        ],
      ),
    );
  }
}

/// 直播源探针结论卡（P4：M3U / TXT 清单）。
///
/// 「直播源加载成功」这句话本身没有信息量：真正要回答的是解析出多少分组、
/// 多少频道、有没有节目单。取不回来就写原因，取回来是空清单也照实说。
class _LiveProbeCard extends StatelessWidget {
  const _LiveProbeCard({
    required this.theme,
    this.result,
    this.error,
    this.probing = false,
  });

  final ThemeData theme;
  final LiveProbeSummary? result;
  final String? error;

  /// 探针还在跑时 [result] 必为空，不能写成「这份订阅里没有直播源」。
  final bool probing;

  @override
  Widget build(BuildContext context) {
    final String body;
    final LiveProbeSummary? r = result;
    if (error != null) {
      body = '直播源探针异常：$error';
    } else if (r == null && probing) {
      body = '正在拉取订阅里的直播源（M3U / TXT）并解析频道…';
    } else if (r == null) {
      body = '这份订阅里没有直播源（lives 为空），无需探针。';
    } else {
      body = r.summaryLine;
    }
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('直播源解析探针', style: AppTextStyle.title3.of(context)),
          const SizedBox(height: 6),
          Text(
            body,
            style: AppTextStyle.caption1
                .of(context)
                .copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.45,
                ),
          ),
        ],
      ),
    );
  }
}

/// 原生探针结论卡：这一块不是猜的，是内核 `routes()` 返回的真实轨道。
class _ProbeCard extends StatelessWidget {
  const _ProbeCard({
    required this.theme,
    required this.probing,
    required this.error,
    required this.routes,
    this.note,
  });

  final ThemeData theme;
  final bool probing;
  final String? error;
  final List<SiteRouteInfo>? routes;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final String body;
    if (probing) {
      body = '正在向内核查询路由结论…';
    } else if (error != null) {
      body = '原生通道没有应答：$error';
    } else {
      final List<SiteRouteInfo> list = routes ?? const <SiteRouteInfo>[];
      final Map<String, int> tracks = <String, int>{};
      for (final SiteRouteInfo r in list) {
        tracks[r.track] = (tracks[r.track] ?? 0) + 1;
      }
      final String trackLine = tracks.entries
          .map((MapEntry<String, int> e) => '${e.key} ${e.value}')
          .join(' · ');
      body = list.isEmpty
          ? '内核返回 0 条路由结论（可能还没应用配置）。'
          : '内核已返回 ${list.length} 条路由结论：${trackLine.isEmpty ? '全部 UNKNOWN' : trackLine}';
    }
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('原生路由探针', style: AppTextStyle.title3.of(context)),
          const SizedBox(height: 6),
          Text(
            body,
            style: AppTextStyle.caption1
                .of(context)
                .copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.45,
                ),
          ),
          if (note != null && note!.isNotEmpty) ...<Widget>[
            const SizedBox(height: 6),
            Text(
              '内核探针回执：$note',
              style: AppTextStyle.caption1
                  .of(context)
                  .copyWith(
                    color: theme.colorScheme.onSurfaceVariant.withValues(
                      alpha: 0.78,
                    ),
                    height: 1.45,
                  ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.matrix, required this.theme});

  final RuntimeMatrix matrix;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    final Map<SourceRuntime, int> counts = matrix.counts;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            '共 ${matrix.items.length} 个站源 · 可执行 ${matrix.runnableCount} · '
            '不可执行 ${matrix.blockedCount}',
            style: AppTextStyle.title3.of(context),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              _CountChip('jar', counts[SourceRuntime.javaJar] ?? 0, theme),
              _CountChip('JS', counts[SourceRuntime.javascript] ?? 0, theme),
              _CountChip(
                'Python',
                counts[SourceRuntime.pythonMissing] ?? 0,
                theme,
              ),
              _CountChip('CMS', counts[SourceRuntime.cmsHttp] ?? 0, theme),
              _CountChip('直播', counts[SourceRuntime.liveStream] ?? 0, theme),
              _CountChip('未知', counts[SourceRuntime.unknown] ?? 0, theme),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            matrix.jarPresent
                ? '订阅声明了 spider jar：${matrix.jarUrl ?? ''}'
                : '订阅没有声明 spider jar：`csp_` 型站源不可执行',
            style: AppTextStyle.caption1
                .of(context)
                .copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _CountChip extends StatelessWidget {
  const _CountChip(this.label, this.count, this.theme);

  final String label;
  final int count;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(
      color: count == 0
          ? theme.colorScheme.surfaceContainerHighest
          : theme.colorScheme.primaryContainer,
      borderRadius: BorderRadius.circular(999),
    ),
    child: Text('$label $count', style: AppTextStyle.caption2.of(context)),
  );
}

class _RuntimeNotes extends StatelessWidget {
  const _RuntimeNotes({required this.theme});

  final ThemeData theme;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: theme.colorScheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text('运行时的真实约束', style: AppTextStyle.title3.of(context)),
        const SizedBox(height: 8),
        for (final String line in const <String>[
          'JS 站源：内核走 FongMi 的 RuntimeModule，要求宿主另装同签名模块包 '
              'com.fongmi.runtime.quickjs；没装时该类站源跑不起来（不是配置错误）。',
          'Python 站源：当前内核没有 Python 通道，标为不可执行，不是漏配。',
          'jar 站源：需要订阅里声明 spider jar，并用 `csp_` 前缀引用类名。',
          '剧本缓存：JS 脚本会落盘 6 小时，断网时优先用旧缓存，不会每次启动重下。',
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              '· $line',
              style: AppTextStyle.caption1
                  .of(context)
                  .copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    height: 1.45,
                  ),
            ),
          ),
      ],
    ),
  );
}

class _SiteRow extends StatelessWidget {
  const _SiteRow({required this.item, required this.theme, this.route});

  final RuntimeCapability item;
  final ThemeData theme;
  final SiteRouteInfo? route;

  @override
  Widget build(BuildContext context) {
    final Color dot = item.runnable
        ? const Color(0xFF2E7D32)
        : theme.colorScheme.error;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 8,
            height: 8,
            margin: const EdgeInsets.only(top: 7),
            decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(item.siteName, style: AppTextStyle.title3.of(context)),
                const SizedBox(height: 2),
                Text(
                  '${item.runtimeLabel} · ${runtimeReasonText(item)}',
                  style: AppTextStyle.caption1
                      .of(context)
                      .copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        height: 1.4,
                      ),
                ),
                if (item.api.isNotEmpty)
                  Text(
                    _shortApi(item.api),
                    style: AppTextStyle.caption2
                        .of(context)
                        .copyWith(
                          color: theme.colorScheme.onSurfaceVariant.withValues(
                            alpha: 0.7,
                          ),
                        ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String _shortApi(String api) =>
    api.length <= 56 ? api : '${api.substring(0, 56)}…';

/// 把 `runtime_capability.dart` 里的原因码翻成人话。
///
/// 约定：**不新增原因码**，只翻译既有三种；后续加码时这里会返回原文，
/// 便于一眼看出漏了翻译而不是显示空串。
String runtimeReasonText(RuntimeCapability item) {
  if (item.runnable) {
    return '可执行';
  }
  return switch (item.reason) {
    'no-python-runtime' => '缺 Python 运行时，当前内核没有这条通道',
    'jar-missing' => '订阅没有声明 spider jar',
    'unknown-api-shape' => 'api 形态认不出（不是 csp_/js/py/http 站点）',
    _ => item.reason.isEmpty ? '原因未记录' : item.reason,
  };
}
