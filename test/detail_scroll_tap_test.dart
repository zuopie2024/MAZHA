import 'package:flutter/gestures.dart';
import 'package:flutter_localizations/flutter_localizations.dart' as fl;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:m3_catvod/catvod/aggregate_models.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/config/tvbox_config.dart';
import 'package:m3_catvod/metadata/tmdb_match.dart';
import 'package:m3_catvod/providers/catvod_providers.dart';
import 'package:m3_catvod/providers/tmdb_providers.dart';
import 'package:m3_catvod/ui/detail/unified_detail_view.dart';

/// R0-1：详情页「滚动后点击失效」回归。
///
/// 真机现象（APK 2064 四渡 / 2067 小鞋子）：未滚动时能点开线路与选集，
/// 向下滚动之后同一批芯片点击无任何反应（无 PLAYER page create、无 pan.detect）。
///
/// 这里用**真实** UnifiedDetailView，只把网络来源（detail/tmdb）替换成固定数据，
/// 验证的是真实命中与真实打开抽屉。
///
/// P2H 起详情页删除线路芯片与独立选集区，集数入口只剩右侧紧凑组的「查看集数」，
/// 因此回归目标改为同一个可点击控件：滚动/重进后点它必须能打开「全部集数」抽屉。
Finder viewEpisodes() => find.text('查看集数').first;
void main() {
  final TvBoxSite site = TvBoxSite(
    key: '玩偶',
    name: '玩偶哥哥 | 4K弹幕',
    type: 3,
    api: 'csp_WoGG',
  );

  /// 线路 0：1 集；线路 1：2 集——用集数变化观察「到底有没有点中」。
  Vod buildVod({String content = '简介'}) => Vod(
    vodId: '/voddetail/130955.html',
    vodName: '四渡',
    vodYear: '2026',
    vodArea: '中国大陆',
    vodContent: content,
    vodPlayFrom: '轉存原畫#01\$\$\$分享原畫#01',
    vodPlayUrl:
        '第1集\$http://example.invalid/a1.m3u8'
        '\$\$\$'
        '第1集\$http://example.invalid/b1.m3u8#第2集\$http://example.invalid/b2.m3u8',
  );

  Widget harness(Vod vod) {
    final AggregateHit hit = AggregateHit(site: site, vod: vod);
    return ProviderScope(
      overrides: [
        detailProvider.overrideWith((Ref ref, DetailQuery query) async => vod),
        tmdbInfoProvider.overrideWith((Ref ref, TmdbQuery query) async => null),
        tmdbApiKeyProvider.overrideWith((Ref ref) async => ''),
      ],
      child: MaterialApp(
          localizationsDelegates: fl.GlobalMaterialLocalizations.delegates,
        home: UnifiedDetailView(
          title: '四渡',
          year: '2026',
          hits: <AggregateHit>[hit],
        ),
      ),
    );
  }

  /// 目标控件中心（按当前帧布局计算，不猜坐标）。
  Offset centerOf(WidgetTester tester, String text) {
    return tester.getCenter(find.textContaining(text).first);
  }

  Future<void> pumpDetail(WidgetTester tester, Vod vod) async {
    await tester.pumpWidget(harness(vod));
    await tester.pump(); // 解析 future
    await tester.pump(const Duration(milliseconds: 50)); // 布局稳定
    // P2G 起不再有「选集」分类页，线路芯片就在主页面流里。
  }

  testWidgets('未滚动：点「查看集数」打开全部集数抽屉', (WidgetTester tester) async {
    final Vod vod = buildVod();
    await pumpDetail(tester, vod);
    await tester.scrollUntilVisible(
      viewEpisodes(),
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump(const Duration(milliseconds: 50));

    expect(viewEpisodes(), findsOneWidget);

    await tester.tap(viewEpisodes());
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('全部集数'), findsOneWidget, reason: '未滚动时「查看集数」应能打开抽屉');
  });

  testWidgets('向下滚动后：命中路径必须落在控件上，且能打开抽屉', (WidgetTester tester) async {
    final Vod vod = buildVod();
    await pumpDetail(tester, vod);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -420));
    await tester.pumpAndSettle();

    final Finder target = viewEpisodes();
    if (target.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        viewEpisodes(),
        -300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump(const Duration(milliseconds: 50));
    }

    expect(target, findsWidgets, reason: '滚动后控件仍应在树里');

    // 真实命中路径：不是「看起来在」，而是 hit test 真的打到控件。
    final Offset center = tester.getCenter(target);
    final HitTestResult result = tester.hitTestOnBinding(center);
    final List<String> path = result.path
        .map((HitTestEntry entry) => entry.target.runtimeType.toString())
        .toList();
    debugPrint('HIT_PATH afterScroll=$path');

    expect(
      path.any(
        (String type) =>
            type.contains('RenderSemanticsGestureHandler') ||
            type.contains('RenderPointerListener'),
      ),
      isTrue,
      reason: '命中路径里必须出现手势/指针监听节点，实际路径：$path',
    );

    await tester.tap(target);
    await tester.pump(const Duration(milliseconds: 400));

    expect(
      find.text('全部集数'),
      findsOneWidget,
      reason: '滚动后「查看集数」仍必须能打开抽屉；命中路径：$path',
    );
  });

  testWidgets('滚动停止后立即点击（不等待 settle）', (WidgetTester tester) async {
    final Vod vod = buildVod();
    await pumpDetail(tester, vod);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -420));
    await tester.pump();
    await tester.scrollUntilVisible(
      viewEpisodes(),
      -300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump();

    await tester.tap(viewEpisodes(), warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('全部集数'), findsOneWidget);
  });

  testWidgets('快速连续滚动后点击', (WidgetTester tester) async {
    final Vod vod = buildVod();
    await pumpDetail(tester, vod);

    for (int i = 0; i < 3; i++) {
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -160));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      viewEpisodes(),
      -300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump(const Duration(milliseconds: 50));

    await tester.tap(viewEpisodes());
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('全部集数'), findsOneWidget);
  });

  testWidgets('页面重新进入后点击', (WidgetTester tester) async {
    final Vod vod = buildVod();
    await pumpDetail(tester, vod);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -420));
    await tester.pumpAndSettle();

    // 重新挂载（等价于返回后再进同一详情）
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await pumpDetail(tester, vod);
    await tester.scrollUntilVisible(
      viewEpisodes(),
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump(const Duration(milliseconds: 50));

    await tester.tap(viewEpisodes());
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('全部集数'), findsOneWidget);
  });

  testWidgets('长内容（超长简介）下滚动后点击仍有效', (WidgetTester tester) async {
    final Vod vod = buildVod(content: '简介' * 400);
    await pumpDetail(tester, vod);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -420));
    await tester.pumpAndSettle();

    if (viewEpisodes().evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        viewEpisodes(),
        -300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump(const Duration(milliseconds: 50));
    }

    await tester.tap(viewEpisodes());
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('全部集数'), findsOneWidget);
  });
}
