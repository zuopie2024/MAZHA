import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/vod_ref.dart';

/// P3-2 / N3：来源选择里只显示可安全展示的资源摘要。
///
/// 站源 `vodId` 可能是网盘分享链接，直接展示等于把分享码抄给用户。
void main() {
  group('describeVodRef', () {
    test('普通站源 ID 原样返回', () {
      expect(describeVodRef('68133'), '68133');
      expect(describeVodRef('94.html'), '94.html');
      expect(describeVodRef('/voddetail/95997.html'), '/voddetail/95997.html');
    });

    test('空值返回空串，不抛异常', () {
      expect(describeVodRef(''), '');
      expect(describeVodRef('   '), '');
    });

    test('网盘分享链接只留域名与标识长度', () {
      expect(
        describeVodRef('https://pan.quark.cn/s/abcdef123456'),
        'pan.quark.cn · 12 位',
      );
    });

    test('查询串（分享码）被丢弃，不进入展示文本', () {
      final text = describeVodRef(
        'https://pan.quark.cn/s/abcdef?pwd=SECRET123&fid=abc',
      );
      expect(text, 'pan.quark.cn · 6 位');
      expect(text.contains('SECRET123'), isFalse);
      expect(text.contains('pwd'), isFalse);
      expect(text.contains('fid'), isFalse);
      expect(text.contains('?'), isFalse);
    });

    test('自定义协议保留协议名与标识长度', () {
      expect(describeVodRef('quarkown://abc/def'), 'abc · 3 位');
    });

    test('无路径的链接退回主机名 + 整串长度', () {
      final text = describeVodRef('https://example.com');
      expect(text.startsWith('example.com'), isTrue);
      expect(text.contains('://'), isFalse);
    });
  });
}
