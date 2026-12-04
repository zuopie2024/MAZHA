import 'package:m3_catvod/diag/entry_timing.dart';
import 'package:m3_catvod/ui/navigation/soft_fade_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/catvod/aggregate_models.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/config/tvbox_config.dart';
import 'package:m3_catvod/metadata/tmdb_card.dart';
import 'package:m3_catvod/providers/catvod_providers.dart';
import 'package:m3_catvod/providers/discover_modules.dart';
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
  markDetailEntry('openUnifiedDetail.route');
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
  // P2-③：不再先等站源详情再 push。标题/年份先用调用方给的，缺的年稍后由
  // 页内命中补；Vod 在后台解析，页面骨架立刻可见。
  final String pendingTitle = (vodName != null && vodName.trim().isNotEmpty)
      ? vodName!
      : '';
  final Future<List<AggregateHit>> pending = container
      .read(detailProvider((siteKey: siteKey, vodId: vodId)).future)
      .then<List<AggregateHit>>((Vod? vod) {
        if (vod == null) {
          return const <AggregateHit>[];
        }
        return (<AggregateHit>[
          AggregateHit(site: site!, vod: vod, configVersion: ''),
        ]);
      })
      .catchError((Object _) => const <AggregateHit>[]);
  await Navigator.of(context).push(
    SoftFadeRoute<void>(
      builder: (_) => UnifiedDetailView(
        title: pendingTitle,
        year: (year != null && year.isNotEmpty) ? year! : '',
        hits: const <AggregateHit>[],
        pendingHits: pending,
      ),
    ),
  );
}

/// TMDB 作品卡片（发现页模块 / 人物作品 / 平台 / 公司）统一入口：
/// 按标题聚合搜索站源，命中后进入唯一详情页；没有命中给出轻提示。
Future<void> openWorkDetail(BuildContext context, TmdbCard card) async {
  markDetailEntry('openWorkDetail.route');
  if (!context.mounted) {
    return;
  }
  final ProviderContainer container = ProviderScope.containerOf(
    context,
    listen: false,
  );
  // P2-③：立刻 push，命中在页内异步填；空结果由页面自己给重试，不弹框。
  final Future<List<AggregateHit>> pending = container
      .read(aggregateSearchProvider(card.title).future)
      .catchError((Object _) => const <AggregateHit>[]);
  await Navigator.of(context).push(
    SoftFadeRoute<void>(
      builder: (_) => UnifiedDetailView(
        title: card.title,
        year: card.year,
        hits: const <AggregateHit>[],
        pendingHits: pending,
      ),
    ),
  );
}
