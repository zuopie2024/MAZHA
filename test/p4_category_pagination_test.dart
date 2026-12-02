import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/catvod/catvod_repository.dart';
import 'package:m3_catvod/providers/catvod_providers.dart';
import 'package:m3_catvod/ui/home/home_view.dart';

/// 一页装不满屏幕时，第 2 页必须自己补上来。
///
/// 现场（2026-12-02 真机，本地夹具每页 8 条、共 3 页）：
/// 分类页只显示 `P1-01…P1-08`，滑不动 → 没有滚动事件 → `_onScroll` 不触发 →
/// 第 2/3 页永远不加载，`js.category` 日志只有 `page=1`。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> pumpView(WidgetTester tester, _PagedRepository repo) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [catVodRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          supportedLocales: const <Locale>[Locale('zh'), Locale('en')],
          home: const CategoryListView(
            siteKey: 'demo_js',
            typeId: 'movie',
            title: '自检分类',
          ),
        ),
      ),
    );
    // 首帧 + 补页的 post-frame 回调 + 各页 await 都跑完。
    for (int i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('首页装不下时就补第 2 页（真机夹具：8 条/页）', (WidgetTester tester) async {
    final _PagedRepository repo = _PagedRepository(perPage: 8);
    await pumpView(tester, repo);

    expect(repo.pages, <int>[1, 2]);
    expect(find.text('分类片 P1-01'), findsOneWidget);
    expect(find.text('分类片 P2-01'), findsOneWidget);
  });

  testWidgets('一直补到最后一页就停，不会越界请求第 4 页', (WidgetTester tester) async {
    final _PagedRepository repo = _PagedRepository(perPage: 2);
    await pumpView(tester, repo);

    expect(repo.pages, <int>[1, 2, 3]);
    expect(find.text('分类片 P3-02'), findsOneWidget);
  });
}

class _PagedRepository implements CatVodRepository {
  _PagedRepository({required this.perPage});

  final int perPage;
  final List<int> pages = <int>[];

  @override
  Future<CategoryContent> category({
    required String siteKey,
    required String tid,
    required int page,
    bool quick = false,
    Map<String, String> filters = const <String, String>{},
  }) async {
    pages.add(page);
    final List<Vod> rows = <Vod>[
      for (int i = 1; i <= perPage; i++)
        Vod(
          vodId: '$page-$i',
          vodName: '分类片 P$page-${i.toString().padLeft(2, '0')}',
          vodPic: '',
          vodRemarks: '',
          vodYear: '2026',
          vodArea: '',
          typeName: '',
          vodContent: '',
          vodActor: '',
          vodDirector: '',
          vodPlayFrom: '',
          vodPlayUrl: '',
          vodTag: '',
        ),
    ];
    return CategoryContent(
      page: page,
      pageCount: 3,
      limit: perPage,
      total: perPage * 3,
      list: rows,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
