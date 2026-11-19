import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/data/pan_qr_provider.dart';
import 'package:m3_catvod/data/watch_migration.dart';
import 'package:m3_catvod/catvod/quark_pan.dart';

Map<String, Object?> _record({
  required String key,
  required String siteKey,
  String vodName = '同名片',
  String origin = '',
}) => <String, Object?>{
  'key': key,
  'vodName': vodName,
  'siteKey': siteKey,
  if (origin.isNotEmpty) 'origin': origin,
};

class _FakeQuark implements QuarkQrBackend {
  _FakeQuark({required this.state, this.cookie = 'ck=1'});

  QuarkScanState state;
  String cookie;
  int pollCount = 0;

  @override
  Future<QuarkScanSession> newSession() async =>
      QuarkScanSession(token: 'tk', qrData: 'quark://qr/tk');

  @override
  Future<QuarkScanState> poll(String token) async {
    pollCount++;
    return state;
  }

  @override
  Future<String> exchangeTicket(String token) async => cookie;
}

void main() {
  group('A4-MIGRATION 十场景', () {
    const SubscriptionShape a = SubscriptionShape(
      url: 'https://a.example.com/tv',
      siteKeys: <String>{'csp_A', 'csp_Shared'},
    );
    const SubscriptionShape b = SubscriptionShape(
      url: 'https://b.example.com/tv',
      siteKeys: <String>{'csp_B', 'csp_Shared'},
    );

    test('①无 origin + 唯一命中 → fill，只补 origin', () {
      final MigrationPlan plan = WatchMigration.plan(
        records: <Map<String, Object?>>[_record(key: 'k1', siteKey: 'csp_A')],
        subscriptions: <SubscriptionShape>[a, b],
        currentRev: 0,
      );
      expect(plan.rows.single.status, MigrationStatus.fill);
      expect(plan.rows.single.toOrigin, 'https://a.example.com/tv');
      expect(plan.rev, 0, reason: '计划阶段不改版本号，落地时才 +1');
    });

    test('②origin 已指向当前订阅 → alreadyOk，无需迁移', () {
      final MigrationPlan plan = WatchMigration.plan(
        records: <Map<String, Object?>>[
          _record(key: 'k1', siteKey: 'csp_A', origin: 'https://a.example.com/tv'),
        ],
        subscriptions: <SubscriptionShape>[a, b],
        currentRev: 3,
      );
      expect(plan.rows.single.status, MigrationStatus.alreadyOk);
      expect(plan.hasWork, isFalse);
    });

    test('③订阅换了 URL 但站点指纹一致 → rebind 到新地址', () {
      const SubscriptionShape renamed = SubscriptionShape(
        url: 'https://a2.example.com/tv',
        siteKeys: <String>{'csp_A'},
      );
      final MigrationPlan plan = WatchMigration.plan(
        records: <Map<String, Object?>>[
          _record(key: 'k1', siteKey: 'csp_A', origin: 'https://a.example.com/tv'),
        ],
        subscriptions: <SubscriptionShape>[renamed, b],
        currentRev: 0,
      );
      expect(plan.rows.single.status, MigrationStatus.rebind);
      expect(plan.rows.single.toOrigin, 'https://a2.example.com/tv');
    });

    test('④站点 key 变了（订阅里没有这个 key）→ unmatched，不乱猜', () {
      final MigrationPlan plan = WatchMigration.plan(
        records: <Map<String, Object?>>[_record(key: 'k1', siteKey: 'csp_Gone')],
        subscriptions: <SubscriptionShape>[a, b],
        currentRev: 0,
      );
      expect(plan.rows.single.status, MigrationStatus.unmatched);
      expect(plan.rows.single.toOrigin, isEmpty);
    });

    test('⑤同名不同片：不按片名合并，各自按 siteKey 判定', () {
      final MigrationPlan plan = WatchMigration.plan(
        records: <Map<String, Object?>>[
          _record(key: 'k1', siteKey: 'csp_A', vodName: '同名片'),
          _record(key: 'k2', siteKey: 'csp_Gone', vodName: '同名片'),
        ],
        subscriptions: <SubscriptionShape>[a, b],
        currentRev: 0,
      );
      expect(plan.count(MigrationStatus.fill), 1);
      expect(plan.count(MigrationStatus.unmatched), 1);
    });

    test('⑥多源同片（两个订阅都含该站点）→ ambiguous，不自动合并', () {
      final MigrationPlan plan = WatchMigration.plan(
        records: <Map<String, Object?>>[_record(key: 'k1', siteKey: 'csp_Shared')],
        subscriptions: <SubscriptionShape>[a, b],
        currentRev: 0,
      );
      expect(plan.rows.single.status, MigrationStatus.ambiguous);
      expect(plan.rows.single.toOrigin, isEmpty);
    });

    test('⑦记录没有 siteKey → 直接 unmatched（不按片名兜底）', () {
      final MigrationPlan plan = WatchMigration.plan(
        records: <Map<String, Object?>>[
          <String, Object?>{'key': 'k1', 'vodName': '无站点记录'},
        ],
        subscriptions: <SubscriptionShape>[a, b],
        currentRev: 0,
      );
      expect(plan.rows.single.status, MigrationStatus.unmatched);
    });

    test('⑧有歧义时 apply 一条都不改（宁可留空给人看）', () {
      final List<Map<String, Object?>> records = <Map<String, Object?>>[
        _record(key: 'k1', siteKey: 'csp_Shared'),
      ];
      final MigrationPlan plan = WatchMigration.plan(
        records: records,
        subscriptions: <SubscriptionShape>[a, b],
        currentRev: 0,
      );
      final (List<Map<String, Object?>> out, bool changed) =
          WatchMigration.apply(records, plan);
      expect(changed, isFalse);
      expect(out.single.containsKey('origin'), isFalse);
      expect(out.single['rev'], isNull, reason: '未迁移的记录不能被动过');
    });

    test('⑨重复迁移幂等：第二次不再产生变更', () {
      final List<Map<String, Object?>> records = <Map<String, Object?>>[
        _record(key: 'k1', siteKey: 'csp_A'),
      ];
      final MigrationPlan first = WatchMigration.plan(
        records: records,
        subscriptions: <SubscriptionShape>[a, b],
        currentRev: 0,
      );
      final (List<Map<String, Object?>> after, bool changed1) =
          WatchMigration.apply(records, first);
      expect(changed1, isTrue);
      expect(after.single['origin'], 'https://a.example.com/tv');
      expect(after.single['rev'], 2);
      final MigrationPlan second = WatchMigration.plan(
        records: after,
        subscriptions: <SubscriptionShape>[a, b],
        currentRev: first.rev,
      );
      expect(second.hasWork, isFalse);
      final (_, bool changed2) = WatchMigration.apply(after, second);
      expect(changed2, isFalse);
    });

    test('⑩中途失败可恢复：apply 不删记录、不改身份 key，只动 origin', () {
      final List<Map<String, Object?>> records = <Map<String, Object?>>[
        _record(key: 'k1', siteKey: 'csp_A', vodName: '片一'),
        _record(key: 'k2', siteKey: 'csp_B', vodName: '片二'),
      ];
      final MigrationPlan plan = WatchMigration.plan(
        records: records,
        subscriptions: <SubscriptionShape>[a, b],
        currentRev: 0,
      );
      final (List<Map<String, Object?>> out, bool changed) =
          WatchMigration.apply(records, plan);
      expect(changed, isTrue);
      expect(out.length, records.length, reason: '迁移不得删除记录');
      expect(
        out.map((Map<String, Object?> r) => r['key']).toList(),
        <String>['k1', 'k2'],
        reason: '身份 key 不得被替换',
      );
      expect(out.map((Map<String, Object?> r) => r['vodName']).toList(),
          <String>['片一', '片二']);
    });
  });

  group('E1 QR Provider', () {
    test('夸克：waiting → pending，scanned → scanned', () async {
      final _FakeQuark backend = _FakeQuark(state: QuarkScanState.waiting);
      final QuarkQrProvider provider = QuarkQrProvider(backend: backend);
      final PanQrChallenge challenge = await provider.request();
      expect(provider.capability, PanQrCapability.nativeQr);
      expect(provider.engine, PanQrEngine.native);
      expect(challenge.hasNativePayload, isTrue);
      expect((await provider.poll(challenge)).state, PanQrState.pending);
      backend.state = QuarkScanState.scanned;
      expect((await provider.poll(challenge)).state, PanQrState.scanned);
    });

    test('夸克：confirmed 换 ticket 后交付凭据并落安全存储', () async {
      final _FakeQuark backend = _FakeQuark(
        state: QuarkScanState.confirmed,
        cookie: 'cookie-xyz',
      );
      String? saved;
      final QuarkQrProvider provider = QuarkQrProvider(
        backend: backend,
        saveCredential: (String c) async => saved = c,
        readCredential: () async => saved,
      );
      final PanQrChallenge challenge = await provider.request();
      final PanQrUpdate update = await provider.poll(challenge);
      expect(update.state, PanQrState.authorized);
      expect(update.credential, 'cookie-xyz');
      expect(saved, 'cookie-xyz');
      expect(await provider.hasCredential(), isTrue);
    });

    test('夸克：取消之后 poll 立刻 cancelled，不再打网络', () async {
      final _FakeQuark backend = _FakeQuark(state: QuarkScanState.scanned);
      final QuarkQrProvider provider = QuarkQrProvider(backend: backend);
      final PanQrChallenge challenge = await provider.request();
      await provider.cancel(challenge);
      final PanQrUpdate update = await provider.poll(challenge);
      expect(update.state, PanQrState.cancelled);
      expect(backend.pollCount, 0, reason: '取消后不应再轮询');
    });

    test('夸克：failed 与 expired 不会被说成成功', () async {
      final _FakeQuark backend = _FakeQuark(state: QuarkScanState.failed);
      final QuarkQrProvider provider = QuarkQrProvider(backend: backend);
      final PanQrChallenge challenge = await provider.request();
      expect((await provider.poll(challenge)).state, PanQrState.failed);
      backend.state = QuarkScanState.expired;
      expect((await provider.poll(challenge)).state, PanQrState.expired);
    });

    test('阿里：能力是「官方页辅助扫码」，实现引擎 webView，不伪造码', () async {
      final AliyunQrProvider provider = AliyunQrProvider(
        readCredential: () async => null,
      );
      expect(provider.capability, PanQrCapability.webAssistedQr);
      expect(provider.engine, PanQrEngine.webView);
      final PanQrChallenge challenge = await provider.request();
      expect(challenge.hasNativePayload, isFalse);
      expect(challenge.webLoginUri, isNotEmpty);
      expect((await provider.poll(challenge)).state, PanQrState.pending);
      expect(await provider.hasCredential(), isFalse);
    });

    test('阿里：有凭据即 authorized，取消后 cancelled', () async {
      final AliyunQrProvider provider = AliyunQrProvider(
        readCredential: () async => 'refresh-token',
      );
      final PanQrChallenge challenge = await provider.request();
      final PanQrUpdate update = await provider.poll(challenge);
      expect(update.state, PanQrState.authorized);
      expect(update.credential, 'refresh-token');
      await provider.cancel(challenge);
      expect((await provider.poll(challenge)).state, PanQrState.cancelled);
    });

    test('注册表：默认注册夸克+阿里，unsupported 不进可用列表', () {
      final PanQrRegistry registry = PanQrRegistry(<PanQrProvider>[
        QuarkQrProvider(backend: _FakeQuark(state: QuarkScanState.waiting)),
        AliyunQrProvider(),
      ]);
      expect(registry.byId('quark'), isNotNull);
      expect(registry.byId('aliyun'), isNotNull);
      expect(registry.usable.length, 2);
      expect(registry.usable.map((PanQrProvider p) => p.id),
          everyElement(isIn(<String>['quark', 'aliyun'])));
    });
  });
}
