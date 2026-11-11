import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/diag/diag_event.dart';
import 'package:m3_catvod/diag/diag_store.dart';
import 'package:m3_catvod/diag/playback_diag.dart';

/// SOURCE-P2-08B1：诊断记录核心的 13 项验收测试。
///
/// 全部使用临时目录 + 注入时钟，跑真实文件 IO，不做 mock 文件系统。
void main() {
  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('p08b1_');
  });

  tearDown(() {
    if (tmp.existsSync()) {
      tmp.deleteSync(recursive: true);
    }
  });

  String pathOf(String name) => '${tmp.path}/$name.jsonl';

  int diagSeed = 0;

  PlaybackDiag buildDiag({
    String? name,
    DateTime Function()? clock,
    int maxMemory = 500,
  }) {
    final DiagFileStore store = DiagFileStore(
      path: pathOf(name ?? 'diag'),
      clock: clock,
    );
    return PlaybackDiag(
      store: store,
      clock: clock,
      maxMemory: maxMemory,
      appVersion: '0.1.0+1',
      configVersion: 'fp2:caa8f739',
      random: Random(7 + diagSeed++),
    );
  }

  // 1. 13 类事件的字段完整性
  test('T01 13 类事件都存在且字段集合等于白名单', () {
    expect(DiagEvent.values.length, 13);
    final Set<String> wires =
        DiagEvent.values.map((DiagEvent e) => e.wire).toSet();
    expect(wires.length, 13);
    expect(
      wires,
      containsAll(<String>[
        'source_selected',
        'detail_started',
        'detail_completed',
        'player_started',
        'player_url_returned',
        'player_url_empty',
        'media_type_detected',
        'hls_master_received',
        'hls_variant_received',
        'hls_segment_received',
        'player_initialized',
        'playback_error',
        'playback_released',
      ]),
    );

    for (final DiagEvent evt in DiagEvent.values) {
      final List<String> allowed = kDiagEventKeys[evt.wire]!;
      final Map<String, Object?> payload = <String, Object?>{
        for (final String key in allowed) key: _sampleFor(key),
      };
      final DiagRecord record = DiagRecord(
        evt: evt,
        sid: 'a1b2c3d4',
        ep: 0,
        stage: DiagStage.playback,
        outcome: DiagOutcome.success,
        ts: DateTime.utc(2026, 11, 11, 12),
        site: 'vis',
        flag: 'FF有广',
        app: '0.1.0+1',
        cfg: 'fp2:caa8f739',
        payload: payload,
      );
      final Set<String> keys = record.keys;
      expect(
        keys,
        <String>{...kDiagCommonKeys, ...allowed},
        reason: '${evt.wire} 字段集合必须等于公共 + 专属白名单',
      );
      expect(keys.length, kDiagCommonKeys.length + allowed.length);
    }
  });

  // 2. 五态区分
  test('T02 五态互斥且原样落盘，不会被归一成成功/失败', () async {
    final PlaybackDiag diag = buildDiag();
    diag.startSession(site: 'vis');
    for (final DiagOutcome outcome in DiagOutcome.values) {
      final DiagRecord? r = diag.emit(
        DiagEvent.detailCompleted,
        stage: DiagStage.detail,
        outcome: outcome,
      );
      expect(r, isNotNull);
      expect(r!.toJson()['outcome'], outcome.wire);
    }
    await diag.flush();
    final List<String> lines = _lines(pathOf('diag'));
    expect(lines.length, 5);
    final Set<String> outcomes = lines
        .map((String l) => jsonDecode(l) as Map<String, Object?>)
        .map((Map<String, Object?> m) => m['outcome']! as String)
        .toSet();
    expect(outcomes, <String>{
      'success',
      'failed',
      'not_applicable',
      'not_tested',
      'unobserved',
    });
  });

  // 3. sid 关联与隔离
  test('T03 sid 每个会话独立，ep 只在会话内递增', () async {
    final PlaybackDiag a = buildDiag(name: 'a');
    final PlaybackDiag b = buildDiag(name: 'b');

    final String sid1 = a.startSession(site: 'vis');
    a.emit(DiagEvent.playerStarted, stage: DiagStage.playback);
    a.nextEpoch();
    a.emit(DiagEvent.playerUrlReturned, stage: DiagStage.resolve);

    final String sid2 = b.startSession(site: 'dm84');
    b.emit(DiagEvent.playerStarted, stage: DiagStage.playback);

    expect(sid1.length, 8);
    expect(sid2.length, 8);
    expect(sid1, isNot(equals(sid2)));

    await a.flush();
    final List<Map<String, Object?>> linesA = _lines(pathOf('a'))
        .map((String l) => jsonDecode(l) as Map<String, Object?>)
        .toList();
    expect(linesA.every((Map<String, Object?> m) => m['sid'] == sid1), isTrue);
    expect(linesA.first['ep'], 0);
    expect(linesA.last['ep'], 1);

    final String sid3 = a.startSession(site: 'vis');
    expect(sid3, isNot(equals(sid1)));
    final DiagRecord? r = a.emit(DiagEvent.playerStarted);
    expect(r!.ep, 0, reason: '新会话 ep 归零');
    expect(r.sid, sid3);
  });

  // 4. ±3 秒近似关联边界
  test('T04 时间近似关联只在 ±3 秒内命中，并标 corr=time', () async {
    final DateTime base = DateTime(2026, 11, 11, 12, 0, 0);
    final PlaybackDiag diag = buildDiag(clock: () => base);
    diag.startSession(site: 'vis');
    diag.emit(
      DiagEvent.hlsMasterReceived,
      stage: DiagStage.proxy,
      outcome: DiagOutcome.success,
      payload: <String, Object?>{
        'host_domain': 'ffzy-plays.com',
        'bytes': 404,
        'variant_count': 1,
      },
      at: base,
    );

    expect(diag.matchByTime(hostDomain: 'ffzy-plays.com', at: base).length, 1);
    expect(
      diag
          .matchByTime(
            hostDomain: 'ffzy-plays.com',
            at: base.add(const Duration(seconds: 3)),
          )
          .length,
      1,
      reason: '正好 3 秒仍在窗内',
    );
    expect(
      diag
          .matchByTime(
            hostDomain: 'ffzy-plays.com',
            at: base.add(const Duration(seconds: 3, milliseconds: 1)),
          )
          .length,
      0,
      reason: '3 秒 +1 ms 出窗',
    );
    expect(
      diag.matchByTime(hostDomain: 'other.com', at: base).length,
      0,
      reason: '不同 host_domain 不归并',
    );
    expect(
      diag.matchByTime(hostDomain: 'ffzy-plays.com', at: base).first['corr'],
      'time',
      reason: '近似关联必须显式标记',
    );
  });

  // 5. URL 白名单摘要
  test('T05 URL 只留 scheme/host_domain/port/ext/len/qkey_count', () {
    final DiagUrlSummary s = DiagUrlSummary.of(
      'https://v14.wsyzym3u8.com:8443/2026/11/index.m3u8?sign=SECRET&expires=1',
    );
    expect(s.scheme, 'https');
    expect(s.hostDomain, 'wsyzym3u8.com', reason: 'eTLD+1，去掉子域');
    expect(s.port, 8443);
    expect(s.ext, 'm3u8');
    expect(s.length, greaterThan(40));
    expect(s.qkeys.length, 2);

    final String json = jsonEncode(s.payload);
    expect(json.contains('://'), isFalse);
    expect(json.contains('/2026/'), isFalse);
    expect(json.contains('SECRET'), isFalse);
    expect(json.contains('sign'), isFalse, reason: '只留键名计数，不落键名');
    expect(json.contains('wsyzym3u8.com'), isTrue);

    expect(DiagUrlSummary.of('').hostDomain, '-');
    expect(DiagUrlSummary.of('not a url').hostDomain, '-');
    expect(DiagUrlSummary.of('quark://file/abc?pwd=1').hostDomain, '-');
    expect(registrableDomain('a.b.com.cn'), 'b.com.cn');
    expect(registrableDomain('127.0.0.1'), '127.0.0.1');
  });

  // 6. 敏感值扫描
  test('T06 分享 ID/pwd/fid/token/Cookie/Authorization 一律不落盘', () async {
    final PlaybackDiag diag = buildDiag();
    diag.startSession(site: 'vis');
    final DiagRecord? r = diag.emit(
      DiagEvent.playerUrlReturned,
      stage: DiagStage.resolve,
      outcome: DiagOutcome.success,
      payload: <String, Object?>{
        'url': 'https://x.com/a.m3u8?sign=SECRET_SIGN',
        'path': '/a/b.m3u8',
        'cookie': 'sid=SECRET_COOKIE',
        'authorization': 'Bearer SECRET_TOKEN',
        'pwd': 'SECRET_PWD',
        'fid': 'SECRET_FID',
        'share': 'SECRET_SHARE',
        'token': 'SECRET_TOKEN2',
        'kind': 'hls',
        'scheme': 'https',
        'host_domain': 'x.com',
        'ext': 'm3u8',
        'qkey_count': 1,
        'len': 36,
        'parse': 0,
        'ms': 12,
      },
    );
    expect(r, isNotNull);
    expect(r!.droppedKeys, 8, reason: '8 个禁用键必须被丢弃');
    await diag.flush();

    final String all = File(pathOf('diag')).readAsStringSync();
    for (final String secret in <String>[
      'SECRET_SIGN',
      'SECRET_COOKIE',
      'SECRET_TOKEN',
      'SECRET_PWD',
      'SECRET_FID',
      'SECRET_SHARE',
      '://',
      'pwd=',
      'fid=',
      'sign=',
    ]) {
      expect(all.contains(secret), isFalse, reason: '不得出现 $secret');
    }
    expect(all.contains('"kind":"hls"'), isTrue);
  });

  // 7. JSONL 格式与并发写
  test('T07 JSONL 逐行合法，并发写入串行化', () async {
    final PlaybackDiag diag = buildDiag();
    diag.startSession(site: 'vis');
    for (int i = 0; i < 50; i++) {
      diag.emit(
        DiagEvent.hlsSegmentReceived,
        stage: DiagStage.proxy,
        outcome: DiagOutcome.success,
        payload: <String, Object?>{
          'host_domain': 'ffzy-plays.com',
          'status': 200,
          'bytes': 1000 + i,
          'has_range': false,
          'ct_class': 'video',
          'ms': 5,
        },
      );
    }
    await diag.flush();
    final List<String> lines = _lines(pathOf('diag'));
    expect(lines.length, 50);
    for (final String line in lines) {
      final Object? decoded = jsonDecode(line);
      expect(decoded, isA<Map<String, Object?>>());
      expect(line.contains('\n'), isFalse, reason: '一行一条，不允许嵌入换行');
    }
  });

  // 8. 1 MB 轮转
  test('T08 单文件写满 1 MB 即轮转为 .1', () async {
    final DiagFileStore store = DiagFileStore(path: pathOf('rot'), maxBytes: 2 * 1024);
    await store.append('${'x' * 900}\n');
    await store.append('${'x' * 900}\n');
    expect(File('${pathOf('rot')}.1').existsSync(), isFalse, reason: '未超限不轮转');
    await store.append('${'x' * 900}\n');
    expect(File('${pathOf('rot')}.1').existsSync(), isTrue, reason: '超限后旧文件变 .1');
    expect(File(pathOf('rot')).lengthSync(), lessThanOrEqualTo(2 * 1024));
    await store.close();
  });

  // 9. 两轮文件上限
  test('T09 只保留当前文件 + 一代轮转，最老一代被删除', () async {
    final DiagFileStore store = DiagFileStore(
      path: pathOf('cap'),
      maxBytes: 1024,
      maxRotations: 1,
    );
    for (int i = 0; i < 6; i++) {
      await store.append('${'y' * 700}\n');
    }
    final List<File> files = <File>[
      File(pathOf('cap')),
      File('${pathOf('cap')}.1'),
      File('${pathOf('cap')}.2'),
    ].where((File f) => f.existsSync()).toList();
    expect(files.length, 2, reason: '当前 + 一代，共 2 个文件');
    expect(File('${pathOf('cap')}.2').existsSync(), isFalse);
    for (final File f in files) {
      expect(f.lengthSync(), lessThanOrEqualTo(1024 + 700));
    }
    await store.close();
  });

  // 10. 7 天过期清理
  test('T10 超过 7 天的诊断文件在 open 时被清理', () async {
    final String p = pathOf('expire');
    final File f = File(p);
    f.writeAsStringSync('old\n');
    f.setLastModifiedSync(DateTime.now().subtract(const Duration(days: 8)));

    final File fresh = File('$p.1');
    fresh.writeAsStringSync('fresh\n');

    final DiagFileStore store = DiagFileStore(path: p);
    await store.open();
    expect(File(p).existsSync(), isFalse, reason: '8 天前的文件删除');
    expect(File('$p.1').existsSync(), isTrue, reason: '新文件保留');
    expect(store.expiredRemovals, 1);
    await store.close();
  });

  // 11. 内存 500 条上限
  test('T11 内存最多保留 500 条，超出丢最旧', () {
    final PlaybackDiag diag = buildDiag(maxMemory: 500);
    diag.startSession();
    for (int i = 0; i < 620; i++) {
      diag.emit(
        DiagEvent.hlsSegmentReceived,
        payload: <String, Object?>{'bytes': i},
      );
    }
    expect(diag.recent.length, 500);
    expect(diag.recent.first['bytes'], 120);
    expect(diag.recent.last['bytes'], 619);
  });

  // 12. 写入失败不影响播放
  test('T12 写入失败只计数，不向调用方抛异常', () async {
    // 把文件路径指到一个「文件」下面，父目录不可能是目录 → 必然失败。
    final File blocker = File('${tmp.path}/blocker');
    blocker.writeAsStringSync('x');
    final DiagFileStore store = DiagFileStore(path: '${blocker.path}/diag.jsonl');
    final PlaybackDiag diag = PlaybackDiag(store: store, random: Random(1));
    diag.startSession(site: 'vis');

    DiagRecord? record;
    expect(() {
      record = diag.emit(DiagEvent.playerStarted, stage: DiagStage.playback);
    }, returnsNormally);
    expect(record, isNotNull);
    await diag.flush();
    expect(store.writeFailures, greaterThan(0));
    expect(diag.recent.length, 1, reason: '写盘失败不影响内存记录');
  });

  // 13. 关闭与资源释放
  test('T13 dispose 后不再写入，队列已排空', () async {
    final PlaybackDiag diag = buildDiag();
    diag.startSession();
    diag.emit(DiagEvent.playerStarted);
    await diag.dispose();
    final int before = File(pathOf('diag')).lengthSync();

    diag.emit(DiagEvent.playerUrlEmpty, payload: <String, Object?>{'parse': 1});
    await diag.flush();
    expect(File(pathOf('diag')).lengthSync(), before, reason: '关闭后不再落盘');
    expect(diag.enabled, isFalse);
  });
}

Object? _sampleFor(String key) {
  switch (key) {
    case 'ms':
    case 'bytes':
    case 'len':
    case 'ep_count':
    case 'flag_count':
    case 'variant_count':
    case 'segments':
    case 'status':
    case 'port':
    case 'qkey_count':
    case 'dur_ms':
    case 'width':
    case 'height':
    case 'streams_open':
    case 'id_len':
    case 'ep_len':
    case 'parse':
      return <String, Object?>{'ms': 12, 'bytes': 10, 'len': 10, 'ep_count': 2}[key] ?? 1;
    case 'has_map':
    case 'has_key':
    case 'byterange':
    case 'has_range':
    case 'resume':
      return false;
    case 'kind':
      return 'hls';
    case 'scheme':
      return 'https';
    case 'host_domain':
      return 'ffzy-plays.com';
    case 'ext':
      return 'm3u8';
    case 'by':
      return 'suffix';
    case 'hint':
      return 'hls';
    case 'ct_class':
      return 'video';
    case 'cls':
      return 'platform';
    case 'code':
      return 'wx';
    case 'msg_digest':
      return 'Source error';
    case 'stage_name':
      return 'init';
    case 'error_cls':
      return 'timeout';
    case 'reason':
      return 'dispose';
    case 'corr':
      return 'time';
    case 'id_kind':
      return 'html';
    case 'jx':
      return 0;
    default:
      return 'x';
  }
}

List<String> _lines(String path) {
  final File f = File(path);
  if (!f.existsSync()) {
    return <String>[];
  }
  return f
      .readAsStringSync()
      .split('\n')
      .where((String l) => l.trim().isNotEmpty)
      .toList(growable: false);
}
