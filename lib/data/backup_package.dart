import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:m3_catvod/data/tombstones.dart';

/// 整包导出/导入（C2）。
///
/// 设计要点（任务书 §4）：
/// * 有明确的格式版本号与校验和；解析不出格式或校验不通过一律拒绝。
/// * **凭据永不进包**：夸克 Cookie、阿里 Token、WebDAV 密码、Keystore 材料
///   全部排除（见 [excludedSections]）。
/// * 导入先 `preview` 再 `apply`：预览给出新增/更新/跳过/冲突/墓碑/版本兼容。
/// * 导入是「分阶段写入」：先写临时键，全部成功再换正式键；中途失败保留原数据。
@immutable
class BackupSnapshot {
  const BackupSnapshot({
    this.subscriptionUrls = const <String>[],
    this.subscriptionActive = '',
    this.singleFiles = const <Map<String, Object?>>[],
    this.favorites = const <Map<String, Object?>>[],
    this.history = const <Map<String, Object?>>[],
    this.tombstones = const <Map<String, Object?>>[],
    this.settings = const <String, Object?>{},
    this.migration = const <String, Object?>{},
  });

  final List<String> subscriptionUrls;
  final String subscriptionActive;
  final List<Map<String, Object?>> singleFiles;
  final List<Map<String, Object?>> favorites;
  final List<Map<String, Object?>> history;
  final List<Map<String, Object?>> tombstones;

  /// 只放「用户设置」：外观与播放偏好。不含任何凭据。
  final Map<String, Object?> settings;

  /// 迁移状态等元数据（`originMigratedAt` / `originMigrationRev`）。
  final Map<String, Object?> migration;

  Map<String, Object?> toDataJson() => <String, Object?>{
    'subscriptions': <String, Object?>{
      'urls': subscriptionUrls,
      'active': subscriptionActive,
    },
    'singleFiles': singleFiles,
    'favorites': favorites,
    'history': history,
    'tombstones': tombstones,
    'settings': settings,
    'migration': migration,
  };

  static BackupSnapshot fromDataJson(Map<String, Object?> data) {
    List<Map<String, Object?>> listOf(Object? raw) {
      if (raw is! List) {
        return const <Map<String, Object?>>[];
      }
      return raw
          .whereType<Map<Object?, Object?>>()
          .map(
            (Map<Object?, Object?> m) => m.map(
              (Object? k, Object? v) => MapEntry<String, Object?>('$k', v),
            ),
          )
          .toList(growable: false);
    }

    final Object? subs = data['subscriptions'];
    final Map<String, Object?> subMap = subs is Map
        ? subs.map(
            (Object? k, Object? v) => MapEntry<String, Object?>('$k', v),
          )
        : const <String, Object?>{};
    return BackupSnapshot(
      subscriptionUrls:
          (subMap['urls'] as List?)?.whereType<String>().toList(
            growable: false,
          ) ??
          const <String>[],
      subscriptionActive: subMap['active'] as String? ?? '',
      singleFiles: listOf(data['singleFiles']),
      favorites: listOf(data['favorites']),
      history: listOf(data['history']),
      tombstones: listOf(data['tombstones']),
      settings: data['settings'] is Map
          ? (data['settings'] as Map).map(
              (Object? k, Object? v) => MapEntry<String, Object?>('$k', v),
            )
          : const <String, Object?>{},
      migration: data['migration'] is Map
          ? (data['migration'] as Map).map(
              (Object? k, Object? v) => MapEntry<String, Object?>('$k', v),
            )
          : const <String, Object?>{},
    );
  }
}

enum ImportIssue { none, notJson, wrongFormat, unsupportedVersion, checksumMismatch }

@immutable
class BackupPackage {
  const BackupPackage({required this.snapshot, this.createdAt = 0, this.deviceId = ''});

  static const String formatName = 'mazha.backup';
  static const int formatVersion = 1;

  /// 明确「不导出」的段落，写进包里也写进文档，避免以后有人往里塞 token。
  static const List<String> excludedSections = <String>[
    'quark_cookie',
    'aliyun.session.v1',
    'aliyun.oauth.v1',
    'webdav.password',
    'keystore.private',
  ];

  final BackupSnapshot snapshot;
  final int createdAt;
  final String deviceId;

  Map<String, Object?> toJson() {
    final Map<String, Object?> data = snapshot.toDataJson();
    return <String, Object?>{
      'format': formatName,
      'version': formatVersion,
      'createdAt': createdAt,
      'deviceId': deviceId,
      'checksum': checksumOf(data),
      'excluded': excludedSections,
      'data': data,
    };
  }

  String encode() => const JsonEncoder.withIndent('  ').convert(toJson());

  /// 规范化 JSON（键排序、无空格）后取 sha256，保证同一份数据校验和稳定。
  static String checksumOf(Map<String, Object?> data) {
    final String canonical = jsonEncode(_canonicalize(data));
    return sha256.convert(utf8.encode(canonical)).toString();
  }

  static Object? _canonicalize(Object? value) {
    if (value is Map) {
      final List<String> keys = value.keys.map((Object? k) => '$k').toList()
        ..sort();
      return <String, Object?>{
        for (final String k in keys) k: _canonicalize(value[k]),
      };
    }
    if (value is List) {
      return value.map(_canonicalize).toList(growable: false);
    }
    return value;
  }

  /// 解析 + 校验。任何一步不通过都返回 (null, 原因)，调用方不得写入任何数据。
  static (BackupPackage?, ImportIssue) decode(String raw) {
    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return (null, ImportIssue.notJson);
    }
    if (decoded is! Map) {
      return (null, ImportIssue.notJson);
    }
    final Map<String, Object?> root = decoded.map(
      (Object? k, Object? v) => MapEntry<String, Object?>('$k', v),
    );
    if (root['format'] != formatName) {
      return (null, ImportIssue.wrongFormat);
    }
    final int version = root['version'] is int ? root['version'] as int : -1;
    if (version > formatVersion || version < 1) {
      return (null, ImportIssue.unsupportedVersion);
    }
    final Object? data = root['data'];
    if (data is! Map) {
      return (null, ImportIssue.wrongFormat);
    }
    final Map<String, Object?> dataMap = data.map(
      (Object? k, Object? v) => MapEntry<String, Object?>('$k', v),
    );
    final String expected = root['checksum'] as String? ?? '';
    if (expected.isEmpty || expected != checksumOf(dataMap)) {
      return (null, ImportIssue.checksumMismatch);
    }
    return (
      BackupPackage(
        snapshot: BackupSnapshot.fromDataJson(dataMap),
        createdAt: root['createdAt'] is int ? root['createdAt'] as int : 0,
        deviceId: root['deviceId'] as String? ?? '',
      ),
      ImportIssue.none,
    );
  }
}

/// 导入预览：先算清楚会发生什么，再决定写不写。
@immutable
class BackupPreview {
  const BackupPreview({
    required this.added,
    required this.updated,
    required this.skipped,
    required this.conflicts,
    required this.removedByTombstone,
    required this.hasTombstones,
    required this.versionCompatible,
  });

  final int added;
  final int updated;
  final int skipped;
  final int conflicts;
  final int removedByTombstone;
  final bool hasTombstones;
  final bool versionCompatible;

  String get summary =>
      '新增 $added / 更新 $updated / 跳过 $skipped / 冲突 $conflicts'
      ' / 墓碑挡下 $removedByTombstone'
      ' / 含墓碑 ${hasTombstones ? '是' : '否'}'
      ' / 版本${versionCompatible ? '兼容' : '不兼容'}';
}

/// 合并规则（写死在这里，文档里同步）：
///
/// 1. 墓碑优先：`identity` 在墓碑集合里 → 直接跳过（防复活）。
/// 2. 同身份比较 `rev`：远大于本地 → 更新；否则跳过（本地更新）。
/// 3. `rev` 相同但内容不同 → 记为冲突，保留本地（不静默覆盖）。
/// 4. 收藏/历史按 `identity` 对齐，**不按名字**。
class BackupMerge {
  const BackupMerge._();

  static BackupPreview preview({
    required BackupSnapshot current,
    required BackupSnapshot incoming,
    required Set<String> tombstonedIdentities,
  }) {
    int added = 0;
    int updated = 0;
    int skipped = 0;
    int conflicts = 0;
    int blocked = 0;

    void diff(
      List<Map<String, Object?>> local,
      List<Map<String, Object?>> remote,
    ) {
      final Map<String, Map<String, Object?>> localById = <String, Map<String, Object?>>{
        for (final Map<String, Object?> item in local)
          (item['identity'] as String? ?? ''): item,
      };
      for (final Map<String, Object?> item in remote) {
        final String id = item['identity'] as String? ?? '';
        if (id.isEmpty) {
          skipped++;
          continue;
        }
        if (tombstonedIdentities.contains(id)) {
          blocked++;
          continue;
        }
        final Map<String, Object?>? existing = localById[id];
        if (existing == null) {
          added++;
          continue;
        }
        final int localRev = existing['rev'] is int ? existing['rev'] as int : 1;
        final int remoteRev = item['rev'] is int ? item['rev'] as int : 1;
        if (remoteRev > localRev) {
          updated++;
        } else if (_differs(existing, item)) {
          conflicts++;
        } else {
          skipped++;
        }
      }
    }

    diff(current.favorites, incoming.favorites);
    diff(current.history, incoming.history);

    return BackupPreview(
      added: added,
      updated: updated,
      skipped: skipped,
      conflicts: conflicts,
      removedByTombstone: blocked,
      hasTombstones: incoming.tombstones.isNotEmpty,
      versionCompatible: true,
    );
  }

  static bool _differs(Map<String, Object?> a, Map<String, Object?> b) {
    for (final String key in const <String>[
      'vodName',
      'flag',
      'positionMs',
      'durationMs',
      // 跨订阅同名的两条记录必须能被识别成「内容不同」：来源与订阅 id 也算内容，
      // 否则一条会静默盖掉另一条（D-REPAIR-1 / P0）。
      'origin',
      'subscriptionId',
    ]) {
      if (a[key] != b[key]) {
        return true;
      }
    }
    return false;
  }

  /// 合并后的收藏/历史（不改写本地更新的条目，墓碑优先）。
  static List<Map<String, Object?>> merge(
    List<Map<String, Object?>> local,
    List<Map<String, Object?>> remote,
    Set<String> tombstoned,
  ) {
    // 本地旧数据同样受墓碑约束：否则「A 删了、B 还留着旧副本」导入后会复活。
    final Map<String, Map<String, Object?>> merged = <String, Map<String, Object?>>{
      for (final Map<String, Object?> item in local)
        if (!tombstoned.contains(item['identity'] as String? ?? ''))
          (item['identity'] as String? ?? ''): item,
    };
    for (final Map<String, Object?> item in remote) {
      final String id = item['identity'] as String? ?? '';
      if (id.isEmpty || tombstoned.contains(id)) {
        continue;
      }
      final Map<String, Object?>? existing = merged[id];
      if (existing == null) {
        merged[id] = item;
        continue;
      }
      final int localRev = existing['rev'] is int ? existing['rev'] as int : 1;
      final int remoteRev = item['rev'] is int ? item['rev'] as int : 1;
      if (remoteRev > localRev) {
        merged[id] = item;
      }
    }
    return merged.values.toList(growable: false);
  }

  /// 从一份快照里提取所有身份（写墓碑用）。
  static Set<String> identitiesOf(Map<String, Object?> data) {
    final BackupSnapshot snapshot = BackupSnapshot.fromDataJson(data);
    return <String>{
      for (final Map<String, Object?> f in snapshot.favorites)
        f['identity'] as String? ?? '',
      for (final Map<String, Object?> h in snapshot.history)
        h['identity'] as String? ?? '',
    }..removeWhere((String id) => id.isEmpty);
  }

  /// 从墓碑列表里取身份集合（导入/同步前的快速判定）。
  static Set<String> tombstoneIdentities(Iterable<Tombstone> tombstones) =>
      tombstones.map((Tombstone t) => t.identity).toSet();

  /// 订阅变更的合并：URL 集合取并集，当前源保持本地（本地没设才用远端）。
  static (List<String>, String) mergeSubscriptions(
    BackupSnapshot local,
    BackupSnapshot remote,
  ) {
    final List<String> urls = <String>[...local.subscriptionUrls];
    for (final String url in remote.subscriptionUrls) {
      if (!urls.contains(url)) {
        urls.add(url);
      }
    }
    final String active = local.subscriptionActive.isNotEmpty
        ? local.subscriptionActive
        : remote.subscriptionActive;
    return (urls, active);
  }

  /// 身份校验辅助：同一内容是否同源（用于迁移与去重判定）。
  static bool sameContent({
    required String siteKeyA,
    required String vodIdA,
    required String siteKeyB,
    required String vodIdB,
  }) => siteKeyA == siteKeyB && vodIdA == vodIdB;

  /// 名称只用于展示，**永远不参与身份判定**（任务书 §2.1 明令）。
  static bool looksLikeSameTitle(String a, String b) =>
      a.trim().isNotEmpty && a.trim() == b.trim();

  /// 计算订阅内容指纹：站点 key 排序后 sha256 前 12 位。
  ///
  /// 换 URL 但站点集合不变时指纹相同 —— 这是「订阅地址变化但身份不变」的判据。
  static String contentFingerprint(Iterable<String> siteKeys) {
    final List<String> sorted = siteKeys
        .map((String s) => s.trim())
        .where((String s) => s.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
    if (sorted.isEmpty) {
      return 'empty';
    }
    return sha256
        .convert(utf8.encode(sorted.join('|')))
        .toString()
        .substring(0, 12);
  }
}
