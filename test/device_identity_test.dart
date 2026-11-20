import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/data/backup_package.dart';
import 'package:m3_catvod/data/backup_service.dart';
import 'package:m3_catvod/data/data_identity.dart';
import 'package:m3_catvod/data/device_identity.dart';
import 'package:m3_catvod/data/tombstones.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// D 阶段 P0：设备身份的持久化、独立性与同源性。
///
/// 口径：
/// * 「进程重启」= 新建 `ProviderContainer` 重新 `ensure()`，prefs 内容不变；
/// * 「独立安装实例」= 换一份 prefs（`setMockInitialValues`），互不共享键值；
/// * 这里只换存储介质，读写逻辑、JSON、迁移分支都是生产代码。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('P0-1 首次 ensure 生成 dev- 前缀的 UUID 并落盘', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final SharedPreferences prefs = await SharedPreferences.getInstance();

    expect(DeviceIdentity.peek(prefs), isNull, reason: '初始不该有身份');
    final String id = await DeviceIdentity.ensure(prefs);

    expect(id.startsWith('dev-'), isTrue);
    expect(
      RegExp(r'^dev-[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')
          .hasMatch(id),
      isTrue,
      reason: '必须是标准 UUID v4，不接受毫秒时间戳或硬件串',
    );
    expect(prefs.getString(DeviceIdentity.key), id);
  });

  test('P0-2 幂等：重复 ensure 与进程重启后 id 不变', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final String first = await DeviceIdentity.ensure(prefs);

    expect(await DeviceIdentity.ensure(prefs), first);
    expect(await DeviceIdentity.ensure(prefs), first);

    // 进程重启：新容器 + 新 store，只靠 prefs 里的值恢复。
    final ProviderContainer container = ProviderContainer();
    addTearDown(container.dispose);
    final String afterRestart =
        await container.read(deviceIdProvider.notifier).ensure();
    expect(afterRestart, first);

    final ProviderContainer second = ProviderContainer();
    addTearDown(second.dispose);
    expect(await second.read(deviceIdProvider.notifier).ensure(), first);
  });

  test('P0-3 两个独立安装实例身份不同', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final String a =
        await DeviceIdentity.ensure(await SharedPreferences.getInstance());

    // 换一份 prefs = 另一个安装实例
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final String b =
        await DeviceIdentity.ensure(await SharedPreferences.getInstance());

    expect(a, isNot(b));
  });

  test('P0-4 旧键 sync_device_id.v1 被沿用并补写新键（不破已入库墓碑）', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      DeviceIdentity.legacyKey: 'dev-legacy-keepme',
      TombstoneStore.storeKey: '[]',
    });
    final SharedPreferences prefs = await SharedPreferences.getInstance();

    expect(DeviceIdentity.peek(prefs), 'dev-legacy-keepme');
    final String id = await DeviceIdentity.ensure(prefs);

    expect(id, 'dev-legacy-keepme', reason: '换键不能改身份');
    expect(prefs.getString(DeviceIdentity.key), 'dev-legacy-keepme');
    expect(prefs.getString(DeviceIdentity.legacyKey), 'dev-legacy-keepme');
  });

  test('P0-5 空字符串视为缺失并重新生成', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      DeviceIdentity.key: '',
      DeviceIdentity.legacyKey: '',
    });
    final SharedPreferences prefs = await SharedPreferences.getInstance();

    expect(DeviceIdentity.peek(prefs), isNull);
    final String id = await DeviceIdentity.ensure(prefs);
    expect(id.startsWith('dev-'), isTrue);
    expect(prefs.getString(DeviceIdentity.key), id);
  });

  test('P0-6 不依赖墓碑/收藏/同步：只要启动 ensure 就有身份', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final ProviderContainer container = ProviderContainer();
    addTearDown(container.dispose);

    final String id = await container.read(deviceIdProvider.notifier).ensure();
    expect(id, isNotEmpty);
    expect(
      container.read(tombstonesProvider),
      isEmpty,
      reason: '生成身份不该顺手写墓碑',
    );

    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(TombstoneStore.storeKey), isNull);
  });

  test('P0-7 备份包 deviceId 与身份同源，且导出不再为空', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final String id =
        await DeviceIdentity.ensure(await SharedPreferences.getInstance());

    final BackupService service = BackupService();
    final String text = await service.exportText();
    final (BackupPackage? pkg, ImportIssue issue) = BackupPackage.decode(text);

    expect(issue, ImportIssue.none);
    expect(pkg, isNotNull);
    expect(pkg!.deviceId, id);
    expect(pkg.deviceId.isNotEmpty, isTrue);
  });

  test('P0-8 墓碑 confirmedBy 用同一个身份', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final ProviderContainer container = ProviderContainer();
    addTearDown(container.dispose);

    final String id = await container.read(deviceIdProvider.notifier).ensure();
    final TombstoneStore stones = container.read(tombstonesProvider.notifier);
    await stones.load();
    await stones.record(
      identity: DataIdentity.favoriteScoped(
        subscriptionId: 'sub_x',
        siteKey: 'csp_a',
        vodId: '42',
      ),
      dataRev: 1,
    );

    expect(container.read(tombstonesProvider).single.deviceId, id);
    expect(container.read(tombstonesProvider).single.confirmedBy, <String>{id});
    expect(await stones.deviceId(), id);
  });

  test('P0-9 备份往返：导入别人的包不改本机身份', () async {
    // 本机
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final String self =
        await DeviceIdentity.ensure(await SharedPreferences.getInstance());

    final BackupService service = BackupService();
    final String remote = BackupPackage(
      snapshot: const BackupSnapshot(
        subscriptionUrls: <String>['http://a.example.com/tv'],
      ),
      createdAt: 1,
      deviceId: 'dev-remote-peer',
    ).encode();

    final ImportReport report = await service.importPackage(remote);
    expect(report.outcome, ImportOutcome.ok);

    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(DeviceIdentity.key), self, reason: '导入不得覆盖本机身份');
    expect(DeviceIdentity.peek(prefs), self);
  });

  test('P0-10 身份里不掺账号/订阅/硬件标识', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'quark_cookie': 'kps=abc; sid=def',
      'subscription_active': 'http://a.example.com/tv',
    });
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final String id = await DeviceIdentity.ensure(prefs);

    expect(id.contains('sub_'), isFalse);
    expect(id.contains('kps'), isFalse);
    expect(id.contains('example.com'), isFalse);
    expect(id.length, lessThan(64));
  });
}
