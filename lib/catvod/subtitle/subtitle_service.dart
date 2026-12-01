/// 字幕获取流水线：检索 → 挑语言 → 下载 → 解码 → 解析。
///
/// 上游 MisaTV 把这套写在 `subtitle_service.dart`（GPL-3.0，与 MAZHA 同协议），
/// 那里直接持有 http 客户端；这里把网络收成一个注入点 [SubtitleFetcher]，
/// 好处是全部逻辑都能用离线夹具验证，且播放器不必知道 http 细节。
library;

import 'dart:convert';

import 'subtitle_text.dart';
import 'subtitlecat.dart';

/// 一次 HTTP 响应（只保留判定与正文需要的东西）。
class SubtitleResponse {
  const SubtitleResponse({
    required this.status,
    required this.body,
    this.bytes,
    this.tooLarge = false,
  });

  final int status;

  /// 文本正文（HTML 页面用）。
  final String body;

  /// 字幕二进制的原始字节（下载 SRT 时用；为空表示只拿到了文本）。
  final List<int>? bytes;

  /// 超过体积上限被截断/拒绝（此时 [body] 为空）。
  final bool tooLarge;

  bool get ok => status >= 200 && status < 300 && !tooLarge;
}

/// 网络注入点。
typedef SubtitleFetcher = Future<SubtitleResponse> Function(String url);

/// 字幕检索失败的原因（稳定错误码，UI 负责翻译成文案）。
class SubtitleException implements Exception {
  const SubtitleException(this.code, [this.detail = '']);

  /// 见 [SubtitleErrorCode]。
  final String code;
  final String detail;

  @override
  String toString() =>
      'SubtitleException($code${detail.isEmpty ? '' : ': $detail'})';
}

/// 稳定错误码。
abstract final class SubtitleErrorCode {
  static const String emptyQuery = 'subtitle-empty-query';
  static const String network = 'subtitle-network';
  static const String httpStatus = 'subtitle-http-status';
  static const String tooLarge = 'subtitle-too-large';
  static const String noResult = 'subtitle-no-result';
  static const String noDownload = 'subtitle-no-download';
  static const String parseFailed = 'subtitle-parse-failed';
}

/// 一条可下载的字幕（检索结果 + 语言 + 直链）。
class SubtitleOffer {
  const SubtitleOffer({
    required this.title,
    required this.language,
    required this.url,
    this.detailUrl = '',
    this.size = '',
    this.downloads = 0,
  });

  /// 片名（SubtitleCat 结果行里的名字）。
  final String title;

  /// 归一化语言标签（简中/繁中/中文/英文/原样）。
  final String language;

  /// `.srt` 直链。
  final String url;

  /// 详情页地址（排查用）。
  final String detailUrl;
  final String size;
  final int downloads;

  @override
  String toString() => 'SubtitleOffer($language, $url)';
}

/// 一条已经解析好的字幕轨。
class SubtitleTrack {
  const SubtitleTrack({
    required this.language,
    required this.cues,
    required this.sourceUrl,
    this.usedFallbackDecode = false,
    this.truncated = false,
  });

  final String language;
  final List<SubtitleCue> cues;
  final String sourceUrl;

  /// 编码不是可信 UTF-8（中文老字幕常见）——UI 应当提示「编码可能不准」。
  final bool usedFallbackDecode;

  /// cue 数量超过上限被截断（异常大的文件保护）。
  final bool truncated;

  bool get isEmpty => cues.isEmpty;

  /// 某时刻应显示的字幕文本。
  String textAt(double seconds) => cueTextAt(cues, seconds);
}

/// 字幕服务：把「搜什么 → 下哪条 → 解析成什么」拆成三个可单测的步骤。
class SubtitleService {
  SubtitleService({
    required this.fetcher,
    this.maxDownloadBytes = 3 * 1024 * 1024,
    this.maxCues = 20000,
  });

  final SubtitleFetcher fetcher;

  /// 单个字幕文件体积上限（超过直接判 tooLarge，不把内存吃穿）。
  final int maxDownloadBytes;

  /// cue 条数上限（保护异常文件）。
  final int maxCues;

  /// 检索词 → SubtitleCat 搜索页地址。
  static String searchUrl(String keyword) =>
      '$catBase/index.php?search=${Uri.encodeQueryComponent(keyword.trim())}';

  /// 检索：返回按「相关性 + 语言优先级」排序的候选。
  ///
  /// 相关性过滤用的是**检索词里长度 ≥2 的片段**；一个都不沾的结果直接丢，
  /// 避免 SubtitleCat 的模糊命中把无关片子塞给用户。
  Future<List<SubtitleOffer>> search(String keyword) async {
    final String kw = keyword.trim();
    if (kw.isEmpty) {
      throw const SubtitleException(SubtitleErrorCode.emptyQuery);
    }
    final SubtitleResponse page = await _get(SubtitleService.searchUrl(kw));
    if (!page.ok) {
      throw SubtitleException(
        page.tooLarge ? SubtitleErrorCode.tooLarge : SubtitleErrorCode.network,
        'search status=${page.status}',
      );
    }
    final List<CatRow> rows = parseCatSearch(page.body);
    final List<String> keywords = _keywordsOf(kw);
    final List<SubtitleOffer> offers = <SubtitleOffer>[];
    for (final CatRow row in rows.take(12)) {
      if (!catRelevant(row.name, keywords)) {
        continue;
      }
      final SubtitleResponse detail = await _get(row.url);
      if (!detail.ok) {
        continue;
      }
      final CatPick? pick = pickCatDownload(parseCatDetail(detail.body));
      if (pick == null) {
        continue;
      }
      offers.add(
        SubtitleOffer(
          title: row.name,
          language: pick.label,
          url: pick.url,
          detailUrl: row.url,
          size: row.size,
          downloads: row.downloads,
        ),
      );
    }
    if (offers.isEmpty) {
      throw SubtitleException(SubtitleErrorCode.noResult, 'kw=$kw');
    }
    // 语言优先级：简中 > 繁中 > 中文 > 英文 > 其它；同语言按下载量。
    offers.sort((SubtitleOffer a, SubtitleOffer b) {
      final int byLang = _langRank(a.language) - _langRank(b.language);
      if (byLang != 0) {
        return byLang;
      }
      return b.downloads - a.downloads;
    });
    return offers;
  }

  /// 下载并解析成字幕轨。
  Future<SubtitleTrack> load(SubtitleOffer offer) async {
    if (offer.url.isEmpty) {
      throw const SubtitleException(SubtitleErrorCode.noDownload);
    }
    final SubtitleResponse res = await _get(offer.url);
    if (res.tooLarge) {
      throw SubtitleException(SubtitleErrorCode.tooLarge, offer.url);
    }
    if (!res.ok) {
      throw SubtitleException(
        SubtitleErrorCode.httpStatus,
        'status=${res.status}',
      );
    }
    final List<int> bytes = res.bytes ?? utf8.encode(res.body);
    final SubtitleDecode decode = decodeSubtitleBytes(bytes);
    final String name = catFileNameFromUrl(offer.url);
    final List<SubtitleCue> all = parseSubtitleFile(name, decode.text);
    if (all.isEmpty) {
      throw SubtitleException(SubtitleErrorCode.parseFailed, name);
    }
    final bool truncated = all.length > maxCues;
    return SubtitleTrack(
      language: offer.language,
      cues: truncated ? all.sublist(0, maxCues) : all,
      sourceUrl: offer.url,
      usedFallbackDecode: decode.usedFallback,
      truncated: truncated,
    );
  }

  Future<SubtitleResponse> _get(String url) async {
    try {
      return await fetcher(url);
    } on SubtitleException {
      rethrow;
    } catch (error) {
      throw SubtitleException(SubtitleErrorCode.network, '$error');
    }
  }

  static List<String> _keywordsOf(String keyword) {
    final List<String> out = <String>[
      for (final String part in keyword.split(RegExp(r'[\s\-_.]+')))
        if (part.trim().length >= 2) part.trim(),
    ];
    return out.isEmpty ? <String>[keyword] : out;
  }

  static int _langRank(String label) => switch (label) {
    '简中' => 0,
    '繁中' => 1,
    '中文' => 2,
    '英文' => 3,
    _ => 4,
  };
}

/// 把字节按 UTF-8 → 文本（下载接口只给了 string 时的兜底，保持入口单一）。
String subtitleTextOfBytes(List<int> bytes) => decodeSubtitleBytes(bytes).text;
