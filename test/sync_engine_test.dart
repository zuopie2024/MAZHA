import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/data/backup_service.dart';
import 'package:m3_catvod/data/sync_engine.dart';
import 'package:m3_catvod/data/webdav_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

ResponseBody _xml(int status, [String body = '']) => ResponseBody.fromString(
  body,
  status,
  headers: <String, List<String>>{
    Headers.contentTypeHeader: <String>['application/xml; charset=utf-8'],
  },
);

ResponseBody _json(int status, String body) => ResponseBody.fromString(
  body,
  status,
  headers: <String, List<String>>{
    Headers.contentTypeHeader: <String>['application/json; charset=utf-8'],
  },
);

Future<WebdavClient> _client(_FakeAdapter adapter) async {
  final Dio dio = Dio(
    BaseOptions(validateStatus: (int? code) => code != null && code < 500),
  );
  dio.httpClientAdapter = adapter;
  return WebdavClient(
    config: const WebdavConfig(
      baseUrl: 'https://dav.example.com/dav',
      username: 'u',
      directory: 'mazha',
    ),
    password: 'pw',
    dio: dio,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SyncPlanner 七情形', () {
    SyncPlan decide({
      String? remoteChecksum,
      int localRev = 1,
      int remoteRev = 1,
      bool tombstone = false,
      String localChecksum = 'aaa',
    }) => SyncPlanner.decide(
      localChecksum: localChecksum,
      remoteChecksum: remoteChecksum,
      localRev: localRev,
      remoteRev: remoteRev,
      hasPendingTombstone: tombstone,
    );

    test('远端为空 → upload', () {
      expect(decide(remoteChecksum: null).decision, SyncDecision.upload);
    });

    test('校验和一致 → noop', () {
      expect(decide(remoteChecksum: 'aaa').decision, SyncDecision.noop);
    });

    test('有未同步墓碑 → 必须 merge（不能被「本地更新」盖掉）', () {
      expect(
        decide(remoteChecksum: 'bbb', localRev: 9, remoteRev: 1, tombstone: true).decision,
        SyncDecision.merge,
      );
    });

    test('远端 rev 更高 → download', () {
      expect(
        decide(remoteChecksum: 'bbb', localRev: 1, remoteRev: 5).decision,
        SyncDecision.download,
      );
    });

    test('本地 rev 更高 → upload', () {
      expect(
        decide(remoteChecksum: 'bbb', localRev: 5, remoteRev: 1).decision,
        SyncDecision.upload,
      );
    });

    test('rev 相同但内容不同 → merge（交给冲突规则，不直接覆盖）', () {
      expect(
        decide(remoteChecksum: 'bbb', localRev: 2, remoteRev: 2).decision,
        SyncDecision.merge,
      );
    });
  });

  group('SyncRetrier 有界退避', () {
    test('可重试错误重试到成功，最多 3 次尝试', () async {
      int calls = 0;
      final Object? result = await SyncRetrier(
        maxAttempts: 3,
        baseDelay: const Duration(milliseconds: 1),
      ).run((int attempt) async {
        calls++;
        if (calls < 3) {
          throw const WebdavFailure(WebdavFailureKind.server, 503, '暂时不可用');
        }
        return 'ok';
      });
      expect(result, 'ok');
      expect(calls, 3);
    });

    test('不可重试（auth）立刻抛，不浪费重试', () async {
      int calls = 0;
      await expectLater(
        SyncRetrier(
          maxAttempts: 3,
          baseDelay: const Duration(milliseconds: 1),
        ).run<void>((int attempt) async {
          calls++;
          throw const WebdavFailure(WebdavFailureKind.auth, 401, '认证失败');
        }),
        throwsA(isA<WebdavFailure>()),
      );
      expect(calls, 1);
    });

    test('超过上限后抛最后一次错误', () async {
      int calls = 0;
      await expectLater(
        SyncRetrier(
          maxAttempts: 2,
          baseDelay: const Duration(milliseconds: 1),
        ).run<void>((int attempt) async {
          calls++;
          throw const WebdavFailure(WebdavFailureKind.network, 0, '断网');
        }),
        throwsA(isA<WebdavFailure>()),
      );
      expect(calls, 2);
    });
  });

  group('SyncDebouncer 去抖', () {
    test('窗口内连续三次变更只执行一次', () async {
      int executed = 0;
      final SyncDebouncer debouncer = SyncDebouncer(
        window: const Duration(milliseconds: 40),
        task: () async {
          executed++;
        },
      );
      debouncer.schedule();
      debouncer.schedule();
      debouncer.schedule();
      expect(debouncer.scheduled, 3);
      await Future<void>.delayed(const Duration(milliseconds: 160));
      expect(executed, 1);
      expect(debouncer.executed, 1);
      debouncer.dispose();
    });

    test('dispose 之后的 schedule 不会再执行（取消不复活）', () async {
      int executed = 0;
      final SyncDebouncer debouncer = SyncDebouncer(
        window: const Duration(milliseconds: 30),
        task: () async {
          executed++;
        },
      );
      debouncer.schedule();
      debouncer.dispose();
      debouncer.schedule();
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(executed, 0);
    });
  });

  group('SyncEngine 端到端（假 WebDAV）', () {
    setUp(() {
      // 注意：收藏/历史/墓碑在 prefs 里是 **JSON 字符串**（不是 List），
      // 传成 List 会在 getString 处抛 _TypeError —— 这正是同步整包要防的脏数据。
      SharedPreferences.setMockInitialValues(<String, Object>{
        'subscription_urls': <String>['https://a.example.com/tv'],
        'subscription_active': 'https://a.example.com/tv',
        'watch_history': '[]',
        'favorites.v1': '[]',
        'tombstones.v1': '[]',
        'single_file_sources.v1': '[]',
      });
    });

    test('远端没有备份 → 上传，且 body 是合法整包', () async {
      final _FakeAdapter adapter = _FakeAdapter((RequestOptions o) {
        if (o.method == 'PROPFIND') {
          return _xml(404);
        }
        if (o.method == 'MKCOL') {
          return _xml(405);
        }
        return _xml(201);
      });
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final BackupService service = BackupService(prefs: prefs);
      final SyncEngine engine = SyncEngine(
        service: service,
        client: await _client(adapter),
        retrier: const SyncRetrier(baseDelay: Duration(milliseconds: 1)),
      );

      final SyncResult result = await engine.run();
      expect(result.status, SyncStatus.ok, reason: result.message);
      expect(result.uploaded, isTrue);
      final RequestOptions put = adapter.calls.firstWhere(
        (RequestOptions o) => o.method == 'PUT',
      );
      final Map<String, dynamic> body =
          jsonDecode(put.data as String) as Map<String, dynamic>;
      expect(body['format'], 'mazha.backup');
      expect(body['checksum'], isA<String>());
    });

    test('远端备份损坏 → corruptRemote，且绝不上传覆盖', () async {
      final _FakeAdapter adapter = _FakeAdapter((RequestOptions o) {
        if (o.method == 'PROPFIND') {
          return o.headers['Depth'] == '0'
              ? _xml(207, '<d:multistatus xmlns:d="DAV:"><d:response><d:propstat><d:prop>'
                  '<d:getetag>"e1"</d:getetag><d:getcontentlength>12</d:getcontentlength>'
                  '</d:prop></d:propstat></d:response></d:multistatus>')
              : _xml(207);
        }
        if (o.method == 'MKCOL') {
          return _xml(405);
        }
        if (o.method == 'GET') {
          return _json(200, 'not-a-json');
        }
        return _xml(201);
      });
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final SyncEngine engine = SyncEngine(
        service: BackupService(prefs: prefs),
        client: await _client(adapter),
        retrier: const SyncRetrier(baseDelay: Duration(milliseconds: 1)),
      );

      final SyncResult result = await engine.run();
      expect(result.status, SyncStatus.corruptRemote);
      expect(
        adapter.calls.where((RequestOptions o) => o.method == 'PUT'),
        isEmpty,
        reason: '远端损坏时不能上传，否则会把可恢复的远端直接覆盖掉',
      );
    });
  });
}
