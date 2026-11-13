import 'package:m3_catvod/catvod/catvod_models.dart';

/// 播放页「线路 ↔ 选集」的纯逻辑（可单测，不依赖 UI）。
///
/// 关键不变量：**集的身份是 `Episode.url`，不是它在列表里的位置**。
/// 切线路后旧线路的下标对新线路没有意义，所有查找都按 id 走，
/// 找不到就返回 `null`，由调用方决定「不高亮 / 不自动续播」。

/// 按真实 `flag` 找线路；找不到返回 null（调用方决定回落策略）。
EpisodeGroup? groupOfFlag(List<EpisodeGroup> groups, String flag) {
  for (final EpisodeGroup group in groups) {
    if (group.flag == flag) {
      return group;
    }
  }
  return null;
}

/// 在当前线路里按 `episode.url` 找下标；找不到返回 -1。
///
/// 返回 -1 时调用方不得把它当索引用（不得 `clamp` 成 0 冒充命中）。
int indexOfEpisode(EpisodeGroup? group, String episodeId) {
  if (group == null || episodeId.isEmpty) {
    return -1;
  }
  final List<Episode> episodes = group.episodes;
  for (int i = 0; i < episodes.length; i++) {
    if (episodes[i].url == episodeId) {
      return i;
    }
  }
  return -1;
}

/// 在当前线路里按 id 取集；找不到返回 null。
Episode? episodeById(EpisodeGroup? group, String episodeId) {
  final int index = indexOfEpisode(group, episodeId);
  return index < 0 ? null : group!.episodes[index];
}

/// 换线路后要播的那一集：优先保留同一个 id（同源续播），
/// 否则回落到该线路自己的第一集；线路为空返回 null。
///
/// 这个函数就是「不得直接把旧索引当新线路索引」的落地实现。
Episode? episodeAfterLineSwitch({
  required List<EpisodeGroup> groups,
  required String fromEpisodeId,
  required String toFlag,
}) {
  final EpisodeGroup? target = groupOfFlag(groups, toFlag);
  if (target == null || target.episodes.isEmpty) {
    return null;
  }
  return episodeById(target, fromEpisodeId) ?? target.episodes.first;
}
