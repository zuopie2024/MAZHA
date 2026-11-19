/// TVBox / CatVod 订阅配置的数据模型（只读解析，不做任何改写）。
///
/// 订阅 JSON 的字段沿用 CatVod 原版：
/// `sites[].key/name/type/api/searchable/quickSearch/filterable/ext`、
/// `parses[]`、`lives[]`、`spider`、`wallpaper`、`logo`。
/// 这里只把 UI 需要的那部分抽出来，`ext` 原样透传给内核 —— 爬虫逻辑不碰。
library;

import 'dart:convert';

import 'package:m3_catvod/config/config_fingerprint.dart';

class TvBoxConfig {
  const TvBoxConfig({
    this.spider,
    this.wallpaper,
    this.logo,
    this.sites = const [],
    this.parses = const [],
    this.lives = const [],
    this.hosts = const [],
    this.headers,
    this.doh = const [],
    this.rules = const [],
    this.ads = const [],
  });

  /// 配置里自带的 jar / js 地址（CatVod 的 `spider` 字段），内核加载时要用。
  final String? spider;
  final String? wallpaper;
  final String? logo;
  final List<TvBoxSite> sites;
  final List<TvBoxParse> parses;
  final List<TvBoxLive> lives;

  /// 域名热替换表：老域名=新域名（CatVod 的 hosts 字段，源站换域时用）。
  final List<String> hosts;

  /// 全局请求头（CatVod 的 `headers` 字段：`{"host": "...", "header": {...}}`）。
  ///
  /// 顶级播放/请求会用它；原样保留，不在这一层做去重或改写。
  final Map<String, dynamic>? headers;

  /// 自定义 DoH 解析器（`doh` 字段，数组，含 http/https 地址或已知 provider 名）。
  final List<String> doh;

  /// 嗅探 / 点击 / 代理规则（`rules` 字段，数组，内核按字符串自己解释）。
  final List<String> rules;

  /// 广告过滤规则（`ads` 字段，数组）。
  final List<String> ads;

  bool get isValid => sites.isNotEmpty;

  /// 订阅内容指纹（SOURCE-P2-06-1 起为强指纹）。
  ///
  /// 不持久化、不进网络请求，只在内存里代表"这一份配置"。
  /// 聚合搜索结果会记下它；订阅变更后版本号变化，旧结果据此判定为失效，
  /// 避免 `siteKey` 指向新站后静默串源。
  ///
  /// 纳入字段、规范化方式与双分量语义见 `lib/config/config_fingerprint.dart`。
  String get configVersion => fingerprintOf(this).version;

  factory TvBoxConfig.fromJson(Map<String, dynamic> json) {
    return TvBoxConfig(
      spider: json['spider'] as String?,
      wallpaper: json['wallpaper'] as String?,
      logo: json['logo'] as String?,
      sites: _listOf(json['sites'], TvBoxSite.fromJson),
      parses: _listOf(json['parses'], TvBoxParse.fromJson),
      lives: _listOf(json['lives'], TvBoxLive.fromJson),
      hosts: [for (final h in (json['hosts'] is List ? json['hosts'] as List : const [])) h.toString()],
      headers: json['headers'] is Map
          ? (json['headers'] as Map).cast<String, dynamic>()
          : null,
      doh: _stringListOf(json['doh']),
      rules: _stringListOf(json['rules']),
      ads: _stringListOf(json['ads']),
    );
  }

  /// 多个订阅源合并：同名站点保留先到的（原网页顺序即优先级）。
  TvBoxConfig merge(TvBoxConfig other) {
    final keys = sites.map((site) => site.key).toSet();
    return TvBoxConfig(
      spider: spider ?? other.spider,
      wallpaper: wallpaper ?? other.wallpaper,
      logo: logo ?? other.logo,
      sites: [...sites, ...other.sites.where((s) => !keys.contains(s.key))],
      parses: [...parses, ...other.parses],
      lives: [...lives, ...other.lives],
      hosts: [...hosts, ...other.hosts],
      headers: headers ?? other.headers,
      doh: _union(doh, other.doh),
      rules: _union(rules, other.rules),
      ads: _union(ads, other.ads),
    );
  }

  /// 替换站点表（js 源的相对路径要按订阅地址解析成绝对地址）。
  TvBoxConfig withSites(List<TvBoxSite> value) => TvBoxConfig(
    spider: spider,
    wallpaper: wallpaper,
    logo: logo,
    sites: value,
    parses: parses,
    lives: lives,
    hosts: hosts,
    headers: headers,
    doh: doh,
    rules: rules,
    ads: ads,
  );

  /// 只替换 spider（订阅里的相对路径要在拿到配置地址后才能解析成绝对地址）。
  TvBoxConfig replacedSpider(String? value) => TvBoxConfig(
    spider: value,
    wallpaper: wallpaper,
    logo: logo,
    sites: sites,
    parses: parses,
    lives: lives,
    hosts: hosts,
    headers: headers,
    doh: doh,
    rules: rules,
    ads: ads,
  );
}

class TvBoxSite {
  const TvBoxSite({
    required this.key,
    required this.name,
    required this.type,
    this.api,
    this.ext,
    this.searchable = 0,
    this.quickSearch = 0,
    this.filterable = 0,
    this.playerType = 0,
  });

  final String key;
  final String name;

  /// 0 = xml 源，1 = json 源，3 = 内置 spider（`csp_XXX`），4 = js 源。
  final int type;
  final String? api;
  final String? ext;
  final int searchable;
  final int quickSearch;
  final int filterable;
  final int playerType;

  bool get canSearch => searchable == 1;

  /// 替换 api（js 源的相对路径要按订阅地址解析成绝对地址）。
  TvBoxSite withApi(String value) => TvBoxSite(
    key: key,
    name: name,
    type: type,
    api: value,
    ext: ext,
    searchable: searchable,
    quickSearch: quickSearch,
    filterable: filterable,
    playerType: playerType,
  );

  /// 替换 ext（drpy 这类 JS 源要靠 ext 指到规则文件，相对路径要解析成绝对地址）。
  TvBoxSite withExt(String? value) => TvBoxSite(
    key: key,
    name: name,
    type: type,
    api: api,
    ext: value,
    searchable: searchable,
    quickSearch: quickSearch,
    filterable: filterable,
    playerType: playerType,
  );

  /// 是否由 CatVodSpider 内核自己的类/脚本实现。
  ///
  /// 除了 `csp_*`（Java 类）与 `js_*`（内核 JS 线程）之外，生态里还有一类
  /// 直接把 **js 文件地址** 填在 `api` 里的写法（drpy2/drpy3 常见），内核
  /// 会按 JS 源加载。这里一并归类，否则它会掉进 MacCMS 分支、被当成
  /// 普通 JSON 接口去请求。
  bool get isSpiderSite {
    final value = api ?? '';
    if (value.startsWith('csp_') || value.startsWith('js_')) {
      return true;
    }
    if (!value.startsWith('http://') && !value.startsWith('https://')) {
      return false;
    }
    final path = Uri.tryParse(value)?.path.toLowerCase() ?? '';
    return path.endsWith('.js');
  }

  /// A5：单文件站源——把一个脚本文件直接当成一个站。
  ///
  /// 生态里 drpy2/drpy3 经常只下发一个脚本，没有 `sites` 外壳。这里用文件名
  /// 生成 key/name，`api` 放脚本绝对地址：`.js` 能进内核 JS 通道
  /// （见 [isSpiderSite]），`.py` 目前**没有运行时**，调用方必须显式提示，
  /// 不能当作导入成功。
  factory TvBoxSite.singleFile(String url, {String? name}) {
    final uri = Uri.tryParse(url);
    final file = (uri?.pathSegments.isNotEmpty ?? false) ? uri!.pathSegments.last : url;
    final base = file.contains('.') ? file.substring(0, file.lastIndexOf('.')) : file;
    final slug = base.replaceAll(RegExp(r'[^A-Za-z0-9_\-]'), '_');
    return TvBoxSite(
      key: 'file_${slug.isEmpty ? 'source' : slug}',
      name: (name == null || name.trim().isEmpty) ? (base.isEmpty ? '单文件源' : base) : name.trim(),
      type: 4,
      api: url,
      searchable: 1,
      quickSearch: 1,
      filterable: 0,
    );
  }

  /// A5：单文件站源的运行时归属。
  ///
  /// 返回 `js` 表示内核 JS 通道可以加载；`python-unavailable` 表示格式认识、
  /// 但 MAZHA 没有 Python 运行时不作承诺；`unsupported` 表示不是可识别的脚本。
  static String singleFileRuntimeOf(String url) {
    final path = Uri.tryParse(url)?.path.toLowerCase() ?? '';
    if (path.endsWith('.js')) {
      return 'js';
    }
    if (path.endsWith('.py')) {
      return 'python-unavailable';
    }
    return 'unsupported';
  }

  factory TvBoxSite.fromJson(Map<String, dynamic> json) {    return TvBoxSite(
      key: (json['key'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      type: _asInt(json['type']),
      api: json['api']?.toString(),
      // ext 可能是字符串，也可能是对象（`{"json":"https://…"}`）。
      // 对象必须用 jsonEncode 保住引号，否则 toString() 会给出 `{json: …}`
      // 这种非法 JSON，内核再当 URL 用就报 `no scheme`。
      ext: _extToText(json['ext']),
      searchable: _asInt(json['searchable']),
      quickSearch: _asInt(json['quickSearch']),
      filterable: _asInt(json['filterable']),
      playerType: _asInt(json['playerType']),
    );
  }
}

class TvBoxParse {
  const TvBoxParse({required this.name, required this.type, required this.url});

  final String name;
  final int type;
  final String url;

  factory TvBoxParse.fromJson(Map<String, dynamic> json) => TvBoxParse(
    name: (json['name'] ?? '').toString(),
    type: _asInt(json['type']),
    url: (json['url'] ?? '').toString(),
  );
}

class TvBoxLive {
  const TvBoxLive({required this.name, required this.url});

  final String name;
  final String url;

  factory TvBoxLive.fromJson(Map<String, dynamic> json) => TvBoxLive(
    name: (json['name'] ?? '').toString(),
    url: (json['url'] ?? '').toString(),
  );
}

List<T> _listOf<T>(Object? value, T Function(Map<String, dynamic>) build) {
  if (value is! List) {
    return const [];
  }
  return [
    for (final item in value)
      if (item is Map) build(item.cast<String, dynamic>()),
  ];
}

/// 字符串数组字段（`doh`/`rules`/`ads`）：非数组给空表，元素转字符串并丢掉空值。
List<String> _stringListOf(Object? value) {
  if (value is! List) {
    return const [];
  }
  final out = <String>[];
  for (final item in value) {
    final text = item?.toString().trim() ?? '';
    if (text.isNotEmpty && !out.contains(text)) {
      out.add(text);
    }
  }
  return out;
}

/// 多订阅合并时按「先到者优先、去重」拼数组。
List<String> _union(List<String> a, List<String> b) {
  final out = <String>[...a];
  for (final item in b) {
    if (!out.contains(item)) {
      out.add(item);
    }
  }
  return out;
}

int _asInt(Object? value) {
  if (value is int) {
    return value;
  }
  if (value is bool) {
    return value ? 1 : 0;
  }
  return int.tryParse(value?.toString() ?? '') ?? 0;
}

/// ext 归一化：字符串原样，Map/List 用 jsonEncode（保住引号），其它转字符串。
String? _extToText(Object? value) {
  if (value == null) {
    return null;
  }
  if (value is String) {
    return value;
  }
  if (value is Map || value is List) {
    return jsonEncode(value);
  }
  return value.toString();
}
