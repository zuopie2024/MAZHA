import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/common/idna.dart';

void main() {
  test('punycode：饭太硬 → xn--sss604efuw', () {
    expect(punycodeLabel('饭太硬'), 'xn--sss604efuw');
  });

  test('punycode：纯 ASCII 标签原样小写', () {
    expect(punycodeLabel('WWW'), 'www');
  });

  test('归一化：中文域名 + 无协议', () {
    expect(
      normalizeSubscriptionUrl('饭太硬.cc/tv'),
      'http://xn--sss604efuw.cc/tv',
    );
  });

  test('归一化：带 www 与协议（用户真实输入）', () {
    expect(
      normalizeSubscriptionUrl('http://www.饭太硬.cc/tv'),
      'http://www.xn--sss604efuw.cc/tv',
    );
  });

  test('归一化：纯 ASCII 地址保持原样', () {
    expect(
      normalizeSubscriptionUrl('https://raw.liucn.cc/box/m.json'),
      'https://raw.liucn.cc/box/m.json',
    );
  });

  test('归一化：首尾空白被去掉', () {
    expect(
      normalizeSubscriptionUrl('  http://example.com/tv  '),
      'http://example.com/tv',
    );
  });
}
