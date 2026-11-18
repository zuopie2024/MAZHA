import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:m3_catvod/config/app_config.dart';

/// Dart 侧唯一的原生出口。
///
/// Android 侧 `CatVodBridge`（Kotlin）把调用转给 `CatVodEngine`（Java），后者
/// 直接调用 CatVodSpider 的 `com.github.catvod.crawler.Spider`：
///   首页  → `homeContent(boolean filter)`
///   分类  → `categoryContent(tid, page, quick, filters)`
///   详情  → `detailContent(List<String> ids)`
///   搜索  → `searchContent(keyword, quick)`
///   播放  → `playerContent(flag, id, vipFlags)`
/// 返回的是内核原始 JSON 字符串，Dart 侧只解析不加工。
class CatVodApi {
  CatVodApi({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(channelName);

  static const channelName = 'com.m3catvod/catvod';
  static final CatVodApi instance = CatVodApi();

  final MethodChannel _channel;

  /// 初始化内核：缓存目录（spider jar / dex 输出都落在里面）。
  Future<void> init({required String cacheDir}) async {
    await _channel.invokeMethod<void>('init', {
      'cacheDir': cacheDir,
      'connectTimeout': kSpiderConnectTimeoutMs,
      'readTimeout': kSpiderReadTimeoutMs,
    });
  }

  /// 把 Dart 侧抓到的 TVBox 配置（合并后的 JSON）交给内核建站点表。
  /// [spider] 是订阅里 `spider` 字段（已解析成绝对地址），内核会下载并用
  /// DexClassLoader 加载，`csp_XXX` 类就在这个 jar 里。
  Future<int> setConfig(String configJson, {String? spider}) async {
    final count = await _channel.invokeMethod<int>('setConfig', {
      'config': configJson,
      if (spider != null && spider.isNotEmpty) 'spider': spider,
    });
    return count ?? 0;
  }

  Future<String> home(String siteKey) async {
    return await _channel.invokeMethod<String>('home', {'site': siteKey}) ??
        '{}';
  }

  /// 内核自检挑出来的「真能出片」的站点（有 vod_id 且详情带播放地址）。
  Future<String> bestSite() async {
    try {
      return await _channel.invokeMethod<String>('bestSite') ?? '';
    } on Object {
      return '';
    }
  }

  Future<String> category({
    required String siteKey,
    required String tid,
    required int page,
    required bool quick,
    Map<String, String> filters = const {},
  }) async {
    return await _channel.invokeMethod<String>('category', {
          'site': siteKey,
          'tid': tid,
          'page': page,
          'quick': quick,
          'filters': filters,
        }) ??
        '{}';
  }

  Future<String> detail(String siteKey, List<String> ids) async {
    return await _channel.invokeMethod<String>('detail', {
          'site': siteKey,
          'ids': ids,
        }) ??
        '{}';
  }

  /// [taskId] 是这条搜索在内核里的句柄：超时/换关键词时用它精确取消，
  /// 内核日志与 Dart 日志靠它串成一条生命周期。
  Future<String> search({
    required String siteKey,
    required String keyword,
    required bool quick,
    String? taskId,
  }) async {
    return await _channel.invokeMethod<String>('search', {
          'site': siteKey,
          'keyword': keyword,
          'quick': quick,
          if (taskId != null) 'taskId': taskId,
        }) ??
        '{}';
  }

  /// 取消一条搜索任务。内核若已真正结束会返回 false（幂等，不报错）。
  Future<bool> cancelSearch({
    required String taskId,
    String reason = 'caller',
  }) async {
    if (taskId.isEmpty) {
      return false;
    }
    return await _channel.invokeMethod<bool>('cancelSearch', {
          'taskId': taskId,
          'reason': reason,
        }) ??
        false;
  }

  /// 解析型线路（`parse=1`）的播放页地址交给原生 WebView 嗅探，
  /// 命中真实媒体流（m3u8/mp4）后返回，失败返回 null。
  Future<String?> sniff(String url, {int timeoutMs = 12000}) async {
    return await _channel.invokeMethod<String>('sniff', {
      'url': url,
      'timeoutMs': timeoutMs,
    });
  }
  Future<String> player({
    required String siteKey,
    required String flag,
    required String id,
    List<String> vipFlags = const [],
  }) async {
    return await _channel.invokeMethod<String>('player', {
          'site': siteKey,
          'flag': flag,
          'id': id,
          'vipFlags': vipFlags,
        }) ??
        '{}';
  }

  /// 释放内核（退出/切换订阅时调用）。
  Future<void> dispose() async {
    await _channel.invokeMethod<void>('dispose');
  }
}

/// 内核返回的 JSON 偶尔带 BOM 或前后空白，统一在这里清一遍。
Map<String, dynamic> decodeKernelJson(String raw) {
  final text = raw.replaceFirst('\uFEFF', '').trim();
  if (text.isEmpty) {
    return const {};
  }
  final decoded = jsonDecode(text);
  return decoded is Map<String, dynamic> ? decoded : const {};
}
