import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/aliyun_pan.dart';

/// 记录请求并按需返回状态码 + JSON（不联网）。令牌一律用脱敏样本。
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

AliyunPan _pan(_Fake fake) {
  final Dio dio = Dio(BaseOptions(baseUrl: 'https://api.alipan.com'));
  dio.httpClientAdapter = fake;
  return AliyunPan(dio: dio);
}

const AliyunSession _session = AliyunSession(
  accessToken: 'test-access-token',
  refreshToken: 'test-refresh-token',
);

void main() {
  test('listShareWithSession 带 Bearer 令牌并按真实结构解析条目', () async {
    final _Fake fake = _Fake(<String, Object?>{
      'items': <Object?>[
        <String, Object?>{
          'file_id': '6603ee1eab293c1f78784e7493a917da12106232',
          'name': '功夫熊猫 1',
          'type': 'folder',
        },
        <String, Object?>{'file_id': 'f2', 'name': 'a.mp4', 'type': 'file'},
      ],
    });
    final List<AliyunShareFile> files = await _pan(fake).listShareWithSession(
      session: _session,
      shareId: 'cwmBZMHz549',
    );

    expect(files.length, 2);
    expect(files.first.name, '功夫熊猫 1');
    expect(files.first.isFolder, isTrue);
    expect(files.last.isFolder, isFalse);

    final RequestOptions call = fake.calls.single;
    expect(call.path, '/adrive/v2/file/list');
    expect((call.headers['Authorization'] ?? '').toString(), 'Bearer test-access-token');
    final Map<String, Object?> sent = (call.data as Map).cast<String, Object?>();
    expect(sent['share_id'], 'cwmBZMHz549');
    expect(sent['parent_file_id'], 'root');
  });

  test('401 映射成需要登录（AccessTokenInvalid）', () async {
    final _Fake fake = _Fake(<String, Object?>{
      'code': 'AccessTokenInvalid',
      'message': 'AccessToken is invalid. ErrValidateTokenFailed',
    }, status: 401);

    await expectLater(
      _pan(fake).listShareWithSession(session: _session, shareId: 'x'),
      throwsA(isA<AliyunPanException>()
          .having((AliyunPanException e) => e.code, 'code', 'AccessTokenInvalid')
          .having((AliyunPanException e) => e.needsLogin, 'needsLogin', isTrue)),
    );
  });

  test('404 / 403 与登录失败区分开，不被统一成登录问题', () async {
    await expectLater(
      _pan(_Fake(<String, Object?>{'message': 'share not found'}, status: 404))
          .listShareWithSession(session: _session, shareId: 'gone'),
      throwsA(isA<AliyunPanException>()
          .having((AliyunPanException e) => e.code, 'code', 'NotFound')
          .having((AliyunPanException e) => e.needsLogin, 'needsLogin', isFalse)),
    );
    await expectLater(
      _pan(_Fake(<String, Object?>{'message': 'no permission'}, status: 403))
          .listShareWithSession(session: _session, shareId: 'x'),
      throwsA(isA<AliyunPanException>()
          .having((AliyunPanException e) => e.code, 'code', 'Forbidden')
          .having((AliyunPanException e) => e.needsLogin, 'needsLogin', isFalse)),
    );
  });

  test('copyShareFileToDrive 走转存接口并回传新 file_id', () async {
    final _Fake fake = _Fake(<String, Object?>{'file_id': 'new-file-id'});
    final String copied = await _pan(fake).copyShareFileToDrive(
      session: _session,
      shareId: 'cwmBZMHz549',
      fileId: 'src-file-id',
    );
    expect(copied, 'new-file-id');
    final RequestOptions call = fake.calls.single;
    expect(call.path, '/adrive/v2/file/copy');
    expect((call.data as Map)['share_id'], 'cwmBZMHz549');
    expect((call.data as Map)['auto_rename'], true);
  });

  test('downloadUrlOfOwnFile 解析 url 与过期时间', () async {
    final _Fake fake = _Fake(<String, Object?>{
      'url': 'https://cn-beijing-data.aliyundrive.net/test?x=1',
      'expiration': '2026-11-16T20:00:00.000Z',
    });
    final AliyunDownloadTarget target = await _pan(fake).downloadUrlOfOwnFile(
      session: _session,
      driveId: 'drive-1',
      fileId: 'file-1',
    );
    expect(target.isEmpty, isFalse);
    expect(target.expiration, '2026-11-16T20:00:00.000Z');
    expect(target.expiresAt?.year, 2026);
    expect(fake.calls.single.path, '/adrive/v2/file/get_download_url');
  });

  test('分享直链接口已下线，如实抛 ApiGone 且不发请求', () async {
    final _Fake fake = _Fake(const <String, Object?>{});
    await expectLater(
      _pan(fake).downloadUrlOfShare(shareId: 'x', fileId: 'y'),
      throwsA(isA<AliyunPanException>()
          .having((AliyunPanException e) => e.code, 'code', 'ApiGone')),
    );
    expect(fake.calls, isEmpty);
  });

  test('没有令牌时直接拒绝，不发出任何请求', () async {
    final _Fake fake = _Fake(const <String, Object?>{});
    await expectLater(
      _pan(fake).listShareWithSession(
        session: const AliyunSession(accessToken: '  '),
        shareId: 'x',
      ),
      throwsA(isA<AliyunPanException>()
          .having((AliyunPanException e) => e.needsLogin, 'needsLogin', isTrue)),
    );
    expect(fake.calls, isEmpty);
  });

  test('会话过期判定提前 60 秒，toString 不泄漏令牌', () {
    final DateTime now = DateTime.utc(2026, 11, 16, 12);
    expect(const AliyunSession(accessToken: 't').expiredAt(now), isFalse);
    expect(
      AliyunSession(
        accessToken: 't',
        expiresAt: now.add(const Duration(minutes: 5)),
      ).expiredAt(now),
      isFalse,
    );
    expect(
      AliyunSession(
        accessToken: 't',
        expiresAt: now.add(const Duration(seconds: 30)),
      ).expiredAt(now),
      isTrue,
    );
    expect(_session.toString(), isNot(contains('test-access-token')));
    expect(_session.toString(), isNot(contains('test-refresh-token')));
  });
}
