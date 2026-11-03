import 'package:m3_catvod/catvod/kernel_route.dart';

/// 一次播放任务的路由身份（S9）。
///
/// 只搬运「站点是谁 / 走哪条轨 / 指纹 / 线路 / 这一集」，不含任何内核对象，
/// 也**不做任何推断**：track 与 fingerprint 一律来自 [SiteRouteInfo]（原生
/// `RouteCore.kt` 的判定结果），页面只负责把它带到播放页与历史记录里。
///
/// 夸克是**独立的 resolver**，不属于 KERNEL/LEGACY/DIRECT/UNKNOWN 四条业务轨道；
/// 云盘直取时 [resolver] 为 `QUARK`，[track] 仍保留站点原本的轨道。
class RouteContext {
  const RouteContext({
    required this.siteKey,
    required this.track,
    required this.fingerprint,
    required this.flag,
    required this.episodeUrl,
    this.vodId = '',
    this.vodName = '',
    this.vodPic = '',
    this.resolver = 'NONE',
  });

  final String siteKey;
  final String track;
  final String fingerprint;
  final String flag;
  final String episodeUrl;
  final String vodId;
  final String vodName;
  final String vodPic;
  final String resolver;

  /// 轨道是否已知。UNKNOWN 表示还没探过，不能当成某条轨去用。
  bool get isKnown => track.isNotEmpty && track != 'UNKNOWN';

  bool get isQuarkResolver => resolver == 'QUARK';

  /// 从原生路由判定结果构造。路由缺失时**不猜**，落成 UNKNOWN + 空指纹。
  factory RouteContext.fromRoute(
    SiteRouteInfo? route, {
    required String siteKey,
    required String flag,
    required String episodeUrl,
    String vodId = '',
    String vodName = '',
    String vodPic = '',
    String resolver = 'NONE',
  }) {
    return RouteContext(
      siteKey: siteKey,
      track: route?.track ?? 'UNKNOWN',
      fingerprint: route?.fingerprint ?? '',
      flag: flag,
      episodeUrl: episodeUrl,
      vodId: vodId,
      vodName: vodName,
      vodPic: vodPic,
      resolver: resolver,
    );
  }

  RouteContext copyWith({
    String? flag,
    String? episodeUrl,
    String? vodName,
    String? resolver,
  }) {
    return RouteContext(
      siteKey: siteKey,
      track: track,
      fingerprint: fingerprint,
      flag: flag ?? this.flag,
      episodeUrl: episodeUrl ?? this.episodeUrl,
      vodId: vodId,
      vodName: vodName ?? this.vodName,
      vodPic: vodPic,
      resolver: resolver ?? this.resolver,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'siteKey': siteKey,
    'track': track,
    'fingerprint': fingerprint,
    'flag': flag,
    'episodeUrl': episodeUrl,
    'vodId': vodId,
    'vodName': vodName,
    'vodPic': vodPic,
    'resolver': resolver,
  };

  static RouteContext? fromJson(Map<String, Object?>? json) {
    if (json == null) return null;
    final String siteKey = json['siteKey'] as String? ?? '';
    if (siteKey.isEmpty) return null;
    return RouteContext(
      siteKey: siteKey,
      track: json['track'] as String? ?? 'UNKNOWN',
      fingerprint: json['fingerprint'] as String? ?? '',
      flag: json['flag'] as String? ?? '',
      episodeUrl: json['episodeUrl'] as String? ?? '',
      vodId: json['vodId'] as String? ?? '',
      vodName: json['vodName'] as String? ?? '',
      vodPic: json['vodPic'] as String? ?? '',
      resolver: json['resolver'] as String? ?? 'NONE',
    );
  }

  /// 日志用：只打身份，不打播放地址（直链可能带签名）。
  String get tag =>
      'site=$siteKey track=$track fp=$fingerprint flag=$flag resolver=$resolver';

  @override
  String toString() => 'RouteContext($tag)';
}
