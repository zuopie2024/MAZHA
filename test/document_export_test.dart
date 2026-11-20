import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/data/backup_package.dart';
import 'package:m3_catvod/data/backup_service.dart';
import 'package:m3_catvod/data/document_export.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// D 阶段 P3：系统文件选择器交付（通道层）。
///
/// 真机走系统 UI，这里只验证通道语义：成功/取消/通道缺席/平台异常
/// 四种情况都必须可区分，且**取消不得伪装成成功**。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const MethodChannel channel = MethodChannel(DocumentExporter.channelName);
  final TestDefaultBinaryMessenger messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('P3-1 exportText 传文件名与内容，返回 uri', () async {
    Map<String, Object?>? seen;
    messenger.setMockMethodCallHandler(channel, (MethodCall call) async {
      if (call.method == 'exportText') {
        seen = (call.arguments as Map).cast<String, Object?>();
        return 'content://com.android.providers.downloads.documents/document/42';
      }
      return null;
    });

    final String? uri = await DocumentExporter(channel: channel).exportText(
      content: '{"format":"mazha.backup"}',
      fileName: 'mazha-backup-1.json',
    );

    expect(uri, 'content://com.android.providers.downloads.documents/document/42');
    expect(seen?['fileName'], 'mazha-backup-1.json');
    expect(seen?['content'], '{"format":"mazha.backup"}');
  });

  test('P3-2 用户取消（原生返回 null）→ 调用方拿到 null，不当成功', () async {
    messenger.setMockMethodCallHandler(channel, (MethodCall call) async => null);
    final String? uri = await DocumentExporter(channel: channel)
        .exportText(content: '{}', fileName: 'x.json');
    expect(uri, isNull);
  });

  test('P3-3 通道缺席（桌面/单测）→ null，不抛异常', () async {
    messenger.setMockMethodCallHandler(channel, null);
    expect(
      await DocumentExporter(channel: channel)
          .exportText(content: '{}', fileName: 'x.json'),
      isNull,
    );
    expect(await DocumentExporter(channel: channel).pickText(), isNull);
  });

  test('P3-4 平台异常（写失败）→ null，不伪装成功', () async {
    messenger.setMockMethodCallHandler(channel, (MethodCall call) async {
      throw PlatformException(code: 'write_failed', message: 'disk full');
    });
    expect(
      await DocumentExporter(channel: channel)
          .exportText(content: '{}', fileName: 'x.json'),
      isNull,
    );
  });

  test('P3-5 pickText 返回文件全文', () async {
    messenger.setMockMethodCallHandler(
      channel,
      (MethodCall call) async => call.method == 'pickText' ? '{"a":1}' : null,
    );
    expect(await DocumentExporter(channel: channel).pickText(), '{"a":1}');
  });

  test('P3-6 选回坏文件：被 preview 拒绝且不改动现有数据', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'favorites.v1': '[]',
    });
    final BackupService service = BackupService();

    final (BackupPreview? preview, ImportIssue issue, BackupPackage? pkg) =
        await service.preview('not a backup');

    expect(preview, isNull);
    expect(pkg, isNull);
    expect(issue, ImportIssue.notJson);

    // 没有走 importPackage：现有数据原样
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('favorites.v1'), '[]');
  });

  test('P3-7 选回不兼容版本：被拒绝且不改动现有数据', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final BackupService service = BackupService();

    final String text = BackupPackage(
      snapshot: const BackupSnapshot(),
      createdAt: 1,
      deviceId: 'dev-x',
    ).encode().replaceFirst('"version": 1', '"version": 99');

    final (BackupPreview? preview, ImportIssue issue, BackupPackage? _) =
        await service.preview(text);
    expect(preview, isNull);
    expect(issue, ImportIssue.unsupportedVersion);

    final ImportReport report = await service.importPackage(text);
    expect(report.outcome, ImportOutcome.rejected);
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('favorites.v1'), isNull);
  });
}
