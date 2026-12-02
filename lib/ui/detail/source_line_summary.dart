/// 「换源」菜单里每个站源那一行要显示什么。
///
/// 为什么需要它：换源菜单以前只写站源名 + 站源备注，而播放器顶栏写的是**线路名**。
/// 同一个站源可能有多条线路（`自检线路A` / `自检线路B`），用户在菜单里看不到
/// 「这个源有几条线路、现在播的是哪条」，选完才发现集数对不上。
///
/// 这里只做**描述**，不生成任何不存在的线路：
/// - 线路数 = 站源真实解析出的 `episodeGroups` 条数；
/// - 集数 = 第一条线路的真实集数（各线路集数可能不同，逐条列会撑爆宽度）；
/// - 当前线路只在调用方确认「这就是正在播的那条」时才传 `currentFlag`。
library;

import 'package:m3_catvod/catvod/catvod_models.dart';

/// 拼一行「线路 / 集数 / 当前线路 / 站源备注」。
///
/// 示例：
/// - `1 条线路 · 3 集 · 自检样本`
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
    '${lines.first.episodes.length} 集',
  ];
  final String flag = currentFlag.trim();
  if (flag.isNotEmpty) {
    final EpisodeGroup? hit = lines
        .where((EpisodeGroup g) => g.flag.trim() == flag)
        .firstOrNull;
    if (hit != null) {
      // 用站源给的线路名，不自己造词。
      parts.add('当前线路 ${hit.label.trim().isEmpty ? hit.flag : hit.label}');
    }
  }
  if (note.isNotEmpty) {
    parts.add(note);
  }
  return parts.join(' · ');
}
