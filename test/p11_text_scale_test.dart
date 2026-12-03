import 'package:flutter_riverpod/flutter_riverpod.dart';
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
import 'package:m3_catvod/ui/text_scale.dart';

/// P11 第五片：系统字体放大后详情页不能溢出。
///
/// 现实场景：用户在系统设置里把字体调到「大 / 特大」（Android 对应
/// `textScaleFactor` 1.3 / 2.0），详情页的站源名、选集标题、按钮文字都会等比放大。
/// 这里把 360dp 窄屏 + 三档字号真实渲染一遍，只断言**没有布局溢出**：
/// 溢出是确定性错误（`A RenderFlex overflowed by N pixels`），不需要截图比对。
void main() {
  final TvBoxSite site = TvBoxSite(
    key: '玩偶',
    name: '玩偶哥哥 | 4K弹幕',
    type: 3,
    api: 'csp_WoGG',
  );

  const String flag = '轉存原畫';

  Vod buildVod() => Vod(
    vodId: '/voddetail/130955.html',
    vodName: '四渡赤水出奇兵的一部长片名字',
    vodYear: '2026',
    vodArea: '中国大陆',
    vodContent: '简介',
    vodPlayFrom: flag,
    vodPlayUrl: List<String>.generate(
      24,
      (int i) => '第${i + 1}集\$http://example.invalid/e$i.m3u8',
    ).join('#'),
  );

  Future<void> pumpDetail(WidgetTester tester, double scale) async {
    tester.view.physicalSize = const Size(720, 1600); // 360dp × 2.0
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues(<String, Object>{});
    final Vod vod = buildVod();
    final ProviderContainer container = ProviderContainer(
      overrides: [
        detailProvider.overrideWith((Ref ref, DetailQuery query) async => vod),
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
          builder: (BuildContext context, Widget? child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child ?? const SizedBox.shrink(),
          ),
          home: UnifiedDetailView(
            title: '四渡赤水出奇兵的一部长片名字',
            year: '2026',
            hits: <AggregateHit>[AggregateHit(site: site, vod: vod)],
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
  }

  for (final double scale in <double>[1.0, 1.3, 2.0]) {
    testWidgets('360dp 下字号 ×$scale 详情页不溢出', (WidgetTester tester) async {
      await pumpDetail(tester, scale);
      expect(
        tester.takeException(),
        isNull,
        reason: '字号 ×$scale 时详情页出现布局溢出（见上方 RenderFlex 报错）',
      );
    });
  }

  group('固定高度行的高度增量', () {
    testWidgets('放大字号后行高增量按行数与字号折算', (WidgetTester tester) async {
      late double growth1;
      late double growth2;
      late double growth100;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (BuildContext context) {
              growth1 = textBlockGrowth(context, fontSize: 13, lines: 2);
              return const SizedBox();
            },
          ),
        ),
      );
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
          child: MaterialApp(
            home: Builder(
              builder: (BuildContext context) {
                growth2 = textBlockGrowth(context, fontSize: 13, lines: 2);
                return const SizedBox();
              },
            ),
          ),
        ),
      );
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1)),
          child: MaterialApp(
            home: Builder(
              builder: (BuildContext context) {
                growth100 = textBlockGrowth(context, fontSize: 13, lines: 2);
                return const SizedBox();
              },
            ),
          ),
        ),
      );
      expect(growth100, 0);
      expect(growth1, 0);
      // 13 → 16.9，两行各多 3.9 行高，按 1.2 折算 = 9.36
      expect(growth2, closeTo((13 * 1.3 - 13) * 2 * 1.2, 1e-6));
    });
  });
  group('App 字号 × 系统字号合成', () {
    test('两边都是 1.0 时保持 1.0', () {
      expect(combinedTextScale(appScale: 1, systemScale: 1), 1.0);
    });

    test('系统放大必须生效（改前这里被吞成 1.0）', () {
      expect(combinedTextScale(appScale: 1, systemScale: 1.3), 1.3);
      expect(combinedTextScale(appScale: 1, systemScale: 2.0), 2.0);
    });

    test('App 字号与系统字号相乘', () {
      expect(
        combinedTextScale(appScale: 1.5, systemScale: 1.3),
        closeTo(1.95, 1e-9),
      );
    });

    test('上限封在 2.0、下限封在 0.8', () {
      expect(combinedTextScale(appScale: 1.5, systemScale: 2.0), 2.0);
      expect(combinedTextScale(appScale: 0.8, systemScale: 0.5), 0.8);
    });

    test('系统给到 3.0 时**渲染仍是 2.0** —— 上限是产品决定，不是字体没生效', () {
      // 这条是给文档兜底的：`UPSTREAM_P11_TEXT_SCALE.md` §12 曾把「369dp × 3.0 全过」
      // 写成结论，但 `kMaxCombinedTextScale = 2.0` 决定了 3.0 档永远按 2.0 渲染
      // （真机上两次截图逐像素相同就是这件事的证据）。任何改动上限的补丁都会先撞到这里。
      expect(kMaxCombinedTextScale, 2.0);
      expect(combinedTextScale(appScale: 1, systemScale: 3.0), 2.0);
      expect(combinedTextScale(appScale: 1.5, systemScale: 3.0), 2.0);
      expect(combinedTextScale(appScale: 1, systemScale: 5.0), 2.0);
    });

    test('非法输入退回 1.0', () {
      expect(combinedTextScale(appScale: double.nan, systemScale: 1), 1.0);
      expect(combinedTextScale(appScale: 1, systemScale: double.infinity), 1.0);
      expect(combinedTextScale(appScale: -2, systemScale: 1), 1.0);
    });
  });
}
