import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/data/webdav_client.dart';

/// 假适配器：直接返回预设响应，并把每次请求记下来，用于断言方法/头/body。
class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.onFetch);

  final ResponseBody Function(RequestOptions options) onFetch;
  final List<RequestOptions> calls = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls.add(options);
    return onFetch(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _text(int status, String body) => ResponseBody.fromString(
  body,
  status,
  headers: <String, List<String>>{
    Headers.contentTypeHeader: <String>['application/xml; charset=utf-8'],
  },
);

WebdavClient _client(_FakeAdapter adapter, {String password = 'pw'}) {
  final Dio dio = Dio(
    BaseOptions(
      validateStatus: (int? code) => code != null && code < 500,
    ),
  );
  dio.httpClientAdapter = adapter;
  return WebdavClient(
    config: const WebdavConfig(
      baseUrl: 'https://dav.example.com/remote.php/dav',
      username: 'u1',
      directory: 'mazha',
    ),
    password: password,
    dio: dio,
  );
}

void main() {
  group('WebdavConfig', () {
    test('未填地址时 unusable；填了就可用并能拼出文件名', () {
      expect(const WebdavConfig(baseUrl: '', username: '', directory: '').usable, isFalse);
      const WebdavConfig config = WebdavConfig(
        baseUrl: 'https://dav.example.com/dav/',
        username: 'u',
        directory: '/mazha/',
      );
      expect(config.usable, isTrue);
      expect(config.resolve('mazha.backup.json').toString(),
          'https://dav.example.com/dav/mazha/mazha.backup.json');
    });
  });

  group('WebdavClient', () {
    test('testConnection 走 PROPFIND 且带 Basic 认证', () async {
      final _FakeAdapter adapter = _FakeAdapter((_) => _text(207, ''));
      final WebdavClient client = _client(adapter);
      expect(await client.testConnection(), isTrue);
      final RequestOptions call = adapter.calls.single;
      expect(call.method, 'PROPFIND');
      expect(call.headers['Depth'], '0');
      expect(call.headers['Authorization'], startsWith('Basic '));
    });

    test('testConnection 遇 401 抛 auth 且不可重试', () async {
      final WebdavClient client = _client(_FakeAdapter((_) => _text(401, '')));
      await expectLater(
        client.testConnection(),
        throwsA(
          isA<WebdavFailure>()
              .having((WebdavFailure f) => f.kind, 'kind', WebdavFailureKind.auth)
              .having((WebdavFailure f) => f.retryable, 'retryable', isFalse),
        ),
      );
    });

    test('ensureDirectory 把 405（目录已存在）当作成功', () async {
      final WebdavClient client = _client(_FakeAdapter((_) => _text(405, '')));
      await client.ensureDirectory();
    });

    test('stat 解析 getetag 与 getcontentlength', () async {
      final String xml =
          '<d:multistatus xmlns:d="DAV:"><d:response><d:propstat><d:prop>'
          '<d:getetag>"abc123"</d:getetag><d:getcontentlength>4096</d:getcontentlength>'
          '</d:prop></d:propstat></d:response></d:multistatus>';
      final WebdavClient client = _client(_FakeAdapter((_) => _text(207, xml)));
      final WebdavEntry? entry = await client.stat('mazha.backup.json');
      expect(entry, isNotNull);
      expect(entry!.etag, 'abc123');
      expect(entry.length, 4096);
    });

    test('stat 遇 404 返回 null（远端还没有备份）', () async {
      final WebdavClient client = _client(_FakeAdapter((_) => _text(404, '')));
      expect(await client.stat('none.json'), isNull);
      expect(await client.download('none.json'), isNull);
    });

    test('upload 带 If-Match，412 归类为 conflict', () async {
      final WebdavClient client = _client(_FakeAdapter((_) => _text(412, '')));
      await expectLater(
        client.upload('mazha.backup.json', '{}', ifMatch: 'etag-old'),
        throwsA(
          isA<WebdavFailure>()
              .having((WebdavFailure f) => f.kind, 'kind', WebdavFailureKind.conflict),
        ),
      );
    });

    test('upload 成功返回 null（无异常）', () async {
      final _FakeAdapter adapter = _FakeAdapter((_) => _text(201, ''));
      final WebdavClient client = _client(adapter);
      await client.upload('mazha.backup.json', '{"a":1}');
      expect(adapter.calls.single.method, 'PUT');
      expect(adapter.calls.single.headers['If-Match'], isNull);
    });

    test('5xx 归类 server 且可重试', () async {
      final WebdavClient client = _client(_FakeAdapter((_) => _text(503, '')));
      await expectLater(
        client.download('x.json'),
        throwsA(
          isA<WebdavFailure>()
              .having((WebdavFailure f) => f.kind, 'kind', WebdavFailureKind.server)
              .having((WebdavFailure f) => f.retryable, 'retryable', isTrue),
        ),
      );
    });

    test('409 归类 conflict（父目录不存在）', () async {
      final WebdavClient client = _client(_FakeAdapter((_) => _text(409, '')));
      await expectLater(
        client.upload('x.json', '{}'),
        throwsA(
          isA<WebdavFailure>()
              .having((WebdavFailure f) => f.kind, 'kind', WebdavFailureKind.conflict),
        ),
      );
    });
  });

  group('WebdavClient probe（目录不存在 != 连不上）', () {
    test('目录 404 但服务器根 207 → ok 且 directoryExists=false', () async {
      final _FakeAdapter adapter = _FakeAdapter((RequestOptions options) {
        if (options.path.endsWith('/mazha/') || options.path.endsWith('/mazha')) {
          return _text(404, '');
        }
        return _text(207, '');
      });
      final WebdavProbe probe = await _client(adapter).probe();
      expect(probe.ok, isTrue);
      expect(probe.directoryExists, isFalse);
      expect(probe.detail, contains('目录待创建'));
      expect(adapter.calls.length, 2);
    });

    test('目录 404 且服务器根也 404 → notFound 异常', () async {
      final WebdavClient client = _client(_FakeAdapter((_) => _text(404, '')));
      await expectLater(
        client.probe(),
        throwsA(
          isA<WebdavFailure>().having(
            (WebdavFailure f) => f.kind,
            'kind',
            WebdavFailureKind.notFound,
          ),
        ),
      );
    });
  });
}
