import 'dart:convert';

import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/catvod/js/js_script_cache.dart';
import 'package:m3_catvod/catvod/js/js_site_probe.dart';
import 'package:m3_catvod/catvod/js/js_spider_engine.dart';
import 'package:m3_catvod/catvod/js/js_vod_parse.dart';

export 'package:m3_catvod/catvod/js/js_vod_parse.dart';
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
      throw JsSpiderException('站源 ${site.key} 没有可执行的脚本地址');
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

  /// 首页：返回该源自己的分类与推荐位。
  ///
  /// 生态里首页动作有三种写法：drpy 系多数实现 `homeContent(filter)`，也有只写
  /// `home` / `homeVod` 的。按顺序试，第一个能给出非空 `class`/`list` 的胜出；
  /// 全都拿不到就返回空 [HomeContent]（页面显示空态），不编造分类。
  Future<HomeContent> home() async {
    for (final String action in _kHomeActions) {
      try {
        final String raw = await _engine.invokeWithHttp(action, <Object?>[
          true,
        ], fetcher: _fetch);
        final Object? decoded = _tryDecodeJson(raw);
        if (decoded is! Map) {
          continue;
        }
        final HomeContent home = HomeContent.fromJson(
          decoded.cast<String, dynamic>(),
        );
        if (home.categories.isNotEmpty || home.list.isNotEmpty) {
          return home;
        }
      } on Object {
        // 这个动作脚本里没有 / 跑失败：换下一个写法，别把整页搞崩。
        continue;
      }
    }
    return const HomeContent();
  }

  /// 分类列表：`tid` 是站源自己的分类 id，`page` 从 1 开始。
  /// 分类：`categoryContent [tid, page, false, filters]`。
  ///
  /// 第四个参数是站源在首页 `filters` 里声明的筛选值（类型/地区/年份…），
  /// 蜘蛛自己按需读取；没有筛选项时传空表，与上游 FongMi 的口径一致。
  Future<List<Vod>> category(
    String tid, {
    int page = 1,
    Map<String, String> filters = const <String, String>{},
  }) async {
    final String id = tid.trim();
    if (id.isEmpty) {
      return const <Vod>[];
    }
    final String raw = await _engine.invokeWithHttp(
      'categoryContent',
      <Object?>[
        id,
        page,
        false,
        <String, Object?>{...filters},
      ],
      fetcher: _fetch,
    );
    return parseVodList(raw);
  }

  /// 详情：`detailContent [id]`。返回 null 表示这条 id 拿不到可播详情
  /// （蜘蛛返回空、或被站源判为无效）—— 调用方按「详情缺失」处理。
  Future<Vod?> detail(String vodId) async {
    final String id = vodId.trim();
    if (id.isEmpty) {
      return null;
    }
    // 上游口径是 `detailContent(ids)`：参数本身是数组，所以这里要再套一层。
    final String raw = await _engine.invokeWithHttp('detailContent', <Object?>[
      <Object?>[id],
    ], fetcher: _fetch);
    return parseVodDetail(raw);
  }

  /// 播放地址：`playerContent [flag, id]`。
  ///
  /// 上游口径是 `{parse, url, header}`：`parse == 0` 当直链放，
  /// `parse == 1` 需要外部解析器。解析不出 url 时返回 null，不编地址。
  Future<JsPlayUrl?> play(String flag, String vodId) async {
    final String id = vodId.trim();
    if (id.isEmpty) {
      return null;
    }
    final String raw = await _engine.invokeWithHttp('playerContent', <Object?>[
      flag,
      id,
    ], fetcher: _fetch);
    return parsePlayerContent(raw);
  }

  void dispose() => _engine.dispose();
}

/// 蜘蛛返回的播放信息（上游 `{parse, url, header}`）。
class JsPlayUrl {
  const JsPlayUrl({
    required this.parse,
    required this.url,
    this.header = const <String, String>{},
  });

  final int parse;
  final String url;
  final Map<String, String> header;

  bool get isDirect => parse == 0;
}

/// 解析 `playerContent` 的返回：认 `{"parse":0,"url":"…","header":{…}}`
/// 与直接给字符串 URL 两种形态；认不出返回 null。
JsPlayUrl? parsePlayerContent(String raw) {
  final String text = raw.trim();
  if (text.isEmpty) {
    return null;
  }
  if (!text.startsWith('{') && !text.startsWith('[')) {
    // 有些蜘蛛直接返回一条地址。
    return text.startsWith('http') ? JsPlayUrl(parse: 0, url: text) : null;
  }
  final Object? decoded = _tryDecodeJson(text);
  if (decoded is! Map) {
    return null;
  }
  final Map<String, dynamic> map = decoded.cast<String, dynamic>();
  final String url = _firstJsonText(map, <String>[
    'url',
    'play_url',
    'playUrl',
  ]);
  if (url.isEmpty) {
    return null;
  }
  final Object? parseRaw = map['parse'];
  final int parse = parseRaw is num
      ? parseRaw.toInt()
      : int.tryParse('${parseRaw ?? ''}'.trim()) ?? 0;
  final Map<String, String> header = <String, String>{};
  final Object? headerRaw = map['header'];
  if (headerRaw is Map) {
    headerRaw.forEach((Object? key, Object? value) {
      final String k = '${key ?? ''}'.trim();
      final String v = '${value ?? ''}'.trim();
      if (k.isNotEmpty && v.isNotEmpty) {
        header[k] = v;
      }
    });
  }
  return JsPlayUrl(parse: parse, url: url, header: header);
}

Object? _tryDecodeJson(String text) {
  try {
    return jsonDecode(text);
  } on FormatException {
    return null;
  }
}

String _firstJsonText(Map<String, dynamic> map, List<String> keys) {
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

/// 把蜘蛛返回的列表 JSON 解析成 [Vod]。
///
/// 认三种常见形状：`{"list":[…]}`、`{"data":{"list":[…]}}`、裸数组 `[…]`。
/// 认不出或字段缺失时返回空表 —— 不猜、不补默认内容。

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

/// 首页动作的尝试顺序（与探针的 `kJsHomeActions` 同口径，这里独立一份是为了
/// 让 client 不依赖 probe，避免 probe ↔ client 互相 import 成环）。
const List<String> _kHomeActions = <String>['homeContent', 'home', 'homeVod'];
