import 'dart:convert';
import 'dart:typed_data';

import 'aes_cbc.dart';

/// 订阅正文的「信封」形态。
///
/// TVBox 生态实际存在三类非常规正文，MAZHA 必须按字节而不是按 UTF-8 字符串处理：
/// 1. 图片马：图片二进制 + 8 位字母数字标记 + `**` + base64 配置（标记前的字节可能是任意二进制，
///    先按 UTF-8 解码会丢字节，base64 段也跟着坏掉）；
/// 2. `2423` 加密：`$#key#$` + AES-128-CBC 密文 + 13 字符 IV 的 hex 串；
/// 3. HTML 错误页：站点挂掉/被劫持时返回网页，必须与「配置为空」区分开。
enum SubscriptionEnvelope { plain, image, catvod2423 }

/// 订阅正文无法解析时的分类错误，`code` 供 UI 与日志使用。
class SubscriptionEnvelopeException implements Exception {
  const SubscriptionEnvelopeException(this.code);

  /// `htmlPayload`：服务器返回网页；`envelopeDecode`：图片马 base64 坏了；
  /// `unsupported2423`：加密配置解不开（key/iv/密文不符合规范）；
  /// `emptyPayload`：解出来的内容为空。
  final String code;

  @override
  String toString() => 'SubscriptionEnvelopeException($code)';
}

/// 是否为「看起来像网页」的正文（用于把 HTML 错误页与空配置区分开）。
bool looksLikeHtmlPayload(String text) {
  final head = text.trimLeft().toLowerCase();
  return head.startsWith('<!doctype html') || head.startsWith('<html');
}

/// 把订阅原始字节解成可 JSON 解析的文本。
///
/// 顺序与生态实现保持一致：剥 BOM → 首个非空白字节判断是否已是文本 → 图片马 →
/// HTML 分型 → `2423` 解密 → 控制字符转义与注释清理。
String decodeSubscriptionBytes(List<int> raw, {SubscriptionEnvelope? envelope}) {
  var bytes = Uint8List.fromList(raw);
  bytes = _stripBom(bytes);
  if (bytes.isEmpty) {
    throw const SubscriptionEnvelopeException('emptyPayload');
  }

  final first = _firstNonWhitespace(bytes);
  final bool textLike =
      first == 0x7b /* { */ || first == 0x5b /* [ */ || first == 0x2f /* / */ || first == 0x23 /* # */;

  if (!textLike) {
    final start = _imageEnvelopeStart(bytes);
    if (start != null) {
      final payload = <int>[
        for (var i = start; i < bytes.length; i++)
          if (!_isWhitespace(bytes[i])) bytes[i],
      ];
      Uint8List decoded;
      try {
        decoded = base64Decode(String.fromCharCodes(payload));
      } on FormatException {
        throw const SubscriptionEnvelopeException('envelopeDecode');
      }
      bytes = _stripBom(decoded);
    }
  }

  var text = utf8.decode(bytes, allowMalformed: true);
  if (looksLikeHtmlPayload(text)) {
    throw const SubscriptionEnvelopeException('htmlPayload');
  }

  if (text.trimLeft().toLowerCase().startsWith('2423')) {
    text = utf8.decode(_decrypt2423(bytes), allowMalformed: true);
    if (looksLikeHtmlPayload(text)) {
      throw const SubscriptionEnvelopeException('htmlPayload');
    }
  }

  final normalized = _normalize(bytes.isEmpty ? Uint8List(0) : Uint8List.fromList(utf8.encode(text)));
  final cleaned = utf8.decode(normalized, allowMalformed: true);
  if (cleaned.trim().isEmpty) {
    throw const SubscriptionEnvelopeException('emptyPayload');
  }
  return cleaned;
}

/// 判定正文形态（不含解码动作），供日志与测试使用。
SubscriptionEnvelope detectEnvelope(List<int> raw) {
  final bytes = _stripBom(Uint8List.fromList(raw));
  if (bytes.isEmpty) {
    return SubscriptionEnvelope.plain;
  }
  final first = _firstNonWhitespace(bytes);
  final textLike =
      first == 0x7b || first == 0x5b || first == 0x2f || first == 0x23;
  if (!textLike && _imageEnvelopeStart(bytes) != null) {
    return SubscriptionEnvelope.image;
  }
  final head = utf8.decode(bytes.take(256).toList(), allowMalformed: true).trimLeft().toLowerCase();
  if (head.startsWith('2423')) {
    return SubscriptionEnvelope.catvod2423;
  }
  return SubscriptionEnvelope.plain;
}

// ---- 图片马 ----

/// 返回 base64 段的起始下标：在 `8..len-2` 找 `**`，且其前 8 字节都是字母数字。
int? _imageEnvelopeStart(Uint8List bytes) {
  if (bytes.length < 10) {
    return null;
  }
  for (var i = 8; i < bytes.length - 1; i++) {
    if (bytes[i] == 0x2a && bytes[i + 1] == 0x2a) {
      var ok = true;
      for (var j = i - 8; j < i; j++) {
        if (!_isAlphanumeric(bytes[j])) {
          ok = false;
          break;
        }
      }
      if (ok) {
        return i + 2;
      }
    }
  }
  return null;
}

bool _isAlphanumeric(int byte) =>
    (byte >= 0x30 && byte <= 0x39) || (byte >= 0x41 && byte <= 0x5a) || (byte >= 0x61 && byte <= 0x7a);

// ---- 2423 加密订阅 ----

Uint8List _decrypt2423(Uint8List bytes) {
  final hex = String.fromCharCodes(bytes.where((b) => !_isWhitespace(b))).trim();
  final data = _hexDecode(hex);
  if (data == null || data.length < 20) {
    throw const SubscriptionEnvelopeException('unsupported2423');
  }
  // 明文以 `$#` 开头，紧随其后是 key，key 之后是 `#$`，末尾 13 字节是 IV。
  if (data[0] != 0x24 || data[1] != 0x23) {
    throw const SubscriptionEnvelopeException('unsupported2423');
  }
  final ivStart = data.length - 13;
  if (ivStart <= 3) {
    throw const SubscriptionEnvelopeException('unsupported2423');
  }
  int? keyEnd;
  for (var i = 2; i < ivStart - 1; i++) {
    if (data[i] == 0x23 && data[i + 1] == 0x24) {
      keyEnd = i;
      break;
    }
  }
  if (keyEnd == null) {
    throw const SubscriptionEnvelopeException('unsupported2423');
  }
  final key = _padded(data.sublist(2, keyEnd));
  final iv = _padded(data.sublist(ivStart));
  if (key == null || iv == null) {
    throw const SubscriptionEnvelopeException('unsupported2423');
  }
  try {
    final plain = AesCbc.decrypt(
      key: key,
      iv: iv,
      ciphertext: data.sublist(keyEnd + 2, ivStart),
    );
    return _stripBom(plain);
  } on FormatException {
    throw const SubscriptionEnvelopeException('unsupported2423');
  }
}

/// 大写转小写，再用 `'0'` 补齐到 16 字节；超过 16 字节视为不合法。
Uint8List? _padded(List<int> text) {
  if (text.length > 16) {
    return null;
  }
  final out = Uint8List(16)..fillRange(0, 16, 0x30);
  for (var i = 0; i < text.length; i++) {
    final b = text[i];
    out[i] = (b >= 0x41 && b <= 0x5a) ? b + 0x20 : b;
  }
  return out;
}

Uint8List? _hexDecode(String text) {
  if (text.isEmpty || text.length.isOdd) {
    return null;
  }
  final out = Uint8List(text.length ~/ 2);
  for (var i = 0; i < out.length; i++) {
    final hi = _hexValue(text.codeUnitAt(i * 2));
    final lo = _hexValue(text.codeUnitAt(i * 2 + 1));
    if (hi < 0 || lo < 0) {
      return null;
    }
    out[i] = (hi << 4) | lo;
  }
  return out;
}

int _hexValue(int c) {
  if (c >= 0x30 && c <= 0x39) return c - 0x30;
  if (c >= 0x61 && c <= 0x66) return c - 0x61 + 10;
  if (c >= 0x41 && c <= 0x46) return c - 0x41 + 10;
  return -1;
}

// ---- 文本清理 ----

/// Gson 系客户端接受字符串里的裸换行/制表符，严格 JSON 不接受：这里转成 `\uXXXX`。
/// 同时把字符串外的 `#`、`//`、`/* */` 注释替换成空格。
///
/// 控制字符会变长（1 字节 → 6 字节），因此不能原地改，必须重建缓冲区。
Uint8List _normalize(Uint8List input) {
  final out = BytesBuilder(copy: false);
  var quoted = false;
  var i = 0;
  while (i < input.length) {
    final byte = input[i];
    if (quoted) {
      if (byte == 0x5c /* \ */) {
        out.addByte(byte);
        if (i + 1 < input.length) {
          out.addByte(input[i + 1]);
        }
        i += 2;
        continue;
      }
      if (byte == 0x22) {
        quoted = false;
        out.addByte(byte);
        i++;
        continue;
      }
      if (byte < 0x20) {
        out.add(utf8.encode('\\u${byte.toRadixString(16).padLeft(4, '0')}'));
        i++;
        continue;
      }
      out.addByte(byte);
      i++;
      continue;
    }
    if (byte == 0x22) {
      quoted = true;
      out.addByte(byte);
      i++;
      continue;
    }
    final next = i + 1 < input.length ? input[i + 1] : 0;
    if (byte == 0x23 || (byte == 0x2f && next == 0x2f)) {
      while (i < input.length && input[i] != 0x0a && input[i] != 0x0d) {
        i++;
      }
      out.addByte(0x20);
      continue;
    }
    if (byte == 0x2f && next == 0x2a) {
      i += 2;
      while (i < input.length - 1 && !(input[i] == 0x2a && input[i + 1] == 0x2f)) {
        i++;
      }
      if (i < input.length - 1) {
        i += 2;
      }
      out.addByte(0x20);
      continue;
    }
    out.addByte(byte);
    i++;
  }
  return out.takeBytes();
}

Uint8List _stripBom(Uint8List bytes) {
  if (bytes.length >= 3 && bytes[0] == 0xef && bytes[1] == 0xbb && bytes[2] == 0xbf) {
    return Uint8List.sublistView(bytes, 3);
  }
  return bytes;
}

int _firstNonWhitespace(Uint8List bytes) {
  for (final b in bytes) {
    if (!_isWhitespace(b)) {
      return b;
    }
  }
  return -1;
}

bool _isWhitespace(int byte) => byte == 9 || byte == 10 || byte == 13 || byte == 32;
