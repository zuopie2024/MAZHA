import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/catvod/aggregate_models.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/config/tvbox_config.dart';
import 'package:m3_catvod/providers/catvod_providers.dart';
import 'package:m3_catvod/ui/detail/unified_detail_view.dart';

/// 全项目**唯一**的详情页入口：把「站源 + vodId」翻译成一条资源命中，
/// 再打开 [UnifiedDetailView]。
///
/// 首页、搜索、站源页、发现页、猜你喜欢、播放页都走这里；项目里不再有
/// 第二个详情页。站源条目取不到时静默返回（不弹空页、不留死路由）。
Future<void> openUnifiedDetail(
  BuildContext context, {
  required String siteKey,
  required String vodId,
  String? vodName,
  String? year,
}) async {
  final ProviderContainer container = ProviderScope.containerOf(
    context,
    listen: false,
  );
  final TvBoxConfig? config = container.read(subscriptionProvider).value;
  TvBoxSite? site;
  for (final candidate in config?.sites ?? const <TvBoxSite>[]) {
    if (candidate.key == siteKey) {
      site = candidate;
      break;
    }
  }
  if (site == null) {
    return;
  }
  Vod? vod;
  try {
    vod = await container.read(
      detailProvider((siteKey: siteKey, vodId: vodId)).future,
    );
  } on Object {
    vod = null;
  }
  final Vod? found = vod;
  if (found == null || !context.mounted) {
    return;
  }
  final String title = (vodName != null && vodName.trim().isNotEmpty)
      ? vodName!
      : found.vodName;
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => UnifiedDetailView(
        title: title,
        year: (year != null && year.isNotEmpty) ? year! : (found.vodYear ?? ''),
        hits: <AggregateHit>[
          AggregateHit(site: site!, vod: found, configVersion: ''),
        ],
      ),
    ),
  );
}
