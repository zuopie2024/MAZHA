import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/js/js_script_cache.dart';
import 'package:m3_catvod/catvod/js/js_site_probe.dart';
import 'package:m3_catvod/catvod/js/js_spider_engine.dart';
import 'package:m3_catvod/config/tvbox_config.dart';

/// 只记录调用、按脚本返回预设值的假引擎（不启动 QuickJS）。
class _FakeEngine extends JsSpiderEngine {
  _FakeEngine({this.responses = const {}, this.loadError});

  final Map<String, String> responses;
  final Object? loadError;

  final List<String> openedApis = <String>[];
  final List<String> actions = <String>[];
  String? openedExt;

  @override
  Future<void> open(
    JsScriptCache cache,
    String api, {
    String? ext,
    int timeoutSeconds = 15,
  }) async {
    openedApis.add(api);
    openedExt = ext;
    if (loadError != null) {
      throw loadError!;
    }
  }

  @override
  String invoke(String action, List<Object?> args) {
    actions.add(action);
    return responses[action] ?? '';
  }

  @override
  void dispose() {}
}

JsScriptCache _cache() => JsScriptCache(fetcher: _StubFetcher());

class _StubFetcher implements JsScriptFetcher {
  @override
  Future<String> get(String url, int timeoutSeconds) async =>
      'var rule = { homeContent: function(){ return {} } };';
}

TvBoxSite _site({String api = 'https://x.test/drpy2.min.js', String? ext}) =>
    TvBoxSite(key: 'js_site', name: 'JS 源', type: 4, api: api, ext: ext);

void main() {
  group('probeJsSite 真能跑吗', () {
    test('第一个动作有返回就判成功，并带上动作名与预览', () async {
      final engine = _FakeEngine(
        responses: {'homeContent': '{"class":[{"type_id":"1"}]}'},
      );
      final result = await probeJsSite(
        site: _site(ext: './rule.json'),
        cache: _cache(),
        engineFactory: () => engine,
        // 这些用例用 _FakeEngine 只验证编排逻辑；宿主库装载有 p4_host_dsl_test 覆盖。
        loadHostLibs: false,
      );
      expect(result.ok, isTrue);
      expect(result.action, 'homeContent');
      expect(result.preview, contains('class'));
      expect(engine.openedApis, isNotEmpty);
      expect(engine.openedExt, './rule.json');
    });

    test('第一个动作为空会继续试下一个，命中即停', () async {
      final engine = _FakeEngine(responses: {'home': '{"list":[]}'});
      final result = await probeJsSite(
        site: _site(),
        cache: _cache(),
        engineFactory: () => engine,
        // 这些用例用 _FakeEngine 只验证编排逻辑；宿主库装载有 p4_host_dsl_test 覆盖。
        loadHostLibs: false,
      );
      expect(result.ok, isTrue);
      expect(result.action, 'home');
      // 首页命中后，因为这次没走网络（fetches == 0），探针会顺带打一次
      // searchContent 去验证「Dart 补取 + 重放」；结论仍算首页那条。
      expect(engine.actions, <String>['homeContent', 'home', 'searchContent']);
    });

    test('全部动作都空 → 失败并说明返回空', () async {
      final engine = _FakeEngine();
      final result = await probeJsSite(
        site: _site(),
        cache: _cache(),
        engineFactory: () => engine,
        // 这些用例用 _FakeEngine 只验证编排逻辑；宿主库装载有 p4_host_dsl_test 覆盖。
        loadHostLibs: false,
      );
      expect(result.ok, isFalse);
      expect(result.action, 'homeVod');
      expect(result.detail, contains('返回空'));
      expect(engine.actions, <String>['homeContent', 'home', 'homeVod']);
    });

    test('脚本返回 __error 不当成功', () async {
      final engine = _FakeEngine(
        responses: {'homeContent': '{"__error":"缺少方法：homeContent"}'},
      );
      final result = await probeJsSite(
        site: _site(),
        cache: _cache(),
        engineFactory: () => engine,
        // 这些用例用 _FakeEngine 只验证编排逻辑；宿主库装载有 p4_host_dsl_test 覆盖。
        loadHostLibs: false,
      );
      expect(result.ok, isFalse);
      expect(result.detail, contains('报错'));
    });

    test('脚本加载失败如实上报，不伪装成通过', () async {
      final engine = _FakeEngine(loadError: JsSpiderException('初始化炸了'));
      final result = await probeJsSite(
        site: _site(),
        cache: _cache(),
        engineFactory: () => engine,
        // 这些用例用 _FakeEngine 只验证编排逻辑；宿主库装载有 p4_host_dsl_test 覆盖。
        loadHostLibs: false,
      );
      expect(result.ok, isFalse);
      expect(result.detail, contains('脚本加载失败'));
      expect(engine.actions, isEmpty);
    });

    test('拿不到脚本地址时直接失败', () async {
      final engine = _FakeEngine();
      final result = await probeJsSite(
        site: _site(api: 'https://x.test/api.php/provide/vod/'),
        cache: _cache(),
        engineFactory: () => engine,
        // 这些用例用 _FakeEngine 只验证编排逻辑；宿主库装载有 p4_host_dsl_test 覆盖。
        loadHostLibs: false,
      );
      expect(result.ok, isFalse);
      expect(result.detail, contains('api 为空'));
      expect(engine.openedApis, isEmpty);
    });
  });

  group('firstJsSite', () {
    test('跳过 CMS 站，挑出第一个 js 站源', () {
      final config = TvBoxConfig(
        sites: <TvBoxSite>[
          TvBoxSite(
            key: 'cms',
            name: 'CMS',
            type: 1,
            api: 'https://x.test/api.php/provide/vod/',
          ),
          _site(),
        ],
      );
      expect(firstJsSite(config)?.key, 'js_site');
    });

    test('没有 js 站源时返回 null', () {
      final config = TvBoxConfig(
        sites: <TvBoxSite>[
          TvBoxSite(
            key: 'cms',
            name: 'CMS',
            type: 1,
            api: 'https://x.test/api.php/provide/vod/',
          ),
        ],
      );
      expect(firstJsSite(config), isNull);
    });
  });
}
