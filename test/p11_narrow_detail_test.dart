import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_localizations/flutter_localizations.dart' as fl;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:m3_catvod/catvod/aggregate_models.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/config/tvbox_config.dart';
import 'package:m3_catvod/metadata/tmdb_match.dart';
import 'package:m3_catvod/providers/catvod_providers.dart';
import 'package:m3_catvod/providers/playback_providers.dart';
import 'package:m3_catvod/providers/tmdb_providers.dart';
import 'package:m3_catvod/ui/detail/unified_detail_view.dart';

/// P11：窄屏适配回归。
///
/// 详情页的标题行右侧是「站源 | 第 N 季 | 查看集数」相连组，站源名可能很长；
/// 窗口一窄就容易 RenderFlex overflow。这里用 320 / 360 / 412 dp 三档真实宽度
/// 渲染真实页面，断言**不抛异常**且关键元素仍在 —— 不靠肉眼截图。
void main() {
  final TvBoxSite site = TvBoxSite(
    key: '玩偶',
    name: '玩偶哥哥 | 4K弹幕 | 这是一个特别长的站源名字用来挤爆标题行',
    type: 3,
    api: 'csp_WoGG',
  );

  Vod buildVod() {
    final List<String> parts = <String>[
      for (int i = 1; i <= 24; i++)
        '第$i集\$${'https://example.invalid/ep$i.m3u8'}',
    ];
    return Vod(
      vodId: '/voddetail/1.html',
      vodName: '一个非常非常长的作品名字用来测试窄屏下的标题换行与截断行为',
      vodYear: '2026',
      vodArea: '中国大陆',
      vodContent: '简介文本',
      vodPlayFrom: '轉存原畫',
      vodPlayUrl: parts.join('#'),
    );
  }

  Future<void> pumpAt(WidgetTester tester, Size logicalSize, double dpr) async {
    tester.view.physicalSize = Size(
      logicalSize.width * dpr,
      logicalSize.height * dpr,
    );
    tester.view.devicePixelRatio = dpr;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues(<String, Object>{});
    final ProviderContainer container = ProviderContainer(
      overrides: [
        detailProvider.overrideWith(
          (Ref ref, DetailQuery query) async => buildVod(),
        ),
        tmdbInfoProvider.overrideWith((Ref ref, TmdbQuery query) async => null),
        tmdbApiKeyProvider.overrideWith((Ref ref) async => ''),
      ],
    );
    addTearDown(container.dispose);
    await container.read(playbackSettingsProvider.notifier).load();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          localizationsDelegates: fl.GlobalMaterialLocalizations.delegates,
          home: UnifiedDetailView(
            title: '一个非常非常长的作品名字',
            year: '2026',
            hits: <AggregateHit>[AggregateHit(site: site, vod: buildVod())],
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
  }

  for (final Size size in <Size>[
    Size(320, 640),
    Size(360, 780),
    Size(412, 915),
  ]) {
    testWidgets('宽度 ${size.width.toInt()}dp 不溢出', (WidgetTester tester) async {
      await pumpAt(tester, size, 2.0);
      expect(tester.takeException(), isNull);
      // 关键入口仍在（不靠隐藏内容换「不溢出」）。
      expect(find.text('播放'), findsOneWidget);
      expect(find.text('查看集数'), findsOneWidget);
    });
  }
}
