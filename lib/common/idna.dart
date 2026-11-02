/// 中文域名 → punycode（IDNA ASCII 形式）。
///
/// Dart 的 `Uri` 不会替你把非 ASCII 主机名转成 punycode，
/// 直接拿 `http://饭太硬.cc/tv` 去请求会失败（也解释了我们之前把
/// 饭太硬.cc 写成 xn--sss604efuw.**com** 就再也连不上的问题）。
library;

const _base = 36;
const _tMin = 1;
const _tMax = 26;
const _skew = 38;
const _damp = 700;
const _initialBias = 72;
const _initialN = 128;

int _adapt(int delta, int numPoints, bool firstTime) {
  var value = firstTime ? delta ~/ _damp : delta ~/ 2;
  value += value ~/ numPoints;
  var k = 0;
  while (value > ((_base - _tMin) * _tMax) ~/ 2) {
    value ~/= (_base - _tMin);
    k += _base;
  }
  return k + (((_base - _tMin + 1) * value) ~/ (value + _skew));
}

int _digit(int value) => value < 26 ? 0x61 + value : 0x30 + (value - 26);

/// 单个标签编码：`饭太硬` → `xn--sss604efuw`。
String punycodeLabel(String label) {
  if (!label.runes.any((rune) => rune >= 0x80)) {
    return label.toLowerCase();
  }
  final codePoints = label.runes.toList(growable: false);
  final out = StringBuffer();
  final basic = codePoints.where((rune) => rune < 0x80).toList(growable: false);
  for (final rune in basic) {
    out.writeCharCode(rune);
  }
  var handled = basic.length;
  final basicCount = basic.length;
  if (basicCount > 0) {
    out.write('-');
  }
  var n = _initialN;
  var delta = 0;
  var bias = _initialBias;

  while (handled < codePoints.length) {
    var next = 0x7FFFFFFF;
    for (final rune in codePoints) {
      if (rune >= n && rune < next) {
        next = rune;
      }
    }
    delta += (next - n) * (handled + 1);
    n = next;
    for (final rune in codePoints) {
      if (rune < n) {
        delta++;
      }
      if (rune == n) {
        var q = delta;
        for (var k = _base; ; k += _base) {
          final t = k <= bias
              ? _tMin
              : (k >= bias + _tMax ? _tMax : k - bias);
          if (q < t) {
            break;
          }
          out.writeCharCode(_digit(t + (q - t) % (_base - t)));
          q = (q - t) ~/ (_base - t);
        }
        out.writeCharCode(_digit(q));
        bias = _adapt(delta, handled + 1, handled == basicCount);
        delta = 0;
        handled++;
      }
    }
    delta++;
    n++;
  }
  return 'xn--${out.toString()}';
}

/// 整机主机名编码：逐标签处理，ASCII 标签原样小写。
String toAsciiHost(String host) {
  if (host.isEmpty) {
    return host;
  }
  return host.split('.').map(punycodeLabel).join('.');
}

/// 归一化用户填的订阅地址：
/// - 没写协议就补 `http://`；
/// - 中文域名转 punycode（否则请求必失败）；
/// - 去掉首尾空白，保留原有路径与查询。
///
/// 注意：不用 `Uri` 取 host —— Dart 会把非 ASCII 主机名字节化，
/// 拿到的 host 已经不是中文字符了，判断会漏。这里直接按字符串拆。
String normalizeSubscriptionUrl(String input) {
  var text = input.trim();
  if (text.isEmpty) {
    return text;
  }
  if (!RegExp('^[a-zA-Z][a-zA-Z0-9+.-]*://').hasMatch(text)) {
    text = 'http://$text';
  }
  final match = RegExp(
    r'^([a-zA-Z][a-zA-Z0-9+.-]*)://([^/?#]*)(.*)$',
    dotAll: true,
  ).firstMatch(text);
  if (match == null) {
    return text;
  }
  final scheme = match.group(1)!;
  final authority = match.group(2)!;
  final rest = match.group(3)!;
  if (!authority.runes.any((rune) => rune >= 0x80)) {
    return text;
  }
  var userinfo = '';
  var hostPort = authority;
  final at = authority.lastIndexOf('@');
  if (at >= 0) {
    userinfo = authority.substring(0, at + 1);
    hostPort = authority.substring(at + 1);
  }
  var port = '';
  final colon = hostPort.lastIndexOf(':');
  if (colon >= 0 && !hostPort.contains(']')) {
    port = hostPort.substring(colon);
    hostPort = hostPort.substring(0, colon);
  }
  return '$scheme://$userinfo${toAsciiHost(hostPort)}$port$rest';
}
