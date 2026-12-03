import 'package:m3_catvod/catvod/catvod_models.dart';

/// 把一页新结果合并进已有列表，并按 `vodId` 去重。
///
/// 为什么需要：分类页是「滑到底再要下一页」的追加模型，站源分页偶尔会把同一条
/// 作品放进相邻两页（第 4 页末尾与第 5 页开头重复）。真机 2026-12-03 现场：
/// 折叠外屏 369dp + 2.0× 字号下连滑到第 5 页，同一屏出现两个《红色恋人》。
///
/// 口径（宁留勿丢）：
/// * 只有 `vodId` 非空且**已经出现过**时才跳过；
/// * `vodId` 为空的条目无法判定身份，一律保留（宁可重复，也不把没有 id 的条目吃掉）；
/// * 保留原有顺序：已有条目前后不变，新条目按站源返回的先后追加。
List<Vod> mergePageUnique(List<Vod> base, List<Vod> page) {
  if (page.isEmpty) {
    return base;
  }
  final Set<String> seen = <String>{
    for (final Vod vod in base)
      if (vod.vodId.isNotEmpty) vod.vodId,
  };
  final List<Vod> merged = <Vod>[...base];
  for (final Vod vod in page) {
    if (vod.vodId.isEmpty) {
      merged.add(vod);
      continue;
    }
    if (seen.add(vod.vodId)) {
      merged.add(vod);
    }
  }
  return merged;
}
