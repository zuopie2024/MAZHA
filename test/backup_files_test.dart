import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/data/backup_files.dart';
import 'package:m3_catvod/data/backup_package.dart';
import 'package:m3_catvod/data/backup_service.dart';
import 'package:m3_catvod/data/favorites.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// D 阶段批次 B：整包备份要能**真正交付**（可被 adb pull / 文件管理器取走），
/// 并且能从落盘文件恢复回来。这里验证导出→落盘→列举→读回→导入的闭环。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory temp;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    temp = await Directory.systemTemp.createTemp('mazha-backup-test');
  });

  tearDown(() async {
    if (await temp.exists()) {
      await temp.delete(recursive: true);
    }
  });

  BackupFileStore storeIn(Directory dir) =>
      BackupFileStore(externalDirectory: () async => dir);

  /// 用真实 store 写一条收藏，保证快照里有内容可验。
  Future<void> seedFavorite() async {
    final ProviderContainer c = ProviderContainer();
    addTearDown(c.dispose);
    await c.read(favoritesProvider.notifier).load();
    await c.read(favoritesProvider.notifier).toggle(
      siteKey: 'csp_a',
      vodId: '42',
      vodName: '示例片',
      subscriptionId: 'sub_x',
      origin: 'https://a.example.com/tv',
    );
  }

  test('导出落盘：文件存在、名字符合约定、大小等于内容长度', () async {
    final BackupFileStore store = storeIn(temp);
    final String text = await BackupService().exportText();

    final BackupFile file = await store.write(text);

    expect(file.path.startsWith(temp.path), isTrue);
    expect(file.name, startsWith('mazha-backup-'));
    expect(file.name, endsWith('.json'));
    expect(await File(file.path).exists(), isTrue);
    expect(file.bytes, text.length);
    expect(file.sizeLabel, isNotEmpty);
  });

  test('列举：新的在前，且忽略非备份文件', () async {
    final BackupFileStore store = storeIn(temp);
    await File('${temp.path}/notes.txt').writeAsString('x');
    await File('${temp.path}/mazha-backup-1.json').writeAsString('{}');
    await Future<void>.delayed(const Duration(milliseconds: 5));
    final BackupFile newest = await store.write('{"format":"mazha.backup"}');

    final List<BackupFile> files = await store.list();

    expect(files.length, 2);
    expect(files.first.name, newest.name);
    expect(files.any((BackupFile f) => f.name == 'notes.txt'), isFalse);
  });

  test('闭环：导出 → 落盘 → 读回 → 导入真的改了数据', () async {
    await seedFavorite();
    final BackupFileStore store = storeIn(temp);
    final BackupFile file = await store.write(await BackupService().exportText());

    final String text = await store.read(file);
    final (BackupPreview? preview, ImportIssue issue, BackupPackage? pkg) =
        await BackupService().preview(text);
    expect(issue, ImportIssue.none);
    expect(preview, isNotNull);
    expect(pkg, isNotNull);
    expect(preview!.versionCompatible, isTrue);
    // 同一份数据原样导回：不会重复新增（幂等）
    expect(preview.added, 0);

    // 清空后从文件恢复
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final ImportReport report = await BackupService().importPackage(text);
    expect(report.outcome, ImportOutcome.ok);

    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(BackupKeys.favorites), contains('favorite:'));
    final List<dynamic> favorites =
        jsonDecode(prefs.getString(BackupKeys.favorites)!) as List<dynamic>;
    expect(favorites.length, 1);
  });

  test('损坏文件：读得回来但导入被拒，不产生伪成功', () async {
    final BackupFileStore store = storeIn(temp);
    final BackupFile file = await store.write('{ not json');
    final String text = await store.read(file);

    final (BackupPreview? preview, ImportIssue issue, _) =
        await BackupService().preview(text);

    expect(preview, isNull);
    expect(issue, ImportIssue.notJson);
  });

  test('外部目录不可用 → 退化到私有目录（导出不失败）', () async {
    final Directory fallback = Directory('${temp.path}/private');
    await fallback.create(recursive: true);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (MethodCall call) async => fallback.path,
        );
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            null,
          );
    });

    final BackupFileStore store = BackupFileStore(
      externalDirectory: () async => null,
    );
    final BackupFile file = await store.write('{"format":"mazha.backup"}');

    expect(file.path.startsWith(fallback.path), isTrue);
  });
}
