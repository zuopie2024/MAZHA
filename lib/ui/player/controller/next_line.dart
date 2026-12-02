/// 「换一条线路」的目标选择：**纯函数**，不碰播放器状态。
///
/// 为什么单独一层：失败卡上的文案一直写着「换一条线路试试」，
/// 但恢复决策器（`RecoveryPlanner`）在预算用尽、解码器错误、用户手动钉住线路
/// 时会返回 `askUser` —— 那一刻界面上只有「重试 / 重新解析」，
/// 用户没有任何入口去换线。这里把「下一条线路是哪条、对应的第几集」算清楚，
/// 播放页只负责把结果套上去。
library;

import 'package:m3_catvod/catvod/catvod_models.dart';

/// 当前线路之外的**下一条**可用线路（按站源给的顺序循环）。
///
/// - 只有一条线路、或除当前线路外没有非空线路时返回 `null`；
/// - 当前 `flag` 不在列表里（例如站源改名）时，从第 1 条开始；
/// - 不合并、不删线路：就是为了让用户能一条条试过去。
EpisodeGroup? nextEpisodeGroup(
  List<EpisodeGroup> groups, {
  required String currentFlag,
}) {
  if (groups.length < 2) {
    return null;
  }
  int index = groups.indexWhere((EpisodeGroup g) => g.flag == currentFlag);
  for (int step = 1; step <= groups.length; step++) {
    final int i = index < 0 ? step - 1 : (index + step) % groups.length;
    final EpisodeGroup candidate = groups[i];
    if (candidate.flag == currentFlag && index >= 0) {
      continue;
    }
    if (candidate.episodes.isNotEmpty) {
      return candidate;
    }
  }
  return null;
}

/// 在 [group] 里找「同一个序号」的集：先按集名精确匹配，
/// 匹配不上就按当前集在当前线路里的下标，越界则退回第 1 集。
///
/// 不做「按 URL 猜」——换线路后 URL 必然不同，拿它匹配只会永远落在第 1 集。
Episode? episodeInGroupAt(
  EpisodeGroup group, {
  required String episodeName,
  int? currentIndex,
}) {
  if (group.episodes.isEmpty) {
    return null;
  }
  final String name = episodeName.trim();
  if (name.isNotEmpty) {
    final int byName = group.episodes.indexWhere(
      (Episode e) => e.name.trim() == name,
    );
    if (byName >= 0) {
      return group.episodes[byName];
    }
  }
  if (currentIndex != null && currentIndex >= 0) {
    if (currentIndex < group.episodes.length) {
      return group.episodes[currentIndex];
    }
  }
  return group.episodes.first;
}
