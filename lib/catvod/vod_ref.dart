/// 站源资源标识的人话描述（P3-2 / N3）。
///
/// 站源返回的 `vodId` 有两种形态：普通 ID（`68133`、`94.html`、
/// `/voddetail/95997.html`）和**网盘分享链接**（`https://pan.quark.cn/s/<id>`）。
/// 后者带着分享码/路径，直接显示在来源选择弹窗里等于把链接抄给用户，
/// 也会跟着截图、日志扩散出去。
///
/// 这里只做**展示层**收敛：URL 变成「域名 · 标识长度」，普通 ID 原样返回。
/// 不碰任何请求、授权、播放参数——真正取流仍然用原始 `vodId`。
library;

/// 返回可安全展示的资源摘要。
///
/// - `https://pan.quark.cn/s/abcdef123456` → `pan.quark.cn · 12 位`
/// - `https://pan.quark.cn/s/abcdef?pwd=xxxx` → `pan.quark.cn · 6 位`（查询串一律丢弃）
/// - `quarkown://abc/def` → `abc · 3 位`
/// - `68133` / `/voddetail/95997.html` → 原样
/// - 空串 → 空串
String describeVodRef(String ref) {
  final value = ref.trim();
  if (value.isEmpty) {
    return '';
  }
  if (!value.contains('://')) {
    return value;
  }
  final uri = Uri.tryParse(value);
  if (uri == null) {
    return '资源 · ${value.length} 位';
  }
  var host = uri.host.toLowerCase();
  if (host.isEmpty) {
    // 形如 `magnet:?xt=…`：没有 authority，只留协议名。
    host = uri.scheme.isEmpty ? '资源' : uri.scheme;
  }
  final idLength = _idLength(uri);
  return idLength <= 0 ? host : '$host · $idLength 位';
}

/// 取「标识长度」：路径最后一段的长度；没有路径时退回整串长度。
int _idLength(Uri uri) {
  final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
  if (segments.isEmpty) {
    return uri.toString().length;
  }
  return segments.last.length;
}
