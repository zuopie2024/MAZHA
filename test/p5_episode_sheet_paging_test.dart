import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:m3_catvod/metadata/tmdb_models.dart';
import 'package:m3_catvod/providers/tmdb_providers.dart';
import 'package:m3_catvod/ui/detail/detail_episode_media.dart';

/// 「全部集数」抽屉的分页与正序/倒序。
///
/// 现场：265 集的线路（AI剧《异界争雄录》）把 265 张卡一次铺进抽屉，
/// 既长又卡，也没有正序/倒序；而仓库里 `episode_selection.dart` 早就写好了
/// `kEpisodePageSize = 50` 的分组与 `EpisodeOrder`，只是没接到这个抽屉上。
Future<void> _openSheet(
  WidgetTester tester, {
  required List<String> names,
  int selectedIndex = -1,
  List<int> played = const <int>[],
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        // 抽屉会读 TMDB 资料季补封面/标题；测试里给空数据，只验证站源集数。
        tmdbSeasonProvider.overrideWith(
          (Ref ref, (int, int) key) async => null,
        ),
      ],
      child: MaterialApp(
        home: Builder(
          builder: (BuildContext context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () {
                  showEpisodePicker(
                    context,
                    tvId: 0,
                    seasonCount: 1,
                    episodeNames: names,
                    lineLabel: '自检线路',
                    selectedIndex: selectedIndex,
                    onPlay: (int index) => played.add(index),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  final List<String> names120 = <String>[
    for (int i = 1; i <= 120; i++) '第$i集',
  ];

  testWidgets('120 集分三页：页码条 1-50 / 51-100 / 101-120，初始只渲染第一页', (WidgetTester tester) async {
    await _openSheet(tester, names: names120);

    expect(find.text('1-50'), findsWidgets);
    expect(find.text('51-100'), findsOneWidget);
    expect(find.text('101-120'), findsOneWidget);

    expect(find.text('第 1 集'), findsOneWidget);
    expect(find.text('第 51 集'), findsNothing);
    expect(find.text('第 120 集'), findsNothing);
  });

  testWidgets('点 51-100 换页：出现第 51 集，第一页的集号消失', (WidgetTester tester) async {
    await _openSheet(tester, names: names120);

    await tester.tap(find.text('51-100'));
    await tester.pumpAndSettle();

    expect(find.text('第 51 集'), findsOneWidget);
    expect(find.text('第 1 集'), findsNothing);
  });

  testWidgets('倒序：首个分组是最后一页，页内从大到小', (WidgetTester tester) async {
    await _openSheet(tester, names: names120);

    await tester.tap(find.text('正序'));
    await tester.pumpAndSettle();

    expect(find.text('倒序'), findsOneWidget);
    // 倒序第 0 页 = 最后一组，标签跟着显示顺序走。
    expect(find.text('101-120'), findsWidgets);
    expect(find.text('第 120 集'), findsOneWidget);
    expect(find.text('第 1 集'), findsNothing);
  });

  testWidgets('播放回调带回站源里的真实下标（不是本页第几张）', (WidgetTester tester) async {
    final List<int> played = <int>[];
    await _openSheet(tester, names: names120, played: played);

    await tester.tap(find.text('51-100'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('第 51 集'));
    await tester.pumpAndSettle();

    expect(played, <int>[50]);
  });

  testWidgets('只有 3 集时不出页码条', (WidgetTester tester) async {
    await _openSheet(tester, names: <String>['第1集', '第2集', '第3集']);

    expect(find.text('1-3'), findsOneWidget);
    expect(find.text('第 1 集'), findsOneWidget);
    expect(find.text('倒序'), findsNothing);
    expect(find.text('正序'), findsOneWidget);
  });
}
