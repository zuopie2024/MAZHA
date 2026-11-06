import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/pan_identity.dart';

void main() {
  const String fid = 'af6cb87fe8e344dea4080e589641ab40';

  group('夸克规范身份', () {
    test('分享链接与自有盘链接归一为同一个身份', () {
      final String? fromShare = panCanonicalId('quark://2a313c90d4d4/$fid');
      final String? fromOwn = panCanonicalId('quarkown://$fid');

      expect(fromShare, 'quark:file:$fid');
      expect(fromOwn, 'quark:file:$fid');
      expect(fromShare, fromOwn);
      expect(isCanonicalPanId(fromShare!), isTrue);
    });

    test('普通 HTTP 地址不会被误判成夸克资源', () {
      expect(panCanonicalId('https://example.com/a/$fid'), isNull);
      expect(panCanonicalId('http://hhjx.hhplayer.com/p/1.html'), isNull);
      expect(isPanResource('https://example.com/$fid'), isFalse);
    });

    test('缺字段或格式异常的夸克地址安全返回 null', () {
      expect(panCanonicalId(''), isNull);
      expect(panCanonicalId('   '), isNull);
      expect(panCanonicalId('quark://'), isNull);
      expect(panCanonicalId('quark://$fid'), isNull); // 没有 pwdId
      expect(panCanonicalId('quark://pwd/'), isNull); // fid 为空
      expect(panCanonicalId('quarkown://'), isNull);
      expect(panCanonicalId('quarkown://../etc/passwd'), isNull);
      expect(panCanonicalId('quark://pwd/short'), isNull); // 不足 8 位
    });

    test('带查询串的地址只取 fid', () {
      expect(panCanonicalId('quark://pwd/$fid?from=share'), 'quark:file:$fid');
      expect(panFileId('quarkown://$fid#t=1'), fid);
    });

    test('非规范值不被认作规范身份', () {
      expect(isCanonicalPanId('quark:file:'), isFalse);
      expect(isCanonicalPanId('quark:file:bad/../'), isFalse);
    });
  });
}
