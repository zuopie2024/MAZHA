/// 影视作品名归一：从站源标题里剥出 TMDB 能搜到的**作品本名**。
///
/// 站源的标题常带季号、年份、清晰度后缀（「镀金时代 第四季」「深渊之上（2025）」
/// 「The Gilded Age Season 2」），而 TMDB 的条目名是作品名。带季号去查会连搜索都
/// 打不准（真机实测：`镀金时代 第四季` 只拿到一个没有 Logo 的错误条目），所以
/// 查询前先归一。只影响查询，不改界面显示的作品名。
String logoTitleOf(String raw) {
  String title = raw.trim();
  title = title.replaceAll(
    RegExp(r'\s*第\s*[0-9一二三四五六七八九十]+\s*[季部]\s*$'),
    '',
  );
  title = title.replaceAll(RegExp(r'\s*[Ss]eason\s*\d+\s*$'), '');
  title = title.replaceAll(RegExp(r'\s+[Ss]\d+\s*$'), '');
  title = title.replaceAll(RegExp(r'\s*[（(]\s*(?:19|20)\d{2}\s*[)）]\s*$'), '');
  final String trimmed = title.trim();
  return trimmed.isEmpty ? raw.trim() : trimmed;
}
