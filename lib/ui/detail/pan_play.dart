import 'package:flutter/services.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/catvod/quark_tv_api.dart';
import 'package:m3_catvod/catvod/route_context.dart';
import 'package:m3_catvod/ui/pan/pan_web_login_view.dart';
import 'package:m3_catvod/ui/player/player_view.dart';
import 'package:material_ui/material_ui.dart';

/// 分享链接 / 选集 URL → 夸克 pwd_id。
String shareIdOf(String url) {
  final Match? m = RegExp(r'pan\.quark\.cn/s/([A-Za-z0-9_\-]+)').firstMatch(url);
  if (m != null) return m.group(1) ?? '';
  if (url.startsWith('quark://')) {
    final List<String> parts = url.substring(8).split('/');
    if (parts.isNotEmpty) return parts.first;
  }
  return '';
}

/// 分享 → 转存当前库 → 自有 fid。需要一次 PC 会话授权时回 needLogin=true。
Future<Map<dynamic, dynamic>?> trySaveShare(
  String shareId,
  String keyword,
  EpisodeGroup group,
  Episode episode,
) async {
  final int idx = group.episodes.indexOf(episode);
  final Map<dynamic, dynamic>? r =
      await quarkTvApi.saveSharePlay(shareId, keyword, idx < 0 ? 0 : idx);
  debugPrint('PANPLAY save share.len=${shareId.length} needLogin=${r?['needLogin']} '
      'ok=${r?['ok']} msg=${r?['message']}');
  return r;
}

/// PC 会话授权页（夸克官方页面，扫码一次；不是外部浏览器）。
Future<bool?> showPcLogin(BuildContext context) {
  return Navigator.of(context).push<bool>(
    MaterialPageRoute<bool>(builder: (_) => const PanWebLoginView(embedded: true)),
  );
}

/// 用自有网盘 fid 起播（downloadUrl → ExoPlayer，这条链路已验收）。
///
/// S9：不再把 `siteKey` 写成 `'quark'`。云盘只是 **QUARK resolver**，
/// 站点身份、轨道、指纹一律由调用方通过 [route] 带进来，播放页与历史记录
/// 因此保留的是「这一集属于哪个站点」，而不是被改写成云盘。
Future<void> openOwnQuarkFile(
  BuildContext context, {
  required String fid,
  required String title,
  required String episodeName,
  required RouteContext route,
}) async {
  await SystemChrome.setPreferredOrientations(<DeviceOrientation>[
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);
  if (!context.mounted) return;
  final RouteContext ctx = route.copyWith(
    flag: 'own',
    episodeUrl: 'quarkown://$fid',
    vodName: title,
    resolver: 'QUARK',
  );
  debugPrint('ROUTECTX stage=PAN_PLAY ${ctx.tag}');
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => PlayerView(
        siteKey: ctx.siteKey,
        flag: ctx.flag,
        episodeId: ctx.episodeUrl,
        episodeUrl: ctx.episodeUrl,
        vodName: title,
        episodeName: episodeName,
        route: ctx,
      ),
    ),
  );
}

/// 纯夸克（无站点上下文）播放：只有极少数「从网盘页直接点播」的入口会用到。
///
/// 这类播放的 `siteKey` 明确是 `quark`，属于 QUARK resolver 自身，不是业务轨道。
Future<void> openQuarkStandalone(
  BuildContext context, {
  required String fid,
  required String title,
}) {
  return openOwnQuarkFile(
    context,
    fid: fid,
    title: title,
    // 网盘页直接点播：这一「集」就是网盘里的那个文件本身，文件名即真实集名。
    episodeName: title,
    route: RouteContext(
      siteKey: 'quark',
      track: 'UNKNOWN',
      fingerprint: '',
      flag: 'own',
      episodeUrl: 'quarkown://$fid',
      vodName: title,
      resolver: 'QUARK',
    ),
  );
}
