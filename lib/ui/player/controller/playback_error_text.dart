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

  /// 分类标识：source / network / format / decoder / permission / unknown。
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

/// 从 `VideoPlayerValue.errorDescription`（或任意错误字符串）解析出中文说明。
///
/// [live] 为真时，所有「换一条线路」的建议改成「换个频道」——直播没有线路可换。
PlaybackErrorText describePlaybackError(String raw, {bool live = false}) {
  final String text = raw.trim();
  if (text.isEmpty) {
    return const PlaybackErrorText(summary: '播放器没有给出具体原因', diagnostic: '', kind: 'unknown');
  }
  final String lower = text.toLowerCase();

  // 1) 源站层：地址失效 / 拒绝 / 404 / 5xx / 签名过期
  if (_containsAny(lower, <String>['source error', 'unrecognizedinputformat']) ||
      _containsAny(lower, <String>['402', '403', '404', '410'])) {
    if (_containsAny(lower, <String>['404'])) {
      return PlaybackErrorText(
        summary: '源站返回 404：这条地址已经失效，${_retryHint(live: live)}',
        diagnostic: text,
        kind: 'source',
      );
    }
    if (_containsAny(lower, <String>['403', '410'])) {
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
