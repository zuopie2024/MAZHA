/// 网盘 Cookie 的清洗与合并（通用）。
///
/// 移植自 MisaTV `lib/services/drive/quark_session_io.dart`（GPL-3.0，与本仓库同协议），
/// 只取这两个纯函数，不加业务分支：夸克/百度都用同一套规则处理 `Set-Cookie`。
///
/// 为什么需要它：
/// * 历史版本合并出错会留下键名带 `$` 的坏键（如 `$1__puus`），这类键服务端不认，
///   还会让同名 `Set-Cookie` 永远命中不到、把新值吞掉；
/// * 网盘常在校验/下载响应里下发新 cookie，不合并就会一直用旧值直到过期。
library;

/// 清掉键名里带 `$` 的坏键，并统一成 `k=v; k=v` 形态。
String sanitizeCookie(String cookie) => cookie
    .split(';')
    .map((String seg) => seg.trim())
    .where((String seg) {
      final int eq = seg.indexOf('=');
      if (eq <= 0) {
        return false;
      }
      return !seg.substring(0, eq).contains(r'$');
    })
    .join('; ');

/// 把响应里的 `Set-Cookie` 合并进账号 Cookie（同名覆盖、新键追加）。
///
/// 注意：Dart 的 `replaceFirst` 不解析 `$1`（会按字面量插入），
/// 必须用 `replaceFirstMapped` 取分组，否则拼出来的 cookie 里会出现字面 `$1`。
String mergeSetCookies(String base, Iterable<String> setCookies) {
  String out = base.trim();
  for (final String line in setCookies) {
    final String pair = line.split(';').first.trim();
    final int eq = pair.indexOf('=');
    if (eq <= 0) {
      continue;
    }
    final String key = pair.substring(0, eq).trim();
    if (key.isEmpty) {
      continue;
    }
    final String value = pair.substring(eq + 1).trim();
    final RegExp reg = RegExp(
      '(^|;\\s*)${RegExp.escape(key)}=[^;]*',
      caseSensitive: false,
    );
    out = reg.hasMatch(out)
        ? out.replaceFirstMapped(
            reg,
            (Match m) => '${m.group(1) ?? ''}$key=$value',
          )
        : (out.isEmpty ? '$key=$value' : '$out; $key=$value');
  }
  return out;
}
