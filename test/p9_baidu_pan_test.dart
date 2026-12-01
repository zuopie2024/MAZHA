import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/baidu_session.dart';
import 'package:m3_catvod/catvod/pan_cookie.dart';
import 'package:m3_catvod/data/pan_qr_provider.dart';

BaiduProbeRaw raw(
  int status,
  String body, {
  List<String> setCookies = const <String>[],
}) {
  return BaiduProbeRaw(status: status, body: body, setCookies: setCookies);
}

void main() {
  group('pan_cookie', () {
    test('清洗：丢掉键名带 \$ 的坏键并统一分隔', () {
      expect(
        sanitizeCookie(r' BDUSS=a ; $1__puus=b ;BAIDUID=c; '),
        'BDUSS=a; BAIDUID=c',
      );
    });

    test('清洗：没有 = 的片段一并丢掉', () {
      expect(sanitizeCookie('BDUSS=a; garbage; =x'), 'BDUSS=a');
    });

    test('合并：同名大小写不敏感覆盖，不产生字面 \$1', () {
      final String merged = mergeSetCookies('BDUSS=old; BAIDUID=keep', <String>[
        'bduss=new; Path=/; HttpOnly',
      ]);
      expect(merged, 'bduss=new; BAIDUID=keep');
      expect(merged.contains(r'$1'), isFalse);
    });

    test('合并：新键追加，空基串直接成对', () {
      expect(mergeSetCookies('', <String>['STOKEN=1; Path=/']), 'STOKEN=1');
      expect(mergeSetCookies('A=1', <String>['B=2']), 'A=1; B=2');
    });
  });

  group('evaluateBaiduProbe', () {
    test('errno=0 为登录态，并从 result 取 uk', () {
      final BaiduSessionResult r = evaluateBaiduProbe(
        'BDUSS=x',
        raw(200, '{"errno":0,"result":{"bdstoken":"t","uk":"12345"}}'),
      );
      expect(r.valid, isTrue);
      expect(r.loggedIn, isTrue);
      expect(r.userId, '12345');
    });

    test('errno=-6 是明确未登录（不是网络错误）', () {
      final BaiduSessionResult r = evaluateBaiduProbe(
        'BDUSS=x',
        raw(200, '{"errno":-6,"result":{}}'),
      );
      expect(r.valid, isFalse);
      expect(r.unknown, isFalse);
    });

    test('5xx / 非 JSON 一律状态未知，不当成登出', () {
      expect(evaluateBaiduProbe('BDUSS=x', raw(502, '<html>')).valid, isNull);
      expect(evaluateBaiduProbe('BDUSS=x', raw(200, 'not json')).valid, isNull);
      expect(
        evaluateBaiduProbe('BDUSS=x', raw(200, '{"errno":-1}')).valid,
        isNull,
      );
    });

    test('Set-Cookie 合并进结果并标记 changed', () {
      final BaiduSessionResult r = evaluateBaiduProbe(
        'BDUSS=x',
        raw(
          200,
          '{"errno":0,"result":{"uk":"9"}}',
          setCookies: <String>['STOKEN=new; Path=/'],
        ),
      );
      expect(r.cookie, 'BDUSS=x; STOKEN=new');
      expect(r.changed, isTrue);
    });

    test('无新 cookie 时 changed=false（避免无意义回写）', () {
      final BaiduSessionResult r = evaluateBaiduProbe(
        'BDUSS=x; BAIDUID=y',
        raw(200, '{"errno":0,"result":{"uk":"9"}}'),
      );
      expect(r.changed, isFalse);
      expect(r.cookie, 'BDUSS=x; BAIDUID=y');
    });

    test('uk 缺失时用 uinfo 回退；非数字 uk 丢弃', () {
      expect(
        evaluateBaiduProbe(
          'BDUSS=x',
          raw(200, '{"errno":0,"result":{}}'),
          ukFromUinfo: ' 777 ',
        ).userId,
        '777',
      );
      expect(
        evaluateBaiduProbe(
          'BDUSS=x',
          raw(200, '{"errno":0,"result":{"uk":"abc"}}'),
        ).userId,
        '',
      );
    });
  });

  group('refreshBaiduSession', () {
    test('空 cookie 直接返回未知且不发请求', () async {
      int calls = 0;
      final BaiduSessionResult r = await refreshBaiduSession(
        '   ',
        probe: (String _) async {
          calls++;
          return raw(200, '{"errno":0}');
        },
      );
      expect(calls, 0);
      expect(r.valid, isNull);
      expect(r.cookie, '');
    });

    test('缺 uk 时自动补一次 uinfo 探测', () async {
      final BaiduSessionResult r = await refreshBaiduSession(
        'BDUSS=x',
        probe: (String _) async => raw(200, '{"errno":0,"result":{}}'),
        uinfoProbe: (String _) async =>
            raw(200, '{"errno":0,"result":{"uk":"4242"}}'),
      );
      expect(r.valid, isTrue);
      expect(r.userId, '4242');
    });

    test('uinfo 也不给 uk 时保留登录态但没有 userId', () async {
      final BaiduSessionResult r = await refreshBaiduSession(
        'BDUSS=x',
        probe: (String _) async => raw(200, '{"errno":0,"result":{}}'),
        uinfoProbe: (String _) async => raw(200, '{"errno":0,"result":{}}'),
      );
      expect(r.valid, isTrue);
      expect(r.userId, '');
    });

    test('探测抛错：cookie 原样返回、状态未知', () async {
      final BaiduSessionResult r = await refreshBaiduSession(
        'BDUSS=x',
        probe: (String _) async => throw const SocketSpyException(),
      );
      expect(r.valid, isNull);
      expect(r.cookie, 'BDUSS=x');
    });
  });

  group('BaiduCredential.isSessionCookie', () {
    test('只有 BDUSS 才算登录', () {
      expect(BaiduCredential.isSessionCookie('BAIDUID=1; BDUSS=abc'), isTrue);
      expect(BaiduCredential.isSessionCookie('BAIDUID=1'), isFalse);
      expect(BaiduCredential.isSessionCookie(''), isFalse);
    });
  });

  group('BaiduQrProvider', () {
    test('能力声明：网页扫码 + WebView，不伪造原生二维码', () {
      final BaiduQrProvider p = BaiduQrProvider();
      expect(p.id, 'baidu');
      expect(p.label, '百度网盘');
      expect(p.capability, PanQrCapability.webAssistedQr);
      expect(p.engine, PanQrEngine.webView);
    });

    test('request 给出官方登录地址，payload 为空（不伪造码串）', () async {
      final PanQrChallenge c = await BaiduQrProvider().request();
      expect(c.webLoginUri, 'https://pan.baidu.com/');
      expect(c.hasNativePayload, isFalse);
      expect(c.expiresAt, greaterThan(0));
    });

    test('poll：无凭据 pending，有凭据 authorized', () async {
      String? stored;
      final BaiduQrProvider p = BaiduQrProvider(
        readCredential: () async => stored,
      );
      final PanQrChallenge c = await p.request();
      expect((await p.poll(c)).state, PanQrState.pending);

      stored = 'BDUSS=x';
      final PanQrUpdate update = await p.poll(c);
      expect(update.state, PanQrState.authorized);
      expect(update.credential, 'BDUSS=x');
      expect(update.done, isTrue);
    });

    test('cancel 后 poll 立刻 cancelled 且不复活', () async {
      final BaiduQrProvider p = BaiduQrProvider(
        readCredential: () async => 'BDUSS=x',
      );
      final PanQrChallenge c = await p.request();
      await p.cancel(c);
      expect((await p.poll(c)).state, PanQrState.cancelled);
    });

    test('hasCredential：无凭据 false；校验 false 为 false；校验未知按有凭据', () async {
      expect(
        await BaiduQrProvider(readCredential: () async => null).hasCredential(),
        isFalse,
      );

      final BaiduQrProvider invalid = BaiduQrProvider(
        readCredential: () async => 'BDUSS=x',
        validate: (String _) async => false,
      );
      expect(await invalid.hasCredential(), isFalse);

      final BaiduQrProvider unknown = BaiduQrProvider(
        readCredential: () async => 'BDUSS=x',
        validate: (String _) async => null,
      );
      expect(await unknown.hasCredential(), isTrue);
    });

    test('signOut 清掉凭据', () async {
      bool cleared = false;
      final BaiduQrProvider p = BaiduQrProvider(
        clearCredential: () async => cleared = true,
      );
      await p.signOut();
      expect(cleared, isTrue);
    });
  });
}

/// 用一个自有异常代替 `dart:io` 的 SocketException，测试不必依赖平台实现。
class SocketSpyException implements Exception {
  const SocketSpyException();
}
