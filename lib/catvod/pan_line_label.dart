import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/catvod/pan_provider.dart';

/// 网盘线路在 UI 上的两件「只做描述、不做判断」的活（C-B1）：
///
/// 1. **线路徽标**：一条线路到底是哪个网盘，由 [EpisodeGroup.pan]（scheme → 分享 host → 线路名）
///    判定；这里只把它翻成用户可以看的中文，**不新增判定规则**，也不猜。
/// 2. **简介剥离**：不少网盘站的 `vod_content` 里直接塞着分享链接
///    （`https://pan.quark.cn/s/xxxx`），照原样显示会把「简介」变成一串地址。
///    这里把**已识别的网盘分享链接**整段摘掉，其余文本一字不动。
///
/// 两条都只吃已解析的数据；识别不出来的网盘一律返回空串，由调用方按「不提」处理。

/// 线路的网盘徽标；直链线路或识别不出时返回空串。
///
/// 例：`夸克网盘` / `百度网盘` / `UC网盘` / `阿里云盘`。
String panLineBadge(EpisodeGroup group) {
  final PanDetection pan = group.pan;
  return pan.known ? pan.providerLabel : '';
}

/// 线路名 + 徽标，用于选集抽屉标题这类"一句话说清这是哪条线"的位置。
///
/// 识别不出网盘时只回线路名本身，不加任何后缀。
String panLineTitle(EpisodeGroup group) {
  final String label = group.label.trim().isEmpty ? group.flag : group.label;
  final String badge = panLineBadge(group);
  return badge.isEmpty ? label : '$label · $badge';
}

/// 从 `vod_content` 这类文本里摘掉网盘分享链接。
///
/// 只有**能按 [panProviderFromShareUrl] 认出网盘**的 http(s) 链接才会被移除；
/// 普通网址（官网、豆瓣页等）原样保留——把它们也删掉就是在改站源内容。
/// 摘完会压缩多余空格与空白行，但不会改写词句。
String stripPanShareLinks(String text) {
  if (text.isEmpty) {
    return text;
  }
  final RegExp urlPattern = RegExp(r'https?://[^\s，。；、）)】\]"]+');
  final StringBuffer out = StringBuffer();
  int cursor = 0;
  bool removed = false;
  for (final RegExpMatch m in urlPattern.allMatches(text)) {
    final String raw = m.group(0) ?? '';
    if (panProviderFromShareUrl(raw) == PanProvider.unknown) {
      continue;
    }
    out.write(text.substring(cursor, m.start));
    cursor = m.end;
    removed = true;
  }
  if (!removed) {
    return text;
  }
  out.write(text.substring(cursor));
  return out
      .toString()
      .replaceAll(RegExp(r'[ \t\u00A0\u3000]+'), ' ')
      .replaceAll(RegExp(r'\s*\n\s*'), '\n')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n')
      .trim();
}
