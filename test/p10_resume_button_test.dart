import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:m3_catvod/catvod/aggregate_models.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/catvod/position_key.dart';
import 'package:m3_catvod/config/tvbox_config.dart';
import 'package:m3_catvod/metadata/tmdb_match.dart';
import 'package:m3_catvod/providers/catvod_providers.dart';
import 'package:m3_catvod/providers/playback_providers.dart';
import 'package:m3_catvod/providers/tmdb_providers.dart';
import 'package:m3_catvod/ui/detail/unified_detail_view.dart';

/// P10 续播：详情页主按钮必须给出「继续观看 · 第N集」，而不是永远「播放 → 第 1 集」。
///
/// 用真实 UnifiedDetailView 与真实 `PlaybackNotifier.load()`（只换网络来源），
/// 进度通过真实 SharedPreferences 预置 —— 走的是生产读盘路径，不 mock 键名逻辑。
void main() {
  final TvBoxSite site = TvBoxSite(
    key: '玩偶',
    name: '玩偶哥哥 | 4K弹幕',
    type: 3,
    api: 'csp_WoGG',
  );

  const String flag = '轉存原畫';
  const String ep1 = 'http://example.invalid/a1.m3u8';
  const String ep2 = 'http://example.invalid/a2.m3u8';

  Vod buildVod() => Vod(
    vodId: '/voddetail/130955.html',
    vodName: '四渡',
    vodYear: '2026',
    vodArea: '中国大陆',
    vodContent: '简介',
    vodPlayFrom: flag,
    vodPlayUrl: '第1集\$$ep1#第2集\$$ep2',
  );

  Future<ProviderContainer> pumpDetail(WidgetTester tester, Vod vod) async {
    final ProviderContainer container = ProviderContainer(
      overrides: [
        detailProvider.overrideWith((Ref ref, DetailQuery query) async => vod),
        tmdbInfoProvider.overrideWith((Ref ref, TmdbQuery query) async => null),
        tmdbApiKeyProvider.overrideWith((Ref ref) async => ''),
      ],
    );
    addTearDown(container.dispose);
    // 生产启动同样先 load()：没有这一步 `_prefs` 为空，positionOf 恒 0。
    await container.read(playbackSettingsProvider.notifier).load();
    final AggregateHit hit = AggregateHit(site: site, vod: vod);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: UnifiedDetailView(
            title: '四渡',
            year: '2026',
            hits: <AggregateHit>[hit],
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    return container;
  }

  testWidgets('没有进度记录：主按钮就是「播放」', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await pumpDetail(tester, buildVod());
    expect(find.text('播放'), findsOneWidget);
    expect(find.textContaining('继续观看'), findsNothing);
  });

  testWidgets('第 2 集有 1 分钟进度：主按钮变「继续观看 · 第2集」', (WidgetTester tester) async {
    final String key = playbackPositionKey(
      siteKey: site.key,
      flag: flag,
      episodeUrl: ep2,
    );
    SharedPreferences.setMockInitialValues(<String, Object>{
      'play_position_$key': 60000,
    });
    await pumpDetail(tester, buildVod());
    expect(find.text('继续观看 · 第2集'), findsOneWidget);
    expect(find.text('播放'), findsNothing);
  });

  testWidgets('进度太靠前（<10s）不提示继续观看', (WidgetTester tester) async {
    final String key = playbackPositionKey(
      siteKey: site.key,
      flag: flag,
      episodeUrl: ep2,
    );
    SharedPreferences.setMockInitialValues(<String, Object>{
      'play_position_$key': 4000,
    });
    await pumpDetail(tester, buildVod());
    expect(find.textContaining('继续观看'), findsNothing);
  });
}
