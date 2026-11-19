import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/config/aes_cbc.dart';
import 'package:m3_catvod/config/subscription_envelope.dart';

List<int> _hex(String text) {
  final out = <int>[];
  for (var i = 0; i < text.length; i += 2) {
    out.add(int.parse(text.substring(i, i + 2), radix: 16));
  }
  return out;
}

String _toHex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

/// 合成一个 2423 形态的订阅正文（格式与 TVBox `$#key#$` + 密文 + 13 字符 IV 一致）。
///
/// 注意：这是**合成 fixture**，只用于验证解码逻辑，不代表真实站点的密文。
String build2423(String json, {String key = '2b7e151628aed2a6', String iv = '0102030405060'}) {
  final keyBytes = Uint8List.fromList(utf8.encode(key));
  final ivBytes = Uint8List.fromList(utf8.encode(iv));
  expect(keyBytes.length, 16);
  expect(ivBytes.length, 13);
  final cipher = AesCbc.encrypt(
    key: keyBytes,
    iv: Uint8List.fromList([...ivBytes, 0x30, 0x30, 0x30]),
    plaintext: utf8.encode(json),
  );
  final body = <int>[
    0x24, 0x23, // $#
    ...keyBytes,
    0x23, 0x24, // #$
    ...cipher,
    ...ivBytes,
  ];
  return _toHex(body);
}

void main() {
  group('AesCbc', () {
    test('NIST SP 800-38A AES-128-CBC 向量可解', () {
      final plain = AesCbc.decrypt(
        key: _hex('2b7e151628aed2a6abf7158809cf4f3c'),
        iv: _hex('000102030405060708090a0b0c0d0e0f'),
        ciphertext: _hex('7649abac8119b246cee98e9b12e9197d'),
        unpad: false,
      );
      expect(_toHex(plain), '6bc1bee22e409f96e93d7e117393172a');
    });

    test('加密后能解回原文（PKCS7 去填充生效）', () {
      final key = _hex('000102030405060708090a0b0c0d0e0f');
      final iv = _hex('0f0e0d0c0b0a09080706050403020100');
      const text = '{"sites":[{"key":"a","name":"A"}]}';
      final cipher = AesCbc.encrypt(key: key, iv: iv, plaintext: utf8.encode(text));
      expect(cipher.length % 16, 0);
      final back = AesCbc.decrypt(key: key, iv: iv, ciphertext: cipher);
      expect(utf8.decode(back), text);
    });

    test('非法填充被拒绝', () {
      final key = _hex('000102030405060708090a0b0c0d0e0f');
      final iv = _hex('0f0e0d0c0b0a09080706050403020100');
      final cipher = AesCbc.encrypt(key: key, iv: iv, plaintext: const []);
      cipher[cipher.length - 1] = 0x05;
      expect(
        () => AesCbc.decrypt(key: key, iv: iv, ciphertext: cipher),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('SubscriptionEnvelope', () {
    test('普通 JSON 原样通过', () {
      const body = '{"sites":[{"key":"a"}]}';
      expect(decodeSubscriptionBytes(utf8.encode(body)), body);
      expect(detectEnvelope(utf8.encode(body)), SubscriptionEnvelope.plain);
    });

    test('图片马：图片字节 + 8 位标记 + ** + base64 能解出配置', () {
      const json = '{"sites":[{"key":"img","name":"图片马"}]}';
      final bytes = <int>[
        0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, // PNG 头（二进制）
        0xde, 0xad, 0xbe, 0xef,
        ...'abcd1234'.codeUnits,
        0x2a, 0x2a, // **
        ...base64Encode(utf8.encode(json)).codeUnits,
      ];
      expect(detectEnvelope(bytes), SubscriptionEnvelope.image);
      expect(decodeSubscriptionBytes(bytes), json);
    });

    test('图片马标记前不是 8 位字母数字 → 不误判', () {
      final bytes = <int>[
        0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a,
        0xff, 0x00, 0x01, 0x02,
        ...'ab-d1234'.codeUnits,
        0x2a, 0x2a,
        ...base64Encode(utf8.encode('{"sites":[]}')).codeUnits,
      ];
      expect(detectEnvelope(bytes), isNot(SubscriptionEnvelope.image));
    });

    test('HTML 错误页抛 htmlPayload', () {
      final bytes = utf8.encode('<!DOCTYPE html><html><body>404</body></html>');
      expect(
        () => decodeSubscriptionBytes(bytes),
        throwsA(isA<SubscriptionEnvelopeException>().having((e) => e.code, 'code', 'htmlPayload')),
      );
    });

    test('2423 加密配置能解出 JSON', () {
      const json = '{"sites":[{"key":"enc","name":"加密源"}],"parses":[]}';
      final hex = build2423(json);
      expect(hex.startsWith('2423'), isTrue);
      expect(detectEnvelope(utf8.encode(hex)), SubscriptionEnvelope.catvod2423);
      expect(decodeSubscriptionBytes(utf8.encode(hex)), json);
    });

    test('2423 结构不合法抛 unsupported2423', () {
      const broken = '2423deadbeef';
      expect(
        () => decodeSubscriptionBytes(utf8.encode(broken)),
        throwsA(isA<SubscriptionEnvelopeException>().having((e) => e.code, 'code', 'unsupported2423')),
      );
    });

    test('注释与字符串内控制字符被清理而不破坏 JSON', () {
      final bytes = utf8.encode('// 头部注释\n{"name":"a\tb"} /* 尾部 */ # 行尾');
      final text = decodeSubscriptionBytes(bytes);
      expect(text.contains('//'), isFalse);
      expect(text.contains('/*'), isFalse);
      expect(text.contains('\\u0009'), isTrue);
      final decoded = jsonDecode(text) as Map<String, dynamic>;
      expect(decoded['name'], 'a\tb');
    });

    test('空正文抛 emptyPayload', () {
      expect(
        () => decodeSubscriptionBytes(const <int>[]),
        throwsA(isA<SubscriptionEnvelopeException>().having((e) => e.code, 'code', 'emptyPayload')),
      );
    });
  });
}
