import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/pan_account_store.dart';
import 'package:m3_catvod/catvod/secure_store.dart';

class _MemoryStore implements SecureKeyValueStore {
  final Map<String, String> values = <String, String>{};

  @override
  bool get isHardwareBacked => false;

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    values.remove(key);
  }
}

PanAccountStore _store(
  _MemoryStore store,
  Map<String, String> legacy, {
  List<String>? cleared,
  DateTime Function()? now,
}) {
  return PanAccountStore(
    store: store,
    now: now ?? () => DateTime.fromMillisecondsSinceEpoch(1000),
    readLegacy: (String provider) async => legacy[provider] ?? '',
    writeLegacy: (String provider, String credential) async {
      legacy[provider] = credential;
    },
    clearLegacy: (String provider) async {
      legacy.remove(provider);
      cleared?.add(provider);
    },
  );
}

void main() {
  test('迁移旧单槽为账号 1，新增、切换、删除账号同步旧单槽', () async {
    final _MemoryStore store = _MemoryStore();
    final Map<String, String> legacy = <String, String>{
      'baidu': 'BDUSS=legacy',
    };
    final PanAccountStore accounts = _store(store, legacy);

    final List<PanAccountInfo> migrated = await accounts.accounts('baidu');
    expect(migrated, hasLength(1));
    expect(migrated.single.label, '账号 1');
    expect(migrated.single.active, isTrue);
    expect(await accounts.readActiveCredential('baidu'), 'BDUSS=legacy');

    final PanAccountInfo second = await accounts.upsert(
      'baidu',
      'BDUSS=second',
    );
    expect(second.label, '账号 2');
    expect(second.active, isTrue);
    expect(legacy['baidu'], 'BDUSS=second');
    expect(store.values[PanAccountStore.kIndexKey], isNot(contains('BDUSS=')));

    final List<PanAccountInfo> both = await accounts.accounts('baidu');
    expect(both, hasLength(2));
    final PanAccountInfo first = both.firstWhere(
      (PanAccountInfo info) => info.accountId != second.accountId,
    );
    expect(await accounts.switchActive('baidu', first.accountId), isTrue);
    expect(legacy['baidu'], 'BDUSS=legacy');
    expect((await accounts.activeAccount('baidu'))?.accountId, first.accountId);

    expect(await accounts.removeAccount('baidu', first.accountId), isTrue);
    final List<PanAccountInfo> remaining = await accounts.accounts('baidu');
    expect(remaining.single.accountId, second.accountId);
    expect(remaining.single.active, isTrue);
    expect(legacy['baidu'], 'BDUSS=second');

    expect(await accounts.removeAccount('baidu', second.accountId), isTrue);
    expect(await accounts.accounts('baidu'), isEmpty);
    expect(legacy.containsKey('baidu'), isFalse);
    expect(await accounts.readActiveCredential('baidu'), isNull);
  });

  test('相同凭据按指纹去重，支持标签、过期时间与参数校验', () async {
    final _MemoryStore store = _MemoryStore();
    final Map<String, String> legacy = <String, String>{};
    final PanAccountStore accounts = _store(store, legacy);
    final DateTime past = DateTime.utc(2020, 1, 1);

    final PanAccountInfo added = await accounts.upsert(
      'uc',
      '__puus=one',
      label: '主号',
      expiresAt: past,
      setActive: false,
    );
    expect(added.label, '主号');
    expect(added.expired, isTrue);
    expect(legacy.containsKey('uc'), isFalse);

    final PanAccountInfo updated = await accounts.upsert(
      'uc',
      '__puus=one',
      label: '改名',
    );
    expect(updated.accountId, added.accountId);
    expect(updated.label, '改名');
    expect(await accounts.accounts('uc'), hasLength(1));
    expect(legacy['uc'], '__puus=one');

    final PanAccountInfo second = await accounts.upsert('uc', '__puus=two');
    expect(second.label, '账号 2');
    expect(await accounts.accounts('uc'), hasLength(2));
    expect(await accounts.switchActive('uc', 'missing'), isFalse);
    expect(await accounts.removeAccount('uc', 'missing'), isFalse);
    expect(accounts.upsert('uc', '   '), throwsArgumentError);
  });

  test('损坏索引不影响重新登录，clearProvider 清理全部账号与旧槽', () async {
    final _MemoryStore store = _MemoryStore();
    final Map<String, String> legacy = <String, String>{};
    final List<String> cleared = <String>[];
    store.values[PanAccountStore.kIndexKey] = '{broken';
    final PanAccountStore accounts = _store(store, legacy, cleared: cleared);

    await accounts.upsert('quark', '__puus=first');
    await accounts.upsert('quark', '__puus=second');
    expect(await accounts.accounts('quark'), hasLength(2));
    expect(await accounts.clearProvider('quark'), 2);
    expect(await accounts.accounts('quark'), isEmpty);
    expect(legacy.containsKey('quark'), isFalse);
    expect(cleared, contains('quark'));
    expect(
      store.values.keys.where(
        (String key) => key.startsWith('pan.account.v1.quark.'),
      ),
      isEmpty,
    );
  });

  test('signOutActive 只移除当前账号，仍有账号时自动切换默认账号', () async {
    final _MemoryStore store = _MemoryStore();
    final Map<String, String> legacy = <String, String>{};
    final PanAccountStore accounts = _store(store, legacy);

    final PanAccountInfo first = await accounts.upsert(
      'pan115',
      'UID=1; CID=1; SEID=1',
    );
    final PanAccountInfo second = await accounts.upsert(
      'pan115',
      'UID=2; CID=2; SEID=2',
    );
    expect(second.active, isTrue);

    await accounts.signOutActive('pan115');
    final List<PanAccountInfo> remaining = await accounts.accounts('pan115');
    expect(remaining, hasLength(1));
    expect(remaining.single.accountId, first.accountId);
    expect(remaining.single.active, isTrue);
    expect(legacy['pan115'], 'UID=1; CID=1; SEID=1');
  });
}
