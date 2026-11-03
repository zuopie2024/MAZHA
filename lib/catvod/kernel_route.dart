import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// P2 S8：统一路由（SiteRoute）在 Dart 侧的唯一入口。
///
/// 三层职责分清楚，避免"接口存在就算接通"：
/// 1. [KernelRouteClient]：只跟原生 `com.m3catvod/kernel` 通道说话，拿**路由事实**（轨道/验证/原因）；
/// 2. [SiteRouteStore]：路由结果与"当前站点"的持久化，重启后可恢复上下文；
/// 3. 业务分派在 `CatVodRepository._dispatch` 里，S8 阶段只记录不改变行为（probe）。
///
/// 模式只有三种，`on` 在本阶段被原生桥拒绝（`on_not_authorized`）。
enum RouteMode { off, probe, on }

/// 编译期开关：`--dart-define=M3_KERNEL_ROUTES=probe`。缺省 off（与旧行为完全一致）。
RouteMode routeModeFromEnv() {
  const String raw = String.fromEnvironment(
    'M3_KERNEL_ROUTES',
    defaultValue: 'off',
  );
  switch (raw.trim().toLowerCase()) {
    case 'probe':
      return RouteMode.probe;
    case 'on':
      return RouteMode.on;
    default:
      return RouteMode.off;
  }
}

String routeModeName(RouteMode mode) => switch (mode) {
  RouteMode.off => 'off',
  RouteMode.probe => 'probe',
  RouteMode.on => 'on',
};

/// 一个站点的路由结论（与原生 `RouteDecision` 同构）。
class SiteRouteInfo {
  const SiteRouteInfo({
    required this.key,
    required this.name,
    required this.api,
    required this.track,
    required this.resolver,
    required this.verified,
    required this.fingerprint,
    required this.reason,
    required this.evidence,
  });

  final String key;
  final String name;
  final String api;

  /// KERNEL / LEGACY / DIRECT / UNKNOWN
  final String track;

  /// NONE / QUARK（资源解析器，不是轨道）
  final String resolver;

  /// 已被真机证实的出口：HOME/CATEGORY/SEARCH/DETAIL/PLAY
  final Set<String> verified;
  final String fingerprint;
  final String reason;
  final String evidence;

  bool get usable => track != 'UNKNOWN' && verified.isNotEmpty;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'key': key,
    'name': name,
    'api': api,
    'track': track,
    'resolver': resolver,
    'verified': verified.toList()..sort(),
    'fingerprint': fingerprint,
    'reason': reason,
    'evidence': evidence,
    'at': DateTime.now().millisecondsSinceEpoch,
  };

  static SiteRouteInfo? fromJson(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    final Map<String, dynamic> m = <String, dynamic>{};
    raw.forEach((Object? k, Object? v) => m['$k'] = v);
    final Object? verifiedRaw = m['verified'];
    final Set<String> verified = <String>{
      if (verifiedRaw is List)
        for (final Object? v in verifiedRaw) '$v',
    };
    return SiteRouteInfo(
      key: '${m['key'] ?? ''}',
      name: '${m['name'] ?? ''}',
      api: '${m['api'] ?? ''}',
      track: '${m['track'] ?? 'UNKNOWN'}',
      resolver: '${m['resolver'] ?? 'NONE'}',
      verified: verified,
      fingerprint: '${m['fingerprint'] ?? ''}',
      reason: '${m['reason'] ?? ''}',
      evidence: '${m['evidence'] ?? ''}',
    );
  }

  @override
  String toString() =>
      'key=$key track=$track verified=${verified.isEmpty ? '-' : (verified.toList()..sort()).join(',')} '
      'fp=$fingerprint reason=$reason';
}

/// 原生路由通道封装。**所有方法都不发起网络请求**，只做配置解析与本地判定。
class KernelRouteClient {
  KernelRouteClient({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('com.m3catvod/kernel');

  static final KernelRouteClient instance = KernelRouteClient();

  final MethodChannel _channel;

  Future<String> setMode(RouteMode mode) async {
    final String? applied = await _channel.invokeMethod<String>('setMode', {
      'mode': routeModeName(mode),
    });
    return applied ?? 'off';
  }

  Future<String> applyConfig(String configJson) async {
    final String? summary = await _channel.invokeMethod<String>(
      'setConfig',
      {'configJson': configJson},
    );
    return summary ?? '';
  }

  Future<List<SiteRouteInfo>> routes() async {
    final List<Object?>? raw = await _channel.invokeListMethod<Object?>(
      'routes',
    );
    if (raw == null) {
      return const <SiteRouteInfo>[];
    }
    return <SiteRouteInfo>[
      for (final Object? item in raw)
        if (SiteRouteInfo.fromJson(item) case final SiteRouteInfo route) route,
    ];
  }

  Future<String> probeAll() async {
    final String? summary = await _channel.invokeMethod<String>('probeAll');
    return summary ?? '';
  }

  /// 影子观察：只回报"本应走哪条轨"，不改变调用方行为。
  Future<SiteRouteInfo?> observe(String siteKey, String stage) async {
    final Object? raw = await _channel.invokeMethod<Object?>('observe', {
      'key': siteKey,
      'stage': stage,
    });
    return SiteRouteInfo.fromJson(raw);
  }

  Future<String> state() async {
    final String? s = await _channel.invokeMethod<String>('state');
    return s ?? '';
  }

  /// 显式关闭一次路由会话：返回原生侧会话 epoch（每次 close 自增）。
  ///
  /// 关闭后原生拒绝 observe/applyConfig/probeAll，直到再次 setMode 重开。
  /// 关不掉也不影响业务，调用方只记日志。
  Future<int> close({String reason = ''}) async {
    try {
      final int? epoch = await _channel.invokeMethod<int>('close', {
        'reason': reason,
      });
      return epoch ?? 0;
    } on PlatformException {
      return 0;
    }
  }
}

/// 路由结果与「当前站点」的持久化（只新增键，不动订阅/历史/夸克任何旧数据）。
class SiteRouteStore {
  SiteRouteStore(this._prefs);

  static const String _cacheKey = 'm3_route_cache';
  static const String _selectedKey = 'ui.selected_site';

  final SharedPreferences _prefs;

  static Future<SiteRouteStore> open() async =>
      SiteRouteStore(await SharedPreferences.getInstance());

  Map<String, SiteRouteInfo> load() {
    final String? raw = _prefs.getString(_cacheKey);
    if (raw == null || raw.isEmpty) {
      return <String, SiteRouteInfo>{};
    }
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map) {
        return <String, SiteRouteInfo>{};
      }
      final Map<String, SiteRouteInfo> out = <String, SiteRouteInfo>{};
      decoded.forEach((Object? k, Object? v) {
        final SiteRouteInfo? route = SiteRouteInfo.fromJson(v);
        if (route != null) {
          out['$k'] = route;
        }
      });
      return out;
    } catch (error) {
      debugPrint('ROUTESTORE load failed: $error');
      return <String, SiteRouteInfo>{};
    }
  }

  Future<void> saveAll(Iterable<SiteRouteInfo> routes) async {
    final Map<String, Object?> map = <String, Object?>{
      for (final SiteRouteInfo route in routes) route.key: route.toJson(),
    };
    await _prefs.setString(_cacheKey, jsonEncode(map));
  }

  Future<void> remember(SiteRouteInfo route) async {
    final Map<String, SiteRouteInfo> current = load();
    current[route.key] = route;
    await saveAll(current.values);
  }

  String? selectedSite() {
    final String? key = _prefs.getString(_selectedKey);
    return (key == null || key.isEmpty) ? null : key;
  }

  Future<void> saveSelected(String key) async {
    if (key.isEmpty) {
      return;
    }
    await _prefs.setString(_selectedKey, key);
  }
}
