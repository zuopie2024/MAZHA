import 'package:m3_catvod/catvod/catvod_models.dart';

/// 播放结束后的行为（单集循环 / 自动下一集 / 停在结束态）。
enum PlayerEndBehavior {
  /// 单集循环：当前集从头再来。
  replayCurrent,

  /// 自动下一集：按当前线路的真实选集顺序前进。
  playNext,

  /// 两者都不生效：停在结束态，等用户点重播或自己退出。
  stayAtEnd,
}

/// 选集导航与结束行为的**纯逻辑**。
///
/// 这里不碰播放器、不碰网络、不拼 URL：
/// - 上一集/下一集只在 `Vod.episodeGroups` 的当前线路里按 `episodeId` 定位；
/// - 边界（第一集 / 最后一集）返回 null，由调用方决定显示「已是第一集」；
/// - 结束行为按「单集循环 > 自动下一集 > 停在结束态」的优先级裁决。
class PlaybackSequencer {
  const PlaybackSequencer._();

  /// 结束态行为裁决。**循环优先于自动下一集**，两者都关就停在结束态。
  static PlayerEndBehavior resolveEnd({
    required bool loopCurrent,
    required bool autoNext,
    required bool hasNext,
  }) {
    if (loopCurrent) {
      return PlayerEndBehavior.replayCurrent;
    }
    if (autoNext && hasNext) {
      return PlayerEndBehavior.playNext;
    }
    return PlayerEndBehavior.stayAtEnd;
  }

  /// 当前线路的真实选集（线路不存在时返回空表，不跨线路兜底）。
  static List<Episode> episodesOf(List<EpisodeGroup> groups, String flag) {
    for (final EpisodeGroup group in groups) {
      if (group.flag == flag) {
        return group.episodes;
      }
    }
    return const <Episode>[];
  }

  /// 当前集在真实选集里的下标；找不到（或线路不存在）返回 -1。
  static int indexOf(
    List<EpisodeGroup> groups,
    String flag,
    String episodeId,
  ) {
    final List<Episode> episodes = episodesOf(groups, flag);
    return episodes.indexWhere((Episode episode) => episode.url == episodeId);
  }

  /// 上一集：第一集或定位失败时返回 null（不越界、不跨线路）。
  static Episode? previousEpisode(
    List<EpisodeGroup> groups,
    String flag,
    String episodeId,
  ) {
    final List<Episode> episodes = episodesOf(groups, flag);
    final int index = episodes.indexWhere(
      (Episode episode) => episode.url == episodeId,
    );
    if (index <= 0) {
      return null;
    }
    return episodes[index - 1];
  }

  /// 下一集：最后一集或定位失败时返回 null。
  static Episode? nextEpisode(
    List<EpisodeGroup> groups,
    String flag,
    String episodeId,
  ) {
    final List<Episode> episodes = episodesOf(groups, flag);
    final int index = episodes.indexWhere(
      (Episode episode) => episode.url == episodeId,
    );
    if (index < 0 || index + 1 >= episodes.length) {
      return null;
    }
    return episodes[index + 1];
  }

  static bool hasPrevious(
    List<EpisodeGroup> groups,
    String flag,
    String episodeId,
  ) =>
      previousEpisode(groups, flag, episodeId) != null;

  static bool hasNext(
    List<EpisodeGroup> groups,
    String flag,
    String episodeId,
  ) =>
      nextEpisode(groups, flag, episodeId) != null;
}
