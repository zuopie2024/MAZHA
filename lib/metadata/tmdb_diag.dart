/// TMDB 诊断（P3-3-FIX）。
///
/// 目标：把「凭据不对 / 网络不通 / 服务端报错 / JSON 解析失败 / 匹配不到 / 界面没渲染」
/// 区分开，而不是一律变成空列表。所有 message 都经过脱敏，不含凭据。
library;

enum TmdbFailureKind {
  ok('OK'),
  notConfigured('NOT_CONFIGURED'),
  auth('AUTH'),
  network('NETWORK'),
  http('HTTP'),
  parse('PARSE'),
  match('MATCH'),
  ui('UI'),
  unknown('UNKNOWN');

  const TmdbFailureKind(this.label);

  final String label;
}

class TmdbProbeStep {
  const TmdbProbeStep({
    required this.path,
    required this.kind,
    required this.ms,
    this.status = 0,
    this.message = '',
  });

  final String path;
  final TmdbFailureKind kind;
  final int ms;
  final int status;
  final String message;

  String get line {
    final String statusText = status > 0 ? 'HTTP $status' : kind.label;
    final String suffix = message.isEmpty ? '' : ' · $message';
    return '$path → $statusText · ${ms}ms$suffix';
  }
}

class TmdbProbeReport {
  const TmdbProbeReport({
    required this.authMode,
    required this.credentialsMasked,
    required this.steps,
  });

  /// `bearer` / `api_key` / `none`
  final String authMode;
  final String credentialsMasked;
  final List<TmdbProbeStep> steps;

  bool get allOk =>
      steps.isNotEmpty &&
      steps.every((TmdbProbeStep s) => s.kind == TmdbFailureKind.ok);
}

/// 结果 + 失败信息（用于发现页呈现「为什么没有数据」）。
class TmdbFeed<T> {
  const TmdbFeed({
    required this.items,
    this.failure,
    this.message = '',
    this.usedFallback = false,
  });

  const TmdbFeed.empty()
    : items = const <Never>[],
      failure = null,
      message = '',
      usedFallback = false;

  final List<T> items;
  final TmdbFailureKind? failure;
  final String message;

  /// true 表示自定义凭据 401，本次数据来自内置兜底凭据。
  final bool usedFallback;

  bool get ok => failure == null || failure == TmdbFailureKind.ok;
  bool get isEmpty => items.isEmpty;
}

/// 脱敏：去掉任何可能像凭据的长串，保留错误语义。
String tmdbRedact(Object? raw) {
  String text = '${raw ?? ''}'.trim();
  if (text.isEmpty) {
    return '';
  }
  text = text.replaceAll(RegExp(r'eyJ[A-Za-z0-9._\-]{10,}'), '<token>');
  text = text.replaceAll(RegExp(r'[A-Fa-f0-9]{32}'), '<key>');
  if (text.length > 160) {
    text = '${text.substring(0, 160)}…';
  }
  return text.replaceAll(RegExp(r'\s+'), ' ');
}
