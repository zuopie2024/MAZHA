import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/data/data_identity.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 订阅的**稳定身份**（D-REPAIR-1 / P0，D-REPAIR-3 / A1-A4 加固）。
///
/// 为什么需要它：收藏原先的身份是 `favorite:<siteKey>:<vodId>`，两个订阅如果
/// 提供了同一个 `siteKey`，两条收藏会撞成同一个身份，同步时被误并。
///
/// 身份纪律：
/// * `id` 在订阅**首次建立**时生成，此后不随 URL 变化而变（[rebind]）；
/// * 生成方式是 **UUID v4（`Random.secure()`）**，并做碰撞检测 + 重试，
///   不依赖毫秒时间戳、也不依赖进程内计数器（重启后仍唯一）；
/// * 同一个 URL 重复导入只命中已有 id；
/// * 删除订阅只把记录标记为 `retired`（保留 id 与站点集合），
///   同 URL 重新导入能拿回同一个 id；不同 URL 永远不会复用它；
/// * 本类只维护 URL ↔ id 映射，不碰订阅列表顺序、不改 `subscription_urls`。
@immutable
class SubscriptionRecord {
  const SubscriptionRecord({
    required this.id,
    required this.url,
    required this.firstSeen,
    this.siteKeys = const <String>{},
    this.retired = false,
  });

  /// `sub_` + UUID v4，形如 `sub_8f14e45f-ea1c-4f1a-9b7c-2d1f0f6a3b21`。
  final String id;

  /// 最近一次已知的订阅地址（原文，用于展示与重绑）。退役后仍保留，
  /// 这样同 URL 重新导入能被识别成「原订阅」。
  final String url;

  /// 首次建立时间（毫秒）。**只用于展示与审计**，不参与任何冲突判定。
  final int firstSeen;

  /// 该订阅**曾经**解析出过的站点 key 集合（累加，不清空）。
  ///
  /// 用并集而不是覆盖：解析结果偶尔会少几个站点，覆盖会让旧收藏立刻变成
  /// `unmatched`（迁移错误）。并集只会让判定更保守（多命中 → `ambiguous`）。
  final Set<String> siteKeys;

  /// 订阅已被用户删除。保留 id，供同 URL 重新导入时认领。
  final bool retired;

  bool get active => !retired;

  SubscriptionRecord copyWith({
    String? url,
    Set<String>? siteKeys,
    bool? retired,
  }) => SubscriptionRecord(
    id: id,
    url: url ?? this.url,
    firstSeen: firstSeen,
    siteKeys: siteKeys ?? this.siteKeys,
    retired: retired ?? this.retired,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'url': url,
    'firstSeen': firstSeen,
    'siteKeys': siteKeys.toList(growable: false),
    if (retired) 'retired': true,
  };

  static SubscriptionRecord? fromJson(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    final Object? id = raw['id'];
    if (id is! String || id.isEmpty) {
      return null;
    }
    final Object? keys = raw['siteKeys'];
    return SubscriptionRecord(
      id: id,
      url: raw['url'] as String? ?? '',
      firstSeen: raw['firstSeen'] is int ? raw['firstSeen'] as int : 0,
      siteKeys: keys is List
          ? keys.whereType<String>().toSet()
          : const <String>{},
      retired: raw['retired'] == true,
    );
  }
}

/// `rebind` 的结果：冲突时**不改**任何记录，由调用方提示用户。
@immutable
class RebindResult {
  const RebindResult({required this.id, required this.conflict});

  /// 原订阅 id（冲突时也返回它，方便界面继续指向旧地址）。
  final String id;

  /// 新地址已经属于另一条**在用**订阅：拒绝合并，两条各自保留。
  final bool conflict;
}

class SubscriptionIdStore extends Notifier<List<SubscriptionRecord>> {
  static const String storeKey = 'subscription_ids.v1';

  SharedPreferences? _prefs;

  /// 串行化闸门：`ensure` 是 async 的（中间会 `await` 落盘），
  /// 并发调用时用一条 Future 链排队，保证「查重 + 生成 + 落盘」是原子的。
  Future<void> _lock = Future<void>.value();

  /// 测试注入点：第 N 次生成返回固定值时用来验证「碰撞 → 重试」。
  @visibleForTesting
  static String Function()? debugIdGenerator;

  @override
  List<SubscriptionRecord> build() => const <SubscriptionRecord>[];

  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    final String? raw = _prefs!.getString(storeKey);
    if (raw == null || raw.isEmpty) {
      state = const <SubscriptionRecord>[];
      return;
    }
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! List) {
        state = const <SubscriptionRecord>[];
        return;
      }
      state = decoded
          .map(SubscriptionRecord.fromJson)
          .whereType<SubscriptionRecord>()
          .toList(growable: false);
    } on FormatException {
      state = const <SubscriptionRecord>[];
    }
  }

  Future<void> _persist() async {
    _prefs ??= await SharedPreferences.getInstance();
    await _prefs!.setString(
      storeKey,
      jsonEncode(state.map((SubscriptionRecord r) => r.toJson()).toList()),
    );
  }

  Future<T> _serialized<T>(Future<T> Function() action) async {
    final Future<void> previous = _lock;
    final Completer<void> gate = Completer<void>();
    _lock = gate.future;
    await previous;
    try {
      return await action();
    } finally {
      gate.complete();
    }
  }

  Future<void> _ensureLoaded() async {
    if (_prefs == null) {
      await load();
    }
  }

  SubscriptionRecord? byUrl(String url, {bool includeRetired = false}) {
    final String normalized = normalizeSubscriptionUrl(url);
    for (final SubscriptionRecord r in state) {
      if (!includeRetired && r.retired) {
        continue;
      }
      if (normalizeSubscriptionUrl(r.url) == normalized) {
        return r;
      }
    }
    return null;
  }

  SubscriptionRecord? byId(String id) {
    for (final SubscriptionRecord r in state) {
      if (r.id == id) {
        return r;
      }
    }
    return null;
  }

  /// 取该 URL 的 id；没有就生成一个并落盘。
  ///
  /// * 在用记录命中 → 直接返回（幂等）；
  /// * 退役记录命中同一 URL → 认领原 id 并重新激活（规则见 [detach]）；
  /// * 否则生成新 id（UUID v4 + 碰撞检测 + 重试）。
  Future<String> ensure(
    String url, {
    Set<String> siteKeys = const <String>{},
  }) async {
    final String trimmed = url.trim();
    if (trimmed.isEmpty) {
      return '';
    }
    await _ensureLoaded();
    return _serialized(() async {
      final SubscriptionRecord? active = byUrl(trimmed);
      if (active != null) {
        if (siteKeys.isNotEmpty && !_containsAll(active.siteKeys, siteKeys)) {
          state = state
              .map(
                (SubscriptionRecord r) => r.id == active.id
                    ? r.copyWith(siteKeys: <String>{...r.siteKeys, ...siteKeys})
                    : r,
              )
              .toList(growable: false);
          await _persist();
        }
        return active.id;
      }
      // 同 URL 的退役记录：这是「原订阅回来了」，认领原 id（不换身份）。
      final SubscriptionRecord? retired = byUrl(trimmed, includeRetired: true);
      if (retired != null) {
        state = state
            .map(
              (SubscriptionRecord r) => r.id == retired.id
                  ? r.copyWith(
                      retired: false,
                      siteKeys: <String>{...r.siteKeys, ...siteKeys},
                    )
                  : r,
            )
            .toList(growable: false);
        await _persist();
        return retired.id;
      }
      final String id = _mintUniqueId();
      state = <SubscriptionRecord>[
        ...state,
        SubscriptionRecord(
          id: id,
          url: trimmed,
          firstSeen: DateTime.now().millisecondsSinceEpoch,
          siteKeys: siteKeys,
        ),
      ];
      await _persist();
      return id;
    });
  }

  /// 订阅地址变了但仍是同一个源：把 id 搬到新地址，**不换 id**。
  ///
  /// 新地址若已属于另一条在用订阅 → 记为冲突，**不改任何记录**（不合并）。
  Future<RebindResult> rebindChecked(String oldUrl, String newUrl) async {
    final String trimmedNew = newUrl.trim();
    await _ensureLoaded();
    return _serialized(() async {
      final SubscriptionRecord? existing = byUrl(oldUrl);
      if (existing == null) {
        // 旧地址没有记录（例如从没解析过）：走 ensure，但这是「新建」不是「改绑」。
        final String id = await _ensureLocked(trimmedNew);
        return RebindResult(id: id, conflict: false);
      }
      final SubscriptionRecord? taken = byUrl(trimmedNew);
      if (taken != null && taken.id != existing.id) {
        return RebindResult(id: existing.id, conflict: true);
      }
      if (normalizeSubscriptionUrl(existing.url) !=
          normalizeSubscriptionUrl(trimmedNew)) {
        state = <SubscriptionRecord>[
          ...state.where((SubscriptionRecord r) => r.id != existing.id),
          existing.copyWith(url: trimmedNew),
        ];
        await _persist();
      }
      return RebindResult(id: existing.id, conflict: false);
    });
  }

  /// [rebindChecked] 的简化版（冲突时也返回原 id）。
  Future<String> rebind(String oldUrl, String newUrl) async =>
      (await rebindChecked(oldUrl, newUrl)).id;

  /// 把某条订阅解析出的站点集合记下来（**累加**，不清空旧值）。
  Future<void> rememberSiteKeys(String url, Set<String> siteKeys) async {
    await _ensureLoaded();
    if (siteKeys.isEmpty) {
      return;
    }
    await _serialized(() async {
      final SubscriptionRecord? existing = byUrl(url);
      if (existing == null) {
        await _ensureLocked(url, siteKeys: siteKeys);
        return;
      }
      if (_containsAll(existing.siteKeys, siteKeys)) {
        return;
      }
      state = state
          .map(
            (SubscriptionRecord r) => r.id == existing.id
                ? r.copyWith(siteKeys: <String>{...r.siteKeys, ...siteKeys})
                : r,
          )
          .toList(growable: false);
      await _persist();
    });
  }

  /// 删除订阅：标记 `retired` 并**保留** id / url / siteKeys。
  ///
  /// 规则（D-REPAIR-3 / A3）：
  /// * 收藏、观看记录、墓碑都不动 —— 删除订阅不是删除内容；
  /// * 同 URL 重新导入 → 认领同一个 id（判定依据是「归一化 URL 相同」）；
  /// * 不同 URL 永远生成新 id，**不复用**退役 id；
  /// * 退役订阅不参与旧收藏归属判定（见 [candidatesForSiteKey]），
  ///   所以「无法判断是否为原订阅」时不会自动认领旧收藏。
  Future<void> detach(String url) async {
    await _ensureLoaded();
    await _serialized(() async {
      final SubscriptionRecord? existing = byUrl(url);
      if (existing == null) {
        return;
      }
      state = state
          .map(
            (SubscriptionRecord r) =>
                r.id == existing.id ? r.copyWith(retired: true) : r,
          )
          .toList(growable: false);
      await _persist();
    });
  }

  /// 候选订阅：解析结果里含该 `siteKey` 的**在用**订阅。
  /// **多命中即歧义**，不做自动合并。
  List<SubscriptionRecord> candidatesForSiteKey(
    String siteKey, {
    bool includeRetired = false,
  }) => state
      .where(
        (SubscriptionRecord r) =>
            (includeRetired || r.active) && r.siteKeys.contains(siteKey),
      )
      .toList(growable: false);

  static bool _containsAll(Set<String> have, Set<String> want) =>
      have.containsAll(want);

  /// 生成 UUID v4 并确保不与现有 id 冲突（最多重试 8 次）。
  String _mintUniqueId() {
    final Set<String> taken = <String>{for (final SubscriptionRecord r in state) r.id};
    for (int attempt = 0; attempt < 8; attempt++) {
      final String candidate =
          debugIdGenerator?.call() ?? 'sub_${_uuidV4()}';
      if (candidate.isNotEmpty && !taken.contains(candidate)) {
        return candidate;
      }
    }
    // 极端情况（注入器一直返回重复值）：退化为「UUID + 额外随机」。
    return 'sub_${_uuidV4()}-${_uuidV4().substring(0, 8)}';
  }

  /// 内部用：已持有锁时再走一遍 ensure 逻辑（避免 `_serialized` 重入死锁）。
  Future<String> _ensureLocked(
    String url, {
    Set<String> siteKeys = const <String>{},
  }) async {
    final SubscriptionRecord? active = byUrl(url);
    if (active != null) {
      return active.id;
    }
    final SubscriptionRecord? retired = byUrl(url, includeRetired: true);
    if (retired != null) {
      state = state
          .map(
            (SubscriptionRecord r) => r.id == retired.id
                ? r.copyWith(
                    retired: false,
                    siteKeys: <String>{...r.siteKeys, ...siteKeys},
                  )
                : r,
          )
          .toList(growable: false);
      await _persist();
      return retired.id;
    }
    final String id = _mintUniqueId();
    state = <SubscriptionRecord>[
      ...state,
      SubscriptionRecord(
        id: id,
        url: url,
        firstSeen: DateTime.now().millisecondsSinceEpoch,
        siteKeys: siteKeys,
      ),
    ];
    await _persist();
    return id;
  }

  static final Random _random = Random.secure();

  /// RFC 4122 v4：16 个密码学安全随机字节 + 版本/变体位。
  static String _uuidV4() {
    final List<int> bytes = List<int>.generate(16, (_) => _random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40; // version 4
    bytes[8] = (bytes[8] & 0x3f) | 0x80; // variant 10xx
    String hex(int byte) => byte.toRadixString(16).padLeft(2, '0');
    final String h = bytes.map(hex).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-'
        '${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
  }
}

final NotifierProvider<SubscriptionIdStore, List<SubscriptionRecord>>
subscriptionIdsProvider =
    NotifierProvider<SubscriptionIdStore, List<SubscriptionRecord>>(
      SubscriptionIdStore.new,
    );
