/// 订阅源的「发现层」：把一份外部输入（地址 / 文本）先做格式识别，
/// 再递归发现它引用的其它配置，最后合并成一份统一站点表。
///
/// 这一层只做三件事，不碰站源业务：
/// 1. **格式识别**：TVBox JSON、`{"urls":[…]}` 索引、图片/网页里藏 base64 的配置、
///    列链接的 HTML 页面。识别结果决定下一步是「解析成配置」还是「继续发现」。
/// 2. **递归发现**：`urls` / `proxy` / HTML 链接里的地址按层展开，去重、限深、限量，
///    单条失败只记在节点上，不中断其它分支。
/// 3. **来源保留**：每个站点 key 记下它第一次出现的配置地址，依赖（spider jar、
///    js 库、解析器地址）单独收集，供后续依赖解析与诊断使用。
///
/// 解析配置文本本身仍由仓库的 `_parseConfigText` 负责（spider / js 相对路径解析在
/// 那一层做），这里通过注入的 `parse` 回调复用，避免两套语义。
library;

import 'dart:convert';

import 'package:m3_catvod/config/tvbox_config.dart';

/// 一份输入被识别成什么。
enum SubscriptionFormat {
  /// 顶层是 TVBox 配置（有 sites）。
  tvboxJson,

  /// 顶层只有 `urls` / `proxy`，是配置文件索引。
  urlsIndex,

  /// 配置被 base64 藏在网页或图片正文里。
  base64Json,

  /// 列着若干配置地址的网页。
  htmlLinks,

  /// 能解析成 JSON，但没有 sites 也没有 urls。
  jsonNoSites,

  /// 既不是 JSON 也不是能抽链接的网页。
  unknown,
}

/// 一次抓取的节点：哪个地址、第几层、识别成什么、拿到几个站点、失败原因。
class SubscriptionNode {
  const SubscriptionNode({
    required this.url,
    required this.depth,
    required this.format,
    this.siteCount = 0,
    this.error,
    this.children = const <String>[],
    this.index = false,
  });

  final String url;
  final int depth;
  final SubscriptionFormat format;
  final int siteCount;
  final String? error;
  final List<String> children;

  /// 多仓索引节点（`storeHouse` / `urls` / 导航页）：本身没有 sites 是**正常**的，
  /// 它的价值在于 children。不能因为「没有 sites」就判成解析失败。
  final bool index;

  bool get ok => error == null;

  @override
  String toString() =>
      'SubscriptionNode($url depth=$depth format=${format.name} sites=$siteCount'
      '${index ? ' index=${children.length}' : ''}'
      '${error == null ? '' : ' error=$error'})';
}

/// 递归发现的结果。
class SubscriptionCrawlResult {
  const SubscriptionCrawlResult({
    required this.config,
    required this.nodes,
    required this.siteSources,
    required this.dependencies,
    this.discoveredChildren = 0,
    this.skippedChildren = 0,
  });

  final TvBoxConfig config;
  final List<SubscriptionNode> nodes;

  /// 站点 key → 它第一次出现的配置地址（来源保留，便于排错与去重解释）。
  final Map<String, String> siteSources;

  /// spider jar / js 库 / 解析器地址，去重后按发现顺序排列。
  final List<String> dependencies;

  /// 发现到的子仓库地址总数（去重后）。
  final int discoveredChildren;

  /// 因预算/节点上限还没抓就被截断的子仓库数量。
  final int skippedChildren;

  bool get isValid => config.isValid;

  int get fetched => nodes.where((node) => node.error == null).length;

  List<SubscriptionNode> get failures =>
      nodes.where((node) => !node.ok).toList(growable: false);

  /// 多仓索引节点（没有 sites 但有子仓库）。
  List<SubscriptionNode> get indexNodes =>
      nodes.where((node) => node.index).toList(growable: false);

  int get childFailed =>
      nodes.where((node) => node.depth > 0 && !node.ok).length;

  int get childOk => nodes.where((node) => node.depth > 0 && node.ok).length;

  /// 一行汇总，用于 `SOURCE_03_C crawl …` 日志。
  String get summaryLine =>
      'nodes=${nodes.length} fetched=$fetched sites=${config.sites.length} '
      'deps=${dependencies.length} index=${indexNodes.length} '
      'child=$discoveredChildren child_ok=$childOk child_fail=$childFailed '
      'skipped=$skippedChildren';
}

/// 把配置文本解析成 `TvBoxConfig`（仓库那一层的 `_parseConfigText`）。
typedef ConfigTextParser = TvBoxConfig? Function(String text, String baseUrl);

/// 抓取一个地址的正文。
typedef SubscriptionFetch = Future<String> Function(String url);

class _Pending {
  const _Pending(this.url, this.depth);
  final String url;
  final int depth;
}

class _Detected {
  const _Detected({
    required this.format,
    this.configText,
    this.children = const <String>[],
  });

  final SubscriptionFormat format;
  final String? configText;
  final List<String> children;
}

/// 递归发现订阅配置。
///
/// 默认限深 2 层（入口 → 子配置 → 孙配置），最多抓 12 个地址，
/// 网页链接一次最多试 6 条：够覆盖常见的「导航页 → 配置 → 子配置」三层结构，
/// 又不会因为一条坏链接把解析拖成几十秒。
class SubscriptionCrawler {
  SubscriptionCrawler({
    required this.fetch,
    required this.parse,
    this.maxDepth = 2,
    this.maxNodes = 12,
    this.htmlLinkLimit = 6,
    this.budget = const Duration(seconds: 25),
    this.log,
  });

  final SubscriptionFetch fetch;
  final ConfigTextParser parse;
  final int maxDepth;
  final int maxNodes;
  final int htmlLinkLimit;

  /// 整轮抓取的时间预算。到点就带着**已经合并好的部分结果**返回，
  /// 而不是让外层超时把整份配置丢掉（多仓索引常见 90+ 个子地址，
  /// 每个子地址最坏要等一次连接超时）。
  final Duration budget;

  /// 每个节点的诊断行（只带 scheme/host/path，去掉 query 与 fragment）。
  final void Function(String message)? log;

  void _logNode(SubscriptionNode node) {
    final sink = log;
    if (sink == null) {
      return;
    }
    final reason = node.error ?? '';
    sink(
      'node depth=${node.depth} fmt=${node.format.name} ok=${node.ok}'
      ' sites=${node.siteCount} child=${node.children.length}'
      ' url=${_safeUrl(node.url)}'
      '${reason.isEmpty ? '' : ' err=$reason'}',
    );
  }

  static String _safeUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.host.isEmpty) {
      return url.split('?').first;
    }
    final path = uri.path.length > 90 ? '${uri.path.substring(0, 90)}…' : uri.path;
    return '${uri.scheme}://${uri.host}$path';
  }

  Future<SubscriptionCrawlResult> crawl(String startUrl) async {
    final queue = <_Pending>[_Pending(startUrl.trim(), 0)];
    final visited = <String>{};
    final discovered = <String>{};
    final nodes = <SubscriptionNode>[];
    final siteSources = <String, String>{};
    final dependencies = <String>[];
    TvBoxConfig? merged;

    final clock = Stopwatch()..start();

    while (queue.isNotEmpty &&
        nodes.length < maxNodes &&
        clock.elapsed < budget) {
      final item = queue.removeAt(0);
      final url = normalizeUrl(item.url);
      if (url.isEmpty || !visited.add(url)) {
        continue;
      }
      String body;
      try {
        // 单次抓取最多用到本轮预算的剩余时间：一个卡住的地址不该把整轮
        // 拖过外层超时（否则外层直接丢掉已经抓到的部分结果）。
        final remaining = budget - clock.elapsed;
        body = await fetch(
          url,
        ).timeout(remaining > Duration.zero ? remaining : Duration.zero);
      } on Object catch (error) {
        nodes.add(
          SubscriptionNode(
            url: url,
            depth: item.depth,
            format: SubscriptionFormat.unknown,
            error: '$error',
          ),
        );
        continue;
      }

      final detected = detect(body);
      if (detected.configText == null) {
        // 有子地址 → 这是多仓索引/导航页，没有 sites 属于正常形态。
        final bool isIndex = detected.children.isNotEmpty;
        nodes.add(
          SubscriptionNode(
            url: url,
            depth: item.depth,
            format: detected.format,
            index: isIndex,
            children: detected.children,
            error: isIndex
                ? null
                : detected.format == SubscriptionFormat.unknown
                ? '内容既不是 TVBox 配置，也没有可用的配置链接'
                : '配置既没有 sites，也没有可递归的子地址',
          ),
        );
      } else {
        final config = parse(detected.configText!, url);
        if (config == null || !config.isValid) {
          nodes.add(
            SubscriptionNode(
              url: url,
              depth: item.depth,
              format: detected.format,
              error: '配置解析失败或没有 sites',
              children: detected.children,
            ),
          );
        } else {
          for (final site in config.sites) {
            siteSources.putIfAbsent(site.key, () => url);
          }
          _collectDependencies(config, dependencies);
          merged = merged == null ? config : merged.merge(config);
          nodes.add(
            SubscriptionNode(
              url: url,
              depth: item.depth,
              format: detected.format,
              siteCount: config.sites.length,
              children: detected.children,
            ),
          );
        }
      }

      if (item.depth >= maxDepth) {
        continue;
      }
      for (final child in detected.children) {
        final normalized = normalizeUrl(child, base: url);
        if (normalized.isEmpty) {
          continue;
        }
        discovered.add(normalized);
        if (visited.contains(normalized)) {
          continue;
        }
        queue.add(_Pending(normalized, item.depth + 1));
      }
    }

    for (final node in nodes) {
      _logNode(node);
    }

    // 被发现但因预算/节点上限没抓到的子仓库：如实计数，不当作失败。
    final int skipped = discovered
        .where((url) => !visited.contains(url))
        .length;

    return SubscriptionCrawlResult(
      config: merged ?? const TvBoxConfig(),
      nodes: nodes,
      siteSources: siteSources,
      dependencies: dependencies,
      discoveredChildren: discovered.length,
      skippedChildren: skipped,
    );
  }

  /// 识别正文格式，产出「要么配置文本，要么待发现子地址」。
  _Detected detect(String body) {
    final text = body.trim();
    if (text.isEmpty) {
      return const _Detected(format: SubscriptionFormat.unknown);
    }

    final direct = _asConfigJson(text);
    if (direct != null) {
      return direct;
    }

    for (final blob in _base64Blobs(text)) {
      final decoded = _tryDecodeBase64(blob);
      if (decoded == null || !decoded.contains('sites')) {
        continue;
      }
      final found = _asConfigJson(decoded);
      if (found != null && found.configText != null) {
        return _Detected(
          format: SubscriptionFormat.base64Json,
          configText: found.configText,
          children: found.children,
        );
      }
    }

    final links = linksFromHtml(text);
    if (links.isNotEmpty) {
      return _Detected(
        format: SubscriptionFormat.htmlLinks,
        children: links,
      );
    }
    return const _Detected(format: SubscriptionFormat.unknown);
  }

  _Detected? _asConfigJson(String text) {
    final json = _jsonObjectOf(text);
    if (json == null) {
      return null;
    }
    final urls = _childrenOf(json);
    final sites = json['sites'];
    if (sites is List && sites.isNotEmpty) {
      return _Detected(
        format: SubscriptionFormat.tvboxJson,
        configText: text,
        children: urls,
      );
    }
    if (urls.isNotEmpty) {
      return _Detected(format: SubscriptionFormat.urlsIndex, children: urls);
    }
    return const _Detected(format: SubscriptionFormat.jsonNoSites);
  }

  /// 从配置里取子配置地址：`urls`（字符串或对象）与 `proxy`（字符串）。
  List<String> _childrenOf(Map<String, dynamic> json) {
    final out = <String>[];
    final urls = json['urls'];
    if (urls is List) {
      for (final item in urls) {
        if (item is String && item.trim().isNotEmpty) {
          out.add(item.trim());
        } else if (item is Map) {
          final value = item['url'] ?? item['api'] ?? item['name'];
          if (value is String && value.trim().isNotEmpty) {
            out.add(value.trim());
          }
        }
      }
    }
    final proxy = json['proxy'];
    if (proxy is String && proxy.trim().isNotEmpty) {
      // `proxy` 可能是 `url?pwd=1` 或 `js:./x.js`，只把 http 地址当子配置。
      if (proxy.trim().startsWith('http')) {
        out.add(proxy.trim());
      }
    }
    // 多仓（影视仓 / TVBox 衍生客户端）实际用的字段是 `storeHouse`：
    // `[{"sourceName": "...", "sourceUrl": "https://..."}]`，生态里比 `urls`
    // 更常见；不认它等于整类多仓订阅导入失败。
    final storeHouse = json['storeHouse'];
    if (storeHouse is List) {
      for (final item in storeHouse) {
        if (item is String) {
          if (item.trim().startsWith('http')) {
            out.add(item.trim());
          }
          continue;
        }
        if (item is! Map) {
          continue;
        }
        final value = item['sourceUrl'] ?? item['url'];
        if (value is String && value.trim().startsWith('http')) {
          out.add(value.trim());
        }
      }
    }
    return out;
  }

  Map<String, dynamic>? _jsonObjectOf(String text) {
    final start = text.indexOf('{');
    final end = text.lastIndexOf('}');
    if (start < 0 || end <= start) {
      return null;
    }
    final candidate = _stripJsonComments(text.substring(start, end + 1));
    try {
      final decoded = jsonDecode(candidate);
      return decoded is Map ? decoded.cast<String, dynamic>() : null;
    } on Object {
      return null;
    }
  }

  /// 挖出可能藏着配置的 base64 串。
  ///
  /// 两条来源都要：
  /// * 不含空白的连续串（网页里正常嵌的 base64）——门槛 60，小配置也能过；
  /// * 含换行/空格的长串（图片末尾以行折断的 base64）——门槛 200，先去空白。
  /// 解码后还要校验文本里含 `sites`，所以放宽门槛不会把普通文本误判成配置。
  List<String> _base64Blobs(String body) {
    final blobs = <String>[];
    for (final match in RegExp(r'[A-Za-z0-9+/=]{60,}').allMatches(body)) {
      blobs.add(match.group(0)!);
    }
    for (final match in RegExp(r'[A-Za-z0-9+/=\s]{400,}').allMatches(body)) {
      final compact = match.group(0)!.replaceAll(RegExp(r'\s'), '');
      if (compact.length >= 200) {
        blobs.add(compact);
      }
    }
    blobs.sort((a, b) => b.length.compareTo(a.length));
    return blobs.take(4).toList(growable: false);
  }

  /// base64 解码：长度不是 4 的倍数时先补齐，再解；失败返回 null。
  String? _tryDecodeBase64(String blob) {
    var value = blob.replaceAll(RegExp(r'\s'), '');
    if (value.isEmpty) {
      return null;
    }
    final padding = value.length % 4;
    if (padding != 0) {
      value = value.substring(0, value.length - padding);
    }
    if (value.isEmpty) {
      return null;
    }
    try {
      final bytes = base64Decode(value);
      if (bytes.isEmpty) {
        return null;
      }
      return utf8.decode(bytes, allowMalformed: true);
    } on Object {
      return null;
    }
  }

  /// 网页里抽配置候选：只留像配置的 http 地址，图片/备案/网盘页直接丢。
  List<String> linksFromHtml(String body) {
    final found = <String>[];
    for (final match in RegExp(
      r'''https?://[^\s"'<>()\[\]（）]+''',
      caseSensitive: false,
    ).allMatches(body)) {
      final link = match.group(0)!;
      if (_blocked(link) || found.contains(link)) {
        continue;
      }
      if (_score(link) > 0) {
        found.add(link);
      }
      if (found.length >= htmlLinkLimit) {
        break;
      }
    }
    return found;
  }

  bool _blocked(String link) {
    final lower = link.toLowerCase();
    const bad = <String>[
      'assets.',
      '.png',
      '.jpg',
      '.jpeg',
      '.svg',
      '.webp',
      '.gif',
      '.css',
      'beian.miit.gov.cn',
      'analytics',
      'aliyundrive',
      'alipan.com',
      'pan.quark.cn',
      'pan.baidu.com',
    ];
    return bad.any(lower.contains);
  }

  int _score(String link) {
    final lower = link.toLowerCase();
    var score = 0;
    if (lower.endsWith('.json')) {
      score += 6;
    }
    if (lower.contains('tvbox')) {
      score += 5;
    }
    if (lower.contains('/tv') || lower.contains('/box/')) {
      score += 3;
    }
    if (lower.endsWith('.txt') || lower.endsWith('.js') || lower.endsWith('.jar')) {
      score += 2;
    }
    if (lower.contains('github')) {
      score += 1;
    }
    return score;
  }

  /// spider / js / 解析器地址统一进依赖表，去重保序。
  void _collectDependencies(TvBoxConfig config, List<String> out) {
    void add(String? value, {bool splitPipe = false}) {
      if (value == null || value.trim().isEmpty) {
        return;
      }
      final parts = splitPipe ? value.split('|') : <String>[value];
      for (final part in parts) {
        final url = part.split(';').first.trim();
        if (url.isEmpty || out.contains(url)) {
          continue;
        }
        out.add(url);
      }
    }

    add(config.spider, splitPipe: true);
    for (final site in config.sites) {
      final api = site.api;
      if (api == null) {
        continue;
      }
      if (api.startsWith('js:') || api.toLowerCase().endsWith('.js')) {
        add(api.startsWith('js:') ? api.substring(3) : api);
      }
    }
    for (final parse in config.parses) {
      add(parse.url);
    }
    // `sites[].ext` 里常放 douban/txt 列表或附加 js 地址，同样是运行期依赖。
    // 只收 http(s) 形态（ext 也可能是纯 JSON 或 cookie，不当依赖）。
    for (final site in config.sites) {
      final ext = site.ext;
      if (ext == null || ext.trim().isEmpty) {
        continue;
      }
      for (final match in _extUrlPattern.allMatches(ext)) {
        add(match.group(0)!.replaceAll(RegExp(r'[),;.\]]+$'), ''));
      }
    }
  }
}

/// 去空白，能相对父地址解析的解析成绝对地址。
String normalizeUrl(String raw, {String? base}) {
  final text = raw.trim();
  if (text.isEmpty) {
    return '';
  }
  final uri = Uri.tryParse(text);
  if (uri != null && uri.hasScheme) {
    return text;
  }
  final parent = base == null ? null : Uri.tryParse(base);
  if (parent == null || !parent.hasScheme) {
    return text;
  }
  return parent.resolve(text).toString();
}

String _stripJsonComments(String raw) {
  final buffer = StringBuffer();
  var inString = false;
  var escaped = false;
  for (var i = 0; i < raw.length; i++) {
    final ch = raw[i];
    if (inString) {
      buffer.write(ch);
      if (escaped) {
        escaped = false;
      } else if (ch == r'\') {
        escaped = true;
      } else if (ch == '"') {
        inString = false;
      }
      continue;
    }
    if (ch == '"') {
      inString = true;
      buffer.write(ch);
      continue;
    }
    if (ch == '/' && i + 1 < raw.length) {
      final next = raw[i + 1];
      if (next == '/') {
        while (i < raw.length && raw[i] != '\n') {
          i++;
        }
        buffer.write('\n');
        continue;
      }
      if (next == '*') {
        i += 2;
        while (i + 1 < raw.length && !(raw[i] == '*' && raw[i + 1] == '/')) {
          i++;
        }
        i++;
        continue;
      }
    }
    buffer.write(ch);
  }
  return buffer.toString();
}

/// `sites[].ext` 里可能出现的 http(s) 地址（douban/txt 列表、附加 js）。
///
/// 用白名单字符集而不是"排除引号"的写法：ext 是 JSON 文本时地址后面紧跟
/// `"`，白名单天然在那里停下，不需要在 Dart 里拼接引号常量。
final RegExp _extUrlPattern = RegExp(
  r'https?://[A-Za-z0-9\-._~:/?#\[\]@!$&()*+,;=%]+',
);
