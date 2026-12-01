// 移植自 MisaTV lib/services/player/auto_line_switch.dart（GPL-3.0，与本项目同协议）。
// 原始 72 行，逐条对齐；差异只有一处：上游直接吃 `Episode` 对象，
// 这里改为吃集名列表，避免把播放层的数据模型反向耦合进这个纯函数文件。
import 'package:m3_catvod/catvod/episode_normalizer.dart';

/// 集名归一：`第16集` / `【16】` / `S01E16` 都归成 `n16`。
///
/// 日期型综艺集名（`2024-01-01期`）保留完整文本，不能把年份当成集号。
String episodeSignature(String raw) {
  final String text = raw.trim().toLowerCase();
  if (text.isEmpty) {
    return '';
  }
  if (RegExp(r'\d{4}[-/.年]\d{1,2}[-/.月]\d{1,2}').hasMatch(text)) {
    return text.replaceAll(
      RegExp(r'[\s\-_:：·,，。!！?？【】\[\]()（）/\.年月日号]'),
      '',
    );
  }
  final RegExpMatch? se = RegExp(r's\d+e(\d+)').firstMatch(text);
  if (se != null) {
    final int? n = int.tryParse(se.group(1)!);
    if (n != null) {
      return 'n$n';
    }
  }
  final RegExpMatch? cn = RegExp(r'第\s*(\d{1,4})\s*[集期话]').firstMatch(text);
  if (cn != null) {
    final int? n = int.tryParse(cn.group(1)!);
    if (n != null) {
      return 'n$n';
    }
  }
  final RegExpMatch? suffix = RegExp(r'(\d{1,4})\s*[集期话]').firstMatch(text);
  if (suffix != null) {
    final int? n = int.tryParse(suffix.group(1)!);
    if (n != null) {
      return 'n$n';
    }
  }
  final RegExpMatch? bare = RegExp(
    r'^[\s【\[(（]*(\d{1,4})[\s】\])）]*$',
  ).firstMatch(text);
  if (bare != null) {
    final int n = int.tryParse(bare.group(1)!) ?? 0;
    // 1900~2099 是年份，不是集号。
    if (n < 1900 || n > 2099) {
      return 'n$n';
    }
  }
  return text.replaceAll(RegExp(r'[\s\-_:：·,，。!！?？【】\[\]()（）第集话期]'), '');
}

/// 目标集在下一条线路里的下标：先按集名 / 集号匹配，再退回同下标。
///
/// 目标是明确的第 N 集但对方没有这一集时返回 `-1`，避免把第 16 集误播成第 1 集。
int matchEpisodeIndex(
  List<String> episodeNames,
  String targetName,
  int fallback,
) {
  if (episodeNames.isEmpty) {
    return -1;
  }
  final String target = episodeSignature(targetName);
  if (target.isNotEmpty) {
    for (int i = 0; i < episodeNames.length; i++) {
      if (episodeSignature(episodeNames[i]) == target) {
        return i;
      }
    }
    // 目标本身是明确集号，对方却没有 → 不猜。
    if (target.startsWith('n')) {
      return -1;
    }
  }
  if (fallback >= 0 && fallback < episodeNames.length) {
    return fallback;
  }
  return 0;
}

/// 当前线路之后的其它线路（循环一圈，不回头）。
List<String> nextLineCandidates(List<String> flags, String current) {
  if (flags.length <= 1) {
    return const <String>[];
  }
  final int start = flags.indexOf(current);
  if (start < 0) {
    return List<String>.of(flags);
  }
  final List<String> out = <String>[];
  for (int offset = 1; offset < flags.length; offset++) {
    out.add(flags[(start + offset) % flags.length]);
  }
  return out;
}

/// 片名归一：去掉空白、常见标点，以及尾部的 `(2024)` / `【2024】` 年份。
///
/// 跨源同名匹配用；**不去季节/集数后缀**，避免把第二季误配到第一季。
String titleSignature(String raw) {
  final String text = raw.toLowerCase().replaceAll(
    RegExp(r'[（(\[【]\s*(19|20)\d{2}\s*[）)\]】]'),
    '',
  );
  return text.replaceAll(RegExp(r'[\s\-_:：·,，。!！?？]'), '');
}

/// 与 P5a 归一化的兼容层：能解析出集号就用 `n<集号>`，否则退回本文件的文本归一。
///
/// 这样「第16集 / S01E16 / 【16】」三种写法在自动换线时得到同一个签名。
String episodeSignatureViaNormalizer(String raw) {
  final EpisodeInfo info = normalizeEpisodeInfo(raw);
  if (info.episode != null && info.episode! > 0) {
    return 'n${info.episode}';
  }
  return episodeSignature(raw);
}
