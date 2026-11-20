import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/data/backup_package.dart';
import 'package:m3_catvod/data/backup_service.dart';
import 'package:m3_catvod/data/favorites.dart';
import 'package:m3_catvod/data/sync_engine.dart';
import 'package:m3_catvod/data/webdav_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// D 阶段 P2：WebDAV 冲突（**真实 HTTP 服务**，不是 mock adapter）。
///
/// 三层证据的区分：
/// * 本轮这里是「真实单设备服务」—— 真的 `HttpServer`、真的 socket、
///   真的 `ETag`/`If-Match`/412；
/// * `webdav_client_test.dart` 里的 mock adapter 只算「本地模拟」；
/// * 「真实双端并发」（两台设备同时在线上）本机只有一台，标 BLOCKED。
class _DavServer {
  _DavServer(this._server);

  final HttpServer _server;
  final Map<String, String> _files = <String, String>{};

  /// 模拟「另一端已经改过」：PROPFIND 故意报旧 ETag，
  /// 于是客户端基于旧 ETag 的 PUT 必然 412（不覆盖远端）。
  bool staleReporting = false;

  int putOk = 0;
  int putConflict = 0;
  final List<String> log = <String>[];

  static Future<_DavServer> start() async {
    final HttpServer server =
        await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final _DavServer dav = _DavServer(server);
    server.listen(dav._handle);
    return dav;
  }

  String get baseUrl => 'http://127.0.0.1:${_server.port}/dav';

  Future<void> close() => _server.close(force: true);

  static String _etagOf(String body) =>
      '"${body.length.toRadixString(16)}-${body.hashCode.toRadixString(16)}"';

  Future<void> _handle(HttpRequest request) async {
    final String path = request.uri.path;
    final String name = path.split('/').last;
    log.add('${request.method} $path if-match=${request.headers.value('if-match')}');
    try {
      switch (request.method) {
        case 'MKCOL':
          request.response.statusCode = _files.containsKey(name) ? 405 : 201;
        case 'PROPFIND':
          if (name.isEmpty || name == 'dav') {
            request.response.statusCode = 207;
            request.response.write(_multistatus(<String>[]));
          } else if (_files.containsKey(name)) {
            request.response.statusCode = 207;
            final String etag = staleReporting
                ? '"stale-etag"'
                : _etagOf(_files[name]!);
            request.response.write(_multistatus(<String>['$name|$etag']));
          } else {
            request.response.statusCode = 404;
          }
        case 'GET':
          final String? body = _files[name];
          if (body == null) {
            request.response.statusCode = 404;
          } else {
            request.response.statusCode = 200;
            request.response.headers.set('etag', _etagOf(body));
            request.response.write(body);
          }
        case 'PUT':
          final String body = await utf8.decoder.bind(request).join();
          final String? existing = _files[name];
          final String? ifMatch = request.headers.value('if-match');
          if (ifMatch != null &&
              existing != null &&
              ifMatch != _etagOf(existing)) {
            putConflict++;
            request.response.statusCode = 412;
          } else {
            _files[name] = body;
            putOk++;
            request.response.statusCode = existing == null ? 201 : 204;
            request.response.headers.set('etag', _etagOf(body));
          }
        default:
          request.response.statusCode = 405;
      }
    } finally {
      await request.response.close();
    }
  }

  String _multistatus(List<String> entries) {
    final String body = entries
        .map((String e) {
          final List<String> parts = e.split('|');
          return '<d:response><d:href>/${parts[0]}</d:href><d:propstat><d:prop>'
              '<d:getetag>${parts[1]}</d:getetag>'
              '</d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat>'
              '</d:response>';
        })
        .join();
    return '<?xml version="1.0" encoding="utf-8"?>'
        '<d:multistatus xmlns:d="DAV:">$body</d:multistatus>';
  }

  String? get remote => _files[SyncEngine.remoteFileName];
}

WebdavClient _client(_DavServer server) => WebdavClient(
      config: WebdavConfig(
        baseUrl: server.baseUrl,
        username: 'mazha',
        directory: 'mazha',
      ),
      password: 'mazha-test-1234',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // flutter_test 默认把 HttpClient 换成「一律 400」的 mock；
  // 本文件要打真实回环 HTTP，所以显式关掉这层覆盖。
  HttpOverrides.global = null;

  late _DavServer server;
  setUp(() async => server = await _DavServer.start());
  tearDown(() async => server.close());

  test('P2-1 基于旧 ETag 的 PUT → 412，且不覆盖远端内容', () async {
    final WebdavClient a = _client(server);

    // A 先写一版
    await a.upload(SyncEngine.remoteFileName, '{"v":"A1"}');
    final WebdavEntry entryA =
        (await a.stat(SyncEngine.remoteFileName))!;

    // B 读到同一版本（etag 相同）
    final WebdavClient b = _client(server);
    final WebdavEntry entryB = (await b.stat(SyncEngine.remoteFileName))!;
    expect(entryB.etag, entryA.etag, reason: '两端读到的应是同一版本');

    // A 改并上传（基于同一 etag）
    await a.upload(SyncEngine.remoteFileName, '{"v":"A2"}', ifMatch: entryA.etag);

    // B 仍拿旧 etag 上传 → 必须 412
    await expectLater(
      b.upload(SyncEngine.remoteFileName, '{"v":"B-old"}', ifMatch: entryB.etag),
      throwsA(
        isA<WebdavFailure>()
            .having((WebdavFailure f) => f.kind, 'kind',
                WebdavFailureKind.conflict)
            .having((WebdavFailure f) => f.status, 'status', 412),
      ),
    );

    expect(server.putConflict, 1);
    expect(
      server.remote,
      '{"v":"A2"}',
      reason: '冲突的 PUT 不得静默覆盖远端',
    );
  });

  test('P2-2 SyncEngine 遇到 412 → status=conflict，不上传、不丢本地数据', () async {
    // 本地：一条收藏
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final ProviderContainer container = ProviderContainer();
    addTearDown(container.dispose);
    await container.read(favoritesProvider.notifier).load();
    await container.read(favoritesProvider.notifier).toggle(
          siteKey: 'csp_a',
          vodId: '42',
          vodName: '片子 42',
          subscriptionId: 'sub_x',
        );

    // 远端：另一台设备写的包（内容不同，保证不是 noop）
    final BackupService remoteService = BackupService();
    final String remoteText = BackupPackage(
      snapshot: const BackupSnapshot(
        subscriptionUrls: <String>['http://peer.example.com/tv'],
      ),
      createdAt: 1,
      deviceId: 'dev-peer',
    ).encode();
    await _client(server)
        .upload(SyncEngine.remoteFileName, remoteText);

    // 服务端开始「报旧 ETag」：任何基于它上报 etag 的 PUT 都会 412
    server.staleReporting = true;

    final SyncEngine engine = SyncEngine(
      service: BackupService(),
      client: _client(server),
    );
    final SyncResult result = await engine.run();

    expect(result.status, SyncStatus.conflict);
    expect(result.uploaded, isFalse);
    expect(server.putConflict, greaterThan(0));
    expect(
      server.remote,
      remoteText,
      reason: '冲突时远端保持对端原样，等用户决策',
    );

    // 本地收藏没被抹掉
    expect(container.read(favoritesProvider).length, 1);
    expect(remoteService.exportText, isNotNull);
  });

  test('P2-3 冲突解除后再次同步：上传成功并可复现 noop', () async {
    // 本地有一条收藏
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final ProviderContainer container = ProviderContainer();
    addTearDown(container.dispose);
    await container.read(favoritesProvider.notifier).load();
    await container.read(favoritesProvider.notifier).toggle(
          siteKey: 'csp_a',
          vodId: '42',
          vodName: '片子 42',
          subscriptionId: 'sub_x',
        );

    // 先制造一次冲突
    await _client(server).upload(
      SyncEngine.remoteFileName,
      BackupPackage(
        snapshot: const BackupSnapshot(),
        createdAt: 1,
        deviceId: 'dev-peer',
      ).encode(),
    );
    server.staleReporting = true;
    final SyncResult conflicted = await SyncEngine(
      service: BackupService(),
      client: _client(server),
    ).run();
    expect(conflicted.status, SyncStatus.conflict);

    // 用户处理完冲突（本测试里=服务端恢复诚实上报 etag）
    server.staleReporting = false;

    final SyncResult recovered = await SyncEngine(
      service: BackupService(),
      client: _client(server),
    ).run();
    expect(recovered.status, SyncStatus.ok);
    expect(recovered.uploaded, isTrue);
    expect(container.read(favoritesProvider).length, 1);

    // 再跑一次：两边一致
    final SyncResult again = await SyncEngine(
      service: BackupService(),
      client: _client(server),
    ).run();
    expect(again.status, SyncStatus.noop);
  });
}
