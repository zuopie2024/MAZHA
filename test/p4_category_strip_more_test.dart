import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/catvod/catvod_repository.dart';
import 'package:m3_catvod/providers/catvod_providers.dart';
import 'package:m3_catvod/ui/home/home_view.dart';
import 'package:material_ui/material_ui.dart';

/// P4：分类带的「更多」必须真的能进分类页，并且把首页声明的筛选项带过去。
/// 真机上这个按钮曾整体压在浮条下面（点不到），所以这条用例同时锁住
/// 「按钮存在且可点」和「筛选项被带进分类页」。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const FilterGroup area = FilterGroup(
    key: 'area',
    name: '地区',
    values: <FilterValue>[
      FilterValue(name: '不限', value: ''),
      FilterValue(name: '大陆', value: 'cn'),
    ],
  );

  testWidgets('点「更多」进分类页，筛选项随之带过去', (WidgetTester tester) async {
    final repo = _StubRepository();
    await tester.binding.setSurfaceSize(const Size(420, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [catVodRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          supportedLocales: const <Locale>[Locale('zh'), Locale('en')],
          home: Scaffold(
            body: ListView(
              children: const <Widget>[
                CategoryStrip(
                  siteKey: 'demo_js',
                  category: VodCategory(typeId: 'demo', typeName: '自检分类'),
                  filters: <FilterGroup>[area],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('自检分类'), findsOneWidget);
    await tester.tap(find.text('更多'));
    await tester.pumpAndSettle();

    // 分类页：AppBar 标题 + 筛选条都在。
    expect(find.byType(CategoryListView), findsOneWidget);
    expect(find.text('地区'), findsOneWidget);
    expect(find.text('大陆'), findsOneWidget);
    // 第一条数据来自仓储（筛选为空）。
    // 第一条来自分类带自己（筛选为空），第二条来自分类页。
    expect(repo.calls.first, isEmpty);
    expect(repo.calls.length, greaterThanOrEqualTo(2));
  });
}

class _StubRepository extends CatVodRepository {
  _StubRepository() : super(api: null);

  final List<Map<String, String>> calls = <Map<String, String>>[];

  @override
  Future<CategoryContent> category({
    required String siteKey,
    required String tid,
    required int page,
    bool quick = false,
    Map<String, String> filters = const <String, String>{},
  }) async {
    calls.add(Map<String, String>.from(filters));
    return CategoryContent(
      page: page,
      pageCount: 1,
      limit: 1,
      total: 1,
      list: <Vod>[Vod(vodId: 'v1', vodName: '片一')],
    );
  }
}
