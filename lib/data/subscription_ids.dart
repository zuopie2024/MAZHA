import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/data/data_identity.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 订阅的**稳定身份**（D-REPAIR-1 / P0）。
///
/// 为什么需要它：收藏原先的身份是 `favorite:<siteKey>:<vodId>`，两个订阅如果
/// 提供了同一个 `siteKey`，两条收藏会撞成同一个身份，同步时被误并。
///
/// 纪律：
/// * `subscriptionId` 在订阅**首次建立**时生成并落盘，之后只增不减；
/// * URL 变化**不改变** `subscriptionId`（靠 [rebind] 把 id 搬到新地址）；
/// * 同一个 URL 重复导入只会命中已有 id，不会新建；
/// * 本类只维护 URL ↔ id 映射，不碰订阅列表顺序、不改 `subscription_urls`。
@immutable
class SubscriptionRecord {
  const SubscriptionRecord({
    required this.id,
    required this.url,
    required this.firstSeen,
    this.siteKeys = const <String>{},
  });

  /// 形如 `sub_lx8f2a`，只在本机生成，不含任何 URL 原文。
  final String id;

  /// 最近一次已知的订阅地址（原文，用于展示与重绑）。
  final String url;

  /// 首次建立时间（毫秒）。**只用于展示与审计**，不参与任何冲突判定。
  final int firstSeen;

  /// 该订阅最近一次解析出的站点 key 集合；用于旧收藏归属判定。
  final Set<String> siteKeys;

  SubscriptionRecord copyWith({String? url, Set<String>? siteKeys}) =>
      SubscriptionRecord(
        id: id,
        url: url ?? this.url,
        firstSeen: firstSeen,
        siteKeys: siteKeys ?? this.siteKeys,
      );

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'url': url,
    'firstSeen': firstSeen,
    'siteKeys': siteKeys.toList(growable: false),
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
    );
  }
}

class SubscriptionIdStore extends Notifier<List<SubscriptionRecord>> {
  static const String storeKey = 'subscription_ids.v1';

  SharedPreferences? _prefs;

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

  SubscriptionRecord? byUrl(String url) {
    final String normalized = normalizeSubscriptionUrl(url);
    for (final SubscriptionRecord r in state) {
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

  /// 取该 URL 的 id；没有就生成一个并落盘。幂等：同一个 URL 永远同一个 id。
  Future<String> ensure(String url, {Set<String> siteKeys = const <String>{}}) async {
    final String trimmed = url.trim();
    if (trimmed.isEmpty) {
      return '';
    }
    if (_prefs == null) {
      await load();
    }
    final SubscriptionRecord? existing = byUrl(trimmed);
    if (existing != null) {
      if (siteKeys.isNotEmpty && !_sameKeys(existing.siteKeys, siteKeys)) {
        state = state
            .map(
              (SubscriptionRecord r) => r.id == existing.id
                  ? r.copyWith(siteKeys: siteKeys)
                  : r,
            )
            .toList(growable: false);
        await _persist();
      }
      return existing.id;
    }
    final String id = _mintId();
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
  }

  /// 订阅地址变了但仍是同一个源：把 id 搬到新地址，**不换 id**。
  ///
  /// 返回搬过去的 id；旧地址不存在时退化为 [ensure]。
  Future<String> rebind(String oldUrl, String newUrl) async {
    if (_prefs == null) {
      await load();
    }
    final SubscriptionRecord? existing = byUrl(oldUrl);
    if (existing == null) {
      return ensure(newUrl);
    }
    state = <SubscriptionRecord>[
      ...state.where((SubscriptionRecord r) => r.id != existing.id),
      existing.copyWith(url: newUrl.trim()),
    ];
    await _persist();
    return existing.id;
  }

  /// 把某条订阅最近一次解析出的站点集合记下来（旧收藏归属判定要用）。
  Future<void> rememberSiteKeys(String url, Set<String> siteKeys) async {
    if (_prefs == null) {
      await load();
    }
    final SubscriptionRecord? existing = byUrl(url);
    if (existing == null) {
      await ensure(url, siteKeys: siteKeys);
      return;
    }
    if (_sameKeys(existing.siteKeys, siteKeys)) {
      return;
    }
    state = state
        .map(
          (SubscriptionRecord r) =>
              r.id == existing.id ? r.copyWith(siteKeys: siteKeys) : r,
        )
        .toList(growable: false);
    await _persist();
  }

  /// 删除订阅时**保留** id 记录（只清 URL），这样重新导入同一个地址还能拿回同一个 id，
  /// 旧收藏不会因为「订阅被删过一次」而失去归属。
  Future<void> detach(String url) async {
    if (_prefs == null) {
      await load();
    }
    final SubscriptionRecord? existing = byUrl(url);
    if (existing == null) {
      return;
    }
    state = state
        .map(
          (SubscriptionRecord r) =>
              r.id == existing.id ? r.copyWith(url: '') : r,
        )
        .toList(growable: false);
    await _persist();
  }

  /// 候选订阅：解析结果里含该 `siteKey` 的订阅。**多命中即歧义**，不做自动合并。
  List<SubscriptionRecord> candidatesForSiteKey(String siteKey) => state
      .where((SubscriptionRecord r) => r.siteKeys.contains(siteKey))
      .toList(growable: false);

  static bool _sameKeys(Set<String> a, Set<String> b) =>
      a.length == b.length && a.containsAll(b);

  static int _counter = 0;

  /// 生成一个短 id。**必须唯一**：同一毫秒内连续创建两个订阅时，
  /// 只靠时间戳会撞（实测过），所以再加一个进程内自增序号。
  static String _mintId() {
    _counter += 1;
    final String time = DateTime.now().millisecondsSinceEpoch.toRadixString(36);
    final String seq = _counter.toRadixString(36);
    return 'sub_${time}_$seq';
  }
}

final NotifierProvider<SubscriptionIdStore, List<SubscriptionRecord>>
subscriptionIdsProvider =
    NotifierProvider<SubscriptionIdStore, List<SubscriptionRecord>>(
      SubscriptionIdStore.new,
    );
