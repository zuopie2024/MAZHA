/// 剧集标题的季 / 集归一化（移植自 MisaTV `lib/services/matching/episode_normalizer.dart`）。
///
/// 为什么需要它：站源给的集名五花八门——`[4K] 庆余年.S02E05`、`第05集 决战`、
/// `EP05-06连播`、`2024-05-10期`、`SP01`、`更新至12集`。此前详情页用「第 i 条 ↔
/// 第 i 集」硬映射，只要站源从第 11 集起排、或集名带 `S02E05`、或是综艺日期集，
/// 剧照与集号就会错位。这里把集名解析成结构化信息，让映射按「真实集号」而不是
/// 「列表下标」进行，解析不出来时才退回下标。
///
/// 与上游的差异：上游依赖 `text_key.dart` 的 `normalizeWidth` / `parseChineseNumber`，
/// 本文件自带这两段最小实现，保持零依赖（纯 Dart，无 IO、无 Flutter）。
library;

/// 归一化后的集数信息。
class EpisodeInfo {
  const EpisodeInfo({
    required this.raw,
    this.season,
    this.episode,
    this.episodeEnd,
    this.dateOrdinal,
    this.isSpecial = false,
    this.cleanTitle = '',
  });

  final String raw;
  final int? season;
  final int? episode;
  final int? episodeEnd;

  /// 综艺日期集：`20240510`。
  final String? dateOrdinal;
  final bool isSpecial;

  /// 去掉发布标签与季 / 集标记后的标题。
  final String cleanTitle;

  /// 集号：优先正片集号，其次日期集的日序号（仅用于排序，不参与与 TMDB 的集号匹配）。
  int? get ordinal => episode;
}

final RegExp _special = RegExp(
  r'(?:^|[^\p{L}\p{N}])(?:SP|OVA|OAD|特别篇|番外篇?|彩蛋|花絮|前传)',
  caseSensitive: false,
  unicode: true,
);

final RegExp _specialNumber = RegExp(
  r'(?:SP|OVA|OAD|特别篇|番外篇?)\s*0*(\d{1,3})',
  caseSensitive: false,
);

final RegExp _seasonCode = RegExp(
  r'\bS(?:EASON)?\s*0*(\d{1,2})(?=[Ee\D]|$)',
  caseSensitive: false,
);

final RegExp _seasonCn = RegExp(
  r'第\s*([0-9零〇一二三四五六七八九十百两兩]+)\s*[季部]',
  unicode: true,
);

final RegExp _dateSeparated = RegExp(
  r'(?:^|\D)((?:19|20)\d{2})[-.年/](1[0-2]|0?[1-9])[-.月/]([12]\d|3[01]|0?[1-9])[日号期\s]?',
  unicode: true,
);

final RegExp _dateCompact = RegExp(
  r'(?:^|\D)((?:19|20)\d{2})(0[1-9]|1[0-2])(0[1-9]|[12]\d|3[01])(?=\D|$)',
  unicode: true,
);

final RegExp _episodeCode = RegExp(
  r'\b(?:S\s*\d{1,2}\s*)?E(?:P)?\s*0*(\d{1,4})'
  r'(?:\s*[-~+到至]\s*(?:E(?:P)?)?\s*0*(\d{1,4}))?(?=$|[^0-9])',
  caseSensitive: false,
);

final RegExp _episodeCross = RegExp(
  r'(?:^|[^\p{L}\p{N}])0*(\d{1,2})\s*[xX]\s*0*(\d{1,4})(?=$|[^\p{L}\p{N}])',
  unicode: true,
);

final RegExp _episodeCn = RegExp(
  r'第\s*([0-9零〇一二三四五六七八九十百两兩]+)\s*'
  r'(?:[-~+到至连播]\s*(?:第)?\s*'
  r'([0-9零〇一二三四五六七八九十百两兩]+)\s*)?'
  r'[集话話期回]'
  r'(?:\s*[-~+到至连播]\s*(?:第)?\s*'
  r'([0-9零〇一二三四五六七八九十百两兩]+)\s*[集话話期回]?)?',
  unicode: true,
);

final RegExp _episodeUpdate = RegExp(
  r'(?:更新至|更新到|已更新至|至)\s*0*(\d{1,4})\s*[集话話期]?',
  unicode: true,
);

final RegExp _episodeRange = RegExp(
  r'(?:^|[^\p{L}\p{N}])0*(\d{1,4})\s*[-~+到至连播]\s*0*(\d{1,4})'
  r'\s*(?:集|话|期)?(?=$|[^\p{L}\p{N}])',
  unicode: true,
);

final RegExp _episodeStandalone = RegExp(
  r'(?:^|[^\p{L}\p{N}])0*(\d{1,4})\s*(?:集|话|期)?(?=$|[^\p{L}\p{N}])',
  unicode: true,
);

final List<RegExp> _noiseTags = <RegExp>[
  RegExp(r'\[[^\]]*\]'),
  RegExp(r'\([^)]*\)'),
  RegExp(r'【[^】]*】'),
  RegExp(r'（[^）]*）'),
];

final List<RegExp> _noiseWords = <RegExp>[
  RegExp(
    r'\b(?:2160p|1440p|1080p|1080i|720p|576p|480p|4k|8k|uhd|fhd|hd|sd)\b',
    caseSensitive: false,
  ),
  RegExp(
    r'\b(?:hdr10\+?|hdr|hlg|dolby[\s._-]*(?:vision)?|dovi|dv)\b',
    caseSensitive: false,
  ),
  RegExp(
    r'(?:4k|1080p|720p|超清|高清|标清|蓝光|原画|杜比视界|杜比音效)',
    caseSensitive: false,
  ),
  RegExp(
    r'\b(?:x264|h264|x265|h265|hevc|avc|av1|vc-1|vp9|10bit|8bit)\b',
    caseSensitive: false,
  ),
  RegExp(
    r'\b(?:dts(?:-hd)?|truehd|atmos|aac(?:\d\.\d)?|flac|ac3|ddp\+?|dd|mp3)\b',
    caseSensitive: false,
  ),
  RegExp(
    r'\b(?:web-?dl|web-?rip|bluray|blu-?ray|remux|bdrip|dvdrip|hdtv|tvrip|dvd)\b',
    caseSensitive: false,
  ),
  RegExp(
    r'(?:中英双字|中文字幕|国粤双语|双语字幕|官方双语|内嵌字幕|简繁中字|纯净版|抢先版|修复版|无删减版?|未删减版?|加长版|导演剪辑版|典藏版|重制版|正片|电影版|完结|全集|连播)',
    caseSensitive: false,
  ),
  RegExp(
    r'\.(?:mkv|mp4|ts|m2ts|avi|rmvb|flv|mov|wmv|webm)$',
    caseSensitive: false,
  ),
];

/// 每个汉字数字对应的值。
///
/// 注意不能改回「在 `零〇一二三四五六七八九` 里取下标」：`零` 和 `〇` 占了两个位置，
/// 下标会整体错位一位（`十二` 会被算成 13）。
const Map<String, int> _cnDigitValues = <String, int>{
  '零': 0,
  '〇': 0,
  '一': 1,
  '二': 2,
  '两': 2,
  '兩': 2,
  '三': 3,
  '四': 4,
  '五': 5,
  '六': 6,
  '七': 7,
  '八': 8,
  '九': 9,
};

const String _cnUnits = '十百千';

/// 中文数字 → int（`十二` → 12、`一百零五` → 105）。解析失败返回 null。
int? parseChineseNumber(String raw) {
  final String text = raw.trim();
  if (text.isEmpty) {
    return null;
  }
  final int? direct = int.tryParse(text);
  if (direct != null) {
    return direct;
  }
  int total = 0;
  int section = 0;
  int? digit;
  for (final int rune in text.runes) {
    final String ch = String.fromCharCode(rune);
    final int? digitValue = _cnDigitValues[ch];
    if (digitValue != null) {
      digit = digitValue;
      continue;
    }
    final int unitIndex = _cnUnits.indexOf(ch);
    if (unitIndex >= 0) {
      const List<int> unitValue = <int>[10, 100, 1000];
      final int unit = unitValue[unitIndex];
      section += (digit ?? 1) * unit;
      digit = null;
      continue;
    }
    return null;
  }
  if (digit != null) {
    section += digit;
  }
  total += section;
  return total == 0 ? null : total;
}

/// 全角 → 半角，并把各种空白折叠成单空格。
String normalizeWidth(String raw) {
  final StringBuffer buffer = StringBuffer();
  for (final int rune in raw.runes) {
    if (rune >= 0xFF01 && rune <= 0xFF5E) {
      buffer.writeCharCode(rune - 0xFEE0);
    } else if (rune == 0x3000) {
      buffer.write(' ');
    } else {
      buffer.writeCharCode(rune);
    }
  }
  return buffer.toString().replaceAll(RegExp(r'\s+'), ' ');
}

/// 把原始剧集标题解析成结构化信息。
EpisodeInfo normalizeEpisodeInfo(String raw) {
  final String text = normalizeWidth(raw).trim();
  if (text.isEmpty) {
    return const EpisodeInfo(raw: '');
  }
  int? season;
  int? episode;
  int? episodeEnd;
  String? dateOrdinal;
  bool isSpecial = false;

  if (_special.hasMatch(text)) {
    isSpecial = true;
    final RegExpMatch? sp = _specialNumber.firstMatch(text);
    if (sp != null) {
      episode = int.tryParse(sp.group(1)!);
    }
  }

  final RegExpMatch? seasonCode = _seasonCode.firstMatch(text);
  if (seasonCode != null) {
    season = int.tryParse(seasonCode.group(1)!);
  } else {
    final RegExpMatch? seasonCn = _seasonCn.firstMatch(text);
    if (seasonCn != null) {
      season = parseChineseNumber(seasonCn.group(1)!);
    }
  }

  final RegExpMatch? separated = _dateSeparated.firstMatch(text);
  if (separated != null) {
    final String month = separated.group(2)!.padLeft(2, '0');
    final String day = separated.group(3)!.padLeft(2, '0');
    dateOrdinal = '${separated.group(1)}$month$day';
  } else {
    final RegExpMatch? compact = _dateCompact.firstMatch(text);
    if (compact != null) {
      dateOrdinal =
          '${compact.group(1)}${compact.group(2)}${compact.group(3)}';
    }
  }

  if (episode == null) {
    final RegExpMatch? code = _episodeCode.firstMatch(text);
    if (code != null) {
      episode = int.tryParse(code.group(1)!);
      if (code.group(2) != null) {
        episodeEnd = int.tryParse(code.group(2)!);
      }
    }
  }
  if (episode == null) {
    final RegExpMatch? cross = _episodeCross.firstMatch(text);
    if (cross != null) {
      season = int.tryParse(cross.group(1)!);
      episode = int.tryParse(cross.group(2)!);
    }
  }
  if (episode == null) {
    final RegExpMatch? cn = _episodeCn.firstMatch(text);
    if (cn != null) {
      episode = parseChineseNumber(cn.group(1)!);
      final String? end = cn.group(2) ?? cn.group(3);
      if (end != null) {
        episodeEnd = parseChineseNumber(end);
      }
    }
  }
  if (episode == null) {
    final RegExpMatch? update = _episodeUpdate.firstMatch(text);
    if (update != null) {
      episode = int.tryParse(update.group(1)!);
    }
  }
  // 日期集（综艺）本身已能标识集数，不再把日期里的数字当集号。
  if (episode == null && dateOrdinal == null) {
    final RegExpMatch? range = _episodeRange.firstMatch(text);
    if (range != null) {
      episode = int.tryParse(range.group(1)!);
      episodeEnd = int.tryParse(range.group(2)!);
    }
  }
  if (episode == null && dateOrdinal == null) {
    final RegExpMatch? standalone = _episodeStandalone.firstMatch(text);
    if (standalone != null) {
      final int? value = int.tryParse(standalone.group(1)!);
      final bool marked = RegExp(r'[集话期]').hasMatch(standalone.group(0)!);
      // 未标注「集 / 话 / 期」的四位数按年份处理，避免 2024 被当成第 2024 集。
      if (value != null && (marked || value < 1900 || value > 2099)) {
        episode = value;
      }
    }
  }

  String clean = text;
  for (final RegExp pattern in _noiseTags) {
    clean = clean.replaceAll(pattern, ' ');
  }
  for (final RegExp pattern in _noiseWords) {
    clean = clean.replaceAll(pattern, ' ');
  }
  clean = clean
      .replaceAll(
        RegExp(r'\bS\d{1,2}\s*E(?:P)?\d{1,4}\b', caseSensitive: false),
        ' ',
      )
      .replaceAll(
        RegExp(r'\bS(?:EASON)?\s*\d{1,2}(?![0-9A-Za-z])', caseSensitive: false),
        ' ',
      )
      .replaceAll(RegExp(r'第\s*[0-9零〇一二三四五六七八九十百两兩]+\s*[季部]'), ' ')
      .replaceAll(
        RegExp(
          r'\bE(?:P)?\s*\d{1,4}(?:\s*[-~+到至]\s*(?:E(?:P)?)?\s*\d{1,4})?\b',
          caseSensitive: false,
        ),
        ' ',
      )
      .replaceAll(RegExp(r'第\s*[0-9]+\s*[集话期回]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  return EpisodeInfo(
    raw: raw,
    season: season,
    episode: episode,
    episodeEnd: episodeEnd,
    dateOrdinal: dateOrdinal,
    isSpecial: isSpecial,
    cleanTitle: clean,
  );
}
