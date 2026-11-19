import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/data/data_identity.dart';
import 'package:m3_catvod/data/tombstones.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 收藏条目（C1）。
///
/// 身份来自 [DataIdentity]：`favorite:<siteKey>:<vodId>`。同名不同源的影片
/// 天然是两个身份，不会被合并；订阅源被删掉也不影响收藏（收藏自带来源信息）。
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

  final int createdAt;
  final int updatedAt;

  /// 逻辑版本号：每次修改 +1，同步冲突按它比较，不看设备时钟。
  final int rev;

  Favorite copyWith({
    String? vodName,
    String? vodPic,
    String? sourceKey,
    String? origin,
    int? updatedAt,
    int? rev,
  }) => Favorite(
    identity: identity,
    siteKey: siteKey,
    vodId: vodId,
    vodName: vodName ?? this.vodName,
    vodPic: vodPic ?? this.vodPic,
    sourceKey: sourceKey ?? this.sourceKey,
    origin: origin ?? this.origin,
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
    return Favorite(
      identity: identity,
      siteKey: raw['siteKey'] as String? ?? '',
      vodId: vodId,
      vodName: raw['vodName'] as String? ?? '',
      vodPic: raw['vodPic'] as String? ?? '',
      sourceKey: raw['sourceKey'] as String? ?? '',
      origin: raw['origin'] as String? ?? '',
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

  bool contains({required String siteKey, required String vodId}) =>
      byIdentity(DataIdentity.favorite(siteKey: siteKey, vodId: vodId).value) !=
      null;

  /// 收藏 / 取消收藏。取消走墓碑，不是物理删除。
  Future<FavoriteToggle> toggle({
    required String siteKey,
    required String vodId,
    required String vodName,
    String vodPic = '',
    String sourceKey = '',
    String origin = '',
  }) async {
    final DataIdentity identity = DataIdentity.favorite(
      siteKey: siteKey,
      vodId: vodId,
    );
    final Favorite? existing = byIdentity(identity.value);
    if (existing != null) {
      await remove(identity.value);
      return FavoriteToggle.removed;
    }
    final int now = DateTime.now().millisecondsSinceEpoch;
    state = <Favorite>[
      ...state,
      Favorite(
        identity: identity.value,
        siteKey: siteKey,
        vodId: vodId,
        vodName: vodName,
        vodPic: vodPic,
        sourceKey: sourceKey,
        origin: origin,
        createdAt: now,
        updatedAt: now,
      ),
    ];
    await _persist();
    return FavoriteToggle.added;
  }

  /// 删除收藏：**先写墓碑再删除视图**（任务书 §5.1）。
  Future<void> remove(String identity) async {
    final Favorite? existing = byIdentity(identity);
    final int rev = existing?.rev ?? 0;
    await ref
        .read(tombstonesProvider.notifier)
        .record(
          identity: DataIdentity(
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
