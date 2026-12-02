/// TMDB 图片基址（YXI-P0-A）。
///
/// 与 API 基址（`tmdb_base_url_v1`）分开存储、分开归一：
/// - API 基址决定「元数据从哪来」；
/// - 图片基址决定「海报从哪来」，允许指向自建代理 / CDN。
///
/// 支持两种写法：
/// 1. 前缀型：`https://img.example.com/t/p` → `…/w500/abc.jpg`
/// 2. 模板型：`https://img.example.com/tmdb/{size}{path}`、
///    `https://img.example.com/tmdb{w185}{path}` → 按占位符替换。
///
/// 无论哪种写法，**尺寸档与原始路径都原样保留**，不做任何映射或改写，
/// 这样代理侧只需做透明转发即可。
library;

/// 图片基址的持久化键。
const String kTmdbImageBasePref = 'tmdb_image_base_v1';

/// 归一化用户输入的图片基址：去空白、去尾部 `/`、校验协议。
///
/// 非法输入（非 http/https、含空格）返回空字符串，表示「回到官方域名」，
/// 调用方不得把空字符串当成错误抛出。
String normalizeTmdbImageBase(String raw) {
  final String value = raw.trim();
  if (value.isEmpty) return '';
  if (value.contains(' ')) return '';
  if (!value.startsWith('http://') && !value.startsWith('https://')) {
    return '';
  }
  String out = value;
  while (out.length > 1 && out.endsWith('/')) {
    out = out.substring(0, out.length - 1);
  }
  return out;
}

/// 是否使用了自定义基址（用于 UI 提示与诊断日志）。
bool isCustomTmdbImageBase(String configured) =>
    normalizeTmdbImageBase(configured).isNotEmpty;

/// 解析实际生效的图片基址：配置优先，否则用接口返回的 `secure_base_url`。
String resolveTmdbImageBase({
  required String configured,
  required String secureBaseUrl,
}) {
  final String custom = normalizeTmdbImageBase(configured);
  if (custom.isNotEmpty) return custom;
  final String fallback = secureBaseUrl.trim();
  if (fallback.isEmpty) return 'https://image.tmdb.org/t/p';
  // `/configuration` 给的 `secure_base_url` 末尾可能带多个斜杠（`…/t/p//`），
  // 之前这里写成 `while (…) { return …; }`——循环体里直接 return，
  // 只削掉**一层**，剩下一层会和后面的 `/w500/…` 拼成双斜杠。
  // 自定义基址走的是 `normalizeTmdbImageBase`，不受影响，所以只在这里出问题。
  return fallback.replaceAll(RegExp(r'/+$'), '');
}

/// 把 URL 里的尺寸档换成 `original`（失败回退链的第二档）。
///
/// 只替换 `/t/p/` 之后的 `wNNN`/`hNNN` 段；代理型 URL 里若没有尺寸段则原样返回。
String withOriginalTmdbSize(String url) {
  final String value = url.trim();
  if (value.isEmpty) return value;
  final RegExpMatch? match = RegExp(r'/t/p/[wh]\d+/').firstMatch(value);
  if (match == null) return value;
  return value.replaceRange(match.start, match.end, '/t/p/original/');
}

/// 把 URL 里的尺寸档换成 [size]（如 `w300` / `w1280` / `original`）。
///
/// 详情页按**实际视口**挑选尺寸档时用：模型里存的是解析期的默认档
/// （海报 `w500`、背景 `w1280`），宽窗再要更大的图时只改尺寸段，
/// 不动域名、不动路径——自定义代理与 CDN 因此仍然透明可用。
///
/// 只替换 `/t/p/` 之后的 `wNNN`/`hNNN` 段；没有尺寸段则原样返回。
String withTmdbSize(String url, String size) {
  final String value = url.trim();
  final String wanted = size.trim();
  if (value.isEmpty || wanted.isEmpty) return value;
  final RegExpMatch? match = RegExp(r'/t/p/[wh]\d+/').firstMatch(value);
  if (match == null) return value;
  return value.replaceRange(match.start, match.end, '/t/p/$wanted/');
}

/// 按基址写法拼出最终图片 URL。
///
/// - `path` 必须是以 `/` 开头的 TMDB 原始路径（调用方负责截断前导斜杠时请传 `file`）；
/// - 模板里可用的占位符：`{size}`（如 `w500`）、`{file}`（`abc.jpg`）、
///   `{path}`（`/w500/abc.jpg` 整段，便于代理保持目录结构）。
String applyTmdbImageBase({
  required String base,
  required String size,
  required String file,
}) {
  final String cleanBase = base.trim();
  final String cleanFile = file.startsWith('/') ? file.substring(1) : file;
  final String sized = '/$size/$cleanFile';
  if (cleanBase.contains('{')) {
    return cleanBase
        .replaceAll('{size}', size)
        .replaceAll('{file}', cleanFile)
        .replaceAll('{path}', sized);
  }
  return '$cleanBase$sized';
}
