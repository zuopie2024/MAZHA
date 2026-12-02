import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/providers/tmdb_providers.dart';
import 'package:m3_catvod/ui/detail/detail_episode_media.dart';
import 'package:material_ui/material_ui.dart';

/// P5 补：「全部集数」抽屉高度跟着内容走。
///
/// 现场（真机）：某线路只有 3 集，抽屉却几乎占满整屏，下面一大片空白 ——
/// 因为网格被 `Flexible` 撑满了模态的高度预算。改为按内容收缩、超上限才滚动。
void main() {
  List<String> episodes(int n) =>
      <String>[for (int i = 1; i <= n; i++) '第$i集'];

  Future<Size> openSheet(WidgetTester tester, {required int count}) async {
    tester.view.physicalSize = const Size(1179, 2556);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          tmdbSeasonProvider.overrideWith(
            (Ref ref, (int, int) key) async => null,
          ),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (BuildContext context) {
              return Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () {
                      showEpisodePicker(
                        context,
                        tvId: 1,
                        seasonCount: 1,
                        episodeNames: episodes(count),
                        lineLabel: '自检线路A',
                        onPlay: (_) {},
                      );
                    },
                    child: const Text('打开'),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    return tester.getSize(find.byType(GridView));
  }

  test('高度预算：扣掉标题区后有下限，不会算成负数', () {
    // 393pt 的常见手机：0.82*852 - 148 ≈ 550
    expect(episodePickerGridMaxHeight(852), greaterThan(400));
    // 极矮屏也要留出可点的空间
    expect(episodePickerGridMaxHeight(320), greaterThanOrEqualTo(180));
  });

  testWidgets('只有 3 集：网格按内容收缩，不再撑满整屏', (
    WidgetTester tester,
  ) async {
    final Size grid = await openSheet(tester, count: 3);
    // 3 集 × 104 + 间距/内边距 ≈ 380 上下；关键是远小于 0.82 屏高（≈700）
    expect(grid.height, lessThan(520));
  });

  testWidgets('40 集：网格吃满上限并保持可滚动，不溢出', (
    WidgetTester tester,
  ) async {
    final Size grid = await openSheet(tester, count: 40);
    expect(grid.height, lessThanOrEqualTo(episodePickerGridMaxHeight(852) + 1));
    expect(tester.takeException(), isNull);
  });
}
