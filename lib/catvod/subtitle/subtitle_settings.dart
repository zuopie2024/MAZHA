/// 字幕偏好：开关、语言优先级、字号、整体延迟。
///
/// 只放纯数据与纯函数（可单测），持久化交给 provider；
/// 语言标签沿用 [SubtitleService] 归一化后的「简中/繁中/中文/英文」。
library;

/// 用户偏好的字幕语言。
enum SubtitleLanguagePreference {
  auto('自动（优先中文）'),
  simplified('简体中文'),
  traditional('繁体中文'),
  english('英文');

  const SubtitleLanguagePreference(this.label);

  final String label;

  /// 偏好对某个归一化语言标签的接受度：数字越小越优先，`null` 表示不接受。
  int? rankOf(String offerLabel) {
    final bool simplified = offerLabel == '简中';
    final bool traditional = offerLabel == '繁中';
    final bool chinese = offerLabel == '中文' || simplified || traditional;
    final bool english = offerLabel == '英文';
    return switch (this) {
      SubtitleLanguagePreference.simplified =>
        simplified ? 0 : (chinese ? 2 : (english ? 5 : null)),
      SubtitleLanguagePreference.traditional =>
        traditional ? 0 : (chinese ? 2 : (english ? 5 : null)),
      SubtitleLanguagePreference.english => english ? 0 : (chinese ? 3 : null),
      SubtitleLanguagePreference.auto =>
        simplified
            ? 0
            : traditional
            ? 1
            : (chinese ? 2 : (english ? 3 : 4)),
    };
  }
}

/// 字号倍率允许区间（超过会把画面挡满，低于 0.7 在电视上看不清）。
const double kSubtitleMinFontScale = 0.7;
const double kSubtitleMaxFontScale = 1.8;

/// 延迟允许区间（±30 秒，够修常见的音画不同步）。
const int kSubtitleMaxDelayMs = 30000;

class SubtitleSettings {
  const SubtitleSettings({
    this.enabled = false,
    this.language = SubtitleLanguagePreference.auto,
    this.fontScale = 1,
    this.delayMs = 0,
    this.query = '',
  });

  /// 默认关闭：字幕要联网取，不能替用户做主。
  final bool enabled;

  final SubtitleLanguagePreference language;
  final double fontScale;

  /// 字幕整体延迟：正数表示字幕延后出现（毫秒）。
  final int delayMs;

  /// 手动指定检索词（留空 = 用作品名/原始片名）。
  ///
  /// 中文作品名在字幕站常常 0 命中，用户能自己填英文名是最后的兜底手段，
  /// 比在代码里猜译名靠谱。
  final String query;

  SubtitleSettings copyWith({
    bool? enabled,
    SubtitleLanguagePreference? language,
    double? fontScale,
    int? delayMs,
    String? query,
  }) => SubtitleSettings(
    enabled: enabled ?? this.enabled,
    language: language ?? this.language,
    fontScale: clampSubtitleFontScale(fontScale ?? this.fontScale),
    delayMs: clampSubtitleDelay(delayMs ?? this.delayMs),
    query: (query ?? this.query).trim(),
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'enabled': enabled,
    'language': language.name,
    'fontScale': fontScale,
    'delayMs': delayMs,
    'query': query,
  };

  factory SubtitleSettings.fromJson(Map<String, Object?> json) =>
      SubtitleSettings(
        enabled: json['enabled'] as bool? ?? false,
        language: _languageOf(json['language'] as String?),
        fontScale: clampSubtitleFontScale(
          (json['fontScale'] as num?)?.toDouble() ?? 1,
        ),
        delayMs: clampSubtitleDelay((json['delayMs'] as num?)?.toInt() ?? 0),
        query: (json['query'] as String?)?.trim() ?? '',
      );

  /// 老版本/损坏 JSON 兜底：只认字符串里的键，不整段崩掉。
  factory SubtitleSettings.fromRaw(String raw) {
    if (raw.isEmpty) {
      return const SubtitleSettings();
    }
    return SubtitleSettings(
      enabled: raw.contains('"enabled":true'),
      language: _languageOf(
        RegExp(r'"language":"([a-zA-Z]+)"').firstMatch(raw)?.group(1),
      ),
      fontScale: clampSubtitleFontScale(
        double.tryParse(
              RegExp(r'"fontScale":([0-9.]+)').firstMatch(raw)?.group(1) ?? '',
            ) ??
            1,
      ),
      delayMs: clampSubtitleDelay(
        int.tryParse(
              RegExp(r'"delayMs":(-?\d+)').firstMatch(raw)?.group(1) ?? '',
            ) ??
            0,
      ),
    );
  }

  static SubtitleLanguagePreference _languageOf(String? name) {
    for (final SubtitleLanguagePreference v
        in SubtitleLanguagePreference.values) {
      if (v.name == name) {
        return v;
      }
    }
    return SubtitleLanguagePreference.auto;
  }
}

double clampSubtitleFontScale(double value) {
  if (value.isNaN || value.isInfinite) {
    return 1;
  }
  return value.clamp(kSubtitleMinFontScale, kSubtitleMaxFontScale).toDouble();
}

int clampSubtitleDelay(int value) =>
    value.clamp(-kSubtitleMaxDelayMs, kSubtitleMaxDelayMs);

/// 从候选里挑一条最合适的：先按偏好接受度，其次下载量（同语言优先热门）。
///
/// 返回 `null` 表示这条都不满足偏好 —— 宁可不显示，也不塞错语言。
T? pickPreferredOffer<T>(
  List<T> offers, {
  required String Function(T) labelOf,
  required int Function(T) downloadsOf,
  required SubtitleLanguagePreference preference,
}) {
  T? best;
  int bestRank = 1 << 30;
  for (final T offer in offers) {
    final int? rank = preference.rankOf(labelOf(offer));
    if (rank == null) {
      continue;
    }
    if (rank < bestRank ||
        (rank == bestRank && downloadsOf(offer) > downloadsOf(best as T))) {
      best = offer;
      bestRank = rank;
    }
  }
  return best;
}

/// 把作品名收成字幕站能用的检索词。
///
/// 站源标题常见「《指环王力量之戒》」「xxx 第三季」「[4K] yyy」这类装饰，
/// SubtitleCat 只按拉丁片名索引，带书名号或季标记会直接 0 命中。
/// 这里只做**去装饰**，不改字、不做翻译：翻不出英文名是数据缺失，不是可猜的。
String subtitleSearchKeyword(String vodName) {
  String text = vodName.trim();
  if (text.isEmpty) {
    return '';
  }
  // 书名号 / 引号 / 方括号一律去掉（成对或单个都清）。
  text = text.replaceAll(RegExp(r'[《》〈〉「」『』【】\[\]()（）]'), ' ');
  // 去掉体积/清晰度这类标签段：[4K]、1080p、HDR。
  text = text.replaceAll(
    RegExp(
      r'\b(4K|8K|1080P?|720P?|2160P?|HDR10\+?|HDR|DV|SDR)\b',
      caseSensitive: false,
    ),
    ' ',
  );
  // 去掉「第X季 / 第X部 / Season X / S0X」尾缀。
  text = text.replaceAll(RegExp(r'第\s*[0-9一二三四五六七八九十]+\s*[季部篇]'), ' ');
  text = text.replaceAll(
    RegExp(r'\bSeason\s*\d+\b', caseSensitive: false),
    ' ',
  );
  text = text.replaceAll(RegExp(r'\bS\d{1,2}\b'), ' ');
  // 合并空白。
  text = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  return text;
}

/// 依次尝试的检索词：**原始片名优先**（SubtitleCat 只索引拉丁名），再退回中文名。
///
/// 去重后保序；空串不算候选。逐条试是刻意的：中文名 0 命中不代表原始名 0 命中。
List<String> subtitleSearchCandidates(
  String vodName, {
  String originalTitle = '',
  String query = '',
}) {
  final List<String> out = <String>[];
  void push(String raw) {
    final String value = subtitleSearchKeyword(raw);
    if (value.isEmpty || out.contains(value)) {
      return;
    }
    out.add(value);
  }

  if (query.isNotEmpty) {
    push(query);
  }
  push(originalTitle);
  push(vodName);
  return out;
}
