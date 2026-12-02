import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/js/js_script_cache.dart';
import 'package:m3_catvod/catvod/js/js_site_client.dart';
import 'package:m3_catvod/catvod/js/js_spider_engine.dart';
import 'package:m3_catvod/config/tvbox_config.dart';

/// P4：站源首页声明的筛选条件（类型/地区/年份）必须真的送到脚本里。
///
/// 上游口径是 `categoryContent(tid, page, false, filters)`：第四个参数就是
/// 筛选值。这里用真实 QuickJS 跑一遍，确认第四个参数没被吞掉。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const String spider = r'''
var rule = {
  init: function(ext) {},
  categoryContent: function(tid, page, quick, filters) {
    var area = (filters && filters.area) ? filters.area : '';
    var year = (filters && filters.year) ? filters.year : '';
    return req('/api/list?tid=' + tid + '&page=' + page + '&area=' + area + '&year=' + year);
  }
};
module.exports = rule;
''';

  late Directory temp;

  Future<JsSiteClient> openClient() async {
    temp = Directory.systemTemp.createTempSync('m3_js_filters_');
    return JsSiteClient.open(
      site: const TvBoxSite(
        key: 'demo_js',
        name: '示例 JS 源',
        type: 4,
        api: 'https://stub.local/demo.js',
      ),
      cache: JsScriptCache(fetcher: _StaticFetcher(spider), cacheDir: temp),
      loadHostLibs: false,
      httpFetcher: (JsHttpRequest request) async {
        urls.add(request.url);
        return jsonEncode(<String, Object>{
          'list': <Object>[
            <String, String>{'vod_id': '201', 'vod_name': '筛选结果'},
          ],
        });
      },
    );
  }

  tearDown(() {
    if (!temp.existsSync()) {
      return;
    }
    try {
      temp.deleteSync(recursive: true);
    } on FileSystemException {
      // Windows 上引擎句柄未释放时删不掉，交给系统临时目录。
    }
  });

  test('category 把 filters 作为第四个参数交给脚本', () async {
    urls = <String>[];
    final JsSiteClient client = await openClient();
    addTearDown(client.dispose);

    final List<dynamic> items = await client.category(
      'movie',
      page: 2,
      filters: <String, String>{'area': 'cn', 'year': '2026'},
    );
    expect(items.single.vodName, '筛选结果');
    expect(urls.single, '/api/list?tid=movie&page=2&area=cn&year=2026');
  });

  test('没有筛选项时第四个参数是空表，不塞占位值', () async {
    urls = <String>[];
    final JsSiteClient client = await openClient();
    addTearDown(client.dispose);

    await client.category('movie');
    expect(urls.single, '/api/list?tid=movie&page=1&area=&year=');
  });
}

late List<String> urls;

class _StaticFetcher implements JsScriptFetcher {
  const _StaticFetcher(this.source);

  final String source;

  @override
  Future<String> get(String url, int timeoutSeconds) async => source;
}
