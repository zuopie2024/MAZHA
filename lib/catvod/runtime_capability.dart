import 'package:flutter/foundation.dart';

import 'package:m3_catvod/config/tvbox_config.dart';

/// 站源实际需要的运行时类型。
///
/// 判定依据只有一件事：`TvBoxSite.api` 的形态与内核里**真实存在**的执行通道，
/// 不按站点名字猜、不按「别家有所以我们也能跑」推断。
enum SourceRuntime {
  /// `csp_*`：Java Spider，由内核 `DexClassLoader` 加载订阅下发的 jar。
  javaJar,

  /// `js_*` 或 api 直接是 `.js` 地址：内核 QuickJS 通道。
  javascript,

  /// `.py`：当前内核没有 Python 运行时，导入即不可执行。
  pythonMissing,

  /// 普通 CMS / XML 接口（api 是 http JSON/XML），走 Dart 侧直连。
  cmsHttp,

  /// 直播源（`type == 3` 且非 spider），只有模型、没有直播 UI。
  liveStream,

  /// 形态不认识：既不匹配上面任何一种，也没有可用的执行通道。
  unknown,
}

/// 单个站源的运行时判定结果。
@immutable
class RuntimeCapability {
  const RuntimeCapability({
    required this.siteKey,
    required this.siteName,
    required this.api,
    required this.runtime,
    required this.runnable,
    required this.reason,
    this.dependencies = const <String>[],
    this.packed = false,
  });

  final String siteKey;
  final String siteName;
  final String api;
  final SourceRuntime runtime;

  /// 在当前构建里能不能真正跑起来。`false` 时 [reason] 必须写清缺什么。
  final bool runnable;
  final String reason;
  final List<String> dependencies;

  /// 是否命中过加固壳特征（`csp_*` 里出现过 class-missing 的站点）。
  final bool packed;

  String get runtimeLabel => switch (runtime) {
        SourceRuntime.javaJar => 'Java Spider (jar)',
        SourceRuntime.javascript => 'JavaScript (QuickJS)',
        SourceRuntime.pythonMissing => 'Python（未接入）',
        SourceRuntime.cmsHttp => 'CMS/HTTP',
        SourceRuntime.liveStream => '直播流',
        SourceRuntime.unknown => '未知',
      };
}

/// 一次解析结果的运行时矩阵。
@immutable
class RuntimeMatrix {
  const RuntimeMatrix({
    required this.items,
    required this.jarPresent,
    this.jarUrl,
  });

  final List<RuntimeCapability> items;
  final bool jarPresent;
  final String? jarUrl;

  Map<SourceRuntime, int> get counts {
    final Map<SourceRuntime, int> out = <SourceRuntime, int>{
      for (final SourceRuntime r in SourceRuntime.values) r: 0,
    };
    for (final RuntimeCapability c in items) {
      out[c.runtime] = (out[c.runtime] ?? 0) + 1;
    }
    return out;
  }

  int get runnableCount => items.where((RuntimeCapability c) => c.runnable).length;

  int get blockedCount => items.length - runnableCount;

  /// 不可执行站点的原因分布（值形如 `no-python-runtime`）。
  Map<String, int> get blockedReasons {
    final Map<String, int> out = <String, int>{};
    for (final RuntimeCapability c in items) {
      if (c.runnable) {
        continue;
      }
      out[c.reason] = (out[c.reason] ?? 0) + 1;
    }
    return out;
  }

  /// 一行诊断日志：不含任何 URL query，可直接落盘。
  String summaryLine() {
    final Map<SourceRuntime, int> c = counts;
    final String why = blockedReasons.entries
        .map((MapEntry<String, int> e) => '${e.key}:${e.value}')
        .join(',');
    return 'total=${items.length} java=${c[SourceRuntime.javaJar]} '
        'js=${c[SourceRuntime.javascript]} py=${c[SourceRuntime.pythonMissing]} '
        'cms=${c[SourceRuntime.cmsHttp]} live=${c[SourceRuntime.liveStream]} '
        'unknown=${c[SourceRuntime.unknown]} runnable=$runnableCount '
        'blocked=$blockedCount jar=${jarPresent ? 'yes' : 'no'}'
        '${why.isEmpty ? '' : ' why=$why'}';
  }
}

const String _kPythonReason = 'no-python-runtime';
const String _kNoJarReason = 'jar-missing';
const String _kUnknownReason = 'unknown-api-shape';

/// 判定一个站源需要什么运行时、当前能否执行。
///
/// 规则来源（只读对照，不抄代码）：FongMi `cv/utils/RuntimeModule.java:36-43`
/// 把运行时分成 PYTHON / NODEJS / QUICKJS / THUNDER / MPV / BDJ；MAZHA 当前内核
/// 只有 Java jar 与 QuickJS 两条通道，Python 没有，直播只有模型。
RuntimeCapability capabilityOf(TvBoxSite site, {required bool jarPresent}) {
  final String api = (site.api ?? '').trim();
  final String lower = api.toLowerCase();

  if (api.startsWith('csp_')) {
    return RuntimeCapability(
      siteKey: site.key,
      siteName: site.name,
      api: api,
      runtime: SourceRuntime.javaJar,
      runnable: jarPresent,
      reason: jarPresent ? '' : _kNoJarReason,
      dependencies: <String>[if (jarPresent) 'jar'],
    );
  }
  if (api.startsWith('js_') ||
      lower.endsWith('.js') ||
      (lower.startsWith('http') && lower.contains('.js?'))) {
    return RuntimeCapability(
      siteKey: site.key,
      siteName: site.name,
      api: api,
      runtime: SourceRuntime.javascript,
      runnable: true,
      reason: '',
      dependencies: const <String>['quickjs'],
    );
  }
  if (lower.endsWith('.py') || api.startsWith('py_') || api.startsWith('python')) {
    return RuntimeCapability(
      siteKey: site.key,
      siteName: site.name,
      api: api,
      runtime: SourceRuntime.pythonMissing,
      runnable: false,
      reason: _kPythonReason,
      dependencies: const <String>['python'],
    );
  }
  if (site.type == 3 && !api.startsWith('csp_')) {
    return RuntimeCapability(
      siteKey: site.key,
      siteName: site.name,
      api: api,
      runtime: SourceRuntime.liveStream,
      runnable: true,
      reason: '',
      dependencies: const <String>['live-model'],
    );
  }
  if (lower.startsWith('http') && api.isNotEmpty) {
    return RuntimeCapability(
      siteKey: site.key,
      siteName: site.name,
      api: api,
      runtime: SourceRuntime.cmsHttp,
      runnable: true,
      reason: '',
      dependencies: const <String>['dart-http'],
    );
  }
  return RuntimeCapability(
    siteKey: site.key,
    siteName: site.name,
    api: api,
    runtime: SourceRuntime.unknown,
    runnable: false,
    reason: _kUnknownReason,
  );
}

/// 为一份配置整体算运行时矩阵。
RuntimeMatrix runtimeMatrixOf(TvBoxConfig config) {
  final String spider = (config.spider ?? '').trim();
  final bool jarPresent = spider.isNotEmpty;
  final List<RuntimeCapability> items = <RuntimeCapability>[
    for (final TvBoxSite site in config.sites)
      capabilityOf(site, jarPresent: jarPresent),
  ];
  return RuntimeMatrix(
    items: items,
    jarPresent: jarPresent,
    jarUrl: jarPresent ? spider.split(';').first : null,
  );
}
