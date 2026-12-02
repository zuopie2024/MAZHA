import 'dart:convert';

import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/catvod/js/js_script_cache.dart';
import 'package:m3_catvod/catvod/js/js_site_probe.dart';
import 'package:m3_catvod/catvod/js/js_spider_engine.dart';
import 'package:m3_catvod/config/tvbox_config.dart';

/// 把一个 JS 站源变成「能返回真实列表」的客户端。
///
/// 与探针的区别：探针只回答「能不能跑」，这里回答「能不能拿到数据」——
/// 调用的是蜘蛛真正的业务动作（`searchContent` / `categoryContent` / `detailContent`），
/// 并且走 [JsSpiderEngine.invokeWithHttp]，也就是 `req()` 缺响应时由 Dart 侧
/// 补取后重放的那条通道。
class JsSiteClient {
  JsSiteClient._({
    required this.siteKey,
    required JsSpiderEngine engine,
    required JsHttpFetcher fetcher,
  }) : _engine = engine,
       _fetcher = fetcher;

  /// 打开一个站源：装载宿主库 → 取脚本 → `init(ext)`。
  static Future<JsSiteClient> open({
    required TvBoxSite site,
    required JsScriptCache cache,
    JsHttpFetcher? httpFetcher,
    JsEngineFactory? engineFactory,
    int timeoutSeconds = 15,
    bool loadHostLibs = true,
  }) async {
    final JsSpiderEngine engine = (engineFactory ?? JsSpiderEngine.new)();
    if (loadHostLibs) {
      await engine.loadHostLibs();
    }
    final String api = jsScriptUrlOf(site);
    if (api.isEmpty) {
      throw JsSpiderException('站源  没有可执行的脚本地址');
    }
    await engine.open(
      cache,
      api,
      ext: site.ext,
      timeoutSeconds: timeoutSeconds,
    );
    return JsSiteClient._(
      siteKey: site.key,
      engine: engine,
      fetcher: httpFetcher ?? dioJsHttpFetch,
    );
  }

  final String siteKey;
  final JsSpiderEngine _engine;
  final JsHttpFetcher _fetcher;

  /// 本次会话里由 Dart 侧补取的真实网络次数。
  int fetches = 0;

  Future<String> _fetch(JsHttpRequest request) {
    fetches++;
    return _fetcher(request);
  }

  /// 搜索：返回真实条目。空词直接返回空表（不发请求、不编数据）。
  Future<List<Vod>> search(String keyword) async {
    final String word = keyword.trim();
    if (word.isEmpty) {
      return const <Vod>[];
    }
    final String raw = await _engine.invokeWithHttp('searchContent', <Object?>[
      word,
    ], fetcher: _fetch);
    return parseVodList(raw);
  }

  /// 分类列表：`tid` 是站源自己的分类 id，`page` 从 1 开始。
  Future<List<Vod>> category(String tid, {int page = 1}) async {
    final String id = tid.trim();
    if (id.isEmpty) {
      return const <Vod>[];
    }
    final String raw = await _engine.invokeWithHttp(
      'categoryContent',
      <Object?>[id, page, false, <String, Object?>{}],
      fetcher: _fetch,
    );
    return parseVodList(raw);
  }

  void dispose() => _engine.dispose();
}

/// 把蜘蛛返回的列表 JSON 解析成 [Vod]。
///
/// 认三种常见形状：`{"list":[…]}`、`{"data":{"list":[…]}}`、裸数组 `[…]`。
/// 认不出或字段缺失时返回空表 —— 不猜、不补默认内容。
List<Vod> parseVodList(String raw) {
  final String text = raw.trim();
  if (text.isEmpty) {
    return const <Vod>[];
  }
  final Object? decoded = _tryDecode(text);
  if (decoded == null) {
    return const <Vod>[];
  }
  final Object? list = _listOf(decoded);
  if (list is! List) {
    return const <Vod>[];
  }
  final List<Vod> out = <Vod>[];
  for (final Object? item in list) {
    if (item is! Map) {
      continue;
    }
    final Map<String, dynamic> map = item.cast<String, dynamic>();
    final String id = _firstText(map, <String>['vod_id', 'id']);
    final String name = _firstText(map, <String>['vod_name', 'name', 'title']);
    if (id.isEmpty || name.isEmpty) {
      continue;
    }
    out.add(
      Vod(
        vodId: id,
        vodName: name,
        vodPic: _firstText(map, <String>['vod_pic', 'pic', 'img']),
      ),
    );
  }
  return out;
}

Object? _tryDecode(String text) {
  try {
    return jsonDecode(text);
  } on FormatException {
    return null;
  }
}

Object? _listOf(Object decoded) {
  if (decoded is List) {
    return decoded;
  }
  if (decoded is Map) {
    final Object? direct = decoded['list'];
    if (direct is List) {
      return direct;
    }
    final Object? data = decoded['data'];
    if (data is Map) {
      final Object? nested = data['list'];
      if (nested is List) {
        return nested;
      }
    }
  }
  return null;
}

String _firstText(Map<String, dynamic> map, List<String> keys) {
  for (final String key in keys) {
    final Object? value = map[key];
    if (value == null) {
      continue;
    }
    final String text = value.toString().trim();
    if (text.isNotEmpty && text != 'null') {
      return text;
    }
  }
  return '';
}

/// 这个 api 是不是 JS 站源形态（`js:` / `js_` / `*.js`）。
bool isJsSiteApi(String? api) {
  final String raw = (api ?? '').trim();
  if (raw.isEmpty) {
    return false;
  }
  final String lower = raw.toLowerCase();
  return raw.startsWith('js:') ||
      raw.startsWith('js_') ||
      lower.endsWith('.js') ||
      lower.contains('.js;');
}

/// 取出真正要拉的脚本地址：去 `js:` 前缀、去 `;` 之后的参数。
String jsScriptUrlOf(TvBoxSite site) {
  final String api = (site.api ?? '').trim();
  if (!isJsSiteApi(api)) {
    return '';
  }
  final String raw = api.startsWith('js:') ? api.substring(3) : api;
  return raw.split(';').first.trim();
}
