import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/diag/diag_event.dart';
import 'package:m3_catvod/diag/diag_export.dart';
import 'package:m3_catvod/diag/diag_records.dart';
import 'package:m3_catvod/diag/diag_settings.dart';
import 'package:m3_catvod/diag/diag_store.dart';
import 'package:m3_catvod/diag/playback_diag.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// SOURCE-P2-08B2-2：诊断管理（开关 / 查看 / 清空 / 导出）的回归测试。
///
/// 所有断言都落在**最终产物**上：磁盘文件内容、`recent` 内存、导出文件字节、
/// SharedPreferences 键值 —— 而不是中间对象。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmp;
  late DiagFileStore store;
  late PlaybackDiag diag;

  PlaybackDiag buildDiag(DiagFileStore s) => PlaybackDiag(
        store: s,
        appVersion: '0.1.0',
        configVersion: 'fp2:test',
        clock: () => DateTime(2026, 11, 11, 20, 0, 0),
      );

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('diagm');
    store = DiagFileStore(path: '${tmp.path}/playback_diag.jsonl');
    diag = buildDiag(store);
  });

  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {
      // 忽略清理失败
    }
  });

  List<String> readDiagFile() {
    final File f = File(store.path);
    if (!f.existsSync()) {
      return const <String>[];
    }
    return f
        .readAsLinesSync()
        .where((String l) => l.trim().isNotEmpty)
        .toList(growable: false);
  }

  test('T01 开关默认开启，并持久化到 SharedPreferences', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final SharedPreferences prefs = await SharedPreferences.getInstance();

    final bool initial = await DiagSettings.load(prefs: prefs, diag: diag);
    expect(initial, isTrue);
    expect(diag.enabled, isTrue);

    final bool now = await DiagSettings.setEnabled(false, prefs: prefs, diag: diag);
    expect(now, isFalse);
    expect(prefs.getBool(DiagSettings.kEnabledKey), isFalse);

    // 换一个实例重新 load，仍然是关闭。
    final PlaybackDiag other = buildDiag(store);
    final bool reloaded = await DiagSettings.load(prefs: prefs, diag: other);
    expect(reloaded, isFalse);
    expect(other.enabled, isFalse);
  });

  test('T02 关闭后普通事件与代理事件都不落盘、不进内存', () async {
    diag.enabled = false;

    final DiagRecord? normal = diag.emit(
      DiagEvent.playerStarted,
      stage: DiagStage.playback,
      outcome: DiagOutcome.success,
    );
    final DiagRecord? proxy = diag.emitProxy(
      DiagEvent.hlsSegmentReceived,
      host: 'example.com',
      status: 200,
      bytes: 1024,
    );
    await store.drain();

    expect(normal, isNull);
    expect(proxy, isNull);
    expect(diag.recent, isEmpty);
    expect(diag.skippedWhenDisabled, 2);
    expect(readDiagFile(), isEmpty);
  });

  test('T03 重新开启后恢复记录', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final SharedPreferences prefs = await SharedPreferences.getInstance();

    await DiagSettings.setEnabled(false, prefs: prefs, diag: diag);
    diag.emit(DiagEvent.playerStarted);
    await DiagSettings.setEnabled(true, prefs: prefs, diag: diag);
    diag.emit(DiagEvent.playerStarted, outcome: DiagOutcome.success);
    await store.drain();

    expect(readDiagFile().length, 1);
    expect(diag.recent.length, 1);
  });

  test('T04 记录按时间倒序读取，字段已白名单化', () async {
    diag.emit(
      DiagEvent.detailStarted,
      stage: DiagStage.detail,
      outcome: DiagOutcome.success,
      payload: <String, Object?>{'id_len': 5},
      at: DateTime(2026, 11, 11, 20, 0, 0),
    );
    diag.emit(
      DiagEvent.playerUrlReturned,
      outcome: DiagOutcome.success,
      payload: <String, Object?>{
        'kind': 'other',
        'len': 322,
        'host_domain': '127.0.0.1',
        'url': 'https://secret.example.com/a?sign=SECRET_SIGN',
        'pwd': 'SECRET_PWD',
      },
      at: DateTime(2026, 11, 11, 20, 0, 5),
    );
    await store.drain();

    final List<String> lines = await store.readRecords();
    expect(lines.length, 2);

    final List<DiagEntry> entries = parseDiagRecords(lines);
    expect(entries.length, 2);
    // 倒序：最新的 player_url_returned 在前。
    expect(entries.first.evt, 'player_url_returned');
    expect(entries.last.evt, 'detail_started');
    expect(entries.first.payload.containsKey('url'), isFalse);
    expect(entries.first.payload.containsKey('pwd'), isFalse);
    expect(entries.first.payload['host_domain'], '127.0.0.1');

    final String all = lines.join('\n');
    expect(all.contains('SECRET_SIGN'), isFalse);
    expect(all.contains('SECRET_PWD'), isFalse);
    expect(all.contains('://'), isFalse);
  });

  test('T05 五种 outcome 原样保留并按中文展示', () async {
    for (final DiagOutcome o in DiagOutcome.values) {
      diag.emit(DiagEvent.playerStarted, outcome: o);
    }
    await store.drain();

    final List<DiagEntry> entries = parseDiagRecords(await store.readRecords());
    expect(entries.length, 5);
    expect(
      entries.map((DiagEntry e) => e.outcome).toSet(),
      <String>{'success', 'failed', 'not_applicable', 'not_tested', 'unobserved'},
    );
    expect(diagOutcomeLabel('success'), '成功');
    expect(diagOutcomeLabel('failed'), '失败');
    expect(diagOutcomeLabel('not_applicable'), '不适用');
    expect(diagOutcomeLabel('not_tested'), '未测试');
    expect(diagOutcomeLabel('unobserved'), '未观测');
  });

  test('T06 未关联的代理事件显示为未关联', () async {
    diag.emitProxy(
      DiagEvent.hlsMasterReceived,
      host: 'ffzy-plays.com',
      bytes: 97,
      count: 1,
      at: DateTime(2026, 11, 11, 20, 30, 0),
    );
    await store.drain();

    final DiagEntry entry = parseDiagRecords(await store.readRecords()).single;
    expect(entry.evt, 'hls_master_received');
    expect(entry.sid, '-');
    expect(entry.unassociated, isTrue);
    expect(entry.shortSid, '—');
    expect(entry.outcome, 'unobserved');
  });

  test('T07 清空同时清除文件与内存，且不动观看历史', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'watch_history': jsonEncode(<Map<String, Object?>>[
        <String, Object?>{'vodName': '某剧', 'positionMs': 1234},
      ]),
    });
    final SharedPreferences prefs = await SharedPreferences.getInstance();

    diag.emit(DiagEvent.playerStarted);
    diag.emit(DiagEvent.playerInitialized);
    await store.drain();
    expect(readDiagFile().length, 2);
    expect(diag.recent.length, 2);

    await store.clear();
    diag.clearMemory();

    expect(readDiagFile(), isEmpty);
    expect(diag.recent, isEmpty);
    expect(prefs.getString('watch_history'), contains('某剧'));
  });

  test('T08 导出 JSONL 有效，文件名带时间戳前缀', () async {
    const MethodChannel mock = MethodChannel('test/share');
    final List<MethodCall> calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(mock, (MethodCall call) async {
      calls.add(call);
      return null;
    });

    diag.emit(
      DiagEvent.playerUrlReturned,
      outcome: DiagOutcome.success,
      payload: <String, Object?>{'kind': 'other', 'len': 322},
    );
    await store.drain();

    final DiagExportResult result = await DiagExport.export(
      store: store,
      diag: diag,
      root: tmp,
      channelOverride: mock,
      now: DateTime(2026, 11, 11, 21, 2, 3),
    );

    expect(result.ok, isTrue);
    expect(result.count, 1);
    expect(result.path, isNotNull);
    expect(result.path!, contains('MAZHA-playback-diagnostics-20261111-210203.jsonl'));
    expect(File(result.path!).existsSync(), isTrue);
    expect(calls.single.method, 'shareFile');
    expect((calls.single.arguments as Map)['mime'], 'application/x-ndjson');

    final List<String> exported = File(result.path!)
        .readAsLinesSync()
        .where((String l) => l.trim().isNotEmpty)
        .toList();
    expect(exported.length, 1);
    final Map<String, Object?> decoded =
        jsonDecode(exported.single) as Map<String, Object?>;
    expect(decoded['evt'], 'player_url_returned');
    expect(decoded['outcome'], 'success');

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(mock, null);
  });

  test('T09 导出内容敏感信息零命中', () async {
    const MethodChannel mock = MethodChannel('test/share');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(mock, (MethodCall call) async => null);

    diag.emit(
      DiagEvent.playerUrlReturned,
      outcome: DiagOutcome.success,
      payload: <String, Object?>{
        'kind': 'other',
        'len': 200,
        'host_domain': 'vip.example.com',
        'url': 'https://vip.example.com/a.m3u8?sign=SECRET_SIGN&token=SECRET_TOKEN',
        'pwd': 'SECRET_PWD',
        'fid': 'SECRET_FID',
        'cookie': 'SECRET_COOKIE',
        'authorization': 'Bearer SECRET_AUTH',
        'qkeys': 'sign,token',
      },
    );
    // 关掉会话再开启，模拟真实事件序列
    diag.startSession(site: '视界', flag: 'FF有广');
    diag.emit(DiagEvent.playerInitialized, outcome: DiagOutcome.success);
    await store.drain();

    final DiagExportResult result = await DiagExport.export(
      store: store,
      diag: diag,
      root: tmp,
      channelOverride: mock,
    );
    expect(result.ok, isTrue);

    final String body = File(result.path!).readAsStringSync();
    for (final String bad in <String>[
      'SECRET_SIGN',
      'SECRET_TOKEN',
      'SECRET_PWD',
      'SECRET_FID',
      'SECRET_COOKIE',
      'SECRET_AUTH',
      '://',
      'pwd=',
      'sign=',
      'token=',
      'fid=',
      'Authorization',
      'Cookie',
    ]) {
      expect(body.contains(bad), isFalse, reason: '导出文件不应包含 $bad');
    }
    expect(RegExp(r'[0-9a-fA-F]{32,}').hasMatch(body), isFalse);

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(mock, null);
  });

  test('T10 分享失败给出明确反馈且不抛异常', () async {
    const MethodChannel mock = MethodChannel('test/share');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(mock, (MethodCall call) async {
      throw PlatformException(code: 'share_failed', message: 'no activity');
    });

    diag.emit(DiagEvent.playerStarted, outcome: DiagOutcome.success);
    await store.drain();

    final DiagExportResult result = await DiagExport.export(
      store: store,
      diag: diag,
      root: tmp,
      channelOverride: mock,
    );
    expect(result.ok, isFalse);
    expect(result.count, 1);
    expect(result.error, contains('分享失败'));
    expect(result.error, contains('no activity'));

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(mock, null);
  });

  test('T11 无记录时导出返回空状态文案', () async {
    const MethodChannel mock = MethodChannel('test/share');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(mock, (MethodCall call) async => null);

    final DiagExportResult result = await DiagExport.export(
      store: store,
      diag: diag,
      root: tmp,
      channelOverride: mock,
    );
    expect(result.ok, isFalse);
    expect(result.count, 0);
    expect(result.error, '暂无诊断记录可导出');
    expect(parseDiagRecords(const <String>[]), isEmpty);
    expect(parseDiagRecords(await store.readRecords()), isEmpty);

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(mock, null);
  });

  test('T12 重复开关 / 清空 / 导出不崩溃且结果稳定', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    const MethodChannel mock = MethodChannel('test/share');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(mock, (MethodCall call) async => null);

    for (int i = 0; i < 3; i++) {
      await DiagSettings.setEnabled(false, prefs: prefs, diag: diag);
      await DiagSettings.setEnabled(true, prefs: prefs, diag: diag);
    }
    expect(diag.enabled, isTrue);

    diag.emit(DiagEvent.playerStarted, outcome: DiagOutcome.success);
    await store.drain();

    for (int i = 0; i < 3; i++) {
      final DiagExportResult r = await DiagExport.export(
        store: store,
        diag: diag,
        root: tmp,
        channelOverride: mock,
      );
      expect(r.ok, isTrue);
    }

    await store.clear();
    diag.clearMemory();
    await store.clear();
    diag.clearMemory();
    expect(readDiagFile(), isEmpty);
    expect(diag.recent, isEmpty);

    final DiagExportResult empty = await DiagExport.export(
      store: store,
      diag: diag,
      root: tmp,
      channelOverride: mock,
    );
    expect(empty.ok, isFalse);
    expect(empty.error, '暂无诊断记录可导出');

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(mock, null);
  });

  test('T13 导出前会清掉上一批导出文件', () async {
    const MethodChannel mock = MethodChannel('test/share');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(mock, (MethodCall call) async => null);

    final Directory exports = Directory('${tmp.path}/exports')..createSync();
    File('${exports.path}/MAZHA-playback-diagnostics-20250101-000000.jsonl')
        .writeAsStringSync('{"evt":"player_started"}\n');

    diag.emit(DiagEvent.playerStarted, outcome: DiagOutcome.success);
    await store.drain();

    final DiagExportResult result = await DiagExport.export(
      store: store,
      diag: diag,
      root: tmp,
      channelOverride: mock,
    );
    expect(result.ok, isTrue);

    final List<String> names = exports
        .listSync()
        .map((FileSystemEntity e) => e.path.split(Platform.pathSeparator).last)
        .toList();
    expect(names.length, 1);
    expect(names.single, contains('MAZHA-playback-diagnostics-'));

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(mock, null);
  });
}
