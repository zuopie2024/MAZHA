import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';

/// 通用 MacCMS（苹果 CMS / 海洋 CMS）源。
///
/// 用途：饭太硬这类订阅里，48 个站点的 `api` 全是 `csp_XxxGuard` ——
/// 这些类由加固 jar 的 .so 运行时生成，第三方壳里必然 `ClassNotFoundException`。
/// 只要能从 `ext` 里拿到站点域名（`siteUrl` / `url` / 裸域名），
/// 就可以用这套标准接口把站点救回来，完全不碰它们的加固类。
///
/// 接口约定（苹果 CMS v10 原生）：
/// - 列表：`/api.php/provide/vod/?ac=list&pg=1`
/// - 详情：`/api.php/provide/vod/?ac=detail&ids=<id>`
/// - 搜索：`/api.php/provide/vod/?ac=detail&wd=<kw>`
class MacCmsClient {
  MacCmsClient({Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 10),
              receiveTimeout: const Duration(seconds: 15),
              headers: const <String, String>{
                'User-Agent':
                    'Mozilla/5.0 (Linux; Android 15; M3CatVod) AppleWebKit/537.36 '
                    '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36',
              },
            ),
          );

  final Dio _dio;

  /// 从站点 `ext` 里挖出可用的站点域名；挖不到返回 null。
  static String? siteUrlOf(String? ext) {
    if (ext == null) {
      return null;
    }
    final text = ext.trim();
    if (text.isEmpty) {
      return null;
    }
    // 1) 纯 URL
    if (text.startsWith('http://') || text.startsWith('https://')) {
      return _rootOf(text);
    }
    // 2) JSON：siteUrl / url / host / api
    if (text.contains('{')) {
      try {
        final decoded = jsonDecode(text.replaceAll("'", '"'));
        if (decoded is Map) {
          for (final key in const <String>['siteUrl', 'site_url', 'url', 'host']) {
            final value = decoded[key];
            if (value is String && value.startsWith('http')) {
              return _rootOf(value);
            }
          }
        }
      } catch (_) {
        // 不是合法 JSON 就继续往下试
      }
    }
    // 3) 裸域名：example.com / www.example.com
    final match = RegExp(r'((?:https?://)?[a-z0-9-]+(?:\.[a-z0-9-]+)+)(?:/|$)')
        .firstMatch(text.toLowerCase());
    if (match != null) {
      final host = match.group(1) ?? '';
      if (host.contains('.')) {
        return _rootOf(host.startsWith('http') ? host : 'https://$host');
      }
    }
    return null;
  }

  static String _rootOf(String url) {
    final uri = Uri.tryParse(url.startsWith('http') ? url : 'https://$url');
    if (uri == null || uri.host.isEmpty) {
      return url;
    }
    return '${uri.scheme}://${uri.host}${uri.hasPort ? ':${uri.port}' : ''}';
  }

  String _api(String root) => '$root/api.php/provide/vod/';

  /// 首页：取第一页列表当作「推荐」，分类用接口里的 `class` 字段（多数源返回空）。
  Future<HomeContent> home(String root) async {
    final last = await _fetchPage(root, page: 1);
    return HomeContent(
      categories: last.categories,
      list: last.list,
      filters: const <String, List<FilterGroup>>{},
    );
  }

  Future<CategoryContent> category(
    String root, {
    required String tid,
    required int page,
  }) async {
    final result = await _fetchPage(root, page: page, tid: tid);
    return CategoryContent(
      page: page,
      pageCount: result.pageCount,
      limit: result.list.length,
      total: result.total,
      list: result.list,
    );
  }

  Future<DetailContent> detail(String root, String ids) async {
    final response = await _dio.get<dynamic>(
      _api(root),
      queryParameters: <String, dynamic>{'ac': 'detail', 'ids': ids},
    );
    final list = _videosOf(response.data);
    if (list.isEmpty) {
      return const DetailContent(vod: null);
    }
    return DetailContent(vod: _toVod(list.first));
  }

  Future<List<Vod>> search(String root, String keyword, {bool quick = true}) async {
    final response = await _dio.get<dynamic>(
      _api(root),
      queryParameters: <String, dynamic>{'ac': 'detail', 'wd': keyword},
    );
    return [for (final item in _videosOf(response.data)) _toVod(item)];
  }

  /// 播放地址：MacCMS 详情里的 `vod_play_url` 形如
  /// `第1集$https://x/a.m3u8#第2集$https://x/b.m3u8`，
  /// 分集 URL 直接用（`parse` 归 0），交给播放器直连。
  Future<PlayerContent> player(String root, String episodeUrl) async {
    return PlayerContent(
      parse: 0,
      url: episodeUrl,
      header: const <String, String>{},
      playUrl: '',
      jx: '',
    );
  }

  Future<_PageResult> _fetchPage(
    String root, {
    required int page,
    String? tid,
  }) async {
    final query = <String, dynamic>{'ac': 'list', 'pg': page};
    if (tid != null && tid.isNotEmpty) {
      query['t'] = tid;
    }
    final response = await _dio.get<dynamic>(_api(root), queryParameters: query);
    final body = response.data;
    final list = _videosOf(body);
    var pageCount = 1;
    var total = list.length;
    if (body is Map) {
      final pagecount = body['pagecount'] ?? body['pageCount'];
      if (pagecount != null) {
        pageCount = int.tryParse(pagecount.toString()) ?? 1;
      }
      final totalValue = body['total'];
      if (totalValue != null) {
        total = int.tryParse(totalValue.toString()) ?? total;
      }
    }
    return _PageResult(
      list: [for (final item in list) _toVod(item)],
      categories: _categoriesOf(body),
      pageCount: pageCount,
      total: total,
    );
  }

  List<Map<String, dynamic>> _videosOf(Object? body) {
    Object? raw = body;
    if (raw is String) {
      try {
        raw = jsonDecode(raw);
      } catch (_) {
        return const [];
      }
    }
    if (raw is Map) {
      final list = raw['list'] ?? raw['data'];
      if (list is List) {
        return [
          for (final item in list)
            if (item is Map) item.cast<String, dynamic>(),
        ];
      }
    }
    return const [];
  }

  List<VodCategory> _categoriesOf(Object? body) {
    Object? raw = body;
    if (raw is String) {
      try {
        raw = jsonDecode(raw);
      } catch (_) {
        return const [];
      }
    }
    if (raw is Map) {
      final classes = raw['class'];
      if (classes is List) {
        final result = <VodCategory>[];
        for (final item in classes) {
          if (item is! Map) {
            continue;
          }
          final id = (item['type_id'] ?? item['type_pid'] ?? '').toString();
          final name = (item['type_name'] ?? '').toString();
          if (id.isEmpty || name.isEmpty) {
            continue;
          }
          result.add(VodCategory(typeId: id, typeName: name));
        }
        return result;
      }
    }
    return const [];
  }

  Vod _toVod(Map<String, dynamic> item) {
    String str(Object? value) => value?.toString() ?? '';
    return Vod(
      vodId: str(item['vod_id']),
      vodName: str(item['vod_name']),
      vodPic: str(item['vod_pic']),
      vodRemarks: str(item['vod_remarks']),
      vodYear: str(item['vod_year']),
      vodArea: str(item['vod_area']),
      typeName: str(item['type_name'] ?? item['vod_class']),
      vodContent: str(item['vod_content']),
      vodActor: str(item['vod_actor']),
      vodDirector: str(item['vod_director']),
      vodPlayFrom: str(item['vod_play_from']),
      vodPlayUrl: str(item['vod_play_url']),
      vodTag: str(item['vod_tag']),
    );
  }
}

class _PageResult {
  const _PageResult({
    required this.list,
    required this.categories,
    required this.pageCount,
    required this.total,
  });

  final List<Vod> list;
  final List<VodCategory> categories;
  final int pageCount;
  final int total;
}

/// 通用 MacCMS 详情结果（与内核返回的 `DetailContent` 对齐）。
class DetailContent {
  const DetailContent({required this.vod});

  final Vod? vod;
}
