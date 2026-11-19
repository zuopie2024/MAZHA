import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/config/tvbox_config.dart';
import 'package:m3_catvod/providers/single_file_sources.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A5：单文件站源的导入校验、落盘、去重与站点合并。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('validateSingleFileImport', () {
    test('js 地址可以直接导入', () {
      final result = validateSingleFileImport(
        url: 'https://cdn.example.com/drpy3.min.js',
        content: '',
      );
      expect(result.accepted, isTrue);
      expect(result.status, SingleFileImportStatus.ok);
    });

    test('Python 站源明确拒绝，不假装支持', () {
      final byUrl = validateSingleFileImport(
        url: 'https://cdn.example.com/spider.py',
        content: '',
      );
      final byBody = validateSingleFileImport(
        url: 'local://spider',
        content: 'def init(self):\n    pass',
      );
      expect(byUrl.status, SingleFileImportStatus.pythonUnsupported);
      expect(byUrl.message, contains('不支持 Python 站源运行'));
      expect(byBody.status, SingleFileImportStatus.pythonUnsupported);
    });

    test('本地非 js 文件拒绝', () {
      final result = validateSingleFileImport(
        url: 'local://spider.txt',
        content: '',
      );
      expect(result.status, SingleFileImportStatus.notJavaScript);
    });

    test('正文不像 JS 时拒绝（防止粘错内容）', () {
      final result = validateSingleFileImport(
        url: 'local://a',
        content: '{"sites":[]}',
      );
      expect(result.status, SingleFileImportStatus.notJavaScript);
    });

    test('超过 512 KB 拒绝', () {
      final result = validateSingleFileImport(
        url: 'https://x/a.js',
        content: 'const a = 1;\n${'x' * (513 * 1024)}',
      );
      expect(result.status, SingleFileImportStatus.tooLarge);
    });

    test('空地址拒绝', () {
      expect(
        validateSingleFileImport(url: '  ', content: '').status,
        SingleFileImportStatus.emptyUrl,
      );
    });

    test('重复地址给出覆盖提示而不是静默新增', () {
      final result = validateSingleFileImport(
        url: 'https://x/a.js',
        content: '',
        existingUrls: const <String>['https://x/a.js'],
      );
      expect(result.status, SingleFileImportStatus.duplicate);
      expect(result.message, contains('覆盖'));
    });
  });

  group('SingleFileSourcesNotifier', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    test('导入后落盘，重建容器仍能读回', () async {
      final first = ProviderContainer();
      addTearDown(first.dispose);
      await first.read(singleFileSourcesProvider.notifier).load();
      final result = await first.read(singleFileSourcesProvider.notifier).import(
        url: 'https://cdn.example.com/a.js',
        name: '甲站',
        content: 'function init() {}',
      );
      expect(result.accepted, isTrue);
      expect(first.read(singleFileSourcesProvider), hasLength(1));

      final second = ProviderContainer();
      addTearDown(second.dispose);
      await second.read(singleFileSourcesProvider.notifier).load();
      final list = second.read(singleFileSourcesProvider);
      expect(list, hasLength(1));
      expect(list.single.name, '甲站');
      expect(list.single.runtime, 'js');
    });

    test('同地址重复导入是同一条，不产生重复站点', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(singleFileSourcesProvider.notifier);
      await notifier.load();
      await notifier.import(
        url: 'https://cdn.example.com/a.js',
        name: '甲',
        content: '',
      );
      final second = await notifier.import(
        url: 'https://cdn.example.com/a.js',
        name: '甲改名',
        content: 'const v = 1;',
      );
      expect(second.status, SingleFileImportStatus.duplicate);
      expect(container.read(singleFileSourcesProvider), hasLength(1));
      expect(container.read(singleFileSourcesProvider).single.name, '甲改名');
    });

    test('Python 站源进不了列表', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(singleFileSourcesProvider.notifier);
      await notifier.load();
      final result = await notifier.import(
        url: 'https://x/spider.py',
        name: 'py',
        content: '',
      );
      expect(result.status, SingleFileImportStatus.pythonUnsupported);
      expect(container.read(singleFileSourcesProvider), isEmpty);
    });

    test('站点 key 由文件名派生，并标记为可搜索的 js 源', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(singleFileSourcesProvider.notifier);
      await notifier.load();
      await notifier.import(
        url: 'https://cdn.example.com/drpy3.min.js',
        name: '',
        content: '',
      );
      final site = container.read(singleFileSitesProvider).single;
      expect(site.key, 'file_drpy3_min');
      expect(site.type, 4);
      expect(site.api, 'https://cdn.example.com/drpy3.min.js');
      expect(site.isSpiderSite, isTrue);
      expect(site.searchable, 1);
    });

    test('移除后从列表与落盘同时消失', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(singleFileSourcesProvider.notifier);
      await notifier.load();
      await notifier.import(
        url: 'https://cdn.example.com/a.js',
        name: '',
        content: '',
      );
      await notifier.remove('https://cdn.example.com/a.js');
      expect(container.read(singleFileSourcesProvider), isEmpty);

      final again = ProviderContainer();
      addTearDown(again.dispose);
      await again.read(singleFileSourcesProvider.notifier).load();
      expect(again.read(singleFileSourcesProvider), isEmpty);
    });
  });

  group('站点合并语义', () {
    test('单文件站点可以并进配置且不影响原有顺序', () {
      final base = TvBoxConfig(
        sites: <TvBoxSite>[
          const TvBoxSite(key: 'a', name: 'A', type: 3, api: 'csp_a'),
          const TvBoxSite(key: 'b', name: 'B', type: 3, api: 'csp_b'),
        ],
      );
      final extra = TvBoxSite.singleFile('https://x/drpy3.js', name: '单文件');
      final merged = base.withSites(<TvBoxSite>[...base.sites, extra]);
      expect(merged.sites.map((TvBoxSite s) => s.key).toList(), <String>[
        'a',
        'b',
        'file_drpy3',
      ]);
    });
  });
}
