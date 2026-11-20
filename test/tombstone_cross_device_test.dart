import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/data/backup_package.dart';
import 'package:m3_catvod/data/backup_service.dart';
import 'package:m3_catvod/data/data_identity.dart';
import 'package:m3_catvod/data/device_identity.dart';
import 'package:m3_catvod/data/favorites.dart';
import 'package:m3_catvod/data/tombstones.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// D 阶段 P1：墓碑跨设备正确性（真实双副本）。
///
/// 这里**不用「同一个对象里改两个变量」冒充两台设备**：
/// 每台设备的数据都是 `SharedPreferences` 的一份独立快照（键→值的 JSON），
/// 切换设备 = 载入对应快照；设备之间只通过「备份包文本」交换数据 ——
/// 与真实 WebDAV 同步时发生的事一模一样。
class _Device {
  _Device(this.name);

  final String name;
  Map<String, Object> _snapshot = <String, Object>{};
  ProviderContainer? _container;

  Future<void> boot([Map<String, Object>? seed]) async {
    SharedPreferences.setMockInitialValues(seed ?? _snapshot);
    _container = ProviderContainer();
    await _container!.read(deviceIdProvider.notifier).ensure();
    await _container!.read(tombstonesProvider.notifier).load();
    await _container!.read(favoritesProvider.notifier).load();
  }

  /// 把当前磁盘状态存下来，切到别的设备前必须调用。
  Future<void> sleep() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    _snapshot = <String, Object>{
      for (final String key in prefs.getKeys()) key: prefs.get(key)!,
    };
  }

  ProviderContainer get c => _container!;
  String get deviceId => c.read(deviceIdProvider);

  Future<FavoriteToggle> favorite(String vodId) =>
      c.read(favoritesProvider.notifier).toggle(
            siteKey: 'csp_a',
            vodId: vodId,
            vodName: '片子 $vodId',
            subscriptionId: 'sub_x',
            origin: 'http://a.example.com/tv',
          );

  Future<void> deleteFavorite(String vodId) async {
    final String identity = DataIdentity.favoriteScoped(
      subscriptionId: 'sub_x',
      siteKey: 'csp_a',
      vodId: vodId,
    ).value;
    await c.read(favoritesProvider.notifier).remove(identity);
  }

  List<Favorite> get favorites => c.read(favoritesProvider);
  List<Tombstone> get tombstones => c.read(tombstonesProvider);

  Future<String> exportText() => BackupService().exportText();

  /// 导入后必须重载内存 store —— 生产侧由 `_reloadAfterImport()` 做同一件事，
  /// `importPackage` 只写 prefs，不重载的话界面/断言读到的还是旧状态。
  Future<ImportReport> importText(String text) async {
    final ImportReport report = await BackupService().importPackage(text);
    if (report.outcome == ImportOutcome.ok) {
      await c.read(favoritesProvider.notifier).load();
      await c.read(tombstonesProvider.notifier).load();
    }
    return report;
  }
}

Future<void> _use(_Device d) async {
  // 切设备：先存当前，再启动目标（目标自己保留上一次的快照）
  await d.boot();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('P1-1 A 删 → B 留旧收藏 → A 的包到 B → B 不复活', () async {
    final _Device a = _Device('A');
    final _Device b = _Device('B');

    // 两端各自加同一条收藏（同一订阅、同一站点、同一片）
    await a.boot();
    await a.favorite('42');
    expect(a.favorites.length, 1);
    await a.sleep();

    await b.boot();
    // B 的种子就是「旧数据」：直接把自己的收藏造出来
    await b.favorite('42');
    expect(b.favorites.length, 1);
    await b.sleep();

    // A 删除 → 产生墓碑 → 导出
    await a.boot();
    await a.deleteFavorite('42');
    expect(a.favorites, isEmpty);
    expect(a.tombstones.length, 1);
    final String fromA = await a.exportText();
    await a.sleep();

    // B 收到 A 的包：旧收藏必须被墓碑挡掉
    await b.boot();
    final ImportReport report = await b.importText(fromA);
    expect(report.outcome, ImportOutcome.ok);
    expect(
      b.favorites,
      isEmpty,
      reason: 'A 已删除，B 的旧收藏不得保留或重新导入',
    );
    expect(b.tombstones.length, 1);

    // 再同步一次（幂等）：仍然为空
    await b.importText(await b.exportText());
    expect(b.favorites, isEmpty);
  });

  test('P1-2 B 上传旧备份 → A 不因旧数据复活', () async {
    final _Device a = _Device('A');
    final _Device b = _Device('B');

    await a.boot();
    await a.favorite('42');
    await a.sleep();

    await b.boot();
    await b.favorite('42');
    final String bOld = await b.exportText(); // B 的「旧备份」
    await b.sleep();

    await a.boot();
    await a.deleteFavorite('42');
    expect(a.favorites, isEmpty);
    await a.sleep();

    // B 把旧备份传回 A
    await a.boot();
    final ImportReport report = await a.importText(bOld);
    expect(report.outcome, ImportOutcome.ok);
    expect(
      a.favorites,
      isEmpty,
      reason: '本机墓碑必须挡住远端旧条目（上一批修的就是这条）',
    );
    expect(report.preview?.removedByTombstone, greaterThan(0));
  });

  test('P1-3 两端确认状态合并正确（并集、按身份收敛）', () async {
    final _Device a = _Device('A');
    final _Device b = _Device('B');

    await a.boot();
    await a.favorite('42');
    await a.deleteFavorite('42');
    final String identity = a.tombstones.single.identity;
    expect(a.tombstones.single.confirmedBy, <String>{a.deviceId});
    await a.sleep();

    await b.boot();
    final String bId = b.deviceId;
    await b.importText(await BackupService().exportText());
    expect(b.tombstones, isEmpty, reason: 'B 端本来就没有墓碑');

    await a.boot();
    await a.importText(await b.exportText());
    expect(a.tombstones.length, 1);
    expect(a.tombstones.single.identity, identity);
    expect(
      a.tombstones.single.confirmedBy.containsAll(<String>{a.deviceId, bId}),
      isFalse,
      reason: 'B 端没确认过，合并后不能凭空多出确认',
    );
  });

  test('P1-4 未确认设备存在时不得提前清理', () async {
    final _Device a = _Device('A');
    await a.boot();
    await a.favorite('42');
    await a.deleteFavorite('42');

    final TombstoneStore stones = a.c.read(tombstonesProvider.notifier);
    final String id = a.tombstones.single.identity;

    // 只有本机一个活跃设备：即使自己确认了也不算「所有参与设备确认」
    final List<String> purged1 = await stones.purgeConfirmed(<String>{a.deviceId});
    expect(purged1, isEmpty);
    expect(a.tombstones.length, 1);

    // 有两台活跃设备，但第二台没确认 → 依旧不能清
    final List<String> purged2 =
        await stones.purgeConfirmed(<String>{a.deviceId, 'dev-other'});
    expect(purged2, isEmpty, reason: '对端未确认就清理 = 旧数据会复活');
    expect(a.tombstones.single.identity, id);
  });

  test('P1-5 全部必要设备确认后才按既定规则清理', () async {
    final _Device a = _Device('A');
    await a.boot();
    await a.favorite('42');
    await a.deleteFavorite('42');

    final TombstoneStore stones = a.c.read(tombstonesProvider.notifier);
    const String peer = 'dev-peer-b';
    await stones.confirm(a.tombstones.single.identity, peer);

    final List<String> purged =
        await stones.purgeConfirmed(<String>{a.deviceId, peer});
    expect(purged.length, 1);
    expect(a.tombstones, isEmpty);
    expect(a.favorites, isEmpty, reason: '清理墓碑不代表恢复被删数据');
  });
}
