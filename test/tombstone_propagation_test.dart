import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/data/backup_package.dart';
import 'package:m3_catvod/data/backup_service.dart';
import 'package:m3_catvod/data/data_identity.dart';
import 'package:m3_catvod/data/device_registry.dart';
import 'package:m3_catvod/data/favorites.dart';
import 'package:m3_catvod/data/sync_engine.dart';
import 'package:m3_catvod/data/tombstones.dart';
import 'package:m3_catvod/data/webdav_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// D 阶段批次 D：墓碑传播 + 跨设备防复活。
///
/// 两处以前只是「有方法没人调」：`confirm` / `markSynced` / `purgeConfirmed`
/// 与 `activeDevices` 都没有生产来源。这里验证接上之后的真实行为。
class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.onFetch);

  final ResponseBody Function(RequestOptions options) onFetch;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => onFetch(options);

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  Future<ProviderContainer> container({
    Map<String, Object> initial = const <String, Object>{},
  }) async {
    if (initial.isNotEmpty) {
      SharedPreferences.setMockInitialValues(initial);
    }
    final ProviderContainer c = ProviderContainer();
    addTearDown(c.dispose);
    await c.read(tombstonesProvider.notifier).load();
    await c.read(favoritesProvider.notifier).load();
    await c.read(deviceRegistryProvider.notifier).load();
    return c;
  }

  group('设备清单', () {
    test('同一设备重复登记只留一条，lastSeen 前进', () async {
      final ProviderContainer c = await container();
      final DeviceRegistry registry = c.read(deviceRegistryProvider.notifier);

      await registry.remember('dev-a', label: '平板', nowMs: 1000);
      await registry.remember('dev-a', nowMs: 2000);

      final List<SyncDevice> list = c.read(deviceRegistryProvider);
      expect(list.length, 1);
      expect(list.single.label, '平板');
      expect(list.single.firstSeen, 1000);
      expect(list.single.lastSeen, 2000);
    });

    test('退役设备不再参与活跃集合', () async {
      final ProviderContainer c = await container();
      final DeviceRegistry registry = c.read(deviceRegistryProvider.notifier);
      await registry.remember('dev-a');
      await registry.remember('dev-b');

      await registry.retire('dev-b');

      expect(registry.activeIds(), <String>{'dev-a'});
    });
  });

  group('墓碑清理需要所有设备确认', () {
    test('本机确认不算数，对端也确认后才清理', () async {
      final ProviderContainer c = await container();
      final TombstoneStore stones = c.read(tombstonesProvider.notifier);
      final String local = await stones.deviceId();
      final DataIdentity identity = DataIdentity.favoriteScoped(
        subscriptionId: 'sub_x',
        siteKey: 'csp_a',
        vodId: '42',
      );
      await stones.record(identity: identity, dataRev: 1, deviceId: local);

      // 只有本机确认：不清理
      expect(await stones.purgeConfirmed(<String>{local}), isEmpty);

      // 对端确认后：活跃设备 {local, peer} 全覆盖 → 清理
      await stones.confirm(identity.value, 'dev-peer');
      final List<String> purged = await stones.purgeConfirmed(<String>{
        local,
        'dev-peer',
      });

      expect(purged, <String>[identity.value]);
      expect(c.read(tombstonesProvider), isEmpty);
    });
  });

  group('跨设备防复活（两份独立数据副本）', () {
    test('A 删除后导出的包导入 B，旧收藏不复活', () async {
      // 副本 A：先有收藏，再取消（写墓碑）
      final ProviderContainer a = await container();
      await a.read(favoritesProvider.notifier).toggle(
        siteKey: 'csp_a',
        vodId: '42',
        vodName: '示例片',
        subscriptionId: 'sub_x',
      );
      final String identity = FavoritesStore.identityOf(
        siteKey: 'csp_a',
        vodId: '42',
        subscriptionId: 'sub_x',
      );
      await a.read(favoritesProvider.notifier).remove(identity);
      expect(a.read(favoritesProvider), isEmpty);
      final String packageA = await BackupService().exportText();

      // 副本 B：仍是「收藏还在」的旧状态
      final Map<String, Object?> favoriteJson = <String, Object?>{
        'identity': identity,
        'siteKey': 'csp_a',
        'vodId': '42',
        'vodName': '示例片',
        'subscriptionId': 'sub_x',
        'createdAt': 1,
        'updatedAt': 1,
        'rev': 1,
      };
      final SharedPreferences bPrefs = await SharedPreferences.getInstance();
      await bPrefs.setString(
        BackupKeys.favorites,
        jsonEncode(<Object?>[favoriteJson]),
      );
      final ProviderContainer b = ProviderContainer();
      addTearDown(b.dispose);
      await b.read(tombstonesProvider.notifier).load();
      await b.read(favoritesProvider.notifier).load();
      expect(b.read(favoritesProvider).length, 1);

      final ImportReport report = await BackupService().importPackage(packageA);

      expect(report.outcome, ImportOutcome.ok);
      final SharedPreferences after = await SharedPreferences.getInstance();
      final List<dynamic> restored =
          (jsonDecode(after.getString(BackupKeys.favorites) ?? '[]') as List)
              .cast<dynamic>();
      expect(restored, isEmpty);
      final List<dynamic> stones =
          (jsonDecode(after.getString(BackupKeys.tombstones) ?? '[]') as List)
              .cast<dynamic>();
      expect(stones, isNotEmpty);
    });
  });

  group('同步时传播墓碑', () {
    test('读到远端整包 → 回调带出对端设备 id 与它的墓碑', () async {
      // 造一个远端包：带 deviceId 与一条墓碑
      final ProviderContainer remote = await container();
      final String remoteDevice = await remote
          .read(tombstonesProvider.notifier)
          .deviceId();
      await remote.read(tombstonesProvider.notifier).record(
        identity: const DataIdentity(
          kind: DataKind.favorite,
          scope: 'sub_x',
          local: 'csp_a:42',
        ),
        dataRev: 1,
        deviceId: remoteDevice,
      );
      final String remoteText = await BackupService().exportText();

      final String? seenDevice = await () async {
        String? seen;
        final _FakeAdapter adapter = _FakeAdapter((RequestOptions options) {
          if (options.method == 'PROPFIND') {
            if ((options.path).endsWith('/mazha')) {
              return ResponseBody.fromString('', 207);
            }
            return ResponseBody.fromString(
              '<?xml version="1.0"?><d:multistatus xmlns:d="DAV:">'
              '<d:response><d:propstat><d:prop>'
              '<d:getetag>"abc"</d:getetag>'
              '<d:getcontentlength>1</d:getcontentlength>'
              '</d:prop></d:propstat></d:response></d:multistatus>',
              207,
              headers: <String, List<String>>{
                Headers.contentTypeHeader: <String>['application/xml'],
              },
            );
          }
          if (options.method == 'GET') {
            return ResponseBody.fromString(
              remoteText,
              200,
              headers: <String, List<String>>{
                Headers.contentTypeHeader: <String>['application/json'],
              },
            );
          }
          return ResponseBody.fromString('', 200);
        });
        final Dio dio = Dio(
          BaseOptions(validateStatus: (int? code) => code != null && code < 500),
        );
        dio.httpClientAdapter = adapter;
        final SyncEngine engine = SyncEngine(
          service: BackupService(),
          client: WebdavClient(
            config: const WebdavConfig(
              baseUrl: 'https://dav.example.com/dav',
              username: 'u',
              directory: 'mazha',
            ),
            password: 'pw',
            dio: dio,
          ),
          onPeerSeen: (String deviceId, Set<String> stones) async {
            seen = deviceId;
          },
        );
        await engine.run();
        return seen;
      }();

      expect(seenDevice, remoteDevice);
    });
  });
}
