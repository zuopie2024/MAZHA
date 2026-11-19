import 'package:flutter/foundation.dart';
import 'package:m3_catvod/data/data_identity.dart';
import 'package:m3_catvod/data/favorites.dart';
import 'package:m3_catvod/data/subscription_ids.dart';
import 'package:m3_catvod/data/tombstones.dart';

/// 旧收藏身份迁移计划的状态（D-REPAIR-1 / P0 §3）。
enum FavoriteMigrationStatus {
  /// 已经是订阅作用域身份，无需处理。
  alreadyScoped,

  /// 能**唯一**确定订阅归属 —— 可以自动迁移。
  migrate,

  /// 同一 `siteKey` 命中多个订阅 —— 保留旧身份，等人工确认。
  ambiguous,

  /// 一个订阅都没命中 —— 保留旧身份（可能是订阅已被删掉）。
  unmatched,

  /// 目标身份已存在且内容不同 —— 不自动合并，保留旧身份并记冲突。
  collision,
}

@immutable
class FavoriteMigrationRow {
  const FavoriteMigrationRow({
    required this.identity,
    required this.vodName,
    required this.siteKey,
    required this.vodId,
    required this.status,
    required this.reason,
    this.subscriptionId = '',
    this.targetIdentity = '',
  });

  final String identity;
  final String vodName;
  final String siteKey;
  final String vodId;
  final FavoriteMigrationStatus status;
  final String reason;
  final String subscriptionId;
  final String targetIdentity;

  bool get willChange => status == FavoriteMigrationStatus.migrate;

  Map<String, Object?> toJson() => <String, Object?>{
    'identity': identity,
    'vodName': vodName,
    'siteKey': siteKey,
    'vodId': vodId,
    'status': status.name,
    'reason': reason,
    'subscriptionId': subscriptionId,
    'targetIdentity': targetIdentity,
  };
}

@immutable
class FavoriteMigrationPlan {
  const FavoriteMigrationPlan({required this.rows});

  final List<FavoriteMigrationRow> rows;

  int get total => rows.length;

  int count(FavoriteMigrationStatus status) =>
      rows.where((FavoriteMigrationRow r) => r.status == status).length;

  bool get hasWork => count(FavoriteMigrationStatus.migrate) > 0;

  String get summary {
    final List<String> parts = <String>[
      '共 $total 条',
      '可迁移 ${count(FavoriteMigrationStatus.migrate)}',
      '已作用域 ${count(FavoriteMigrationStatus.alreadyScoped)}',
      '歧义 ${count(FavoriteMigrationStatus.ambiguous)}',
      '未匹配 ${count(FavoriteMigrationStatus.unmatched)}',
      if (count(FavoriteMigrationStatus.collision) > 0)
        '冲突 ${count(FavoriteMigrationStatus.collision)}',
    ];
    return parts.join(' · ');
  }

  List<Map<String, Object?>> toReviewJson() =>
      rows.map((FavoriteMigrationRow r) => r.toJson()).toList(growable: false);
}

/// 迁移结果：新收藏 + 需要重绑的墓碑（旧身份 → 新身份）+ 是否真的改了东西。
@immutable
class FavoriteMigrationResult {
  const FavoriteMigrationResult({
    required this.favorites,
    required this.tombstoneRekeys,
    required this.changed,
  });

  final List<Favorite> favorites;

  /// `oldIdentity -> newIdentity`；墓碑必须跟着搬，否则旧身份墓碑会失效。
  final Map<String, String> tombstoneRekeys;

  final bool changed;
}

/// 旧收藏身份 → 订阅作用域身份。
///
/// 纪律（不做的事）：
/// * 不按片名合并；
/// * 同一 `siteKey` 命中多个订阅时不迁移（`ambiguous`），不猜；
/// * 一个都没命中时保留旧身份（`unmatched`），不删记录；
/// * 目标身份已存在时不合并，保留旧记录（`collision`）；
/// * 重复执行幂等：第二次 `changed == false`。
class FavoriteMigration {
  const FavoriteMigration._();

  static FavoriteMigrationPlan plan({
    required List<Favorite> favorites,
    required List<SubscriptionRecord> subscriptions,
  }) {
    final Set<String> existingIdentities = <String>{
      for (final Favorite f in favorites) f.identity,
    };
    final List<FavoriteMigrationRow> rows = <FavoriteMigrationRow>[];
    for (final Favorite f in favorites) {
      if (f.isScoped || DataIdentity.parseScopedFavorite(f.identity) != null) {
        rows.add(
          FavoriteMigrationRow(
            identity: f.identity,
            vodName: f.vodName,
            siteKey: f.siteKey,
            vodId: f.vodId,
            status: FavoriteMigrationStatus.alreadyScoped,
            reason: '已是订阅作用域身份',
            subscriptionId: f.subscriptionId,
            targetIdentity: f.identity,
          ),
        );
        continue;
      }
      final List<SubscriptionRecord> candidates = subscriptions
          .where(
            (SubscriptionRecord r) =>
                r.id.isNotEmpty && r.siteKeys.contains(f.siteKey),
          )
          .toList(growable: false);
      if (candidates.isEmpty) {
        rows.add(
          FavoriteMigrationRow(
            identity: f.identity,
            vodName: f.vodName,
            siteKey: f.siteKey,
            vodId: f.vodId,
            status: FavoriteMigrationStatus.unmatched,
            reason: '没有订阅的解析结果包含该 siteKey（可能订阅已删除），保留旧身份',
          ),
        );
        continue;
      }
      if (candidates.length > 1) {
        rows.add(
          FavoriteMigrationRow(
            identity: f.identity,
            vodName: f.vodName,
            siteKey: f.siteKey,
            vodId: f.vodId,
            status: FavoriteMigrationStatus.ambiguous,
            reason:
                '同一 siteKey 命中 ${candidates.length} 个订阅'
                '（${candidates.map((SubscriptionRecord r) => r.id).join(', ')}），不自动迁移',
          ),
        );
        continue;
      }
      final String target = DataIdentity.favoriteScoped(
        subscriptionId: candidates.first.id,
        siteKey: f.siteKey,
        vodId: f.vodId,
      ).value;
      if (existingIdentities.contains(target)) {
        rows.add(
          FavoriteMigrationRow(
            identity: f.identity,
            vodName: f.vodName,
            siteKey: f.siteKey,
            vodId: f.vodId,
            status: FavoriteMigrationStatus.collision,
            reason: '目标身份已存在，不自动合并',
            subscriptionId: candidates.first.id,
            targetIdentity: target,
          ),
        );
        continue;
      }
      rows.add(
        FavoriteMigrationRow(
          identity: f.identity,
          vodName: f.vodName,
          siteKey: f.siteKey,
          vodId: f.vodId,
          status: FavoriteMigrationStatus.migrate,
          reason: '唯一命中订阅 ${candidates.first.id}',
          subscriptionId: candidates.first.id,
          targetIdentity: target,
        ),
      );
    }
    return FavoriteMigrationPlan(rows: rows);
  }

  /// 应用迁移：只改 `identity` / `subscriptionId` / `rev`，其余字段与记录数不变。
  static FavoriteMigrationResult apply({
    required List<Favorite> favorites,
    required FavoriteMigrationPlan plan,
    Set<String> tombstoned = const <String>{},
  }) {
    final Map<String, FavoriteMigrationRow> byIdentity =
        <String, FavoriteMigrationRow>{
          for (final FavoriteMigrationRow r in plan.rows)
            if (r.willChange) r.identity: r,
        };
    if (byIdentity.isEmpty) {
      return FavoriteMigrationResult(
        favorites: favorites,
        tombstoneRekeys: const <String, String>{},
        changed: false,
      );
    }
    final Set<String> taken = <String>{
      for (final Favorite f in favorites)
        if (!byIdentity.containsKey(f.identity)) f.identity,
    };
    final List<Favorite> next = <Favorite>[];
    final Map<String, String> rekeys = <String, String>{};
    for (final Favorite f in favorites) {
      final FavoriteMigrationRow? row = byIdentity[f.identity];
      if (row == null) {
        next.add(f);
        continue;
      }
      // 已经被同批次的另一条占了目标身份：保留旧记录，不合并。
      if (taken.contains(row.targetIdentity)) {
        next.add(f);
        continue;
      }
      taken.add(row.targetIdentity);
      rekeys[f.identity] = row.targetIdentity;
      next.add(
        f.copyWith(
          identity: row.targetIdentity,
          subscriptionId: row.subscriptionId,
          origin: f.origin,
          updatedAt: DateTime.now().millisecondsSinceEpoch,
          rev: f.rev + 1,
        ),
      );
    }
    if (rekeys.isEmpty) {
      return FavoriteMigrationResult(
        favorites: favorites,
        tombstoneRekeys: const <String, String>{},
        changed: false,
      );
    }
    // 墓碑跟着搬：旧身份墓碑重绑到新身份，防止旧身份墓碑失效导致复活。
    final Map<String, String> pendingRekeys = <String, String>{
      for (final MapEntry<String, String> e in rekeys.entries)
        if (tombstoned.contains(e.key)) e.key: e.value,
    };
    return FavoriteMigrationResult(
      favorites: next,
      tombstoneRekeys: pendingRekeys,
      changed: true,
    );
  }

  /// 迁移后的墓碑重绑：返回应当落到 store 里的完整墓碑列表。
  static List<Tombstone> rekeyTombstones(
    List<Tombstone> current,
    Map<String, String> rekeys,
  ) {
    if (rekeys.isEmpty) {
      return current;
    }
    final List<Tombstone> out = <Tombstone>[];
    for (final Tombstone t in current) {
      final String? target = rekeys[t.identity];
      if (target == null) {
        out.add(t);
        continue;
      }
      final Tombstone? existing = current
          .where((Tombstone other) => other.identity == target)
          .firstOrNull;
      final Tombstone moved = Tombstone(
        identity: target,
        kind: t.kind,
        deletedAt: t.deletedAt,
        deviceId: t.deviceId,
        rev: existing == null ? t.rev : (t.rev > existing.rev ? t.rev : existing.rev),
        confirmedBy: <String>{
          ...t.confirmedBy,
          ...?existing?.confirmedBy,
        },
        synced: t.synced || (existing?.synced ?? false),
      );
      out.removeWhere((Tombstone other) => other.identity == target);
      out.add(moved);
    }
    return out;
  }
}
