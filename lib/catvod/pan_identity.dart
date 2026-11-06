/// 夸克网盘资源的**规范身份**。
///
/// 同一个网盘文件有两个播放入口，URL 形态不同但指向同一文件：
/// - 分享侧：`quark://<pwdId>/<fid>`
/// - 自有盘侧：`quarkown://<fid>`
///
/// 自有盘目录接口（`GET /file?method=list`）不返回 `pwd_id`，所以拿不到
/// `pwdId`、也无法凭空补造。好在 `fid` 本身就是夸克文件级唯一 ID，
/// `pwdId` 只服务于「再次转存」，不参与「这是哪个文件」的判定。
///
/// 因此规范身份统一为 `quark:file:<fid>`，只由 provider + fileId 组成。
/// **只用于观看历史 / 续播位置的键**，不改变播放请求本身：转存仍要
/// `quark://<pwdId>/<fid>`，自有盘直取仍要 `quarkown://<fid>`。
library;

/// 规范身份前缀。
const String kPanIdentityPrefix = 'quark:file:';

const String _quarkShareScheme = 'quark://';
const String _quarkOwnScheme = 'quarkown://';

/// fid 的宽松校验：夸克 fid 为 32 位十六进制，这里放宽到 8–64 位的
/// 字母/数字/下划线/连字符，既能容错，也不会把普通 URL 误判成夸克资源。
final RegExp _fidPattern = RegExp(r'^[A-Za-z0-9_-]{8,64}$');

/// 把播放地址归一为规范身份；非夸克资源或缺 fid 时返回 `null`。
///
/// 对空串、`quark://`（没有 fid）、`quark://pwdId/`（fid 为空）、
/// `quarkown://`（fid 为空）、以及任何 http(s) 地址，一律返回 `null`，
/// 调用方据此走原有逻辑。
String? panCanonicalId(String raw) {
  final String? fid = _extractFid(raw);
  if (fid == null) {
    return null;
  }
  return '$kPanIdentityPrefix$fid';
}

/// 从播放地址里取 fid；不是夸克资源时返回 `null`。
String? panFileId(String raw) => _extractFid(raw);

/// 该地址是否属于夸克网盘资源。
bool isPanResource(String raw) => _extractFid(raw) != null;

/// 规范身份是否可跨入口复用（同一文件两个入口得到同一个值）。
bool isCanonicalPanId(String value) =>
    value.startsWith(kPanIdentityPrefix) &&
    _fidPattern.hasMatch(value.substring(kPanIdentityPrefix.length));

String? _extractFid(String raw) {
  final String s = raw.trim();
  if (s.isEmpty) {
    return null;
  }
  final String rest;
  if (s.startsWith(_quarkOwnScheme)) {
    rest = s.substring(_quarkOwnScheme.length);
  } else if (s.startsWith(_quarkShareScheme)) {
    final String body = s.substring(_quarkShareScheme.length);
    final int slash = body.indexOf('/');
    if (slash <= 0) {
      return null; // 没有 pwdId，或 pwdId 为空
    }
    rest = body.substring(slash + 1);
  } else {
    return null;
  }
  // 去掉可能带上的查询串/锚点，再做格式校验。
  final int cut = rest.indexOf(RegExp(r'[?#]'));
  final String fid = (cut >= 0 ? rest.substring(0, cut) : rest).trim();
  if (fid.isEmpty || !_fidPattern.hasMatch(fid)) {
    return null;
  }
  return fid;
}
