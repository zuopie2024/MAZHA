import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/aliyun_oauth.dart';
import 'package:m3_catvod/catvod/aliyun_pan.dart';

/// Records requests and replays a canned JSON body. No network.
class _Fake implements HttpClientAdapter {
  _Fake(this.body, {this.status = 200});

  final Object? body;
  final int status;
  final List<RequestOptions> calls = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls.add(options);
    return ResponseBody.fromString(
      const JsonEncoder().convert(body),
      status,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

AliyunOAuth _oauth(_Fake fake) {
  final Dio dio = Dio(BaseOptions(validateStatus: (_) => true));
  dio.httpClientAdapter = fake;
  return AliyunOAuth(dio: dio);
}

AliyunPan _pan(_Fake fake) {
  final Dio open = Dio(BaseOptions(baseUrl: 'https://openapi.alipan.com'));
  open.httpClientAdapter = fake;
  return AliyunPan(openDio: open);
}

const AliyunSession _session = AliyunSession(
  accessToken: 'redacted-access',
  refreshToken: 'redacted-refresh',
);

const AliyunOAuthApp _app = AliyunOAuthApp(
  clientId: 'test-client-id',
  clientSecret: 'test-client-secret',
  redirectUri: 'https://example.invalid/callback',
);

Map<String, Object?> _sent(_Fake fake) =>
    jsonDecode('${fake.calls.single.data}') as Map<String, Object?>;

void main() {
  group('AliyunOAuthApp', () {
    test('authorizeUrl carries client_id/redirect_uri/scope and encodes them',
        () {
      const AliyunOAuthApp app = AliyunOAuthApp(
        clientId: 'cid',
        clientSecret: 'secret',
        redirectUri: 'https://example.invalid/cb?a=1&b=2',
      );
      final String url = app.authorizeUrl(state: 'st ate');
      expect(url, startsWith('https://open.aliyundrive.com/oauth/users/authorize?'));
      expect(url, contains('client_id=cid'));
      expect(url, contains('redirect_uri=https%3A%2F%2Fexample.invalid%2Fcb%3Fa%3D1%26b%3D2'));
      expect(url, contains('scope=user%3Abase%2Cfile%3Aall%3Aread%2Cfile%3Aall%3Awrite'));
      expect(url, contains('state=st%20ate'));
      // 应用密钥绝不出现在授权页地址里。
      expect(url, isNot(contains('secret')));
    });

    test('isComplete requires all three fields', () {
      expect(_app.isComplete, isTrue);
      expect(
        const AliyunOAuthApp(clientId: 'c', clientSecret: '', redirectUri: 'r')
            .isComplete,
        isFalse,
      );
    });

    test('codeOf reads code from a callback URL and rejects junk', () {
      expect(
        AliyunOAuthApp.codeOf('https://example.invalid/cb?code=abc123&state=x'),
        'abc123',
      );
      expect(AliyunOAuthApp.codeOf('https://example.invalid/cb?state=x'), isNull);
      expect(AliyunOAuthApp.codeOf('   '), isNull);
    });
  });

  group('AliyunOAuth token exchange', () {
    test('exchangeCode posts the four OAuth fields to the token endpoint',
        () async {
      final _Fake fake = _Fake(<String, Object?>{
        'access_token': 'new-access',
        'refresh_token': 'new-refresh',
        'expires_in': 7200,
      });
      final AliyunSession session =
          await _oauth(fake).exchangeCode(app: _app, code: 'code-1');

      expect(fake.calls.single.uri.toString(), AliyunOAuth.tokenUrl);
      final Map<String, Object?> sent = _sent(fake);
      expect(sent['grant_type'], 'authorization_code');
      expect(sent['client_id'], 'test-client-id');
      expect(sent['client_secret'], 'test-client-secret');
      expect(sent['code'], 'code-1');
      expect(sent['redirect_uri'], 'https://example.invalid/callback');
      expect(sent.containsKey('refresh_token'), isFalse);

      expect(session.accessToken, 'new-access');
      expect(session.refreshToken, 'new-refresh');
      expect(session.expiresAt!.isAfter(DateTime.now()), isTrue);
    });

    test('refresh posts grant_type=refresh_token with client credentials',
        () async {
      final _Fake fake = _Fake(<String, Object?>{
        'access_token': 'rotated-access',
        'refresh_token': 'rotated-refresh',
        'expires_in': 3600,
      });
      final AliyunSession session =
          await _oauth(fake).refresh(app: _app, refreshToken: 'old-refresh');
      final Map<String, Object?> sent = _sent(fake);
      expect(sent['grant_type'], 'refresh_token');
      expect(sent['refresh_token'], 'old-refresh');
      expect(sent['client_id'], 'test-client-id');
      expect(sent['client_secret'], 'test-client-secret');
      expect(session.refreshToken, 'rotated-refresh');
    });

    test('invalid_grant surfaces as a re-authorize condition', () async {
      final _Fake fake = _Fake(
        <String, Object?>{'code': 'invalid_grant', 'message': 'code reused'},
        status: 400,
      );
      await expectLater(
        _oauth(fake).exchangeCode(app: _app, code: 'used'),
        throwsA(isA<AliyunOAuthException>()
            .having((AliyunOAuthException e) => e.code, 'code', 'invalid_grant')
            .having((AliyunOAuthException e) => e.needsReauthorize,
                'needsReauthorize', isTrue)),
      );
    });

    test('empty code makes no request at all', () async {
      final _Fake fake = _Fake(<String, Object?>{'access_token': 'x'});
      expect(
        () => _oauth(fake).exchangeCode(app: _app, code: '   '),
        throwsA(isA<AliyunOAuthException>()),
      );
      expect(fake.calls, isEmpty);
    });

    test('empty refresh token makes no request at all', () async {
      final _Fake fake = _Fake(<String, Object?>{'access_token': 'x'});
      expect(
        () => _oauth(fake).refresh(app: _app, refreshToken: ''),
        throwsA(isA<AliyunOAuthException>()),
      );
      expect(fake.calls, isEmpty);
    });

    test('exception text never contains the client secret', () async {
      final _Fake fake = _Fake(
        <String, Object?>{'code': 'invalid_client', 'message': 'rejected'},
        status: 401,
      );
      try {
        await _oauth(fake).refresh(app: _app, refreshToken: 'r');
        fail('should throw');
      } on AliyunOAuthException catch (error) {
        expect('$error', isNot(contains('test-client-secret')));
      }
    });
  });

  group('open-platform file APIs', () {
    test('listShareOpen hits openFile/list with bearer and share id', () async {
      final _Fake fake = _Fake(<String, Object?>{
        'items': <Object?>[
          <String, Object?>{'file_id': 'f1', 'name': 'a.mp4', 'type': 'file'},
          <String, Object?>{'file_id': 'd1', 'name': 'dir', 'type': 'folder'},
        ],
      });
      final List<AliyunShareFile> files = await _pan(fake).listShareOpen(
        session: _session,
        shareId: 'share-1',
      );
      expect(files.length, 2);
      expect(files.first.name, 'a.mp4');
      expect(files.last.isFolder, isTrue);

      final RequestOptions call = fake.calls.single;
      expect(call.path, '/adrive/v1.0/openFile/list');
      expect(call.headers['Authorization'], 'Bearer redacted-access');
      final Map<String, Object?> sent =
          call.data as Map<String, Object?>;
      expect(sent['share_id'], 'share-1');
      expect(sent['parent_file_id'], 'root');
    });

    test('copyShareOpen returns the new drive_id/file_id', () async {
      final _Fake fake = _Fake(<String, Object?>{
        'drive_id': 'drive-1',
        'file_id': 'copied-1',
      });
      final AliyunCopyResult result = await _pan(fake).copyShareOpen(
        session: _session,
        shareId: 'share-1',
        fileId: 'src-1',
        toDriveId: 'drive-1',
      );
      expect(result.isValid, isTrue);
      expect(result.fileId, 'copied-1');
      final Map<String, Object?> sent =
          fake.calls.single.data as Map<String, Object?>;
      expect(sent['to_drive_id'], 'drive-1');
      expect(sent['auto_rename'], isTrue);
    });

    test('copyShareOpen without file_id throws instead of faking success',
        () async {
      final _Fake fake = _Fake(<String, Object?>{'drive_id': 'drive-1'});
      await expectLater(
        _pan(fake).copyShareOpen(
          session: _session,
          shareId: 'share-1',
          fileId: 'src-1',
          toDriveId: 'drive-1',
        ),
        throwsA(isA<AliyunPanException>()),
      );
    });

    test('downloadUrlOpen parses a real address and rejects an empty one',
        () async {
      final _Fake ok = _Fake(<String, Object?>{
        'url': 'https://cdn.example.invalid/v.mp4?sign=1',
        'expiration': '2026-01-01T00:00:00Z',
      });
      final AliyunDownloadTarget target = await _pan(ok).downloadUrlOpen(
        session: _session,
        driveId: 'drive-1',
        fileId: 'copied-1',
      );
      expect(target.url, contains('cdn.example.invalid'));
      expect(target.expiresAt, isNotNull);

      final _Fake empty = _Fake(<String, Object?>{'code': 'ForbiddenFile'});
      await expectLater(
        _pan(empty).downloadUrlOpen(
          session: _session,
          driveId: 'drive-1',
          fileId: 'copied-1',
        ),
        throwsA(isA<AliyunPanException>()),
      );
    });

    test('defaultDriveIdOpen prefers resource_drive_id', () async {
      final _Fake fake = _Fake(<String, Object?>{
        'default_drive_id': 'd-default',
        'resource_drive_id': 'd-resource',
      });
      final String driveId =
          await _pan(fake).defaultDriveIdOpen(session: _session);
      expect(driveId, 'd-resource');
      expect(fake.calls.single.path, '/adrive/v1.0/user/getDriveInfo');
    });

    test('missing token makes no request', () async {
      final _Fake fake = _Fake(<String, Object?>{'items': <Object?>[]});
      await expectLater(
        _pan(fake).listShareOpen(
          session: const AliyunSession(accessToken: ''),
          shareId: 'share-1',
        ),
        throwsA(isA<AliyunPanException>()),
      );
      expect(fake.calls, isEmpty);
    });
  });
}
