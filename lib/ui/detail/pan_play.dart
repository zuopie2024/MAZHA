import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/catvod/quark_tv_api.dart';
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

/// 分享 → 转存当前集 → 自有 fid。需要一次 PC 会话授权时回 needLogin=true。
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
Future<void> openOwnQuarkFile(
  BuildContext context, {
  required String fid,
  required String title,
}) async {
  await SystemChrome.setPreferredOrientations(<DeviceOrientation>[
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);
  if (!context.mounted) return;
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => PlayerView(
        siteKey: 'quark',
        flag: 'own',
        episodeId: 'quarkown://$fid',
        title: title,
      ),
    ),
  );
}

