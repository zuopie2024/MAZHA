/// TVBox / CatVod 订阅配置的数据模型（只读解析，不做任何改写）。
///
/// 订阅 JSON 的字段沿用 CatVod 原版：
/// `sites[].key/name/type/api/searchable/quickSearch/filterable/ext`、
/// `parses[]`、`lives[]`、`spider`、`wallpaper`、`logo`。
/// 这里只把 UI 需要的那部分抽出来，`ext` 原样透传给内核 —— 爬虫逻辑不碰。
library;

import 'dart:convert';

class TvBoxConfig {
  const TvBoxConfig({
    this.spider,
    this.wallpaper,
    this.logo,
    this.sites = const [],
    this.parses = const [],
    this.lives = const [],
    this.hosts = const [],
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

  bool get isValid => sites.isNotEmpty;

  /// 订阅内容指纹（站 key + api + 可搜索位）。
  ///
  /// 不持久化、不进网络请求，只在内存里代表"这一份订阅"。
  /// 聚合搜索结果会记下它；订阅变更后版本号变化，旧结果据此判定为失效，
  /// 避免 `siteKey` 指向新站后静默串源。
  String get configVersion {
    final buffer = StringBuffer();
    for (final site in sites) {
      buffer
        ..write(site.key)
        ..write('|')
        ..write(site.api ?? '')
        ..write('|')
        ..write(site.searchable)
        ..write(';');
    }
    return _fnv1a32(buffer.toString());
  }

  static String _fnv1a32(String input) {
    var hash = 0x811c9dc5;
    for (final unit in input.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return hash.toRadixString(16).padLeft(8, '0');
  }

  factory TvBoxConfig.fromJson(Map<String, dynamic> json) {
    return TvBoxConfig(
      spider: json['spider'] as String?,
      wallpaper: json['wallpaper'] as String?,
      logo: json['logo'] as String?,
      sites: _listOf(json['sites'], TvBoxSite.fromJson),
      parses: _listOf(json['parses'], TvBoxParse.fromJson),
      lives: _listOf(json['lives'], TvBoxLive.fromJson),
      hosts: [for (final h in (json['hosts'] is List ? json['hosts'] as List : const [])) h.toString()],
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

  /// 是否由 CatVodSpider 内核自己的类实现（`csp_AList` 之类）。
  bool get isSpiderSite =>
      (api ?? '').startsWith('csp_') || (api ?? '').startsWith('js_');

  factory TvBoxSite.fromJson(Map<String, dynamic> json) {
    return TvBoxSite(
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
