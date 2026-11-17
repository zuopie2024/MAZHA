import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/aliyun_web_login.dart';

void main() {
  group('AliyunWebLoginProbe.cookieNames', () {
    test('拆出名字并丢弃全部值', () {
      final Set<String> names =
          AliyunWebLoginProbe.cookieNames('cookie2=abc123; _tb_token_=xyz789; t=42');
      expect(names, <String>{'cookie2', '_tb_token_', 't'});
      // 名字集合里不允许出现任何值片段。
      expect(names.any((String n) => n.contains('abc123')), isFalse);
      expect(names.any((String n) => n.contains('xyz789')), isFalse);
    });

    test('空串与多余分隔符不产生空名字', () {
      expect(AliyunWebLoginProbe.cookieNames(''), isEmpty);
      expect(AliyunWebLoginProbe.cookieNames(' ; ;'), isEmpty);
      expect(AliyunWebLoginProbe.cookieNames('a=1;;b=2'), <String>{'a', 'b'});
    });
  });

  group('AliyunWebLoginProbe.looksAuthorized', () {
    test('登录后才下发的 Cookie 名命中即为已登录', () {
      expect(AliyunWebLoginProbe.looksAuthorized('foo=1; LOGIN-TOKEN=v'), isTrue);
      expect(AliyunWebLoginProbe.looksAuthorized('__cn_logon__=v'), isTrue);
      expect(AliyunWebLoginProbe.looksAuthorized('csg=v'), isTrue);
    });

    test('未登录也会出现的 cookie2/_tb_token_ 不得误判为已登录', () {
      // 2026-11-17 真机实测的未登录 Cookie 集合。
      const String preLogin = 'XSRF-TOKEN=a; _samesite_flag_=b; _tb_token_=c;'
          '_uab_collina=d; arms_uid=e; cookie2=f; t=g; tfstk=h';
      expect(AliyunWebLoginProbe.looksAuthorized(preLogin), isFalse);
    });

    test('只有风控/指纹类 Cookie 时不算登录', () {
      expect(AliyunWebLoginProbe.looksAuthorized('XSRF-TOKEN=v; t=1; ck=2'), isFalse);
      expect(AliyunWebLoginProbe.looksAuthorized(''), isFalse);
    });

    test('值里出现会话名不会误判（只看 Cookie 名）', () {
      expect(AliyunWebLoginProbe.looksAuthorized('note=cookie2'), isFalse);
    });
  });

  group('AliyunWebLoginProbe.namesForLog', () {
    test('只输出排序后的名字，不含任何值', () {
      final String line =
          AliyunWebLoginProbe.namesForLog('b=secret-value; a=token-value');
      expect(line, 'a,b');
      expect(line.contains('secret-value'), isFalse);
      expect(line.contains('token-value'), isFalse);
    });
  });

  group('AliyunWebLoginProbe.loginUrl', () {
    test('使用官方登录页与官方应用参数，不含自造风控参数', () {
      final Uri uri = Uri.parse(AliyunWebLoginProbe.loginUrl(rnd: 123456));
      expect(uri.host, 'passport.aliyundrive.com');
      expect(uri.path, '/mini_login.htm');
      expect(uri.queryParameters['appName'], 'aliyun_drive');
      expect(uri.queryParameters['appEntrance'], 'web');
      expect(uri.queryParameters['isMobile'], 'false');
      expect(uri.queryParameters['rnd'], '123456');
      // 不允许出现 Baxia 风控字段。
      expect(uri.queryParameters.containsKey('umidToken'), isFalse);
      expect(uri.queryParameters.containsKey('uab'), isFalse);
    });

    test('未指定 rnd 时自动生成时间戳', () {
      final Uri uri = Uri.parse(AliyunWebLoginProbe.loginUrl());
      expect(int.tryParse(uri.queryParameters['rnd'] ?? ''), isNotNull);
    });
  });

  test('阻断说明是稳定常量且指向 refresh_token 不会被交付', () {
    expect(AliyunWebLoginProbe.noOfficialExchange, contains('refresh_token'));
    expect(AliyunWebLoginProbe.sessionCookieNames, contains('LOGIN-TOKEN'));
    expect(AliyunWebLoginProbe.preLoginCookieNames, contains('cookie2'));
  });
}
