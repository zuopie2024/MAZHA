/// 播放失败文案的**分类**映射。
///
/// 设计约束（SOURCE 系列留过教训）：不能把不同错误都翻译成同一句「播放失败」。
/// 因此这里只做三件事：
/// 1. 按内核真实文案归类，给出**可执行**的中文说明；
/// 2. 原文与原始错误码**原样保留**，作为第二行「诊断」显示；
/// 3. 认不出的错误不编造原因，直接回显原文。
class PlaybackErrorText {
  const PlaybackErrorText({
    required this.summary,
    required this.diagnostic,
    required this.kind,
  });

  /// 给用户看的一句中文（可能等于原文）。
  final String summary;

  /// 给排查用的原始信息（空串表示无需额外展示）。
  final String diagnostic;

  /// 分类标识：drm / source / network / format / decoder / permission / live / unknown。
  final String kind;

  String get display => summary;

  @override
  String toString() => 'PlaybackErrorText($kind, $summary)';
}

bool _containsAny(String s, List<String> needles) {
  for (final String n in needles) {
    if (s.contains(n)) {
      return true;
    }
  }
  return false;
}

/// 失败后用户能做什么：点播可以「换一条线路」，直播没有线路概念，只能换频道。
String _retryHint({required bool live}) =>
    live ? '换个频道或稍后再试' : '换一条线路试试';

/// ExoPlayer `ERROR_CODE_*` 符号 → （中文说明首句, 分类）。
///
/// 为什么按符号而不是按数字码：`video_player` 在 Android 上把
/// `PlaybackException` 序列化成 `Video player had error 2001: ERROR_CODE_IO_…`
/// 这类字符串，数字码随版本变动、符号才是稳定语义；上游 FongMi 也是按
/// `PlaybackException.errorCode` 分流的。
/// 顺序敏感：`_error_code_io_` 较宽的条目放在更具体的条目后面。
const List<(String, String, String)> _exoCodeHints = <(String, String, String)>[
  (
    'error_code_io_bad_http_status',
    '源站返回了错误状态码（HTTP 4xx/5xx），地址可能被限制或已失效',
    'source',
  ),
  ('error_code_io_file_not_found', '地址指向的文件不存在（404）', 'source'),
  (
    'error_code_io_network_connection_failed',
    '连不上源站（连接被拒绝或网络中断）',
    'network',
  ),
  ('error_code_io_network_connection_timeout', '连接源站超时', 'network'),
  (
    'error_code_io_cleartext_not_permitted',
    '这个地址是 http 明文，系统不允许明文播放（需要 https）',
    'permission',
  ),
  ('error_code_io_read', '读取视频流时中断', 'network'),
  ('error_code_io_unexpected_load_error', '加载视频流时出现意外错误', 'network'),
  ('error_code_parsing_manifest_malformed', '播放清单（m3u8/mpd）格式损坏', 'format'),
  ('error_code_parsing_manifest_unsupported', '播放清单格式不受支持', 'format'),
  ('error_code_parsing_container_malformed', '视频容器数据损坏', 'format'),
  ('error_code_parsing_container_unsupported', '视频容器格式不受支持', 'format'),
  ('error_code_decoder_init_failed', '解码器初始化失败（这台设备不支持这个编码）', 'decoder'),
  ('error_code_decoder_query_failed', '查询解码器失败', 'decoder'),
  ('error_code_decoder_decoding_failed', '解码过程中失败', 'decoder'),
  ('error_code_audio_track_init_failed', '音频输出初始化失败', 'decoder'),
  ('error_code_audio_sink_init_failed', '音频输出初始化失败', 'decoder'),
  ('error_code_behind_live_window', '已经落后直播太久，需要重新加载', 'live'),
  ('error_code_timeout', '播放超时', 'network'),
  ('error_code_drm_', '这路流带 DRM/加密保护，当前无法解密', 'drm'),
];

/// 从 `VideoPlayerValue.errorDescription`（或任意错误字符串）解析出中文说明。
///
/// [live] 为真时，所有「换一条线路」的建议改成「换个频道」——直播没有线路可换。
PlaybackErrorText describePlaybackError(String raw, {bool live = false}) {
  final String text = raw.trim();
  if (text.isEmpty) {
    return const PlaybackErrorText(
      summary: '播放器没有给出具体原因',
      diagnostic: '',
      kind: 'unknown',
    );
  }
  final String lower = text.toLowerCase();

  // 0) 先认内核的稳定错误码符号：它们比容器文案（`Source error`）更具体。
  for (final (String symbol, String hint, String kind) in _exoCodeHints) {
    if (lower.contains(symbol)) {
      final bool actionable = kind != 'permission' || !lower.contains('cleartext');
      return PlaybackErrorText(
        summary: actionable ? '$hint，${_retryHint(live: live)}' : hint,
        diagnostic: text,
        kind: kind,
      );
    }
  }

  // 0b) DRM 关键字（有的内核只给自然语言，不给错误码）
  if (_containsAny(lower, <String>['drm', 'license', 'clearkey', 'encrypted'])) {
    return PlaybackErrorText(
      summary: '这路流带 DRM/加密保护，当前无法解密，${_retryHint(live: live)}',
      diagnostic: text,
      kind: 'drm',
    );
  }

  // 0c) HTTP 状态码：只在明确出现 status/response code 时提取，
  //     避免把片名里的数字（`第404集`）当成错误码。
  final RegExpMatch? statusMatch = RegExp(
    r'(?:response code|http status|status code)[^0-9]{0,4}(\d{3})',
    caseSensitive: false,
  ).firstMatch(text);
  if (statusMatch != null) {
    final int status = int.parse(statusMatch.group(1)!);
    if (status == 401 || status == 403 || status == 410) {
      return PlaybackErrorText(
        summary: '源站拒绝了这次请求（$status）：地址可能过期或需要新的鉴权，${_retryHint(live: live)}',
        diagnostic: text,
        kind: 'permission',
      );
    }
    if (status == 404) {
      return PlaybackErrorText(
        summary: '源站返回 404：这条地址已经失效，${_retryHint(live: live)}',
        diagnostic: text,
        kind: 'source',
      );
    }
    if (status == 429) {
      return PlaybackErrorText(
        summary: '源站限流（429）：请求太频繁，稍等再点「重试」',
        diagnostic: text,
        kind: 'network',
      );
    }
    if (status >= 500) {
      return PlaybackErrorText(
        summary: '源站出故障（$status），${_retryHint(live: live)}',
        diagnostic: text,
        kind: 'source',
      );
    }
  }

  // 1) 源站层：地址失效 / 拒绝 / 404 / 5xx / 签名过期
  //    先抹掉「第404集」这类**集号**，别把片名/集数里的数字当错误码。
  final String scrubbed = lower.replaceAll(RegExp(r'第\s*\d+\s*[集话期]'), ' ');
  if (_containsAny(lower, <String>['source error', 'unrecognizedinputformat']) ||
      _containsAny(scrubbed, <String>['402', '403', '404', '410'])) {
    if (_containsAny(scrubbed, <String>['404'])) {
      return PlaybackErrorText(
        summary: '源站返回 404：这条地址已经失效，${_retryHint(live: live)}',
        diagnostic: text,
        kind: 'source',
      );
    }
    if (_containsAny(scrubbed, <String>['403', '410'])) {
      return PlaybackErrorText(
        summary: '源站拒绝了这次请求（403/410）：地址可能过期或需要新的鉴权，${_retryHint(live: live)}',
        diagnostic: text,
        kind: 'permission',
      );
    }
    if (_containsAny(lower, <String>['unrecognizedinputformat'])) {
      return PlaybackErrorText(
        summary:
            '这个地址返回的不是可播放的视频（可能是网页或错误页），'
            '${_retryHint(live: live)}',
        diagnostic: text,
        kind: 'format',
      );
    }
    return PlaybackErrorText(
      summary: '源站没能提供可播放的视频流，${_retryHint(live: live)}',
      diagnostic: text,
      kind: 'source',
    );
  }

  // 2) 网络层
  if (_containsAny(lower, <String>[
    'timeout',
    'timed out',
    'connection',
    'socket',
    'unable to connect',
    'network',
    'unknownhost',
  ])) {
    return PlaybackErrorText(
      summary: '网络连接失败或超时，检查网络后点「重试」',
      diagnostic: text,
      kind: 'network',
    );
  }

  // 3) 解码/渲染层
  if (_containsAny(lower, <String>['decoder', 'codec', 'mediacodec', 'renderer'])) {
    return PlaybackErrorText(
      summary: '解码失败：这路视频的编码当前设备解不了，${_retryHint(live: live)}',
      diagnostic: text,
      kind: 'decoder',
    );
  }

  // 4) 容器/格式层
  if (_containsAny(lower, <String>['parser', 'container', 'format', 'malformed'])) {
    return PlaybackErrorText(
      summary: '视频格式无法解析，${_retryHint(live: live)}',
      diagnostic: text,
      kind: 'format',
    );
  }

  // 5) video_player 的通用包装：`Video player had error <code>: <msg>`
  final RegExp hadError = RegExp(r'Video player had error ([^:]+):\s*(.*)');
  final RegExpMatch? m = hadError.firstMatch(text);
  if (m != null) {
    final String code = m.group(1)?.trim() ?? '';
    final String rest = m.group(2)?.trim() ?? '';
    return PlaybackErrorText(
      summary: rest.isEmpty ? '播放器报错（$code）' : '播放器报错（$code）：$rest',
      diagnostic: text,
      kind: 'unknown',
    );
  }

  // 6) 认不出：原样显示，不编原因。
  return PlaybackErrorText(summary: text, diagnostic: text, kind: 'unknown');
}
