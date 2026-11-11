import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/diag/diag_event.dart';
import 'package:m3_catvod/diag/diag_store.dart';
import 'package:m3_catvod/diag/playback_diag.dart';
import 'package:m3_catvod/diag/proxy_diag_channel.dart';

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

  // ---------------------------------------------------------------------------
  // SOURCE-P2-08B2-1：代理侧三个事件（master / variant / segment）
  // ---------------------------------------------------------------------------

  test('T14 代理三事件的字段集合等于白名单，且都标 corr=time', () async {
    final PlaybackDiag diag = buildDiag(name: 'proxy');
    final DateTime now = DateTime(2026, 11, 11, 16, 0, 0);
    diag.startSession(site: '视界', flag: 'FF有广');

    diag.emitProxy(
      DiagEvent.hlsMasterReceived,
      host: 'vip.ffzy-plays.com',
      bytes: 97,
      count: 1,
      ms: 1889,
      at: now.add(const Duration(seconds: 1)),
    );
    diag.emitProxy(
      DiagEvent.hlsVariantReceived,
      host: 'vip.ffzy-plays.com',
      bytes: 33659,
      count: 363,
      ms: 966,
      hasMap: false,
      hasKey: false,
      byterange: false,
      at: now.add(const Duration(seconds: 2)),
    );
    diag.emitProxy(
      DiagEvent.hlsSegmentReceived,
      host: 'vip.ffzy-plays.com',
      status: 206,
      bytes: 1788068,
      ms: 584,
      range: true,
      ctClass: 'ts',
      at: now.add(const Duration(seconds: 3)),
    );
    await diag.flush();

    final List<Map<String, dynamic>> rows = _jsonRows(pathOf('proxy'));
    expect(rows.length, 3);
    final List<String> allowed = kDiagEventKeys['hls_master_received']!;
    expect(
      rows[0].keys.where((String k) => !kDiagCommonKeys.contains(k)),
      everyElement(isIn(allowed)),
    );
    expect(rows[0]['stage'], 'proxy');
    expect(rows[0]['corr'], 'time');
    expect(rows[0]['variant_count'], 1);
    expect(rows[1]['segments'], 363);
    expect(rows[1]['has_map'], isFalse);
    expect(rows[2]['status'], 206);
    expect(rows[2]['has_range'], isTrue);
    expect(rows[2]['ct_class'], 'ts');
  });

  test('T15 ±3 秒内复用当前 sid，并把结果标为 success', () async {
    final PlaybackDiag diag = buildDiag(name: 'corr');
    final DateTime now = DateTime(2026, 11, 11, 16, 0, 0);
    final String sid = diag.startSession(site: '视界');
    diag.emit(DiagEvent.playerInitialized, at: now);

    final DiagRecord? r = diag.emitProxy(
      DiagEvent.hlsSegmentReceived,
      host: 'vip.ffzy-plays.com',
      status: 200,
      bytes: 1024,
      ms: 10,
      at: now.add(const Duration(milliseconds: 2500)),
    );
    await diag.flush();
    expect(r, isNotNull);
    expect(r!.sid, sid);
    expect(r.outcome, DiagOutcome.success);
    expect(r.payload['corr'], 'time');
  });

  test('T16 超出窗口不伪造 sid，记 unobserved', () async {
    final PlaybackDiag diag = buildDiag(name: 'late');
    final DateTime now = DateTime(2026, 11, 11, 16, 0, 0);
    final String sid = diag.startSession();
    diag.emit(DiagEvent.playerInitialized, at: now);

    final DiagRecord? r = diag.emitProxy(
      DiagEvent.hlsMasterReceived,
      host: 'vip.ffzy-plays.com',
      bytes: 97,
      count: 1,
      at: now.add(const Duration(milliseconds: 3001)),
    );
    await diag.flush();
    expect(r!.sid, '-');
    expect(r.sid, isNot(sid));
    expect(r.outcome, DiagOutcome.unobserved);
  });

  test('T17 没有会话时也能落盘，sid 写 - 且不抛异常', () async {
    final PlaybackDiag diag = buildDiag(name: 'nosession');
    final DiagRecord? r = diag.emitProxy(
      DiagEvent.hlsSegmentReceived,
      host: '',
      status: 0,
      bytes: -1,
      ms: 0,
      ctClass: 'other',
    );
    await diag.flush();
    expect(r, isNotNull);
    expect(r!.sid, '-');
    expect(r.outcome, DiagOutcome.unobserved);
    expect(_jsonRows(pathOf('nosession')).length, 1);
  });

  test('T18 两次会话的代理事件互不串联', () async {
    final PlaybackDiag diag = buildDiag(name: 'isolation');
    final DateTime now = DateTime(2026, 11, 11, 16, 0, 0);

    final String first = diag.startSession(site: 'A');
    diag.emit(DiagEvent.playerInitialized, at: now);
    final DiagRecord? r1 = diag.emitProxy(
      DiagEvent.hlsSegmentReceived,
      host: 'a.example.com',
      status: 200,
      bytes: 1,
      at: now.add(const Duration(seconds: 1)),
    );

    final String second = diag.startSession(site: 'B');
    diag.emit(DiagEvent.playerInitialized, at: now.add(const Duration(seconds: 10)));
    final DiagRecord? r2 = diag.emitProxy(
      DiagEvent.hlsSegmentReceived,
      host: 'b.example.com',
      status: 200,
      bytes: 1,
      at: now.add(const Duration(seconds: 11)),
    );
    await diag.flush();

    expect(first, isNot(second));
    expect(r1!.sid, first);
    expect(r2!.sid, second);
    expect(r2.sid, isNot(first));
  });

  test('T19 代理事件不携带地址/签名，通道也不透传未知键', () async {
    final PlaybackDiag diag = buildDiag(name: 'privacy');
    PlaybackDiag.instance = diag;
    addTearDown(() => PlaybackDiag.instance = PlaybackDiag());
    diag.startSession(site: '视界');

    final int before = ProxyDiagChannel.received;
    ProxyDiagChannel.handle(<String, Object?>{
      'evt': 'segment',
      'host': 'vip.ffzy-plays.com',
      'status': 206,
      'bytes': 4096,
      'count': 0,
      'ms': 12,
      'range': true,
      'ct': 'ts',
      // 下面这些即使原生误传也必须被丢弃
      'url': 'https://vip.ffzy-plays.com/a/b.ts?sign=SECRET_SIGN',
      'path': '/a/b.ts',
      'pwd': 'SECRET_PWD',
      'fid': 'SECRET_FID',
    });
    ProxyDiagChannel.handle(<String, Object?>{'evt': 'unknown-event'});
    await diag.flush();

    expect(ProxyDiagChannel.received, before + 2);
    final List<Map<String, dynamic>> rows = _jsonRows(pathOf('privacy'));
    expect(rows.length, 1, reason: '未知事件不落盘');
    final String raw = _read(pathOf('privacy'));
    expect(raw.contains('SECRET'), isFalse);
    expect(raw.contains('://'), isFalse);
    expect(raw.contains('/a/b.ts'), isFalse);
    expect(raw.contains('"url"'), isFalse);
    expect(rows.first['ct_class'], 'ts');
  });

  test('T20 代理事件写入失败只计数，不影响调用方', () async {
    final File blocker = File('${tmp.path}/blocked');
    blocker.writeAsStringSync('x');
    final PlaybackDiag diag = PlaybackDiag(
      store: DiagFileStore(path: '${blocker.path}/diag.jsonl'),
      random: Random(21),
    );
    diag.startSession();
    expect(
      () => diag.emitProxy(
        DiagEvent.hlsMasterReceived,
        host: 'a.example.com',
        bytes: 1,
        count: 1,
      ),
      returnsNormally,
    );
    await diag.flush();
    expect(diag.store.writeFailures, greaterThan(0));
  });

  test('T21 同一会话重复 endSession 只记录一次释放', () async {
    final PlaybackDiag diag = buildDiag(name: 'release_once');
    final String sid = diag.startSession(site: '视界', flag: 'FF有广');
    diag.emit(DiagEvent.playerStarted);
    final DiagRecord? first = diag.endSession('dispose');
    final DiagRecord? second = diag.endSession('dispose');
    final DiagRecord? third = diag.endSession('session_replaced');
    await diag.flush();

    expect(first, isNotNull);
    expect(second, isNull, reason: '重复 dispose 不得重复记录');
    expect(third, isNull, reason: '已释放会话不得再次记录');

    final List<Map<String, dynamic>> rows = _jsonRows(
      pathOf('release_once'),
    ).where((Map<String, dynamic> r) => r['evt'] == 'playback_released').toList();
    expect(rows.length, 1);
    expect(rows.single['sid'], sid);
    expect(rows.single['reason'], 'dispose');
    expect(rows.single['outcome'], 'success');
    expect(rows.single['stage'], 'release');
    expect(rows.single['streams_open'], 0);
  });

  test('T22 新会话顶掉未释放的旧会话：补记旧 sid 且新 sid 不同', () async {
    final PlaybackDiag diag = buildDiag(name: 'replaced');
    final String sid1 = diag.startSession(site: '视界');
    diag.emit(DiagEvent.playerStarted);
    // 旧会话没有 dispose（页面被 keep-alive 保留），直接开新会话。
    final String sid2 = diag.startSession(site: 'Dm84');
    diag.emit(DiagEvent.playerStarted);
    await diag.flush();

    expect(sid2, isNot(equals(sid1)));
    final List<Map<String, dynamic>> rows = _jsonRows(pathOf('replaced'));
    final List<Map<String, dynamic>> released = rows
        .where((Map<String, dynamic> r) => r['evt'] == 'playback_released')
        .toList();
    expect(released.length, 1);
    expect(released.single['sid'], sid1);
    expect(released.single['reason'], 'session_replaced');
    // 释放记录必须排在旧会话事件之后、新会话事件之前。
    final int releaseIndex = rows.indexWhere(
      (Map<String, dynamic> r) => r['evt'] == 'playback_released',
    );
    final int newSessionIndex = rows.lastIndexWhere(
      (Map<String, dynamic> r) => r['sid'] == sid2,
    );
    expect(newSessionIndex, greaterThan(releaseIndex));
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

List<Map<String, dynamic>> _jsonRows(String path) {
  return _lines(path)
      .map((String l) => jsonDecode(l) as Map<String, dynamic>)
      .toList(growable: false);
}

String _read(String path) {
  final File f = File(path);
  return f.existsSync() ? f.readAsStringSync() : '';
}
