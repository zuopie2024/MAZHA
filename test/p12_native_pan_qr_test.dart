import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/pan_qr_http.dart';
import 'package:m3_catvod/data/native_pan_qr.dart';
import 'package:m3_catvod/data/pan_qr_provider.dart';

class _FakeQrHttp implements PanQrHttp {
  final Map<String, List<PanQrHttpResponse>> _queues =
      <String, List<PanQrHttpResponse>>{};
  final Map<String, String> _cookies = <String, String>{};

  void enqueue(String host, String path, PanQrHttpResponse response) {
    (_queues['$host$path'] ??= <PanQrHttpResponse>[]).add(response);
  }

  void setCookie(String name, String value) {
    _cookies[name] = value;
  }

  @override
  Map<String, String> get cookies => _cookies;

  @override
  void clearSession() => _cookies.clear();

  @override
  Future<PanQrHttpResponse> send(
    Uri uri, {
    String method = 'GET',
    Map<String, String> headers = const <String, String>{},
    String? body,
    bool followRedirects = true,
    int maxRedirects = 6,
    Duration timeout = const Duration(seconds: 12),
  }) async {
    final List<PanQrHttpResponse>? queue = _queues['${uri.host}${uri.path}'];
    if (queue == null || queue.isEmpty) {
      throw StateError('unexpected request: ${uri.host}${uri.path}');
    }
    if (queue.length == 1) {
      return queue.first;
    }
    return queue.removeAt(0);
  }
}

PanQrHttpResponse _json(String host, Object body) {
  return PanQrHttpResponse(
    uri: Uri.https(host, '/'),
    statusCode: 200,
    bytes: utf8.encode(jsonEncode(body)),
  );
}

void main() {
  group('原生网盘扫码协议', () {
    test('阿里云盘二维码轮询从 pending 到 authorized 并保存 refresh token', () async {
      final _FakeQrHttp http = _FakeQrHttp();
      http.enqueue(
        'passport.aliyundrive.com',
        '/newlogin/qrcode/generate.do',
        _json('passport.aliyundrive.com', <String, Object>{
          'content': <String, Object>{
            'success': true,
            'data': <String, Object>{
              'codeContent': 'alipan://qr-content',
              'ck': 'ck-value',
              't': 't-value',
            },
          },
        }),
      );
      http.enqueue(
        'passport.aliyundrive.com',
        '/newlogin/qrcode/query.do',
        _json('passport.aliyundrive.com', <String, Object>{
          'content': <String, Object>{
            'data': <String, Object>{'qrCodeStatus': 'NEW'},
          },
        }),
      );
      http.enqueue(
        'passport.aliyundrive.com',
        '/newlogin/qrcode/query.do',
        _json('passport.aliyundrive.com', <String, Object>{
          'content': <String, Object>{
            'data': <String, Object>{'qrCodeStatus': 'SCANNED'},
          },
        }),
      );
      final String bizExt = base64Encode(
        utf8.encode(
          jsonEncode(<String, Object>{
            'pds_login_result': <String, Object>{
              'refreshToken': 'refresh-token-0123456789',
            },
          }),
        ),
      );
      http.enqueue(
        'passport.aliyundrive.com',
        '/newlogin/qrcode/query.do',
        _json('passport.aliyundrive.com', <String, Object>{
          'content': <String, Object>{
            'data': <String, Object>{
              'qrCodeStatus': 'CONFIRMED',
              'bizExt': bizExt,
            },
          },
        }),
      );
      String? saved;
      final AliyunNativeQrProvider provider = AliyunNativeQrProvider(
        http: http,
        saveCredential: (String credential) async => saved = credential,
      );

      final PanQrChallenge challenge = await provider.request();
      expect(challenge.payload, 'alipan://qr-content');
      expect(challenge.data['t'], 't-value');
      expect(challenge.data['ck'], 'ck-value');
      expect((await provider.poll(challenge)).state, PanQrState.pending);
      expect((await provider.poll(challenge)).state, PanQrState.scanned);
      final PanQrUpdate authorized = await provider.poll(challenge);
      expect(authorized.state, PanQrState.authorized);
      expect(authorized.credential, 'refresh-token-0123456789');
      expect(saved, 'refresh-token-0123456789');
    });

    test('夸克二维码授权后返回包含 __puus 的 Cookie', () async {
      final _FakeQrHttp http = _FakeQrHttp();
      http.enqueue(
        'uop.quark.cn',
        '/cas/ajax/getTokenForQrcodeLogin',
        _json('uop.quark.cn', <String, Object>{
          'status': 2000000,
          'data': <String, Object>{
            'members': <String, Object>{'token': 'quark-token'},
          },
        }),
      );
      http.enqueue(
        'uop.quark.cn',
        '/cas/ajax/getServiceTicketByQrcodeToken',
        _json('uop.quark.cn', <String, Object>{'status': 50004001}),
      );
      http.enqueue(
        'uop.quark.cn',
        '/cas/ajax/getServiceTicketByQrcodeToken',
        _json('uop.quark.cn', <String, Object>{
          'status': 2000000,
          'data': <String, Object>{
            'members': <String, Object>{'service_ticket': 'ticket-1'},
          },
        }),
      );
      http.enqueue(
        'pan.quark.cn',
        '/account/info',
        _json('pan.quark.cn', <String, Object>{'status': 200}),
      );
      http.setCookie('__puus', 'quark-puus');
      String? saved;
      final QuarkNativeQrProvider provider = QuarkNativeQrProvider(
        http: http,
        saveCredential: (String credential) async => saved = credential,
      );

      final PanQrChallenge challenge = await provider.request();
      http.setCookie('__puus', 'quark-puus');
      expect(challenge.payload, contains('su.quark.cn'));
      expect(challenge.payload, contains('quark-token'));
      expect((await provider.poll(challenge)).state, PanQrState.pending);
      final PanQrUpdate authorized = await provider.poll(challenge);
      expect(authorized.state, PanQrState.authorized);
      expect(authorized.credential, contains('__puus=quark-puus'));
      expect(saved, contains('__puus=quark-puus'));
    });

    test('UC 二维码授权后返回包含 __puus 的 Cookie', () async {
      final _FakeQrHttp http = _FakeQrHttp();
      http.enqueue(
        'api.open.uc.cn',
        '/cas/ajax/getTokenForQrcodeLogin',
        _json('api.open.uc.cn', <String, Object>{
          'status': 2000000,
          'data': <String, Object>{
            'members': <String, Object>{'token': 'uc-token'},
          },
        }),
      );
      http.enqueue(
        'api.open.uc.cn',
        '/cas/ajax/getServiceTicketByQrcodeToken',
        _json('api.open.uc.cn', <String, Object>{
          'status': 2000000,
          'data': <String, Object>{
            'members': <String, Object>{'service_ticket': 'uc-ticket'},
          },
        }),
      );
      http.enqueue(
        'drive.uc.cn',
        '/account/info',
        _json('drive.uc.cn', <String, Object>{'status': 200}),
      );
      http.setCookie('__puus', 'uc-puus');
      final UcNativeQrProvider provider = UcNativeQrProvider(http: http);

      final PanQrChallenge challenge = await provider.request();
      http.setCookie('__puus', 'uc-puus');
      expect(challenge.payload, contains('su.uc.cn'));
      final PanQrUpdate authorized = await provider.poll(challenge);
      expect(authorized.state, PanQrState.authorized);
      expect(authorized.credential, contains('__puus=uc-puus'));
    });

    test('115 二维码登录返回 UID/CID/SEID Cookie', () async {
      final _FakeQrHttp http = _FakeQrHttp();
      http.enqueue(
        'qrcodeapi.115.com',
        '/api/1.0/web/1.0/token/',
        _json('qrcodeapi.115.com', <String, Object>{
          'state': 1,
          'data': <String, Object>{
            'uid': 'uid-115',
            'time': '1700000000',
            'sign': 'sign-115',
            'qrcode': 'https://115.com/qr/abc',
          },
        }),
      );
      http.enqueue(
        'qrcodeapi.115.com',
        '/get/status/',
        _json('qrcodeapi.115.com', <String, Object>{
          'state': 1,
          'data': <String, Object>{'status': 2},
        }),
      );
      http.enqueue(
        'passportapi.115.com',
        '/app/1.0/web/1.0/login/qrcode/',
        _json('passportapi.115.com', <String, Object>{
          'state': 1,
          'data': <String, Object>{
            'cookie': <String, Object>{
              'UID': 'uid-115',
              'CID': 'cid-115',
              'SEID': 'seid-115',
            },
          },
        }),
      );
      String? saved;
      final Pan115NativeQrProvider provider = Pan115NativeQrProvider(
        http: http,
        saveCredential: (String credential) async => saved = credential,
      );

      final PanQrChallenge challenge = await provider.request();
      expect(challenge.payload, 'https://115.com/qr/abc');
      final PanQrUpdate authorized = await provider.poll(challenge);
      expect(authorized.state, PanQrState.authorized);
      expect(authorized.credential, contains('UID=uid-115'));
      expect(authorized.credential, contains('CID=cid-115'));
      expect(authorized.credential, contains('SEID=seid-115'));
      expect(saved, authorized.credential);
    });

    test('百度二维码返回官方图片字节并换取 BDUSS Cookie', () async {
      final _FakeQrHttp http = _FakeQrHttp();
      http.enqueue(
        'passport.baidu.com',
        '/v2/api/getqrcode',
        _json('passport.baidu.com', <String, Object>{
          'errno': 0,
          'sign': 'sign-baidu',
          'imgurl': 'https://example.test/qr.png',
        }),
      );
      http.enqueue(
        'example.test',
        '/qr.png',
        PanQrHttpResponse(
          uri: Uri.https('example.test', '/qr.png'),
          statusCode: 200,
          bytes: List<int>.filled(100, 1),
        ),
      );
      http.enqueue(
        'passport.baidu.com',
        '/channel/unicast',
        _json('passport.baidu.com', <String, Object>{
          'errno': 0,
          'channel_v': jsonEncode(<String, Object>{
            'status': 0,
            'v': 'bduss-value',
          }),
        }),
      );
      http.enqueue(
        'passport.baidu.com',
        '/v3/login/main/qrbdusslogin',
        _json('passport.baidu.com', <String, Object>{}),
      );
      http.setCookie('BDUSS', 'bduss-value');
      http.setCookie('STOKEN', 'stoken-value');
      String? saved;
      final BaiduNativeQrProvider provider = BaiduNativeQrProvider(
        http: http,
        saveCredential: (String credential) async => saved = credential,
      );

      final PanQrChallenge challenge = await provider.request();
      http.setCookie('BDUSS', 'bduss-value');
      http.setCookie('STOKEN', 'stoken-value');
      expect(challenge.payload, isEmpty);
      expect(challenge.qrImageBytes, hasLength(100));
      expect(challenge.hasNativePayload, isTrue);
      final PanQrUpdate authorized = await provider.poll(challenge);
      expect(authorized.state, PanQrState.authorized);
      expect(authorized.credential, contains('BDUSS=bduss-value'));
      expect(authorized.credential, contains('STOKEN=stoken-value'));
      expect(saved, authorized.credential);
    });

    test('重新生成二维码前清空上一次登录会话 Cookie', () async {
      final _FakeQrHttp http = _FakeQrHttp();
      http.enqueue(
        'passport.aliyundrive.com',
        '/newlogin/qrcode/generate.do',
        _json('passport.aliyundrive.com', <String, Object>{
          'content': <String, Object>{
            'success': true,
            'data': <String, Object>{
              'codeContent': 'alipan://qr-content',
              'ck': 'ck-value',
              't': 't-value',
            },
          },
        }),
      );
      final AliyunNativeQrProvider provider = AliyunNativeQrProvider(
        http: http,
      );

      await provider.request();
      http.setCookie('stale', 'old-session');
      expect(http.cookies, contains('stale'));

      await provider.request();
      expect(http.cookies.containsKey('stale'), isFalse);
    });
  });
}
