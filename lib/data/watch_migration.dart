import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:m3_catvod/data/backup_package.dart';
import 'package:m3_catvod/data/data_identity.dart';

/// 一条订阅在迁移视角下的样子：地址 + 站点 key 集合 + 内容指纹。
@immutable
class SubscriptionShape {
  const SubscriptionShape({
    required this.url,
    required this.siteKeys,
  });

  final String url;
  final Set<String> siteKeys;

  String get fingerprint => BackupMerge.contentFingerprint(siteKeys);

  bool get usable => url.trim().isNotEmpty && siteKeys.isNotEmpty;
}

enum MigrationStatus {
  /// 原本就有 origin，且与当前订阅一致：不需要动。
  alreadyOk,

  /// 旧记录没有 origin，唯一命中一个订阅：可安全补上。
  fill,

  /// URL 变了但内容指纹不变：把 origin 改绑到新地址（保留旧地址备查）。
  rebind,

  /// 命中多个订阅：歧义，**不自动合并**。
  ambiguous,

  /// 一个都没命中：保留原身份。
  unmatched,
}

@immutable
class MigrationRow {
  const MigrationRow({
    required this.key,
    required this.vodName,
    required this.siteKey,
    required this.fromOrigin,
    required this.toOrigin,
    required this.status,
    required this.reason,
  });

  final String key;
  final String vodName;
  final String siteKey;
  final String fromOrigin;
  final String toOrigin;
  final MigrationStatus status;
  final String reason;

  Map<String, Object?> toJson() => <String, Object?>{
    'key': key,
    'vodName': vodName,
    'siteKey': siteKey,
    'fromOrigin': fromOrigin,
    'toOrigin': toOrigin,
    'status': status.name,
    'reason': reason,
  };
}

@immutable
class MigrationPlan {
  const MigrationPlan({required this.rows, required this.total, required this.rev});

  final List<MigrationRow> rows;
  final int total;

  /// 迁移版本号：每次 apply 成功后 +1，用于同步与幂等判定。
  final int rev;

  int count(MigrationStatus status) =>
      rows.where((MigrationRow r) => r.status == status).length;

  bool get hasWork =>
      count(MigrationStatus.fill) + count(MigrationStatus.rebind) > 0;

  String get summary =>
      '共 $total 条：补 origin ${count(MigrationStatus.fill)} / 改绑 '
      '${count(MigrationStatus.rebind)} / 已正确 ${count(MigrationStatus.alreadyOk)}'
      ' / 歧义 ${count(MigrationStatus.ambiguous)}'
      ' / 未匹配 ${count(MigrationStatus.unmatched)}';

  String toReviewJson() => const JsonEncoder.withIndent('  ').convert(
    <String, Object?>{
      'rev': rev,
      'generatedAt': DateTime.now().toIso8601String(),
      'rows': rows.map((MigrationRow r) => r.toJson()).toList(),
    },
  );
}

/// A4-MIGRATION：给旧记录补 `origin`。
///
/// 铁律（任务书 §2.2）：
/// * 只按「站点 key 归属」判定，**不看片名**；
/// * 命中多个订阅 → 歧义，保持原样；
/// * 幂等：`origin` 已经是目标值时不再改，重复执行不产生新记录；
/// * 不删除任何记录，不修改 `key`。
class WatchMigration {
  const WatchMigration._();

  static MigrationPlan plan({
    required List<Map<String, Object?>> records,
    required List<SubscriptionShape> subscriptions,
    required int currentRev,
  }) {
    final List<SubscriptionShape> usable = subscriptions
        .where((SubscriptionShape s) => s.usable)
        .toList(growable: false);
    final List<MigrationRow> rows = <MigrationRow>[];
    for (final Map<String, Object?> record in records) {
      final String key = _stringOf(record, <String>['key', 'identity']);
      final String vodName = _stringOf(record, <String>['vodName']);
      final String siteKey = _stringOf(record, <String>['siteKey']);
      final String origin = _stringOf(record, <String>['origin']);
      if (siteKey.isEmpty) {
        rows.add(
          MigrationRow(
            key: key,
            vodName: vodName,
            siteKey: siteKey,
            fromOrigin: origin,
            toOrigin: origin,
            status: MigrationStatus.unmatched,
            reason: '记录没有 siteKey，无法判定归属',
          ),
        );
        continue;
      }
      final List<SubscriptionShape> matches = usable
          .where((SubscriptionShape s) => s.siteKeys.contains(siteKey))
          .toList(growable: false);

      if (origin.isNotEmpty) {
        if (matches.any(
          (SubscriptionShape s) =>
              normalizeSubscriptionUrl(s.url) ==
              normalizeSubscriptionUrl(origin),
        )) {
          rows.add(
            MigrationRow(
              key: key,
              vodName: vodName,
              siteKey: siteKey,
              fromOrigin: origin,
              toOrigin: origin,
              status: MigrationStatus.alreadyOk,
              reason: 'origin 已指向当前订阅',
            ),
          );
          continue;
        }
        // URL 换过：站点集合指纹一致才算「同一个源」。
        final SubscriptionShape? rebindTo = matches
            .where(
              (SubscriptionShape s) =>
                  s.fingerprint ==
                  _fingerprintOfOrigin(origin, subscriptions),
            )
            .firstOrNull;
        if (rebindTo != null) {
          rows.add(
            MigrationRow(
              key: key,
              vodName: vodName,
              siteKey: siteKey,
              fromOrigin: origin,
              toOrigin: rebindTo.url,
              status: MigrationStatus.rebind,
              reason: '订阅换了地址但站点集合指纹一致',
            ),
          );
          continue;
        }
        rows.add(
          MigrationRow(
            key: key,
            vodName: vodName,
            siteKey: siteKey,
            fromOrigin: origin,
            toOrigin: matches.length == 1 ? matches.first.url : origin,
            status: matches.length == 1
                ? MigrationStatus.rebind
                : matches.length > 1
                ? MigrationStatus.ambiguous
                : MigrationStatus.unmatched,
            reason: matches.length == 1
                ? '原地址已不在订阅列表，siteKey 在当前订阅里唯一命中'
                : matches.length > 1
                ? '${matches.length} 个订阅都有该 siteKey，不自动合并'
                : '原地址已不在订阅列表，当前订阅也没有该 siteKey',
          ),
        );
        continue;
      }

      if (matches.length == 1) {
        rows.add(
          MigrationRow(
            key: key,
            vodName: vodName,
            siteKey: siteKey,
            fromOrigin: origin,
            toOrigin: matches.first.url,
            status: MigrationStatus.fill,
            reason: 'siteKey 唯一命中该订阅',
          ),
        );
      } else if (matches.length > 1) {
        rows.add(
          MigrationRow(
            key: key,
            vodName: vodName,
            siteKey: siteKey,
            fromOrigin: origin,
            toOrigin: origin,
            status: MigrationStatus.ambiguous,
            reason: '${matches.length} 个订阅都有该 siteKey，不自动合并',
          ),
        );
      } else {
        rows.add(
          MigrationRow(
            key: key,
            vodName: vodName,
            siteKey: siteKey,
            fromOrigin: origin,
            toOrigin: origin,
            status: MigrationStatus.unmatched,
            reason: '当前订阅里没有该 siteKey',
          ),
        );
      }
    }
    return MigrationPlan(rows: rows, total: rows.length, rev: currentRev);
  }

  /// 落地：只改 `origin`（和可选的 `originPrev`），其余字段原样保留。
  ///
  /// 返回新记录列表 + 是否有写入。幂等由「origin 已是目标值 → 跳过」保证。
  static (List<Map<String, Object?>>, bool) apply(
    List<Map<String, Object?>> records,
    MigrationPlan plan,
  ) {
    final Map<String, MigrationRow> byKey = <String, MigrationRow>{
      for (final MigrationRow r in plan.rows)
        if (r.key.isNotEmpty) r.key: r,
    };
    bool changed = false;
    final List<Map<String, Object?>> out = <Map<String, Object?>>[];
    for (final Map<String, Object?> record in records) {
      final String key = _stringOf(record, <String>['key', 'identity']);
      final MigrationRow? row = byKey[key];
      if (row == null ||
          (row.status != MigrationStatus.fill &&
              row.status != MigrationStatus.rebind)) {
        out.add(record);
        continue;
      }
      final String current = _stringOf(record, <String>['origin']);
      if (current == row.toOrigin) {
        out.add(record);
        continue;
      }
      changed = true;
      out.add(<String, Object?>{
        ...record,
        'origin': row.toOrigin,
        if (current.isNotEmpty) 'originPrev': current,
        'rev': (_intOf(record, 'rev') ?? 1) + 1,
      });
    }
    return (out, changed);
  }

  static String? _fingerprintOfOrigin(
    String origin,
    List<SubscriptionShape> subscriptions,
  ) {
    for (final SubscriptionShape s in subscriptions) {
      if (normalizeSubscriptionUrl(s.url) ==
          normalizeSubscriptionUrl(origin)) {
        return s.fingerprint;
      }
    }
    return null;
  }

  static String _stringOf(Map<String, Object?> map, List<String> keys) {
    for (final String k in keys) {
      final Object? v = map[k];
      if (v is String && v.isNotEmpty) {
        return v;
      }
    }
    return '';
  }

  static int? _intOf(Map<String, Object?> map, String key) {
    final Object? v = map[key];
    return v is int ? v : null;
  }
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
