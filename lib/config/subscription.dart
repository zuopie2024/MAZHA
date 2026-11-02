/// 全局常量与订阅相关的通用工具。
///
/// 这个 App 是**壳**：不内置任何播放源。用户在「订阅源」页自己填地址（TVBox 的
/// JSON 配置，或一个列着若干配置链接的网页），填完立刻解析，解析结果交给
/// CatVodSpider 内核。
library;

const appName = 'M3CatVod';

/// 从网页/文本里抽配置链接（用户在「订阅源」里贴了一整篇帖子时用）。
/// 三引号原始串，避免单双引号混排在字符组里被拆成多个字面量。
final subscriptionLinkPattern = RegExp(
  r'''https?://[^\s"'<>()\[\]（）]+''',
  caseSensitive: false,
);

/// 明显不是配置的地址（图片、备案、统计之类），抽链接时丢掉。
const kSubscriptionLinkBlocklist = <String>[
  'assets.',
  '.png',
  '.jpg',
  '.jpeg',
  '.svg',
  '.webp',
  '.gif',
  'beian.miit.gov.cn',
  'analytics',
];

/// 用户输入的第一行是否像 TVBox 配置（`{` 开头 / 以 .json .txt 结尾 / 带 /tv）。
bool looksLikeConfigUrl(String raw) {
  final text = raw.trim();
  if (text.isEmpty) {
    return false;
  }
  if (text.startsWith('{')) {
    return true;
  }
  if (!text.startsWith('http')) {
    return false;
  }
  final lower = text.toLowerCase();
  return lower.endsWith('.json') ||
      lower.endsWith('.txt') ||
      lower.endsWith('/tv') ||
      lower.contains('tvbox') ||
      lower.contains('/box/');
}
