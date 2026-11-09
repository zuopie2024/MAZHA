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

  /// 站点返回的选集顺序可能是「最新在前」（如 185、184、…、1）。
  ///
  /// 这里把它归一化成**播放顺序**（1、2、…、185）：
  /// - 方向只用首尾剧集名**开头的序号**判断一次，不参与边界判定；
  /// - 边界仍然只看归一化后的列表位置（第一项没有上一集，最后一项没有下一集）；
  /// - 名字不带序号（特别篇 / 花絮）时保持站点原顺序，不猜。
  static List<Episode> playOrder(List<EpisodeGroup> groups, String flag) {
    final List<Episode> episodes = episodesOf(groups, flag);
    if (episodes.length < 2) {
      return episodes;
    }
    final int? first = _leadingNumber(episodes.first.name);
    final int? last = _leadingNumber(episodes.last.name);
    if (first == null || last == null || first <= last) {
      return episodes;
    }
    return List<Episode>.of(episodes.reversed);
  }

  static final RegExp _leadingNumberPattern = RegExp(r'^\s*(\d+)');

  static int? _leadingNumber(String name) {
    final Match? match = _leadingNumberPattern.firstMatch(name);
    return match == null ? null : int.tryParse(match.group(1)!);
  }

  /// 当前集在**播放顺序**里的下标；找不到（或线路不存在）返回 -1。
  static int indexOf(
    List<EpisodeGroup> groups,
    String flag,
    String episodeId,
  ) {
    final List<Episode> episodes = playOrder(groups, flag);
    return episodes.indexWhere((Episode episode) => episode.url == episodeId);
  }

  /// 上一集：播放顺序里的第一集或定位失败时返回 null（不越界、不跨线路）。
  static Episode? previousEpisode(
    List<EpisodeGroup> groups,
    String flag,
    String episodeId,
  ) {
    final List<Episode> episodes = playOrder(groups, flag);
    final int index = episodes.indexWhere(
      (Episode episode) => episode.url == episodeId,
    );
    if (index <= 0) {
      return null;
    }
    return episodes[index - 1];
  }

  /// 下一集：播放顺序里的最后一集或定位失败时返回 null。
  ///
  /// 定位失败返回 null 而不是退回第一/最后一集——列表里没有当前集时，
  /// 任何“下一集”都是猜的。
  static Episode? nextEpisode(
    List<EpisodeGroup> groups,
    String flag,
    String episodeId,
  ) {
    final List<Episode> episodes = playOrder(groups, flag);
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
