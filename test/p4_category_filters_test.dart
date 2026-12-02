import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/catvod/catvod_repository.dart';
import 'package:m3_catvod/providers/catvod_providers.dart';
import 'package:m3_catvod/ui/home/home_view.dart';
// 工程只注册 material_ui 那套本地化：测试也必须用它的 MaterialApp，
// 否则 AppBar 会报 No MaterialLocalizations found（真机曾因此灰屏）。
import 'package:material_ui/material_ui.dart';

/// P4：站源在首页声明的分类筛选项（filters）要能真的用起来。
///
/// 这些用例只验 UI→仓储这一跳：点一个筛选项就按新条件重拉第一页，
/// 再点一次取消（回到「不限」）。参数怎么落到脚本里由
/// `p4_js_category_filters_test.dart` 的真实 QuickJS 用例负责。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const FilterGroup area = FilterGroup(
    key: 'area',
    name: '地区',
    values: <FilterValue>[
      FilterValue(name: '全部', value: ''),
      FilterValue(name: '大陆', value: 'cn'),
    ],
  );

  Future<void> pumpView(
    WidgetTester tester,
    _RecordingRepository repo, {
    List<FilterGroup> filters = const <FilterGroup>[area],
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [catVodRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          supportedLocales: const <Locale>[Locale('zh'), Locale('en')],
          home: CategoryListView(
            siteKey: 'demo_js',
            typeId: 'movie',
            title: '电影',
            filters: filters,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  testWidgets('有筛选项时渲染筛选条，没有时不渲染', (WidgetTester tester) async {
    final repo = _RecordingRepository();
    await pumpView(tester, repo);
    expect(find.text('地区'), findsOneWidget);
    expect(find.text('大陆'), findsOneWidget);

    await pumpView(
      tester,
      _RecordingRepository(),
      filters: const <FilterGroup>[],
    );
    expect(find.text('地区'), findsNothing);
  });

  testWidgets('点筛选项按新条件重拉第一页，再点一次回到不限', (WidgetTester tester) async {
    final repo = _RecordingRepository();
    await pumpView(tester, repo);
    expect(repo.calls.single.filters, isEmpty);
    expect(repo.calls.single.page, 1);

    await tester.tap(find.text('大陆'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(repo.calls.length, 2);
    expect(repo.calls.last.filters, <String, String>{'area': 'cn'});
    expect(repo.calls.last.page, 1);

    await tester.tap(find.text('大陆'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(repo.calls.length, 3);
    expect(repo.calls.last.filters, isEmpty);
    expect(repo.calls.last.page, 1);
  });
}

class _RecordingRepository extends CatVodRepository {
  _RecordingRepository() : super(api: null);

  final List<_Call> calls = <_Call>[];

  @override
  Future<CategoryContent> category({
    required String siteKey,
    required String tid,
    required int page,
    bool quick = false,
    Map<String, String> filters = const <String, String>{},
  }) async {
    calls.add(
      _Call(page: page, filters: Map<String, String>.from(filters), tid: tid),
    );
    return CategoryContent(
      page: page,
      pageCount: 1,
      limit: 1,
      total: 1,
      list: <Vod>[Vod(vodId: 'v1', vodName: '片一')],
    );
  }
}

class _Call {
  const _Call({required this.page, required this.filters, required this.tid});

  final int page;
  final Map<String, String> filters;
  final String tid;
}
