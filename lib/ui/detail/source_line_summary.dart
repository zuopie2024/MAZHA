/// 「换源」菜单里每个站源那一行要显示什么。
///
/// 为什么需要它：换源菜单以前只写站源名 + 站源备注，而播放器顶栏写的是**线路名**。
/// 同一个站源可能有多条线路（`自检线路A` / `自检线路B`），用户在菜单里看不到
/// 「这个源有几条线路、现在播的是哪条」，选完才发现集数对不上。
///
/// 这里只做**描述**，不生成任何不存在的线路：
/// - 线路数 = 站源真实解析出的 `episodeGroups` 条数；
/// - 集数 = 各线路真实集数；线路之间不一致时写成区间（`3–5 集`），
///   只有一条线路或全部相同时才写单值（`3 集`）；
/// - 当前线路只在调用方确认「这就是正在播的那条」时才传 `currentFlag`。
library;

import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/catvod/pan_line_label.dart';

/// 拼一行「线路 / 集数 / 当前线路 / 站源备注」。
///
/// 示例：
/// - `1 条线路 · 3 集 · 自检样本`
/// - `2 条线路 · 3–5 集`（两条线路集数不同）
/// - `2 条线路 · 3 集 · 当前线路 自检线路A`
String switchLineSummary({
  required List<EpisodeGroup> groups,
  String currentFlag = '',
  String remarks = '',
}) {
  final List<EpisodeGroup> lines = <EpisodeGroup>[
    for (final EpisodeGroup g in groups)
      if (g.episodes.isNotEmpty) g,
  ];
  final String note = remarks.trim();
  if (lines.isEmpty) {
    // 站源没给线路：只说备注，绝不编「1 条线路」。
    return note;
  }
  final List<String> parts = <String>[
    '${lines.length} 条线路',
    episodesLabel(lines),
  ];
  final String flag = currentFlag.trim();
  if (flag.isNotEmpty) {
    final EpisodeGroup? hit = lines
        .where((EpisodeGroup g) => g.flag.trim() == flag)
        .firstOrNull;
    if (hit != null) {
      // 用站源给的线路名，不自己造词。
      parts.add('当前线路 ${hit.label.trim().isEmpty ? hit.flag : hit.label}');
      // 这条线路若是网盘，把「哪一家」写出来：用户点进去就知道要授权谁，
      // 不用等播放失败才被告知。识别不出就什么都不加。
      final String badge = panLineBadge(hit);
      if (badge.isNotEmpty) {
        parts.add(badge);
      }
    }
  }
  if (note.isNotEmpty) {
    parts.add(note);
  }
  return parts.join(' · ');
}

/// 多条线路的集数怎么写成一句话。
///
/// 以前的写法是「第一条线路的集数」，两条线路 3 集 / 5 集时菜单写「2 条线路 · 3 集」，
/// 用户选第二条发现是 5 集 —— 那一行等于在撒谎。改成区间后仍是**站源真实值**，
/// 只是把「不一致」这件事说出来：`3–5 集`。
String episodesLabel(List<EpisodeGroup> lines) {
  if (lines.isEmpty) {
    return '';
  }
  int min = lines.first.episodes.length;
  int max = min;
  for (final EpisodeGroup g in lines) {
    final int n = g.episodes.length;
    if (n < min) {
      min = n;
    }
    if (n > max) {
      max = n;
    }
  }
  if (min == max) {
    return '$min 集';
  }
  return '$min–$max 集';
}
