import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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
/// 这里用**真实** UnifiedDetailView + 真实 _SourcePanel/_LineChip/_EpisodeChip，
/// 只把网络来源（detail/tmdb）替换成固定数据，验证的是真实命中与真实 setState。
/// 选集计数（14 段布局下由「选集 + 数字」承载，用 key 定位，避免依赖分隔符文案）。
Finder episodeCount(String value) => find.byWidgetPredicate(
  (Widget w) => w is Text && w.key == const ValueKey<String>('detail-episode-count') && w.data == value,
);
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
        home: UnifiedDetailView(
          title: '四渡',
          year: '2026',
          hits: <AggregateHit>[hit],
        ),
      ),
    );
  }

  /// 目标芯片中心（按当前帧布局计算，不猜坐标）。
  Offset centerOf(WidgetTester tester, String text) {
    return tester.getCenter(find.textContaining(text).first);
  }

  Future<void> pumpDetail(WidgetTester tester, Vod vod) async {
    await tester.pumpWidget(harness(vod));
    await tester.pump(); // 解析 future
    await tester.pump(const Duration(milliseconds: 50)); // 布局稳定
    // P1 目标图改造后，线路与选集收进「选集」分类页；先切页再验证命中。
    final Finder episodesTab = find.text('选集');
    if (episodesTab.evaluate().isNotEmpty) {
      await tester.tap(episodesTab.first);
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  testWidgets('未滚动：点线路芯片会切换（1 集 → 2 集）', (WidgetTester tester) async {
    final Vod vod = buildVod();
    await pumpDetail(tester, vod);
    await tester.scrollUntilVisible(
      find.textContaining('夸父智'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump(const Duration(milliseconds: 50));

    expect(episodeCount('1'), findsWidgets);

    await tester.tap(find.textContaining('夸父智'));
    await tester.pump(const Duration(milliseconds: 50));

    expect(episodeCount('2'), findsWidgets, reason: '未滚动时线路芯片应能切换分组');
  });

  testWidgets('向下滚动后：命中路径必须落在芯片上，且能切换', (WidgetTester tester) async {
    final Vod vod = buildVod();
    await pumpDetail(tester, vod);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
    await tester.pumpAndSettle();

    final Finder chip = find.textContaining('夸父智');
    expect(chip, findsOneWidget, reason: '滚动后芯片仍应在树里');

    // 真实命中路径：不是「看起来在」，而是 hit test 真的打到芯片。
    final Offset center = tester.getCenter(chip);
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

    await tester.tap(chip);
    await tester.pump(const Duration(milliseconds: 50));

    expect(
      episodeCount('2'),
      findsOneWidget,
      reason: '滚动后线路芯片仍必须能切换分组；命中路径：$path',
    );
  });

  testWidgets('滚动停止后立即点击（不等待 settle）', (WidgetTester tester) async {
    final Vod vod = buildVod();
    await pumpDetail(tester, vod);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
    await tester.pump();

    await tester.tap(find.textContaining('夸父智'), warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 50));

    expect(episodeCount('2'), findsOneWidget);
  });

  testWidgets('快速连续滚动后点击', (WidgetTester tester) async {
    final Vod vod = buildVod();
    await pumpDetail(tester, vod);

    for (int i = 0; i < 3; i++) {
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -180));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pumpAndSettle();

    await tester.tap(find.textContaining('夸父智'));
    await tester.pump(const Duration(milliseconds: 50));

    expect(episodeCount('2'), findsOneWidget);
  });

  testWidgets('页面重新进入后点击', (WidgetTester tester) async {
    final Vod vod = buildVod();
    await pumpDetail(tester, vod);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
    await tester.pumpAndSettle();

    // 重新挂载（等价于返回后再进同一详情）
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await pumpDetail(tester, vod);
    await tester.scrollUntilVisible(
      find.textContaining('夸父智'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump(const Duration(milliseconds: 50));

    await tester.tap(find.textContaining('夸父智'));
    await tester.pump(const Duration(milliseconds: 50));

    expect(episodeCount('2'), findsOneWidget);
  });

  testWidgets('长内容（超长简介）下滚动后点击仍有效', (WidgetTester tester) async {
    final Vod vod = buildVod(content: '简介' * 400);
    await pumpDetail(tester, vod);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -900));
    await tester.pumpAndSettle();

    final Finder chip = find.textContaining('夸父智');
    if (chip.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        find.textContaining('夸父智'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump(const Duration(milliseconds: 50));
    }

    await tester.tap(find.textContaining('夸父智'));
    await tester.pump(const Duration(milliseconds: 50));

    expect(episodeCount('2'), findsOneWidget);
  });
}
