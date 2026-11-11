/// P2-08A3：诊断日志的安全描述（Dart 侧）。
///
/// 与原生 `com.m3catvod.catvod.SniffLog` / `LogSafe` 同一契约：只保留
/// scheme、host、端口、末段扩展名与长度，**不输出 path、查询串（连键名也不输出）、
/// fragment、凭据**。用于 `sourceLog` 里那些原本直接拼原始 URL / vodId 的行。
///
/// 只做字符串变换、不做 IO，便于单测直接断言最终写进日志的文本。
library;

/// host 超过该长度视为异常输入，只输出 `host=long`，避免载荷塞进 host 段。
const int _kHostMax = 80;

/// 结构化描述一个 URL：`url(scheme=https,host=example.com[,port=8443],ext=mp4,len=127)`。
/// 无法安全解析时返回 `url(bad,len=N)`。
String logDescribeUrl(String? raw) {
  if (raw == null) {
    return 'url(bad,len=0)';
  }
  final String s = raw.trim();
  final int n = s.length;
  if (n == 0) {
    return 'url(bad,len=0)';
  }
  final int sep = s.indexOf('://');
  if (sep <= 0) {
    return 'url(bad,len=$n)';
  }
  final String scheme = s.substring(0, sep).toLowerCase();
  if (scheme != 'http' && scheme != 'https') {
    return 'url(bad,len=$n)';
  }
  final int authStart = sep + 3;
  int authEnd = authStart;
  while (authEnd < n) {
    final String c = s[authEnd];
    if (c == '/' || c == '?' || c == '#') {
      break;
    }
    authEnd++;
  }
  String authority = s.substring(authStart, authEnd);
  if (authority.isEmpty) {
    return 'url(bad,len=$n)';
  }
  final int at = authority.lastIndexOf('@');
  if (at >= 0) {
    authority = authority.substring(at + 1);
  }
  String host;
  int port = -1;
  if (authority.startsWith('[')) {
    final int close = authority.indexOf(']');
    if (close < 0) {
      return 'url(bad,len=$n)';
    }
    host = authority.substring(0, close + 1);
    final String rest = authority.substring(close + 1);
    if (rest.startsWith(':')) {
      port = _parsePort(rest.substring(1));
    }
  } else {
    final int colon = authority.lastIndexOf(':');
    if (colon > 0) {
      host = authority.substring(0, colon);
      port = _parsePort(authority.substring(colon + 1));
    } else {
      host = authority;
    }
  }
  host = host.toLowerCase();
  if (host.isEmpty) {
    return 'url(bad,len=$n)';
  }
  final bool longHost = host.length > _kHostMax;
  if (longHost) {
    host = 'long';
  }

  String ext = '-';
  int pathEnd = authEnd;
  while (pathEnd < n) {
    final String c = s[pathEnd];
    if (c == '?' || c == '#') {
      break;
    }
    pathEnd++;
  }
  final String path = s.substring(authEnd, pathEnd);
  final int slash = path.lastIndexOf('/');
  final String segment = slash >= 0 ? path.substring(slash + 1) : path;
  final int dot = segment.lastIndexOf('.');
  if (dot >= 0 && dot < segment.length - 1) {
    final String candidate = segment.substring(dot + 1);
    if (_isSafeToken(candidate)) {
      ext = candidate.toLowerCase();
    }
  }

  final StringBuffer out = StringBuffer('url(scheme=$scheme,host=$host');
  if (!longHost && port > 0) {
    out.write(',port=$port');
  }
  out.write(',ext=$ext,len=$n)');
  return out.toString();
}

/// 描述一个「可能是 URL、也可能只是 id」的字段：http(s) 走 [logDescribeUrl]，
/// 其余按长度描述，避免把站源自定义 id 原文写进日志。
String logDescribeRef(String? raw) {
  if (raw == null) {
    return 'id(len=0)';
  }
  final String s = raw.trim();
  if (s.isEmpty) {
    return 'id(len=0)';
  }
  final String lower = s.toLowerCase();
  if (lower.startsWith('http://') || lower.startsWith('https://')) {
    return logDescribeUrl(s);
  }
  return 'id(len=${s.length})';
}

int _parsePort(String s) {
  if (s.isEmpty || s.length > 5) {
    return -1;
  }
  int v = 0;
  for (int i = 0; i < s.length; i++) {
    final int c = s.codeUnitAt(i);
    if (c < 0x30 || c > 0x39) {
      return -1;
    }
    v = v * 10 + (c - 0x30);
  }
  return (v > 0 && v <= 65535) ? v : -1;
}

/// 扩展名白名单：1–6 位字母数字，避免把路径里的随机串当扩展名输出。
bool _isSafeToken(String s) {
  if (s.isEmpty || s.length > 6) {
    return false;
  }
  for (int i = 0; i < s.length; i++) {
    final int c = s.codeUnitAt(i);
    final bool ok = (c >= 0x61 && c <= 0x7A) || // a-z
        (c >= 0x41 && c <= 0x5A) || // A-Z
        (c >= 0x30 && c <= 0x39); // 0-9
    if (!ok) {
      return false;
    }
  }
  return true;
}
