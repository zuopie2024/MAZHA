import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/data/backup_package.dart';
import 'package:m3_catvod/data/data_identity.dart';
import 'package:m3_catvod/data/favorites.dart';
import 'package:m3_catvod/data/tombstones.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('数据身份', () {
    test('同站点同 vodId 才是同一内容，跨站点不合并', () {
      final String a = DataIdentity.favorite(siteKey: 'csp_A', vodId: '42').value;
      final String b = DataIdentity.favorite(siteKey: 'csp_A', vodId: '42').value;
      final String c = DataIdentity.favorite(siteKey: 'csp_B', vodId: '42').value;
      expect(a, b);
      expect(a == c, isFalse);
    });

    test('看剧记录与收藏是两种身份（同内容也不混）', () {
      final DataIdentity watch = DataIdentity.watch(
        siteKey: 'csp_A',
        vodId: '42',
      );
      final DataIdentity fav = DataIdentity.favorite(
        siteKey: 'csp_A',
        vodId: '42',
      );
      expect(watch.value == fav.value, isFalse);
      expect(watch.isContent && fav.isContent, isTrue);
    });

    test('网盘身份带 provider 前缀，不与站点内容混并', () {
      final DataIdentity pan = DataIdentity.panFile(
        provider: 'quark',
        fid: 'abc',
      );
      expect(pan.scope, 'pan:quark');
      expect(pan.isContent, isTrue);
      expect(
        pan.value ==
            DataIdentity.favorite(siteKey: 'quark', vodId: 'abc').value,
        isFalse,
      );
    });

    test('订阅指纹对大小写与末尾斜杠不敏感', () {
      expect(
        fingerprintUrl('HTTPS://Example.COM/tv/'),
        fingerprintUrl('https://example.com/tv'),
      );
      expect(
        fingerprintUrl('https://example.com/tv'),
        isNot(fingerprintUrl('https://example.com/tv2')),
      );
    });

    test('身份字符串可解析回原结构', () {
      final DataIdentity id = DataIdentity.favorite(
        siteKey: 'csp_A',
        vodId: 'vod:with:colons',
      );
      final DataIdentity? parsed = DataIdentity.tryParse(id.value);
      expect(parsed, isNotNull);
      expect(parsed!.kind, DataKind.favorite);
      expect(parsed.scope, 'csp_A');
      expect(parsed.local, 'vod:with:colons');
    });
  });

  group('收藏', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    test('收藏后重建容器仍能读回（持久化）', () async {
      final ProviderContainer c1 = ProviderContainer();
      addTearDown(c1.dispose);
      await c1.read(favoritesProvider.notifier).load();
      final FavoriteToggle r = await c1
          .read(favoritesProvider.notifier)
          .toggle(
            siteKey: 'csp_A',
            vodId: '42',
            vodName: '示例影片',
            sourceKey: 'src_1',
            origin: 'http://a/tv',
          );
      expect(r, FavoriteToggle.added);
      expect(c1.read(favoritesProvider).length, 1);

      final ProviderContainer c2 = ProviderContainer();
      addTearDown(c2.dispose);
      await c2.read(favoritesProvider.notifier).load();
      expect(c2.read(favoritesProvider).length, 1);
      expect(c2.read(favoritesProvider).first.vodName, '示例影片');
      expect(c2.read(favoritesProvider).first.origin, 'http://a/tv');
    });

    test('取消收藏写墓碑，不是物理消失', () async {
      final ProviderContainer c = ProviderContainer();
      addTearDown(c.dispose);
      await c.read(tombstonesProvider.notifier).load();
      await c.read(favoritesProvider.notifier).load();
      await c
          .read(favoritesProvider.notifier)
          .toggle(siteKey: 'csp_A', vodId: '42', vodName: '示例影片');
      await c
          .read(favoritesProvider.notifier)
          .toggle(siteKey: 'csp_A', vodId: '42', vodName: '示例影片');

      expect(c.read(favoritesProvider), isEmpty);
      expect(c.read(tombstonesProvider).length, 1);
      expect(
        c.read(tombstonesProvider).first.identity,
        'favorite:csp_A:42',
      );
    });

    test('墓碑挡下旧数据复活（replaceAll 不写回被删对象）', () async {
      final ProviderContainer c = ProviderContainer();
      addTearDown(c.dispose);
      await c.read(tombstonesProvider.notifier).load();
      await c.read(favoritesProvider.notifier).load();
      final Favorite deleted = Favorite(
        identity: 'favorite:csp_A:42',
        siteKey: 'csp_A',
        vodId: '42',
        vodName: '被删的',
        createdAt: 1,
        updatedAt: 1,
      );
      await c
          .read(tombstonesProvider.notifier)
          .record(identity: DataIdentity.tryParse(deleted.identity)!, dataRev: 1);
      await c.read(favoritesProvider.notifier).replaceAll(<Favorite>[deleted]);
      expect(c.read(favoritesProvider), isEmpty);
    });

    test('同名不同源两条收藏共存', () async {
      final ProviderContainer c = ProviderContainer();
      addTearDown(c.dispose);
      await c.read(favoritesProvider.notifier).load();
      await c
          .read(favoritesProvider.notifier)
          .toggle(siteKey: 'csp_A', vodId: '1', vodName: '同名影片');
      await c
          .read(favoritesProvider.notifier)
          .toggle(siteKey: 'csp_B', vodId: '9', vodName: '同名影片');
      expect(c.read(favoritesProvider).length, 2);
    });

    test('来源改绑不动身份、只抬版本', () async {
      final ProviderContainer c = ProviderContainer();
      addTearDown(c.dispose);
      await c.read(favoritesProvider.notifier).load();
      await c
          .read(favoritesProvider.notifier)
          .toggle(
            siteKey: 'csp_A',
            vodId: '42',
            vodName: '示例影片',
            origin: 'http://old/tv',
          );
      await c
          .read(favoritesProvider.notifier)
          .rebindOrigin(
            identity: 'favorite:csp_A:42',
            sourceKey: 'src_2',
            origin: 'http://new/tv',
          );
      final Favorite f = c.read(favoritesProvider).first;
      expect(f.identity, 'favorite:csp_A:42');
      expect(f.origin, 'http://new/tv');
      expect(f.rev, 2);
    });
  });

  group('墓碑', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    test('重复删除同一条只留一条墓碑，rev 抬高', () async {
      final ProviderContainer c = ProviderContainer();
      addTearDown(c.dispose);
      await c.read(tombstonesProvider.notifier).load();
      final DataIdentity id = DataIdentity.favorite(siteKey: 'a', vodId: '1');
      await c.read(tombstonesProvider.notifier).record(identity: id, dataRev: 1);
      await c.read(tombstonesProvider.notifier).record(identity: id, dataRev: 5);
      expect(c.read(tombstonesProvider).length, 1);
      expect(c.read(tombstonesProvider).first.rev, greaterThanOrEqualTo(6));
    });

    test('远端墓碑合并收敛（rev 取大、确认取并集）', () async {
      final ProviderContainer c = ProviderContainer();
      addTearDown(c.dispose);
      await c.read(tombstonesProvider.notifier).load();
      final DataIdentity id = DataIdentity.favorite(siteKey: 'a', vodId: '1');
      await c.read(tombstonesProvider.notifier).record(identity: id, dataRev: 1);
      await c.read(tombstonesProvider.notifier).mergeRemote(<Tombstone>[
        Tombstone(
          identity: id.value,
          kind: DataKind.favorite,
          deletedAt: 1,
          deviceId: 'dev-b',
          rev: 9,
          confirmedBy: const <String>{'dev-b'},
        ),
      ]);
      final Tombstone merged = c.read(tombstonesProvider).single;
      expect(merged.rev, 9);
      expect(merged.confirmedBy.contains('dev-b'), isTrue);
    });

    test('清理必须所有活跃设备确认过', () async {
      final ProviderContainer c = ProviderContainer();
      addTearDown(c.dispose);
      await c.read(tombstonesProvider.notifier).load();
      final DataIdentity id = DataIdentity.favorite(siteKey: 'a', vodId: '1');
      await c.read(tombstonesProvider.notifier).record(identity: id, dataRev: 1);

      final String self = await c.read(tombstonesProvider.notifier).deviceId();
      expect(
        await c.read(tombstonesProvider.notifier).purgeConfirmed(
          <String>{self, 'dev-b'},
        ),
        isEmpty,
      );
      await c.read(tombstonesProvider.notifier).confirm(id.value, 'dev-b');
      final List<String> purged = await c
          .read(tombstonesProvider.notifier)
          .purgeConfirmed(<String>{self, 'dev-b'});
      expect(purged, <String>[id.value]);
      expect(c.read(tombstonesProvider), isEmpty);
    });
  });

  group('整包导出导入', () {
    BackupSnapshot snapshot({int favRev = 1, String name = '示例'}) =>
        BackupSnapshot(
          subscriptionUrls: const <String>['http://a/tv'],
          subscriptionActive: 'http://a/tv',
          favorites: <Map<String, Object?>>[
            <String, Object?>{
              'identity': 'favorite:csp_A:42',
              'siteKey': 'csp_A',
              'vodId': '42',
              'vodName': name,
              'rev': favRev,
            },
          ],
          history: <Map<String, Object?>>[
            <String, Object?>{
              'identity': 'watch:csp_A:42',
              'vodName': name,
              'positionMs': 1000,
              'durationMs': 2000,
              'rev': favRev,
            },
          ],
        );

    test('导出→解析，校验和一致', () {
      final BackupPackage pkg = BackupPackage(
        snapshot: snapshot(),
        createdAt: 1,
        deviceId: 'dev-a',
      );
      final (BackupPackage? decoded, ImportIssue issue) = BackupPackage.decode(
        pkg.encode(),
      );
      expect(issue, ImportIssue.none);
      expect(decoded, isNotNull);
      expect(decoded!.snapshot.favorites.length, 1);
      expect(decoded.snapshot.subscriptionActive, 'http://a/tv');
    });

    test('篡改内容后校验和不通过', () {
      final BackupPackage pkg = BackupPackage(snapshot: snapshot());
      final Map<String, Object?> json =
          jsonDecode(pkg.encode()) as Map<String, Object?>;
      final Map<String, Object?> data = json['data']! as Map<String, Object?>;
      final List<Object?> favs = data['favorites']! as List<Object?>;
      (favs.first! as Map<String, Object?>)['vodName'] = '被改过';
      final (BackupPackage? decoded, ImportIssue issue) = BackupPackage.decode(
        jsonEncode(json),
      );
      expect(decoded, isNull);
      expect(issue, ImportIssue.checksumMismatch);
    });

    test('格式与版本不符被拒', () {
      expect(
        BackupPackage.decode('{"format":"other","version":1,"data":{}}').$2,
        ImportIssue.wrongFormat,
      );
      final Map<String, Object?> json = <String, Object?>{
        'format': BackupPackage.formatName,
        'version': 99,
        'checksum': 'x',
        'data': <String, Object?>{},
      };
      expect(
        BackupPackage.decode(jsonEncode(json)).$2,
        ImportIssue.unsupportedVersion,
      );
      expect(BackupPackage.decode('not json').$2, ImportIssue.notJson);
    });

    test('预览区分新增/更新/冲突/墓碑挡下', () {
      final BackupSnapshot local = snapshot(favRev: 3, name: '本地名');
      final BackupSnapshot remoteNew = BackupSnapshot(
        favorites: <Map<String, Object?>>[
          <String, Object?>{
            'identity': 'favorite:csp_A:99',
            'siteKey': 'csp_A',
            'vodId': '99',
            'vodName': '新的',
            'rev': 1,
          },
        ],
      );
      BackupPreview p1 = BackupMerge.preview(
        current: local,
        incoming: remoteNew,
        tombstonedIdentities: const <String>{},
      );
      expect(p1.added, 1);

      BackupPreview p2 = BackupMerge.preview(
        current: local,
        incoming: snapshot(favRev: 9, name: '远端名'),
        tombstonedIdentities: const <String>{},
      );
      expect(p2.updated, 2);

      BackupPreview p3 = BackupMerge.preview(
        current: local,
        incoming: snapshot(favRev: 3, name: '同名但改了资料'),
        tombstonedIdentities: const <String>{},
      );
      expect(p3.conflicts, 2); // 收藏与历史各一条同 rev 内容不同 → 冲突，本地保留

      BackupPreview p4 = BackupMerge.preview(
        current: local,
        incoming: snapshot(favRev: 9),
        tombstonedIdentities: const <String>{'favorite:csp_A:42'},
      );
      expect(p4.removedByTombstone, 1);
    });

    test('导入合并保留本地更新、墓碑优先', () {
      final List<Map<String, Object?>> local = <Map<String, Object?>>[
        <String, Object?>{'identity': 'favorite:a:1', 'rev': 5, 'vodName': '本地'},
        <String, Object?>{'identity': 'favorite:a:2', 'rev': 1, 'vodName': '旧'},
      ];
      final List<Map<String, Object?>> remote = <Map<String, Object?>>[
        <String, Object?>{'identity': 'favorite:a:1', 'rev': 2, 'vodName': '远端旧'},
        <String, Object?>{'identity': 'favorite:a:2', 'rev': 4, 'vodName': '远端新'},
        <String, Object?>{'identity': 'favorite:a:3', 'rev': 1, 'vodName': '被删'},
      ];
      final List<Map<String, Object?>> merged = BackupMerge.merge(
        local,
        remote,
        <String>{'favorite:a:3'},
      );
      final Map<String, String> byId = <String, String>{
        for (final Map<String, Object?> m in merged)
          m['identity']! as String: m['vodName']! as String,
      };
      expect(byId['favorite:a:1'], '本地');
      expect(byId['favorite:a:2'], '远端新');
      expect(byId.containsKey('favorite:a:3'), isFalse);
    });

    test('订阅合并取并集，当前源保留本地', () {
      final (List<String> urls, String active) = BackupMerge.mergeSubscriptions(
        const BackupSnapshot(
          subscriptionUrls: <String>['http://a/tv'],
          subscriptionActive: 'http://a/tv',
        ),
        const BackupSnapshot(
          subscriptionUrls: <String>['http://a/tv', 'http://b/tv'],
          subscriptionActive: 'http://b/tv',
        ),
      );
      expect(urls, <String>['http://a/tv', 'http://b/tv']);
      expect(active, 'http://a/tv');
    });

    test('订阅内容指纹：换 URL 但站点集合不变时相同', () {
      expect(
        BackupMerge.contentFingerprint(<String>['csp_a', 'csp_b']),
        BackupMerge.contentFingerprint(<String>['csp_b', 'csp_a', 'csp_a']),
      );
      expect(
        BackupMerge.contentFingerprint(<String>['csp_a']),
        isNot(BackupMerge.contentFingerprint(<String>['csp_a', 'csp_c'])),
      );
    });

    test('导出文件的数据区不含任何凭据', () {
      final BackupPackage pkg = BackupPackage(snapshot: snapshot());
      final Map<String, Object?> root =
          jsonDecode(pkg.encode()) as Map<String, Object?>;
      final String dataOnly = jsonEncode(root['data']);
      for (final String secret in const <String>[
        'quark_cookie',
        'aliyun.session',
        'password',
        'Bearer ',
        'token":',
      ]) {
        expect(dataOnly.contains(secret), isFalse);
      }
      // 排除清单本身要出现在包里，用来告诉下游「这些刻意没导出」。
      expect(jsonEncode(root['excluded']).contains('quark_cookie'), isTrue);
    });
  });
}
