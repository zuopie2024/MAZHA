/// SubtitleCat（subtitlecat.com）字幕源：搜索页 / 详情页的纯 HTML 解析。
///
/// 语义对齐上游 MisaTV `lib/services/subtitle/subtitlecat_provider.dart`（GPL-3.0，与 MAZHA 同协议）：
/// 用正则代替 cheerio，逐字节走同一套判定；本文件**只做解析**，不做网络请求，
/// 便于用离线 HTML 夹具单测（网络层放在调用方注入）。
library;

const String catBase = 'https://www.subtitlecat.com';
const String catProviderId = 'subtitlecat';
const String catProviderName = 'SubtitleCat（免 token）';

/// 搜索页的一行结果。
class CatRow {
  const CatRow({
    required this.url,
    required this.name,
    this.size = '',
    this.downloads = 0,
    this.languages = 0,
  });

  /// 详情页绝对地址。
  final String url;

  /// 片名 / 片源名。
  final String name;
  final String size;
  final int downloads;
  final int languages;
}

/// 详情页里一条「语言 → .srt 直链」。
class CatLangRow {
  const CatLangRow({required this.lang, required this.url});

  final String lang;
  final String url;
}

/// 按语言优先级挑出来的一条可下载直链。
class CatPick {
  const CatPick({required this.lang, required this.url, required this.label});

  final String lang;
  final String url;

  /// 归一化后的语言标签（简体 / 繁体 / 中文 / 英文 / 原样）。
  final String label;
}

final RegExp _anchorRe = RegExp(
  r'''<a\b[^>]*?href\s*=\s*(?:"([^"]*)"|'([^']*)')[^>]*>([\s\S]*?)</a>''',
  caseSensitive: false,
);
final RegExp _rowRe = RegExp(
  r'<tr\b[^>]*>([\s\S]*?)</tr>',
  caseSensitive: false,
);
final RegExp _tdRe = RegExp(
  r'<td\b[^>]*>([\s\S]*?)</td>',
  caseSensitive: false,
);

class _Range {
  const _Range(this.start, this.end, this.html);

  final int start;
  final int end;
  final String html;
}

List<_Range> _rows(String html) => <_Range>[
  for (final RegExpMatch m in _rowRe.allMatches(html))
    _Range(m.start, m.end, m.group(0) ?? ''),
];

String _rowAt(List<_Range> rows, int offset) {
  for (final _Range r in rows) {
    if (offset >= r.start && offset < r.end) {
      return r.html;
    }
  }
  return '';
}

/// 相对链接补全成绝对地址。
String absoluteCatUrl(String href) {
  if (href.startsWith('http')) {
    return href;
  }
  return '$catBase${href.startsWith('/') ? '' : '/'}$href';
}

/// URL 里的文件名（去掉查询参数与 .srt 后缀前的部分）。
String catFileNameFromUrl(String url) {
  final String noQuery = url.split('?').first.split('#').first;
  final int slash = noQuery.lastIndexOf('/');
  return slash >= 0 ? noQuery.substring(slash + 1) : noQuery;
}

String _decodeEntities(String raw) {
  String out = raw
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&apos;', "'");
  out = out.replaceAllMapped(RegExp(r'&#(x?[0-9a-fA-F]+);'), (Match m) {
    final String raw = m.group(1)!;
    final int? code = raw.startsWith('x') || raw.startsWith('X')
        ? int.tryParse(raw.substring(1), radix: 16)
        : int.tryParse(raw);
    return code == null ? m.group(0)! : String.fromCharCode(code);
  });
  return out;
}

String _clean(String html) =>
    _decodeEntities(html.replaceAll(RegExp(r'<[^>]*>'), ' '))
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

/// 解析搜索页：只认指向 `subs/….html` 的锚点，按 URL 去重。
List<CatRow> parseCatSearch(String html) {
  if (html.isEmpty) {
    return const <CatRow>[];
  }
  final List<_Range> rows = _rows(html);
  final List<CatRow> out = <CatRow>[];
  for (final RegExpMatch m in _anchorRe.allMatches(html)) {
    final String href = (m.group(1) ?? m.group(2) ?? '').trim();
    final String name = _clean(m.group(3) ?? '');
    if (href.isEmpty || name.isEmpty || !href.contains('subs/')) {
      continue;
    }
    if (!RegExp(r'\.html?(\?|#|$)', caseSensitive: false).hasMatch(href)) {
      continue;
    }
    final String url = absoluteCatUrl(href);
    if (out.any((CatRow r) => r.url == url)) {
      continue;
    }
    final String rowText = _clean(_rowAt(rows, m.start));
    final RegExpMatch? downloads = RegExp(
      r'Downloads?\s*(\d+)',
      caseSensitive: false,
    ).firstMatch(rowText);
    final RegExpMatch? languages = RegExp(
      r'Languages?\s*(\d+)',
      caseSensitive: false,
    ).firstMatch(rowText);
    final RegExpMatch? size = RegExp(
      r'Size\s*([\d.]+\s*[KMG]B)',
      caseSensitive: false,
    ).firstMatch(rowText);
    out.add(
      CatRow(
        url: url,
        name: name,
        size: size == null ? '' : size.group(1)!,
        downloads: downloads == null
            ? 0
            : int.tryParse(downloads.group(1)!) ?? 0,
        languages: languages == null
            ? 0
            : int.tryParse(languages.group(1)!) ?? 0,
      ),
    );
  }
  return out;
}

/// 解析详情页：只认 `.srt` 直链；语言名取自同行的第一个 `<td>`。
List<CatLangRow> parseCatDetail(String html) {
  if (html.isEmpty) {
    return const <CatLangRow>[];
  }
  final List<_Range> rows = _rows(html);
  final List<CatLangRow> out = <CatLangRow>[];
  for (final RegExpMatch m in _anchorRe.allMatches(html)) {
    final String href = (m.group(1) ?? m.group(2) ?? '').trim();
    if (!RegExp(r'\.srt(\?|$)', caseSensitive: false).hasMatch(href)) {
      continue;
    }
    final String url = absoluteCatUrl(href);
    if (out.any((CatLangRow r) => r.url == url)) {
      continue;
    }
    final RegExpMatch? td = _tdRe.firstMatch(_rowAt(rows, m.start));
    final String lang = _clean(td == null ? '' : td.group(1) ?? '');
    out.add(
      CatLangRow(
        lang: lang.isEmpty
            ? catFileNameFromUrl(url)
                  .replaceFirst(RegExp(r'\.srt$', caseSensitive: false), '')
            : lang,
        url: url,
      ),
    );
  }
  return out;
}

/// 语言优先级：简中 > 繁中 > 其它中文 > 英文 > 第一条。
final List<({RegExp re, String label})>
_langOrder = <({RegExp re, String label})>[
  (
    re: RegExp(r'zh-cn|chinese \(simplified\)|简体|简中', caseSensitive: false),
    label: '简中',
  ),
  (
    re: RegExp(r'zh-tw|chinese \(traditional\)|繁体|繁體|繁中', caseSensitive: false),
    label: '繁中',
  ),
  (re: RegExp(r'-zh([-_.]|$)|chinese|中文', caseSensitive: false), label: '中文'),
  (re: RegExp(r'-en([-_.]|$)|english|英文', caseSensitive: false), label: '英文'),
];

/// 按语言优先级挑一条；都没有就取第一条，并原样标注语言。
CatPick? pickCatDownload(List<CatLangRow> rows) {
  if (rows.isEmpty) {
    return null;
  }
  for (final ({RegExp re, String label}) item in _langOrder) {
    for (final CatLangRow r in rows) {
      if (item.re.hasMatch(r.url) || item.re.hasMatch(r.lang)) {
        return CatPick(lang: r.lang, url: r.url, label: item.label);
      }
    }
  }
  final CatLangRow first = rows.first;
  return CatPick(
    lang: first.lang,
    url: first.url,
    label: first.lang.isEmpty ? '未知语言' : first.lang,
  );
}

String _norm(String s) =>
    s.toLowerCase().replaceAll(RegExp(r'[^0-9a-z\u4e00-\u9fff]+'), '');

/// 结果名是否真的与检索词相关（SubtitleCat 会返回大量模糊命中，必须过滤）。
bool catRelevant(String name, List<String> keywords) {
  final String n = _norm(name);
  if (n.isEmpty) {
    return false;
  }
  for (final String k in keywords) {
    final String kk = _norm(k);
    if (kk.length >= 2 && n.contains(kk)) {
      return true;
    }
  }
  return false;
}
