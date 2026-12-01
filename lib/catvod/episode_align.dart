/// P5 第二块：跨源同集对齐。
///
/// 换源时站源给出的集名各不相同（`第08集`、`S01E08`、`[2.1GB] 08.mp4`、`08`），
/// 直接按「第几条」对齐会把第 8 集换成第 3 条。这里先用 `normalizeEpisodeInfo`
/// 把集名解析成真实集号，再按集号找下标；解析不出集号时才退回保守的顺序匹配。
///
/// 只做**定位**，不生成任何站源里不存在的集，也不改选集顺序。
library;

import 'episode_normalizer.dart';

/// 在 [names] 里找「真实集号 == [episode]」的下标。
///
/// 找不到返回 null（调用方应保持原样，不要瞎猜）。
int? indexOfEpisode(List<String> names, int episode) {
  if (episode <= 0 || names.isEmpty) return null;
  for (int i = 0; i < names.length; i++) {
    final EpisodeInfo info = normalizeEpisodeInfo(names[i]);
    if (info.episode == episode) return i;
  }
  return null;
}

/// 优先按集号对齐；失败时若 [names] 里该位置本身解析不出集号，
/// 则退回到 `episode - 1` 的位置。
///
/// 这个回退是保守的：只要该位置能解析出**不同**的集号，就不动。
int? alignedEpisodeIndex(List<String> names, int episode) {
  final int? exact = indexOfEpisode(names, episode);
  if (exact != null) return exact;
  if (episode <= 0 || episode > names.length) return null;
  final EpisodeInfo info = normalizeEpisodeInfo(names[episode - 1]);
  return info.episode == null ? episode - 1 : null;
}
