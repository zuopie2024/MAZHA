import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:m3_catvod/config/app_config.dart';

/// Dart 侧唯一的原生出口。
///
/// Android 侧 `CatVodBridge`（Kotlin）把调用转给 `CatVodEngine`（Java），后者
/// 直接调用 CatVodSpider 的 `com.github.catvod.crawler.Spider`：
///   首页  → `homeContent(boolean filter)`
///   分类  → `categoryContent(tid, page, quick, filters)`
///   详情  → `detailContent(List<String> ids)`
///   搜索  → `searchContent(keyword, quick)`
///   播放  → `playerContent(flag, id, vipFlags)`
/// 返回的是内核原始 JSON 字符串，Dart 侧只解析不加工。
class CatVodApi {
  CatVodApi({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(channelName);

  static const channelName = 'com.m3catvod/catvod';
  static final CatVodApi instance = CatVodApi();

  final MethodChannel _channel;

  /// 初始化内核：缓存目录（spider jar / dex 输出都落在里面）。
  Future<void> init({required String cacheDir}) async {
    await _channel.invokeMethod<void>('init', {
      'cacheDir': cacheDir,
      'connectTimeout': kSpiderConnectTimeoutMs,
      'readTimeout': kSpiderReadTimeoutMs,
    });
  }

  /// P10-H 兼容性认证构建用：关闭内置后台自动探针（默认 true，正式包不变）。
  Future<void> setAutoProbeEnabled(bool enabled) async {
    await _channel.invokeMethod<void>('setAutoProbeEnabled', {
      'enabled': enabled,
    });
  }

  /// 把 Dart 侧抓到的 TVBox 配置（合并后的 JSON）交给内核建站点表。
  /// [spider] 是订阅里 `spider` 字段（已解析成绝对地址），内核会下载并用
  /// DexClassLoader 加载，`csp_XXX` 类就在这个 jar 里。
  Future<int> setConfig(String configJson, {String? spider}) async {
    final count = await _channel.invokeMethod<int>('setConfig', {
      'config': configJson,
      if (spider != null && spider.isNotEmpty) 'spider': spider,
    });
    return count ?? 0;
  }

  Future<String> home(String siteKey) async {
    return await _channel.invokeMethod<String>('home', {'site': siteKey}) ??
        '{}';
  }

  /// 内核自检挑出来的「真能出片」的站点（有 vod_id 且详情带播放地址）。
  Future<String> bestSite() async {
    try {
      return await _channel.invokeMethod<String>('bestSite') ?? '';
    } on Object {
      return '';
    }
  }

  Future<String> category({
    required String siteKey,
    required String tid,
    required int page,
    required bool quick,
    Map<String, String> filters = const {},
  }) async {
    return await _channel.invokeMethod<String>('category', {
          'site': siteKey,
          'tid': tid,
          'page': page,
          'quick': quick,
          'filters': filters,
        }) ??
        '{}';
  }

  Future<String> detail(String siteKey, List<String> ids) async {
    return await _channel.invokeMethod<String>('detail', {
          'site': siteKey,
          'ids': ids,
        }) ??
        '{}';
  }

  /// [taskId] 是这条搜索在内核里的句柄：超时/换关键词时用它精确取消，
  /// 内核日志与 Dart 日志靠它串成一条生命周期。
  Future<String> search({
    required String siteKey,
    required String keyword,
    required bool quick,
    String? taskId,
  }) async {
    return await _channel.invokeMethod<String>('search', {
          'site': siteKey,
          'keyword': keyword,
          'quick': quick,
          'taskId': ?taskId,
        }) ??
        '{}';
  }

  /// 取消一条搜索任务。内核若已真正结束会返回 false（幂等，不报错）。
  Future<bool> cancelSearch({
    required String taskId,
    String reason = 'caller',
  }) async {
    if (taskId.isEmpty) {
      return false;
    }
    return await _channel.invokeMethod<bool>('cancelSearch', {
          'taskId': taskId,
          'reason': reason,
        }) ??
        false;
  }

  /// 解析型线路（`parse=1`）的播放页地址交给原生 WebView 嗅探，
  /// 命中真实媒体流（m3u8/mp4）后返回，失败返回 null。
  Future<String?> sniff(String url, {int timeoutMs = 12000}) async {
    return await _channel.invokeMethod<String>('sniff', {
      'url': url,
      'timeoutMs': timeoutMs,
    });
  }

  Future<String> player({
    required String siteKey,
    required String flag,
    required String id,
    List<String> vipFlags = const [],
  }) async {
    return await _channel.invokeMethod<String>('player', {
          'site': siteKey,
          'flag': flag,
          'id': id,
          'vipFlags': vipFlags,
        }) ??
        '{}';
  }

  /// P13：把 MAZHA 指定网盘的会话同步给真实 Guard spider。
  ///
  /// 空串表示清除该 provider；原生侧只保存在进程内，不写回日志或明文存储。
  Future<void> setPanCookie(String provider, String cookie) async {
    await _channel.invokeMethod<void>('setPanCookie', {
      'provider': provider,
      'cookie': cookie,
    });
  }

  /// P13：回环地址是否属于真实 Guard 内核自己启动的媒体代理。
  ///
  /// 只做归属核对，不放行任意 localhost；失败按 false 处理。
  Future<bool> isGuardProxyUrl(String url) async {
    if (url.isEmpty) {
      return false;
    }
    try {
      return await _channel.invokeMethod<bool>('isGuardProxyUrl', {
            'url': url,
          }) ??
          false;
    } on Object {
      return false;
    }
  }

  /// P10-E6: 直播 Spider 入口。返回 JSON/M3U/TXT 原文，由 LiveSourceManager 解析。
  Future<String> liveContent({
    required String siteKey,
    String flag = '',
  }) async {
    return await _channel.invokeMethod<String>('liveContent', {
          'site': siteKey,
          'flag': flag,
        }) ??
        '';
  }

  /// P10-E5: JAR 扩展解析器（type 2 Json / type 3 Mix）。
  /// [jxs] 是 FongMi 约定的解析器映射；返回原始 JSON 文本。
  Future<String> parseJsonExt({
    required String key,
    required String url,
    required Map<String, Object?> jxs,
    bool mix = false,
    String name = '',
    String flag = '',
  }) async {
    return await _channel.invokeMethod<String>('parseExt', {
          'key': key,
          'url': url,
          'jxs': jsonEncode(jxs),
          'mix': mix,
          'name': name,
          'flag': flag,
        }) ??
        '';
  }

  /// P10-F F2: downloaded jar versions, cache hits and classified errors.
  Future<Map<String, Object?>> spiderJarStatus() async {
    return await _channel.invokeMapMethod<String, Object?>('spiderJarStatus') ??
        const <String, Object?>{};
  }

  /// P10-F F2: force re-download/verify all configured jars. Active loaders
  /// are switched only after the caller reapplies the config.
  Future<Map<String, Object?>> refreshSpiderJars() async {
    return await _channel.invokeMapMethod<String, Object?>(
          'spiderJarRefresh',
        ) ??
        const <String, Object?>{};
  }

  /// P10-F F2: delete the jar cache; next config apply downloads again.
  Future<int> clearSpiderJarCache() async {
    final Map<String, Object?>? raw = await _channel
        .invokeMapMethod<String, Object?>('spiderJarClear');
    return (raw?['removed'] as num?)?.toInt() ?? 0;
  }

  /// 释放内核（退出/切换订阅时调用）。
  Future<void> dispose() async {
    await _channel.invokeMethod<void>('dispose');
  }

  /// C1：本地代理状态。非 Android / 未注册通道时返回 null（调用方按直连处理）。
  Future<ProxyStatus?> proxyStatus() async {
    try {
      final Map<String, Object?>? raw = await _channel
          .invokeMapMethod<String, Object?>('proxyStatus');
      if (raw == null) {
        return null;
      }
      return ProxyStatus(
        ready: raw['ready'] == true,
        port: (raw['port'] as num?)?.toInt() ?? 0,
        bind: (raw['bind'] as String?) ?? '127.0.0.1',
        caps: ((raw['caps'] as String?) ?? '')
            .split(',')
            .where((String s) => s.isNotEmpty)
            .toSet(),
        streams: (raw['streams'] as num?)?.toInt() ?? 0,
        connections: (raw['conns'] as num?)?.toInt() ?? 0,
        reason: (raw['reason'] as String?) ?? '',
      );
    } on Object {
      return null;
    }
  }

  /// P10-D：统一代理决策（SSRF 校验 + 能力检查都在原生侧完成）。
  Future<ProxyDecision?> proxyDecision(
    String url, {
    Map<String, String> headers = const <String, String>{},
    String kind = '',
    bool forceProxy = false,
  }) async {
    try {
      final Map<String, Object?>? raw = await _channel
          .invokeMapMethod<String, Object?>('proxyDecision', {
            'url': url,
            'headers': headers,
            'kind': kind,
            'force_proxy': forceProxy,
          });
      if (raw == null) return null;
      return ProxyDecision(
        action: (raw['action'] as String?) ?? 'BLOCKED_BY_SECURITY',
        reason: (raw['reason'] as String?) ?? 'missing_decision',
        kind: (raw['kind'] as String?) ?? '',
        fallbackAllowed: raw['fallback_allowed'] == true,
        host: (raw['host'] as String?) ?? '',
        requestId: (raw['request_id'] as String?) ?? '',
      );
    } on Object {
      return null;
    }
  }

  /// 把需要请求头/清单改写的媒体地址换成 `127.0.0.1` 代理地址。
  ///
  /// 代理没起来 / 能力未注册 / 通道不可用时返回 null；是否允许退回直连由
  /// [proxyDecision] 的 `fallbackAllowed` 决定，安全阻断场景不得直连。
  Future<String?> proxyMediaUrl(
    String url, {
    Map<String, String> headers = const <String, String>{},
    String? kind,
  }) async {
    try {
      return await _channel.invokeMethod<String>('proxyMediaUrl', {
        'url': url,
        'headers': headers,
        'kind': ?kind,
      });
    } on Object {
      return null;
    }
  }

  /// 与 [proxyMediaUrl] 相同，但把统一决策的 request_id 作为首跳 `pr` 传给原生代理，
  /// 让决策、清单、分片与重定向共享同一条可观测链路。
  Future<String?> proxyMediaUrlForDecision(
    String url, {
    Map<String, String> headers = const <String, String>{},
    String? kind,
    String parentRequestId = '',
  }) async {
    if (parentRequestId.isEmpty) {
      return proxyMediaUrl(url, headers: headers, kind: kind);
    }
    try {
      return await _channel.invokeMethod<String>('proxyMediaUrl', {
        'url': url,
        'headers': headers,
        'kind': ?kind,
        'parent_request_id': parentRequestId,
      });
    } on Object {
      return null;
    }
  }
}

/// 本地代理的可观测状态（C1）。
class ProxyStatus {
  const ProxyStatus({
    required this.ready,
    required this.port,
    required this.bind,
    required this.caps,
    this.streams = 0,
    this.connections = 0,
    this.reason = '',
  });

  final bool ready;
  final int port;
  final String bind;
  final Set<String> caps;
  final int streams;
  final int connections;
  final String reason;

  bool get hasSegment => caps.contains('segment_proxy');
  bool get hasHls => caps.contains('hls_proxy');
  bool get hasDash => caps.contains('dash_proxy');

  String summary() =>
      'ready=$ready port=$port caps=${caps.join('|')} '
      'streams=$streams conns=$connections'
      '${reason.isEmpty ? '' : ' reason=$reason'}';
}

/// 统一代理决策结果（P10-D）。
class ProxyDecision {
  const ProxyDecision({
    required this.action,
    required this.reason,
    required this.kind,
    required this.fallbackAllowed,
    required this.host,
    this.requestId = '',
  });

  static const direct = 'DIRECT';
  static const required = 'PROXY_REQUIRED';
  static const preferred = 'PROXY_PREFERRED';
  static const unavailable = 'PROXY_UNAVAILABLE';
  static const blocked = 'BLOCKED_BY_SECURITY';

  final String action;
  final String reason;
  final String kind;
  final bool fallbackAllowed;
  final String host;
  final String requestId;

  bool get isBlocked => action == blocked;
  bool get isProxyRequired => action == required;
  bool get isProxyPreferred => action == preferred;
  bool get isUnavailable => action == unavailable;
  bool get isDirect => action == direct;
}

/// 内核返回的 JSON 偶尔带 BOM 或前后空白，统一在这里清一遍。
Map<String, dynamic> decodeKernelJson(String raw) {
  final text = raw.replaceFirst('\uFEFF', '').trim();
  if (text.isEmpty) {
    return const {};
  }
  final decoded = jsonDecode(text);
  return decoded is Map<String, dynamic> ? decoded : const {};
}
