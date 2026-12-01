// C3：媒体传输计划的**纯逻辑层**。
//
// 目的：把「站源/网盘给出的一个地址」翻译成「播放器该怎么拉它」的统一描述：
// 传输类型（直链/HLS/DASH）、请求头、长度、有效期、是否需要本地代理、
// Range 是否可用、以及地址失效后找谁刷新。
//
// 这一层只做判断与建模，不发请求。真实请求由两处执行：
// - 直连：Media3 直接拉 `url`（带 `headers`）；
// - 代理：内核 `ProxyRuntime` 的 `/proxy?do=segment|m3u8`（C1），播放器只看
//   `127.0.0.1` 地址，请求头与 Range 由代理负责转发。
//
// 判断「要不要走代理」的界线必须写清（用户要能问出「为什么这条走了代理」）：
// 1. 需要额外请求头（防盗链 / Referer / UA）→ 必须代理，否则 Media3 发不出；
// 2. HLS（m3u8）→ 必须代理，分片相对地址与请求头要靠代理重写；
// 3. 服务端明确不支持 Range → 不代理（代理也变不出 Range），但要在计划里标注；
// 4. 其它 → 直连，少一跳。

/// 传输类型。
enum MediaKind {
  /// 普通文件（mp4/mkv/flv/ts…），可直接交给 Media3。
  directFile,

  /// HLS 播放列表。
  hls,

  /// DASH 清单。
  dash,

  /// 认不出的形态：按直链处理，但标记 unknown。
  unknown,
}

/// 地址失效后由谁负责再给一条。
enum MediaRefreshSource {
  /// 站源 `playerContent` 重新解析（`_reparse`）。
  siteSource,

  /// 网盘授权 + 取直链（夸克/阿里自己的链路）。
  panAuthorization,

  /// 无法刷新（例如纯外链）。
  none,
}

/// 一份媒体传输计划。
class MediaTransportPlan {
  const MediaTransportPlan({
    required this.kind,
    required this.url,
    required this.headers,
    required this.needsProxy,
    required this.proxyReason,
    required this.refresh,
    this.contentLength,
    this.expiresAt,
    this.supportsRange,
    this.mimeHint = '',
    this.singleFlightKey = '',
  });

  final MediaKind kind;
  final String url;
  final Map<String, String> headers;

  /// 是否必须经过本地代理（见文件头的四条界线）。
  final bool needsProxy;

  /// 走代理的人话原因；直连时为空串。
  final String proxyReason;

  final MediaRefreshSource refresh;

  /// 服务端声明的长度；未知为 null。
  final int? contentLength;

  /// 直链有效期（网盘 CDN 常见）；未知为 null。
  final DateTime? expiresAt;

  /// null = 未探测。
  final bool? supportsRange;

  /// `video/mp4` 之类；未知为空串。
  final String mimeHint;

  /// 同一次播放的去重键（同一站点+线路+集）。
  final String singleFlightKey;

  bool expiredAt(DateTime now) =>
      expiresAt != null && !now.isBefore(expiresAt!);

  bool get hasHeaders => headers.isNotEmpty;

  /// 给日志用的稳定摘要：**不含** URL 原文与请求头值（可能带签名）。
  String summary() {
    final Uri? uri = Uri.tryParse(url);
    return 'kind=${kind.name} host=${uri?.host ?? '-'} '
        'len=${contentLength ?? -1} hdr=${headers.length} '
        'proxy=${needsProxy ? 'on' : 'off'} '
        'range=${supportsRange == null ? 'unknown' : (supportsRange! ? 'yes' : 'no')} '
        'exp=${expiresAt == null ? 'none' : (expiredAt(DateTime.now()) ? 'expired' : 'later')} '
        'refresh=${refresh.name}'
        '${needsProxy ? ' why=$proxyReason' : ''}';
  }

  MediaTransportPlan withUrl(String next) => MediaTransportPlan(
        kind: kind,
        url: next,
        headers: headers,
        needsProxy: needsProxy,
        proxyReason: proxyReason,
        refresh: refresh,
        contentLength: contentLength,
        expiresAt: expiresAt,
        supportsRange: supportsRange,
        mimeHint: mimeHint,
        singleFlightKey: singleFlightKey,
      );

  MediaTransportPlan withProbe({bool? supportsRange, int? contentLength}) =>
      MediaTransportPlan(
        kind: kind,
        url: url,
        headers: headers,
        needsProxy: needsProxy,
        proxyReason: proxyReason,
        refresh: refresh,
        contentLength: contentLength ?? this.contentLength,
        expiresAt: expiresAt,
        supportsRange: supportsRange ?? this.supportsRange,
        mimeHint: mimeHint,
        singleFlightKey: singleFlightKey,
      );
}

/// 计划构造器：输入站源/网盘给的东西，输出该怎么拉。
class MediaPlanBuilder {
  const MediaPlanBuilder._();

  static const Set<String> _hlsExt = <String>{'m3u8'};
  static const Set<String> _dashExt = <String>{'mpd'};
  static const Set<String> _fileExt = <String>{
    'mp4',
    'mkv',
    'flv',
    'ts',
    'mov',
    'avi',
    'wmv',
    'webm',
    'mp3',
    'm4a',
    'aac',
  };

  /// 从地址 + 请求头 + 可选长度/有效期推出计划。
  ///
  /// `refresh` 必须由调用方给定：只有它知道这条地址来自站源还是网盘。
  static MediaTransportPlan build({
    required String url,
    Map<String, String> headers = const <String, String>{},
    required MediaRefreshSource refresh,
    int? contentLength,
    DateTime? expiresAt,
    String mimeHint = '',
    String singleFlightKey = '',
    bool forceProxy = false,
  }) {
    final MediaKind kind = detectKind(url: url, mimeHint: mimeHint);
    final bool needsProxy = forceProxy ||
        headers.isNotEmpty ||
        kind == MediaKind.hls ||
        kind == MediaKind.dash;

    String reason = '';
    if (needsProxy) {
      if (headers.isNotEmpty) {
        reason = 'needs-headers';
      } else if (kind == MediaKind.hls) {
        reason = 'hls-rewrite';
      } else if (kind == MediaKind.dash) {
        reason = 'dash-rewrite';
      } else {
        // 凭据/协议都不需要代理，是「直链持续低速」把它推上代理的：
        // 壳内 serve host 的 /chunk 能补 Range、能续传，比直链稳。
        reason = 'direct-low-speed';
      }
    }

    return MediaTransportPlan(
      kind: kind,
      url: url,
      headers: Map<String, String>.unmodifiable(headers),
      needsProxy: needsProxy,
      proxyReason: reason,
      refresh: refresh,
      contentLength: contentLength,
      expiresAt: expiresAt,
      supportsRange: null,
      mimeHint: mimeHint,
      singleFlightKey: singleFlightKey,
    );
  }

  /// 类型判定：mime 优先（网盘 CDN 常无扩展名），再看路径扩展名，最后看 query。
  static MediaKind detectKind({required String url, String mimeHint = ''}) {
    final String mime = mimeHint.toLowerCase();
    if (mime.contains('mpegurl') || mime.contains('vnd.apple')) {
      return MediaKind.hls;
    }
    if (mime.contains('dash+xml')) {
      return MediaKind.dash;
    }
    if (mime.startsWith('video/') || mime.startsWith('audio/')) {
      return MediaKind.directFile;
    }

    String path = '';
    try {
      final Uri uri = Uri.parse(url);
      path = uri.path.toLowerCase();
      final String fmt = (uri.queryParameters['format'] ?? '').toLowerCase();
      if (_hlsExt.contains(fmt)) {
        return MediaKind.hls;
      }
      if (_dashExt.contains(fmt)) {
        return MediaKind.dash;
      }
    } on Object {
      path = url.toLowerCase();
    }
    final String ext = path.contains('.') ? path.split('.').last : '';
    if (_hlsExt.contains(ext)) {
      return MediaKind.hls;
    }
    if (_dashExt.contains(ext)) {
      return MediaKind.dash;
    }
    if (_fileExt.contains(ext)) {
      return MediaKind.directFile;
    }
    return MediaKind.unknown;
  }
}
