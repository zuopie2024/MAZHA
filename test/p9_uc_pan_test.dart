import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:m3_catvod/catvod/baidu_session.dart' show BaiduProbeRaw;
import 'package:m3_catvod/catvod/uc_session.dart';
import 'package:m3_catvod/data/pan_qr_provider.dart';

BaiduProbeRaw _raw(
  String body, {
  int status = 200,
  List<String> set = const <String>[],
}) => BaiduProbeRaw(status: status, body: body, setCookies: set);

void main() {
  group('evaluateUcProbe', () {
    test('200 + code 0 是登录态，并吸收新 Cookie', () {
      final UcSessionResult r = evaluateUcProbe(
        '__pus=guest',
        _raw(
          jsonEncode(<String, Object?>{'code': 0, 'data': <String, Object?>{}}),
          set: <String>['__puus=abc123; Path=/; Domain=.uc.cn'],
        ),
      );
      expect(r.valid, isTrue);
      expect(r.loggedIn, isTrue);
      expect(r.cookie.contains('__puus=abc123'), isTrue);
      expect(r.changed, isTrue);
    });

    test('401 是明确访客（不是未知）', () {
      final UcSessionResult r = evaluateUcProbe(
        '__puus=x',
        _raw('', status: 401),
      );
      expect(r.valid, isFalse);
    });

    test('code 31001 也是访客', () {
      final UcSessionResult r = evaluateUcProbe(
        '__puus=x',
        _raw(jsonEncode(<String, Object?>{'code': 31001})),
      );
      expect(r.valid, isFalse);
    });

    test('5xx / 非 JSON 不当成登出（状态未知）', () {
      expect(
        evaluateUcProbe(
          '__puus=x',
          _raw('<html>bad gateway</html>', status: 502),
        ).valid,
        isNull,
      );
      expect(evaluateUcProbe('__puus=x', _raw('')).valid, isNull);
    });

    test('形态异常但有昵称 → 按登录态', () {
      final UcSessionResult r = evaluateUcProbe(
        '__puus=x',
        _raw(jsonEncode(<String, Object?>{'code': 999})),
        nickname: '小明',
      );
      expect(r.valid, isTrue);
      expect(r.nickname, '小明');
    });

    test('没有新 Set-Cookie 时 changed 为 false', () {
      final UcSessionResult r = evaluateUcProbe(
        '__puus=x',
        _raw(jsonEncode(<String, Object?>{'code': 0})),
      );
      expect(r.changed, isFalse);
    });
  });

  group('refreshUcSession', () {
    test('空 Cookie 不发请求', () async {
      int calls = 0;
      final UcSessionResult r = await refreshUcSession(
        '   ',
        probe: (String c) async {
          calls++;
          return _raw('');
        },
      );
      expect(calls, 0);
      expect(r.valid, isNull);
    });

    test('会员接口返回 200/code 0 就不再打账号信息接口', () async {
      int info = 0;
      final UcSessionResult r = await refreshUcSession(
        '__puus=x',
        probe: (String c) async =>
            _raw(jsonEncode(<String, Object?>{'code': 0})),
        infoProbe: (String c) async {
          info++;
          return _raw('{}');
        },
      );
      expect(r.valid, isTrue);
      expect(info, 0);
    });

    test('会员接口形态异常时用账号信息接口复核', () async {
      final UcSessionResult r = await refreshUcSession(
        '__puus=x',
        probe: (String c) async => _raw('<html>', status: 500),
        infoProbe: (String c) async => _raw(
          jsonEncode(<String, Object?>{
            'data': <String, Object?>{'nickname': '阿U'},
          }),
        ),
      );
      expect(r.valid, isTrue);
      expect(r.nickname, '阿U');
    });

    test('探测抛错 → Cookie 原样、状态未知', () async {
      final UcSessionResult r = await refreshUcSession(
        '__puus=keep',
        probe: (String c) async => throw StateError('boom'),
      );
      expect(r.cookie, '__puus=keep');
      expect(r.valid, isNull);
      expect(r.changed, isFalse);
    });
  });

  group('UcCredential', () {
    test('只有 __puus= 才算会话 Cookie', () {
      expect(UcCredential.isSessionCookie('__puus=abc; PUVID=1'), isTrue);
      expect(UcCredential.isSessionCookie('__pus=guest; PUVID=1'), isFalse);
    });
  });

  group('UcQrProvider', () {
    test('id / label / 引擎 / 能力如实声明网页登录', () {
      final UcQrProvider p = UcQrProvider();
      expect(p.id, 'uc');
      expect(p.label, 'UC网盘');
      expect(p.engine, PanQrEngine.webView);
      expect(p.capability, PanQrCapability.webAssistedQr);
    });

    test('request 给官方登录地址、payload 为空（不伪造码串）', () async {
      final UcQrProvider p = UcQrProvider();
      final PanQrChallenge c = await p.request();
      expect(c.webLoginUri, 'https://drive.uc.cn/');
      expect(c.payload, isEmpty);
      expect(c.token, isEmpty);
    });

    test('poll 无凭据 pending、有凭据 authorized', () async {
      String? stored;
      final UcQrProvider p = UcQrProvider(readCredential: () async => stored);
      final PanQrChallenge c = await p.request();
      expect((await p.poll(c)).state, PanQrState.pending);
      stored = '__puus=abc';
      expect((await p.poll(c)).state, PanQrState.authorized);
    });

    test('hasCredential：无凭据 false、校验 false 为 false、校验未知按有凭据', () async {
      final UcQrProvider none = UcQrProvider(readCredential: () async => null);
      expect(await none.hasCredential(), isFalse);

      final UcQrProvider bad = UcQrProvider(
        readCredential: () async => '__puus=x',
        validate: (String c) async => false,
      );
      expect(await bad.hasCredential(), isFalse);

      final UcQrProvider flaky = UcQrProvider(
        readCredential: () async => '__puus=x',
        validate: (String c) async => null,
      );
      expect(await flaky.hasCredential(), isTrue);
    });

    test('cancel 后 poll 立刻 cancelled', () async {
      final UcQrProvider p = UcQrProvider(readCredential: () async => null);
      final PanQrChallenge c = await p.request();
      await p.cancel(c);
      expect((await p.poll(c)).state, PanQrState.cancelled);
    });

    test('signOut 清凭据', () async {
      bool cleared = false;
      final UcQrProvider p = UcQrProvider(
        readCredential: () async => '__puus=x',
        clearCredential: () async => cleared = true,
      );
      await p.signOut();
      expect(cleared, isTrue);
    });
  });
}
