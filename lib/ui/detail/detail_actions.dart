import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/providers/catvod_providers.dart';
import 'package:m3_catvod/ui/expressive/expressive_haptics.dart';
import 'package:m3_catvod/ui/player/player_view.dart';
import 'package:m3_catvod/catvod/kernel_route.dart';
import 'package:m3_catvod/catvod/route_context.dart';

/// P3-2 纠偏：从统一详情页的**页内选集**直接起播（不再经过第二层详情页）。
///
/// 只做一件事：把这一集的真实身份交给播放器。线路/选集的展示由调用方负责。
/// 这是详情模块里唯一还在用的「起播」入口；旧详情页已整体移除。
void playSourceEpisode(
  BuildContext context, {
  required String siteKey,
  required Vod vod,
  required EpisodeGroup group,
  required Episode episode,
  String subtitleQuery = '',
}) {
  ExpressiveHaptics.selection();
  SiteRouteInfo? route;
  try {
    route = ProviderScope.containerOf(
      context,
      listen: false,
    ).read(siteRouteOfProvider(siteKey));
  } on Object {
    route = null;
  }
  final RouteContext ctx = RouteContext.fromRoute(
    route,
    siteKey: siteKey,
    flag: group.flag,
    episodeUrl: episode.url,
    vodId: vod.vodId,
    vodName: vod.vodName,
    vodPic: vod.vodPic,
  );
  debugPrint('ROUTECTX stage=UNIFIED ${ctx.tag}');
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => PlayerView(
        siteKey: siteKey,
        flag: group.flag,
        episodeId: episode.url,
        episodeUrl: episode.url,
        vodName: vod.vodName,
        episodeName: decodeEpisodeName(episode.name),
        vod: vod,
        subtitleQuery: subtitleQuery,
        route: ctx,
      ),
    ),
  );
}

/// 选集名有时是 base64，展示前解一层（解不开就原样用）。
String decodeEpisodeName(String raw) {
  final String value = raw.trim();
  if (value.length < 12 || value.length % 4 != 0) {
    return raw;
  }
  if (!RegExp(r'^[A-Za-z0-9+/=]+$').hasMatch(value)) {
    return raw;
  }
  try {
    final String text = utf8.decode(base64Decode(value), allowMalformed: false);
    return text.isEmpty ? raw : text;
  } on Object {
    return raw;
  }
}
