/// P5c：跨源「季 + 集」对齐。
///
/// P5b 只按集号对齐：A 源第 2 季第 8 集 ↔ B 源第 1 季第 8 集 会被当成同一集。
/// 多季作品（同一作品的不同季混在一条线路里，或 A 源整季、B 源分季拆开）因此会错位。
///
/// 这里的规则，按优先级：
/// 1. **季与集都对上** → 命中；
/// 2. 没有任何季信息可比（两边都解析不出季）→ 等价于 P5b，按集号命中；
/// 3. 季信息对不上（例如 A 源 S02E08，B 源只有 S01E08）→ **不猜**，返回 null，
///    由调用方如实提示「新源里没有这一季的这一集」，而不是悄悄换成别的季。
///
/// 只做定位：不生成站源里不存在的集，也不重排选集。
library;

import 'episode_normalizer.dart';

/// 在 [names] 里找「季 == [season] 且集 == [episode]」的下标。
///
/// [season] 为 null 时退化为只比集号（`names` 里带季的条目也参与比较，
/// 因为此时调用方本来就没有季信息）。
int? indexOfSeasonEpisode(
  List<String> names, {
  int? season,
  required int episode,
}) {
  if (episode <= 0 || names.isEmpty) return null;
  for (int i = 0; i < names.length; i++) {
    final EpisodeInfo info = normalizeEpisodeInfo(names[i]);
    if (info.episode != episode) continue;
    if (season == null || info.season == null || info.season == season) {
      return i;
    }
  }
  return null;
}

/// 换源时的对齐入口（P5c）。
///
/// - 两边都有季信息且对不上 → null（不换到别的季去）；
/// - 目标源该位置本身解析不出集号 → 保守回退到 `episode - 1`（与 P5b 一致）；
/// - 其余情况按「季 + 集」精确匹配。
int? alignedSeasonEpisodeIndex(
  List<String> names, {
  int? season,
  required int episode,
}) {
  if (episode <= 0 || names.isEmpty) return null;
  final int? exact = indexOfSeasonEpisode(
    names,
    season: season,
    episode: episode,
  );
  if (exact != null) return exact;
  // 目标源里根本没有这一集：只有当该位置本身解析不出集号时才回退，
  // 否则（解析出了别的集号 / 别的季）宁可不选。
  if (episode > names.length) return null;
  final EpisodeInfo atPosition = normalizeEpisodeInfo(names[episode - 1]);
  if (atPosition.episode != null) return null;
  return episode - 1;
}
