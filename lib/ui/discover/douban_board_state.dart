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

/// 榜单页一行能放几张卡。
///
/// 用「最大卡宽」换算列数，而不是钉死 3 列：369dp 与 707dp 都能自己算出来，
/// 也不依赖任何机型尺寸（`MAZHA_ADAPTIVE_LAYOUT.md` 的口径）。
int doubanBoardColumns(
  double availableWidth, {
  double maxTileWidth = 132,
  double spacing = 12,
}) {
  if (!availableWidth.isFinite || availableWidth <= 0) return 1;
  // 与 `SliverGridDelegateWithMaxCrossAxisExtent` 的取整一致：宁可多一列，
  // 也不让卡宽超过 maxTileWidth（369dp→3 列、707dp→5 列）。
  final int columns = (availableWidth / (maxTileWidth + spacing)).ceil();
  return columns < 1 ? 1 : columns;
}

/// 榜单页单张卡的高度。
///
/// 卡片是「海报 + 两行片名 + 豆瓣分」的竖排，若用固定 `childAspectRatio`，
/// 字号放大后标签区放不下、片名第二行会被下一行海报压掉（2.0× 真机实测如此）。
/// 这里按海报比例与**实际字号**把高度算出来，字号越大卡越高。
double doubanBoardTileHeight({
  required double tileWidth,
  required double textScale,
  double posterAspect = 2 / 3,
  double titleFontSize = 12,
  double scoreFontSize = 11,
  double titleLines = 2,
}) {
  final double scale = textScale.isFinite && textScale > 0 ? textScale : 1;
  final double poster = tileWidth / posterAspect;
  const double gap = 6;
  final double title = titleFontSize * 1.25 * scale * titleLines;
  final double score = scoreFontSize * 1.35 * scale;
  // 末尾留 2dp 余量，避免不同平台行高取整后差 1px 又裁一刀。
  return poster + gap + title + score + 2;
}

