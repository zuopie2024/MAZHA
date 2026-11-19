import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/data/data_identity.dart';
import 'package:m3_catvod/data/tombstones.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 收藏条目（C1）。
///
/// 身份来自 [DataIdentity]：
/// * 新数据 —— `favorite:<subscriptionId>:<siteKey>:<vodId>`（订阅作用域内唯一，
///   两个订阅即使站点与影片相同也不会撞车）；
/// * 旧数据 —— `favorite:<siteKey>:<vodId>`，只读兼容，由
///   `favorite_migration.dart` 在能唯一确定订阅时才迁移。
@immutable
class Favorite {
  const Favorite({
    required this.identity,
    required this.siteKey,
    required this.vodId,
    required this.vodName,
    this.vodPic = '',
    this.sourceKey = '',
    this.origin = '',
    this.subscriptionId = '',
    required this.createdAt,
    required this.updatedAt,
    this.rev = 1,
  });

  final String identity;
  final String siteKey;
  final String vodId;
  final String vodName;
  final String vodPic;

  /// 收藏时的订阅源 key（`src_xxxxxxxx`）与原始订阅地址。订阅被删后依然可追溯。
  final String sourceKey;
  final String origin;

  /// 订阅的稳定 id（`subscription_ids.dart`）；空串代表旧格式记录。
  final String subscriptionId;

  final int createdAt;
  final int updatedAt;

  /// 逻辑版本号：每次修改 +1，同步冲突按它比较，不看设备时钟。
  final int rev;

  /// 是否是订阅作用域内的新身份。
  bool get isScoped => subscriptionId.isNotEmpty;

  Favorite copyWith({
    String? identity,
    String? vodName,
    String? vodPic,
    String? sourceKey,
    String? origin,
    String? subscriptionId,
    int? updatedAt,
    int? rev,
  }) => Favorite(
    identity: identity ?? this.identity,
    siteKey: siteKey,
    vodId: vodId,
    vodName: vodName ?? this.vodName,
    vodPic: vodPic ?? this.vodPic,
    sourceKey: sourceKey ?? this.sourceKey,
    origin: origin ?? this.origin,
    subscriptionId: subscriptionId ?? this.subscriptionId,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    rev: rev ?? this.rev,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'identity': identity,
    'siteKey': siteKey,
    'vodId': vodId,
    'vodName': vodName,
    'vodPic': vodPic,
    'sourceKey': sourceKey,
    'origin': origin,
    'subscriptionId': subscriptionId,
    'createdAt': createdAt,
    'updatedAt': updatedAt,
    'rev': rev,
  };

  static Favorite? fromJson(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    final Object? identity = raw['identity'];
    final Object? vodId = raw['vodId'];
    if (identity is! String || identity.isEmpty || vodId is! String) {
      return null;
    }
    final int now = DateTime.now().millisecondsSinceEpoch;
    final String? storedSub = raw['subscriptionId'] as String?;
    final ScopedFavoriteParts? parsed =
        DataIdentity.parseScopedFavorite(identity);
    return Favorite(
      identity: identity,
      siteKey: raw['siteKey'] as String? ?? parsed?.siteKey ?? '',
      vodId: vodId,
      vodName: raw['vodName'] as String? ?? '',
      vodPic: raw['vodPic'] as String? ?? '',
      sourceKey: raw['sourceKey'] as String? ?? '',
      origin: raw['origin'] as String? ?? '',
      subscriptionId: (storedSub != null && storedSub.isNotEmpty)
          ? storedSub
          : (parsed?.subscriptionId ?? ''),
      createdAt: raw['createdAt'] is int ? raw['createdAt'] as int : now,
      updatedAt: raw['updatedAt'] is int ? raw['updatedAt'] as int : now,
      rev: raw['rev'] is int ? raw['rev'] as int : 1,
    );
  }

  /// 内容身份（去掉 kind 前缀），用于与看剧记录互跳。
  String get contentIdentity => '${DataKind.favorite.code}:$siteKey:$vodId';
}

enum FavoriteToggle { added, removed }

class FavoritesStore extends Notifier<List<Favorite>> {
  static const String storeKey = 'favorites.v1';

  SharedPreferences? _prefs;

  @override
  List<Favorite> build() => const <Favorite>[];

  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    final String? raw = _prefs!.getString(storeKey);
    if (raw == null || raw.isEmpty) {
      state = const <Favorite>[];
      return;
    }
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! List) {
        state = const <Favorite>[];
        return;
      }
      state = decoded
          .map(Favorite.fromJson)
          .whereType<Favorite>()
          .toList(growable: false);
    } on FormatException {
      state = const <Favorite>[];
    }
  }

  Future<void> _persist() async {
    _prefs ??= await SharedPreferences.getInstance();
    await _prefs!.setString(
      storeKey,
      jsonEncode(state.map((Favorite f) => f.toJson()).toList()),
    );
  }

  Favorite? byIdentity(String identity) {
    for (final Favorite f in state) {
      if (f.identity == identity) {
        return f;
      }
    }
    return null;
  }

  bool contains({
    required String siteKey,
    required String vodId,
    String subscriptionId = '',
  }) =>
      byIdentity(
        identityOf(
          siteKey: siteKey,
          vodId: vodId,
          subscriptionId: subscriptionId,
        ),
      ) !=
      null;

  /// 生成身份串：有订阅 id 时用作用域格式，没有时退回旧格式（只用于兼容读取）。
  static String identityOf({
    required String siteKey,
    required String vodId,
    String subscriptionId = '',
  }) => subscriptionId.trim().isEmpty
      ? DataIdentity.favorite(siteKey: siteKey, vodId: vodId).value
      : DataIdentity.favoriteScoped(
          subscriptionId: subscriptionId,
          siteKey: siteKey,
          vodId: vodId,
        ).value;

  /// 收藏 / 取消收藏。取消走墓碑，不是物理删除。
  Future<FavoriteToggle> toggle({
    required String siteKey,
    required String vodId,
    required String vodName,
    String vodPic = '',
    String sourceKey = '',
    String origin = '',
    String subscriptionId = '',
  }) async {
    final String identity = identityOf(
      siteKey: siteKey,
      vodId: vodId,
      subscriptionId: subscriptionId,
    );
    final Favorite? existing = byIdentity(identity);
    if (existing != null) {
      await remove(identity);
      return FavoriteToggle.removed;
    }
    final int now = DateTime.now().millisecondsSinceEpoch;
    state = <Favorite>[
      ...state,
      Favorite(
        identity: identity,
        siteKey: siteKey,
        vodId: vodId,
        vodName: vodName,
        vodPic: vodPic,
        sourceKey: sourceKey,
        origin: origin,
        subscriptionId: subscriptionId,
        createdAt: now,
        updatedAt: now,
      ),
    ];
    await _persist();
    return FavoriteToggle.added;
  }

  /// 删除收藏：**先写墓碑再删除视图**（任务书 §5.1）。
  ///
  /// 墓碑身份**直接取收藏自身的 identity**，不再用 siteKey/vodId 重新拼 ——
  /// 否则作用域身份（`favorite:<sub>:<site>:<vod>`）会写出一个对不上的墓碑，
  /// 同步时旧数据就能把删掉的条目复活。
  Future<void> remove(String identity) async {
    final Favorite? existing = byIdentity(identity);
    final int rev = existing?.rev ?? 0;
    final DataIdentity? parsed = DataIdentity.tryParse(identity);
    await ref
        .read(tombstonesProvider.notifier)
        .record(
          identity:
              parsed ??
              DataIdentity(
                kind: DataKind.favorite,
                scope: existing?.siteKey ?? 'unknown-site',
                local: existing?.vodId ?? 'unknown-vod',
              ),
          dataRev: rev,
        );
    state = state
        .where((Favorite f) => f.identity != identity)
        .toList(growable: false);
    await _persist();
  }

  /// 收藏来源变化（订阅地址改了、站点 key 变了）时更新可追溯信息，不动身份。
  Future<void> rebindOrigin({
    required String identity,
    required String sourceKey,
    required String origin,
  }) async {
    final Favorite? existing = byIdentity(identity);
    if (existing == null) {
      return;
    }
    final int now = DateTime.now().millisecondsSinceEpoch;
    state = state
        .map(
          (Favorite f) => f.identity == identity
              ? f.copyWith(
                  sourceKey: sourceKey,
                  origin: origin,
                  updatedAt: now,
                  rev: f.rev + 1,
                )
              : f,
        )
        .toList(growable: false);
    await _persist();
  }

  /// 同步/导入后的整表替换，会先被墓碑裁掉（防复活）。
  Future<void> replaceAll(Iterable<Favorite> incoming) async {
    final Set<String> deleted = ref
        .read(tombstonesProvider)
        .map((Tombstone t) => t.identity)
        .toSet();
    final Map<String, Favorite> merged = <String, Favorite>{
      for (final Favorite f in state) f.identity: f,
    };
    for (final Favorite f in incoming) {
      if (deleted.contains(f.identity)) {
        continue;
      }
      final Favorite? local = merged[f.identity];
      if (local == null || f.rev > local.rev) {
        merged[f.identity] = f;
      }
    }
    state = merged.values.toList(growable: false);
    await _persist();
  }

  /// 身份迁移落地：换成新身份表，并把对应墓碑一起重绑。
  ///
  /// 两件事必须同时做，否则「旧身份墓碑 + 新身份数据」= 删掉的条目会复活。
  Future<void> applyIdentityMigration({
    required List<Favorite> next,
    required Map<String, String> tombstoneRekeys,
  }) async {
    state = List<Favorite>.unmodifiable(next);
    await _persist();
    if (tombstoneRekeys.isEmpty) {
      return;
    }
    final TombstoneStore tombstones = ref.read(tombstonesProvider.notifier);
    final List<Tombstone> rekeyed = <Tombstone>[];
    final List<Tombstone> current = ref.read(tombstonesProvider);
    for (final Tombstone t in current) {
      final String? target = tombstoneRekeys[t.identity];
      rekeyed.add(
        target == null
            ? t
            : Tombstone(
                identity: target,
                kind: t.kind,
                deletedAt: t.deletedAt,
                deviceId: t.deviceId,
                rev: t.rev,
                confirmedBy: t.confirmedBy,
                synced: false,
              ),
      );
    }
    await tombstones.replaceAll(rekeyed);
  }

  /// 墓碑落地：把已删除的对象从收藏里剔掉。
  Future<void> applyTombstones() async {
    final Set<String> deleted = ref
        .read(tombstonesProvider)
        .map((Tombstone t) => t.identity)
        .toSet();
    if (deleted.isEmpty) {
      return;
    }
    final int before = state.length;
    state = state
        .where((Favorite f) => !deleted.contains(f.identity))
        .toList(growable: false);
    if (state.length != before) {
      await _persist();
    }
  }
}

final NotifierProvider<FavoritesStore, List<Favorite>> favoritesProvider =
    NotifierProvider<FavoritesStore, List<Favorite>>(FavoritesStore.new);
