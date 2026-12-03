import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:m3_catvod/metadata/douban_client.dart';

/// 豆瓣榜单的一次取数结果。
///
/// [failed] 与「空表」是两件事：前者是**上游不给**（不可达 / 429 / 熔断），
/// 后者是**上游确实没有条目**。界面文案必须分开，否则用户没法判断是网络问题
/// 还是豆瓣这一栏本来就空。
class DoubanHotFeed {
  const DoubanHotFeed({required this.items, required this.failed});

  static const DoubanHotFeed empty = DoubanHotFeed(
    items: <DoubanHot>[],
    failed: false,
  );

  final List<DoubanHot> items;
  final bool failed;

  bool get isEmpty => items.isEmpty;
}

/// 豆瓣热门电影 / 热门综艺（`j/search_subjects`）。
///
/// 只在运行时联网：widget 测试里 `DoubanClient.networkEnabled` 为 false，
/// provider 直接给空表，避免留下 Dio 的超时定时器。
final doubanHotProvider = FutureProvider.family<DoubanHotFeed, String>((
  Ref ref,
  String kind,
) async {
  if (!DoubanClient.networkEnabled) {
    return DoubanHotFeed.empty;
  }
  final ({List<DoubanHot> items, bool failed}) feed = await DoubanClient.instance
      .hotListFeed(type: kind == 'tv' ? 'tv' : 'movie');
  return DoubanHotFeed(items: feed.items, failed: feed.failed);
});
