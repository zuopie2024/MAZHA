import 'package:m3_catvod/catvod/catvod_models.dart';

/// 从集名里认出「第几集」的数字；认不出就返回 null。
///
/// 只认几种**明确**写法，按可信度从高到低：
/// 1. `第12集` / `第 3 话` / `第8期`
/// 2. 文件名形式的结尾序号：`[1.3GB] 08.mkv` / `12.mp4` / `E05.mkv`
/// 3. 开头的 `EP07` / `E5` / `12`
/// 4. 整串只有一个数字（`1080P` 这种两个数字的不会被误当集号）
///
/// 真机踩过的坑：`[1.3GB] 08.mkv` 这种集名如果直接取「第一个数字串」会得到 `1`，
/// 于是 8 集全被当成第 1 集，排序反而更乱。所以文件大小/清晰度里的数字必须先被排除。
int? episodeNumberFromName(String raw) {
  final String name = raw.trim();
  if (name.isEmpty) return null;

  final RegExpMatch? byJi = RegExp(r'第\s*(\d+)\s*[集话期]').firstMatch(name);
  if (byJi != null) return int.tryParse(byJi.group(1)!);

  // `xxx 08.mkv` / `08.mp4`：扩展名紧挨着的那个数字才是集号。
  final RegExpMatch? byExt =
      RegExp(r'(\d+)\s*\.[A-Za-z0-9]{2,4}$').firstMatch(name);
  if (byExt != null) return int.tryParse(byExt.group(1)!);

  final RegExpMatch? byPrefix =
      RegExp(r'^(?:EP?|E)\s*(\d+)\b', caseSensitive: false).firstMatch(name);
  if (byPrefix != null) return int.tryParse(byPrefix.group(1)!);

  final RegExpMatch? byBare =
      RegExp(r'^(\d+)\s*[集话期]?$').firstMatch(name);
  if (byBare != null) return int.tryParse(byBare.group(1)!);

  final List<RegExpMatch> runs = RegExp(r'\d+').allMatches(name).toList();
  if (runs.length == 1) {
    final RegExpMatch only = runs.first;
    final bool looksLikeResolution =
        only.end < name.length && RegExp('[PpIiKk]').hasMatch(name[only.end]);
    if (!looksLikeResolution) return int.tryParse(only.group(0)!);
  }
  return null;
}

/// 按集名里的集号升序整理选集（站源顺序不可信时用）。
///
/// 为什么需要：站源把 `vod_play_url` 拼出来时常常遍历一个无序容器，
/// 于是选集顺序会变成 `第1集 / 第7集 / 第6集 / 第5集 / 第1集 / 第4集...` 这种样子
/// （真机样本：玩偶哥哥《魔法骑士雷阿斯2026》，站源 8 集，详情页与「全部集数」抽屉都按
/// 这个乱序展示，用户看到的第一张卡是第 7 集）。
///
/// 口径（宁可不动，也不乱动）：
/// - **所有**集名都能认出集号时，才按集号升序排；集号相同保持站源先后（稳定）。
/// - 只要有一个集名认不出（`预告`、`花絮`、`正片`、`S01E05`），就原样返回站源顺序。
///   这条是硬约束：混合内容一旦重排，特别篇/花絮会被挤到中间，比乱序更糟。
List<Episode> orderEpisodesByNumber(List<Episode> episodes) {
  if (episodes.length < 2) return episodes;

  final List<int> numbers = <int>[];
  for (final Episode episode in episodes) {
    final int? value = episodeNumberFromName(episode.name);
    if (value == null) return episodes;
    numbers.add(value);
  }

  final List<int> order = List<int>.generate(episodes.length, (int i) => i);
  order.sort((int a, int b) {
    final int byNumber = numbers[a].compareTo(numbers[b]);
    // 集号相同（站源给了两条同名集）时保持站源顺序，避免每次重建都换位。
    return byNumber != 0 ? byNumber : a.compareTo(b);
  });

  bool alreadyOrdered = true;
  for (int i = 0; i < order.length; i++) {
    if (order[i] != i) {
      alreadyOrdered = false;
      break;
    }
  }
  if (alreadyOrdered) return episodes;

  return <Episode>[for (final int index in order) episodes[index]];
}
