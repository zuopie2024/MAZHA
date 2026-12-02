import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:m3_catvod/metadata/douban_client.dart';

/// 豆瓣热门电影 / 热门剧集（`j/search_subjects`）。
///
/// 只在运行时联网：widget 测试里 `DoubanClient.networkEnabled` 为 false，
/// provider 直接给空表，避免留下 Dio 的超时定时器。
final doubanHotProvider = FutureProvider.family<List<DoubanHot>, String>((
  Ref ref,
  String kind,
) async {
  if (!DoubanClient.networkEnabled) {
    return const <DoubanHot>[];
  }
  return DoubanClient.instance.hotList(type: kind == 'tv' ? 'tv' : 'movie');
});
