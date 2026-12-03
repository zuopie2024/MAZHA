import 'package:m3_catvod/metadata/douban_client.dart';

/// 豆瓣榜单页的翻页状态（纯函数，不碰 UI、不碰网络）。
///
/// 为什么要单独抽出来：`j/search_subjects` 在不同 `page_start` 上会**重叠**
/// （豆瓣自己的推荐流不是严格去重的），直接 `addAll` 会让同一部片在榜单页出现两次；
/// 而「到底了」也不能只按返回条数判断——若整页都是已加载过的条目，
/// 说明再往后翻也不会有新内容，应当停下，否则会无限请求。

/// 按条目 id 合并两页，保持既有顺序、把新条目追加到尾部。
///
/// - `id` 为空的条目一律保留（榜单接口理论上总给 id，宁留勿丢）；
/// - `incoming` 里与 `existing` 重复的条目丢弃；
/// - `incoming` 为空时返回 `existing` 同一个实例，方便上层判等。
List<DoubanHot> mergeDoubanHot(
  List<DoubanHot> existing,
  List<DoubanHot> incoming,
) {
  if (incoming.isEmpty) return existing;
  final Set<String> seen = <String>{
    for (final DoubanHot item in existing)
      if (item.id.isNotEmpty) item.id,
  };
  final List<DoubanHot> merged = <DoubanHot>[...existing];
  for (final DoubanHot item in incoming) {
    if (item.id.isEmpty) {
      merged.add(item);
      continue;
    }
    if (seen.add(item.id)) merged.add(item);
  }
  return merged;
}

/// 一页榜单加载完之后的结果：累积列表 + 是否到底。
class DoubanBoardOutcome {
  const DoubanBoardOutcome({required this.items, required this.exhausted});

  final List<DoubanHot> items;

  /// true 表示不用再请求下一页了。
  final bool exhausted;

  @override
  String toString() =>
      'DoubanBoardOutcome(items=${items.length}, exhausted=$exhausted)';
}

/// 把刚拿到的一页合并进已加载列表，并判断是否到底。
///
/// 到底的两种情形：
/// 1. 返回条数少于整页（接口给完了）；
/// 2. 一条新条目都没加进来（整页都是重复的，再翻也不会有新东西）。
DoubanBoardOutcome doubanBoardOutcome({
  required List<DoubanHot> loaded,
  required List<DoubanHot> received,
  required int limit,
}) {
  final List<DoubanHot> merged = mergeDoubanHot(loaded, received);
  final bool exhausted =
      received.length < limit || merged.length == loaded.length;
  return DoubanBoardOutcome(items: merged, exhausted: exhausted);
}
