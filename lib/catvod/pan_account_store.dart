import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:m3_catvod/catvod/aliyun_pan.dart';
import 'package:m3_catvod/catvod/aliyun_token_store.dart';
import 'package:m3_catvod/catvod/baidu_session.dart';
import 'package:m3_catvod/catvod/pan115_session.dart';
import 'package:m3_catvod/catvod/quark_pan.dart';
import 'package:m3_catvod/catvod/secure_store.dart';
import 'package:m3_catvod/catvod/uc_session.dart';

/// 某个网盘 Provider 的已授权账号（不含凭据本体）。
class PanAccountInfo {
  const PanAccountInfo({
    required this.providerId,
    required this.accountId,
    required this.label,
    required this.addedAt,
    required this.updatedAt,
    required this.active,
    this.expiresAt,
  });

  final String providerId;
  final String accountId;
  final String label;
  final DateTime addedAt;
  final DateTime updatedAt;
  final bool active;
  final DateTime? expiresAt;

  bool get expired => expiresAt != null && expiresAt!.isBefore(DateTime.now());

  String get providerLabel => PanAccountStore.providerLabel(providerId);
}

/// 多账号安全存储：账号凭据在 Keystore 中独立键保存，索引只存元数据。
///
/// 兼容既有单账号存储：首次访问某 Provider 时，如果索引为空但旧槽有凭据，
/// 会迁移为「账号 1」并设为默认；切换/删除账号后同步旧槽，使所有既有播放
/// Provider 无需改读取路径即可继续工作。
class PanAccountStore {
  PanAccountStore({
    SecureKeyValueStore? store,
    DateTime Function()? now,
    Future<String> Function(String providerId)? readLegacy,
    Future<void> Function(String providerId, String credential)? writeLegacy,
    Future<void> Function(String providerId)? clearLegacy,
  }) : _store = store ?? KeystoreSecureStore(),
       _now = now ?? DateTime.now,
       _readLegacyOverride = readLegacy,
       _writeLegacyOverride = writeLegacy,
       _clearLegacyOverride = clearLegacy;

  static const String kIndexKey = 'pan.accounts.index.v1';
  static const String kAccountPrefix = 'pan.account.v1.';
  static const List<String> supportedProviders = <String>[
    'quark',
    'aliyun',
    'baidu',
    'uc',
    'pan115',
  ];

  static String providerLabel(String providerId) {
    switch (providerId) {
      case 'quark':
        return '夸克网盘';
      case 'aliyun':
        return '阿里云盘';
      case 'baidu':
        return '百度网盘';
      case 'uc':
        return 'UC网盘';
      case 'pan115':
        return '115网盘';
      default:
        return providerId;
    }
  }

  final SecureKeyValueStore _store;
  final DateTime Function() _now;
  final Future<String> Function(String providerId)? _readLegacyOverride;
  final Future<void> Function(String providerId, String credential)?
  _writeLegacyOverride;
  final Future<void> Function(String providerId)? _clearLegacyOverride;

  String _accountKey(String providerId, String accountId) =>
      '$kAccountPrefix$providerId.$accountId';

  Future<Map<String, dynamic>> _readIndex() async {
    String raw;
    try {
      raw = (await _store.read(kIndexKey)) ?? '';
    } catch (_) {
      raw = '';
    }
    if (raw.isEmpty) {
      return <String, dynamic>{
        'accounts': <Map<String, dynamic>>[],
        'active': <String, String>{},
      };
    }
    try {
      final dynamic decoded = jsonDecode(raw);
      if (decoded is Map) {
        final List<Map<String, dynamic>> accounts = <Map<String, dynamic>>[];
        final dynamic list = decoded['accounts'];
        if (list is List) {
          for (final dynamic item in list) {
            if (item is Map) {
              accounts.add(<String, dynamic>{
                'provider': '${item['provider'] ?? ''}',
                'id': '${item['id'] ?? ''}',
                'label': '${item['label'] ?? ''}',
                'addedAt': item['addedAt'] is int ? item['addedAt'] : 0,
                'updatedAt': item['updatedAt'] is int ? item['updatedAt'] : 0,
                'expiresAt': item['expiresAt'],
              });
            }
          }
        }
        final Map<String, String> active = <String, String>{};
        final dynamic activeRaw = decoded['active'];
        if (activeRaw is Map) {
          activeRaw.forEach((dynamic key, dynamic value) {
            if (key != null && value != null) {
              active[key.toString()] = value.toString();
            }
          });
        }
        return <String, dynamic>{'accounts': accounts, 'active': active};
      }
    } catch (_) {
      // 损坏索引按空处理，不阻断登录；凭据本体仍各自留在 Keystore。
    }
    return <String, dynamic>{
      'accounts': <Map<String, dynamic>>[],
      'active': <String, String>{},
    };
  }

  Future<void> _writeIndex(Map<String, dynamic> index) async {
    await _store.write(kIndexKey, jsonEncode(index));
  }

  List<Map<String, dynamic>> _accountsOf(
    Map<String, dynamic> index,
    String providerId,
  ) {
    final List<Map<String, dynamic>> out = <Map<String, dynamic>>[];
    final dynamic list = index['accounts'];
    if (list is List) {
      for (final dynamic item in list) {
        if (item is Map && '${item['provider'] ?? ''}' == providerId) {
          out.add(Map<String, dynamic>.from(item));
        }
      }
    }
    return out;
  }

  void _replaceAccountsOf(
    Map<String, dynamic> index,
    String providerId,
    List<Map<String, dynamic>> accounts,
  ) {
    final List<Map<String, dynamic>> all = <Map<String, dynamic>>[];
    final dynamic list = index['accounts'];
    if (list is List) {
      for (final dynamic item in list) {
        if (item is Map && '${item['provider'] ?? ''}' != providerId) {
          all.add(Map<String, dynamic>.from(item));
        }
      }
    }
    all.addAll(accounts);
    index['accounts'] = all;
  }

  Map<String, String> _activeMap(Map<String, dynamic> index) {
    final dynamic raw = index['active'];
    if (raw is Map) {
      final Map<String, String> active = <String, String>{};
      raw.forEach((dynamic key, dynamic value) {
        if (key != null && value != null) {
          active[key.toString()] = value.toString();
        }
      });
      // 把可变副本挂回索引；否则调用方对返回 Map 的赋值不会随 _writeIndex 落盘。
      index['active'] = active;
      return active;
    }
    final Map<String, String> empty = <String, String>{};
    index['active'] = empty;
    return empty;
  }

  Future<String> _readLegacy(String providerId) async {
    try {
      if (_readLegacyOverride != null) {
        return await _readLegacyOverride(providerId);
      }
      switch (providerId) {
        case 'quark':
          await QuarkCredential.load();
          return QuarkCredential.cookie;
        case 'aliyun':
          final AliyunSession session = await AliyunTokenStore().loadSession();
          return session.refreshToken;
        case 'baidu':
          final BaiduCredential credential = BaiduCredential();
          await credential.load();
          return BaiduCredential.cookie;
        case 'uc':
          final UcCredential credential = UcCredential();
          await credential.load();
          return UcCredential.cookie;
        case 'pan115':
          final Pan115Credential credential = Pan115Credential();
          await credential.load();
          return Pan115Credential.cookie;
        default:
          return '';
      }
    } catch (_) {
      return '';
    }
  }

  Future<void> _writeLegacy(String providerId, String credential) async {
    if (_writeLegacyOverride != null) {
      await _writeLegacyOverride(providerId, credential);
      return;
    }
    switch (providerId) {
      case 'quark':
        await QuarkCredential.save(credential);
      case 'aliyun':
        await AliyunTokenStore().saveSession(
          AliyunSession(accessToken: '', refreshToken: credential),
        );
      case 'baidu':
        await BaiduCredential().save(credential);
      case 'uc':
        await UcCredential().save(credential);
      case 'pan115':
        await Pan115Credential().save(credential);
      default:
        break;
    }
  }

  Future<void> _clearLegacy(String providerId) async {
    try {
      if (_clearLegacyOverride != null) {
        await _clearLegacyOverride(providerId);
        return;
      }
      switch (providerId) {
        case 'quark':
          await QuarkCredential.clear();
        case 'aliyun':
          await AliyunTokenStore().clear(keepOAuthApp: true);
        case 'baidu':
          await BaiduCredential().clear();
        case 'uc':
          await UcCredential().clear();
        case 'pan115':
          await Pan115Credential().clear();
        default:
          break;
      }
    } catch (_) {
      // 单槽旧存储清理失败不改变账号索引已删除的事实。
    }
  }

  String _fingerprint(String providerId, String credential) => sha256
      .convert(utf8.encode('$providerId:$credential'))
      .toString()
      .substring(0, 16);

  String _nextLabel(List<Map<String, dynamic>> accounts) {
    int n = accounts.length + 1;
    final Set<String> used = accounts
        .map((Map<String, dynamic> a) => '${a['label'] ?? ''}')
        .toSet();
    while (used.contains('账号 $n')) {
      n++;
    }
    return '账号 $n';
  }

  Future<void> _migrateLegacy(
    String providerId,
    Map<String, dynamic> index,
  ) async {
    if (_accountsOf(index, providerId).isNotEmpty) {
      return;
    }
    final String credential = (await _readLegacy(providerId)).trim();
    if (credential.isEmpty) {
      return;
    }
    final String id = _fingerprint(providerId, credential);
    final DateTime now = _now();
    final List<Map<String, dynamic>> accounts = _accountsOf(index, providerId);
    final Map<String, dynamic> meta = <String, dynamic>{
      'provider': providerId,
      'id': id,
      'label': '账号 1',
      'addedAt': now.millisecondsSinceEpoch,
      'updatedAt': now.millisecondsSinceEpoch,
      'expiresAt': null,
    };
    accounts.add(meta);
    await _store.write(
      _accountKey(providerId, id),
      jsonEncode(<String, dynamic>{
        'credential': credential,
        'label': meta['label'],
        'updatedAt': meta['updatedAt'],
        'expiresAt': null,
      }),
    );
    _replaceAccountsOf(index, providerId, accounts);
    _activeMap(index)[providerId] = id;
    await _writeIndex(index);
  }

  Future<String?> _ensureActiveId(
    String providerId,
    Map<String, dynamic> index,
    List<Map<String, dynamic>> accounts,
  ) async {
    final Map<String, String> active = _activeMap(index);
    final String? current = active[providerId];
    if (current != null &&
        accounts.any((Map<String, dynamic> a) => '${a['id']}' == current)) {
      return current;
    }
    if (accounts.isEmpty) {
      active.remove(providerId);
      return null;
    }
    final String fallback = '${accounts.last['id']}';
    active[providerId] = fallback;
    index['active'] = active;
    await _writeIndex(index);
    return fallback;
  }

  Future<void> _syncLegacyActive(
    String providerId,
    Map<String, dynamic> index,
  ) async {
    final List<Map<String, dynamic>> accounts = _accountsOf(index, providerId);
    final String? active = await _ensureActiveId(providerId, index, accounts);
    if (active == null) {
      await _clearLegacy(providerId);
      return;
    }
    final String credential = await _readCredential(providerId, active);
    if (credential.isEmpty) {
      await _clearLegacy(providerId);
      return;
    }
    await _writeLegacy(providerId, credential);
  }

  Future<String> _readCredential(String providerId, String accountId) async {
    String raw;
    try {
      raw = (await _store.read(_accountKey(providerId, accountId))) ?? '';
    } catch (_) {
      return '';
    }
    if (raw.isEmpty) {
      return '';
    }
    try {
      final dynamic decoded = jsonDecode(raw);
      if (decoded is Map) {
        return '${decoded['credential'] ?? ''}'.trim();
      }
    } catch (_) {
      return '';
    }
    return '';
  }

  Future<PanAccountInfo> upsert(
    String providerId,
    String credential, {
    String? label,
    DateTime? expiresAt,
    bool setActive = true,
  }) async {
    final String clean = credential.trim();
    if (clean.isEmpty) {
      throw ArgumentError('credential is empty');
    }
    final String provider = providerId.trim();
    final Map<String, dynamic> root = await _readIndex();
    await _migrateLegacy(provider, root);
    final List<Map<String, dynamic>> accounts = _accountsOf(root, provider);
    final String id = _fingerprint(provider, clean);
    final DateTime now = _now();
    final int nowMs = now.millisecondsSinceEpoch;
    final int? expiresMs = expiresAt?.millisecondsSinceEpoch;
    int? existingIndex;
    for (int i = 0; i < accounts.length; i++) {
      if ('${accounts[i]['id']}' == id) {
        existingIndex = i;
        break;
      }
    }
    final Map<String, dynamic> meta;
    if (existingIndex != null) {
      meta = accounts[existingIndex];
      if (label != null && label.trim().isNotEmpty) {
        meta['label'] = label.trim();
      }
      meta['updatedAt'] = nowMs;
      meta['expiresAt'] = expiresMs;
    } else {
      meta = <String, dynamic>{
        'provider': provider,
        'id': id,
        'label': (label == null || label.trim().isEmpty)
            ? _nextLabel(accounts)
            : label.trim(),
        'addedAt': nowMs,
        'updatedAt': nowMs,
        'expiresAt': expiresMs,
      };
      accounts.add(meta);
    }
    await _store.write(
      _accountKey(provider, id),
      jsonEncode(<String, dynamic>{
        'credential': clean,
        'label': meta['label'],
        'updatedAt': nowMs,
        'expiresAt': expiresMs,
      }),
    );
    _replaceAccountsOf(root, provider, accounts);
    if (setActive) {
      _activeMap(root)[provider] = id;
    }
    await _writeIndex(root);
    if (setActive) {
      await _writeLegacy(provider, clean);
    }
    return PanAccountInfo(
      providerId: provider,
      accountId: id,
      label: '${meta['label'] ?? ''}',
      addedAt: DateTime.fromMillisecondsSinceEpoch(
        meta['addedAt'] is int ? meta['addedAt'] : nowMs,
      ),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(nowMs),
      active: setActive,
      expiresAt: expiresAt,
    );
  }

  Future<List<PanAccountInfo>> accounts(String providerId) async {
    final Map<String, dynamic> index = await _readIndex();
    await _migrateLegacy(providerId, index);
    final List<Map<String, dynamic>> accounts = _accountsOf(index, providerId);
    String? active = _activeMap(index)[providerId];
    if (accounts.isEmpty) {
      return const <PanAccountInfo>[];
    }
    if (active == null ||
        !accounts.any((Map<String, dynamic> a) => '${a['id']}' == active)) {
      active = '${accounts.last['id']}';
      _activeMap(index)[providerId] = active;
      await _writeIndex(index);
    }
    return accounts
        .map(
          (Map<String, dynamic> a) => PanAccountInfo(
            providerId: providerId,
            accountId: '${a['id']}',
            label: '${a['label'] ?? '账号'}',
            addedAt: DateTime.fromMillisecondsSinceEpoch(
              a['addedAt'] is int ? a['addedAt'] : 0,
            ),
            updatedAt: DateTime.fromMillisecondsSinceEpoch(
              a['updatedAt'] is int ? a['updatedAt'] : 0,
            ),
            active: '${a['id']}' == active,
            expiresAt: a['expiresAt'] is int
                ? DateTime.fromMillisecondsSinceEpoch(a['expiresAt'])
                : null,
          ),
        )
        .toList(growable: false);
  }

  Future<List<PanAccountInfo>> allAccounts() async {
    final List<PanAccountInfo> out = <PanAccountInfo>[];
    for (final String provider in supportedProviders) {
      out.addAll(await accounts(provider));
    }
    return out;
  }

  Future<PanAccountInfo?> activeAccount(String providerId) async {
    for (final PanAccountInfo info in await accounts(providerId)) {
      if (info.active) {
        return info;
      }
    }
    return null;
  }

  Future<String?> readActiveCredential(String providerId) async {
    final Map<String, dynamic> index = await _readIndex();
    await _migrateLegacy(providerId, index);
    final List<Map<String, dynamic>> accounts = _accountsOf(index, providerId);
    final String? id = await _ensureActiveId(providerId, index, accounts);
    if (id == null) {
      return null;
    }
    final String credential = await _readCredential(providerId, id);
    return credential.isEmpty ? null : credential;
  }

  Future<bool> switchActive(String providerId, String accountId) async {
    final Map<String, dynamic> index = await _readIndex();
    await _migrateLegacy(providerId, index);
    final List<Map<String, dynamic>> accounts = _accountsOf(index, providerId);
    if (!accounts.any((Map<String, dynamic> a) => '${a['id']}' == accountId)) {
      return false;
    }
    _activeMap(index)[providerId] = accountId;
    await _writeIndex(index);
    await _syncLegacyActive(providerId, index);
    return true;
  }

  Future<bool> removeAccount(String providerId, String accountId) async {
    final Map<String, dynamic> index = await _readIndex();
    await _migrateLegacy(providerId, index);
    final List<Map<String, dynamic>> accounts = _accountsOf(index, providerId);
    final int before = accounts.length;
    accounts.removeWhere((Map<String, dynamic> a) => '${a['id']}' == accountId);
    if (accounts.length == before) {
      return false;
    }
    try {
      await _store.delete(_accountKey(providerId, accountId));
    } catch (_) {}
    if (_activeMap(index)[providerId] == accountId) {
      if (accounts.isEmpty) {
        _activeMap(index).remove(providerId);
      } else {
        _activeMap(index)[providerId] = '${accounts.last['id']}';
      }
    }
    _replaceAccountsOf(index, providerId, accounts);
    await _writeIndex(index);
    await _syncLegacyActive(providerId, index);
    return true;
  }

  Future<int> clearProvider(String providerId) async {
    final Map<String, dynamic> index = await _readIndex();
    final List<Map<String, dynamic>> accounts = _accountsOf(index, providerId);
    for (final Map<String, dynamic> a in accounts) {
      try {
        await _store.delete(_accountKey(providerId, '${a['id']}'));
      } catch (_) {}
    }
    _replaceAccountsOf(index, providerId, <Map<String, dynamic>>[]);
    _activeMap(index).remove(providerId);
    await _writeIndex(index);
    await _clearLegacy(providerId);
    return accounts.length;
  }

  Future<void> signOutActive(String providerId) async {
    final Map<String, dynamic> index = await _readIndex();
    await _migrateLegacy(providerId, index);
    final String? active = _activeMap(index)[providerId];
    if (active == null) {
      await _clearLegacy(providerId);
      return;
    }
    await removeAccount(providerId, active);
  }
}
