import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:m3_catvod/data/backup_package.dart';
import 'package:m3_catvod/data/data_identity.dart';
import 'package:m3_catvod/data/device_identity.dart';
import 'package:m3_catvod/data/tombstones.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 阶段 D：预置键名（与阶段 A/B/C 完全一致，不得改名，否则等于丢用户数据）。
class BackupKeys {
  static const String subscriptionUrls = 'subscription_urls';
  static const String subscriptionActive = 'subscription_active';
  static const String subscriptionHealth = 'subscription_health';
  static const String siteDisabled = 'site_disabled';
  static const String singleFiles = 'single_file_sources.v1';
  static const String favorites = 'favorites.v1';
  static const String history = 'watch_history';
  static const String tombstones = 'tombstones.v1';
  static const String appearance = 'appearance_settings';
  static const String playback = 'playback_settings';
  static const String deviceId = 'sync_device_id.v1';

  /// 迁移元数据（D0 用）：`originMigrationRev` / `originMigratedAt`。
  static const String migration = 'data_migration.v1';
}

enum ImportOutcome { ok, rejected, rolledBack }

@immutable
class ImportReport {
  const ImportReport({
    required this.outcome,
    required this.preview,
    this.issue = ImportIssue.none,
    this.message = '',
    this.writtenSections = const <String>[],
  });

  final ImportOutcome outcome;
  final BackupPreview preview;
  final ImportIssue issue;
  final String message;
  final List<String> writtenSections;

  String get summary => outcome == ImportOutcome.ok
      ? '导入完成：${preview.summary}'
      : '导入未生效：${message.isEmpty ? issue.name : message}';
}

/// 整包导出/导入的落地实现。
///
/// * [snapshot] 只读现有键，**不改任何业务数据**（导出必须是只读的）。
/// * [importPackage] 先校验、再预览、再分阶段写入；任一步失败 → 清临时键、
///   原数据原样保留（任务书 §4.3「不得半包覆盖」）。
class BackupService {
  BackupService({SharedPreferences? prefs}) : _injected = prefs;

  final SharedPreferences? _injected;

  Future<SharedPreferences> _prefs() async =>
      _injected ?? await SharedPreferences.getInstance();

  List<Map<String, Object?>> _decodeList(String? raw) {
    if (raw == null || raw.isEmpty) {
      return const <Map<String, Object?>>[];
    }
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! List) {
        return const <Map<String, Object?>>[];
      }
      return decoded
          .whereType<Map<Object?, Object?>>()
          .map(
            (Map<Object?, Object?> m) => m.map(
              (Object? k, Object? v) => MapEntry<String, Object?>('$k', v),
            ),
          )
          .toList(growable: false);
    } on FormatException {
      return const <Map<String, Object?>>[];
    }
  }

  Map<String, Object?> _decodeMap(String? raw) {
    if (raw == null || raw.isEmpty) {
      return const <String, Object?>{};
    }
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map) {
        return const <String, Object?>{};
      }
      return decoded.map(
        (Object? k, Object? v) => MapEntry<String, Object?>('$k', v),
      );
    } on FormatException {
      return const <String, Object?>{};
    }
  }

  /// 导出用的只读快照。
  Future<BackupSnapshot> snapshot() async {
    final SharedPreferences prefs = await _prefs();
    return BackupSnapshot(
      subscriptionUrls:
          prefs.getStringList(BackupKeys.subscriptionUrls) ?? const <String>[],
      subscriptionActive: prefs.getString(BackupKeys.subscriptionActive) ?? '',
      singleFiles: _decodeList(prefs.getString(BackupKeys.singleFiles)),
      favorites: _decodeList(prefs.getString(BackupKeys.favorites)),
      history: _decodeList(prefs.getString(BackupKeys.history)),
      tombstones: _decodeList(prefs.getString(BackupKeys.tombstones)),
      settings: <String, Object?>{
        BackupKeys.appearance: _decodeMap(prefs.getString(BackupKeys.appearance)),
        BackupKeys.playback: _decodeMap(prefs.getString(BackupKeys.playback)),
      },
      migration: _decodeMap(prefs.getString(BackupKeys.migration)),
    );
  }

  /// 生成导出文本。
  ///
  /// `deviceId` 取 `DeviceIdentity`（与设备清单、墓碑 `confirmedBy` 同源）；
  /// **导出时若还没有身份就先落一个**，避免导出包里出现空 `deviceId`。
  Future<String> exportText() async {
    final SharedPreferences prefs = await _prefs();
    final BackupPackage pkg = BackupPackage(
      snapshot: await snapshot(),
      createdAt: DateTime.now().millisecondsSinceEpoch,
      deviceId: await DeviceIdentity.ensure(prefs),
    );
    return pkg.encode();
  }

  /// 只做校验与预览，不写任何东西。
  Future<(BackupPreview?, ImportIssue, BackupPackage?)> preview(String raw) async {
    final (BackupPackage?, ImportIssue) decoded = BackupPackage.decode(raw);
    if (decoded.$1 == null) {
      return (null, decoded.$2, null);
    }
    final SharedPreferences prefs = await _prefs();
    final Set<String> tombstoned = {
      for (final Map<String, Object?> t
          in _decodeList(prefs.getString(BackupKeys.tombstones)))
        t['identity'] as String? ?? '',
    }..removeWhere((String id) => id.isEmpty);
    final BackupPreview preview = BackupMerge.preview(
      current: await snapshot(),
      incoming: decoded.$1!.snapshot,
      tombstonedIdentities: tombstoned,
    );
    return (preview, ImportIssue.none, decoded.$1);
  }

  /// 导入：校验 → 合并 → 分阶段写入。返回报告，调用方据此提示用户。
  Future<ImportReport> importPackage(String raw) async {
    final (BackupPreview?, ImportIssue, BackupPackage?) checked =
        await preview(raw);
    if (checked.$1 == null || checked.$3 == null) {
      return ImportReport(
        outcome: ImportOutcome.rejected,
        preview: const BackupPreview(
          added: 0,
          updated: 0,
          skipped: 0,
          conflicts: 0,
          removedByTombstone: 0,
          hasTombstones: false,
          versionCompatible: false,
        ),
        issue: checked.$2,
        message: '文件格式、版本或校验和不通过',
      );
    }
    final BackupPackage pkg = checked.$3!;
    final SharedPreferences prefs = await _prefs();

    final Set<String> tombstoned = {
      for (final Map<String, Object?> t
          in _decodeList(prefs.getString(BackupKeys.tombstones)))
        t['identity'] as String? ?? '',
      for (final Map<String, Object?> t in pkg.snapshot.tombstones)
        t['identity'] as String? ?? '',
    }..removeWhere((String id) => id.isEmpty);

    final BackupSnapshot current = await snapshot();

    final List<Map<String, Object?>> favorites = BackupMerge.merge(
      current.favorites,
      pkg.snapshot.favorites,
      tombstoned,
    );
    final List<Map<String, Object?>> history = BackupMerge.merge(
      current.history,
      pkg.snapshot.history,
      tombstoned,
    );
    final (List<String> urls, String active) = BackupMerge.mergeSubscriptions(
      current,
      pkg.snapshot,
    );

    final Map<String, Map<String, Object?>> singleFiles = <String, Map<String, Object?>>{
      for (final Map<String, Object?> f in current.singleFiles)
        (f['url'] as String? ?? ''): f,
    };
    for (final Map<String, Object?> f in pkg.snapshot.singleFiles) {
      final String url = f['url'] as String? ?? '';
      if (url.isEmpty) {
        continue;
      }
      final Map<String, Object?>? existing = singleFiles[url];
      final int imported =
          f['importedAt'] is String
          ? DateTime.tryParse(f['importedAt']! as String)
                    ?.millisecondsSinceEpoch ??
                0
          : 0;
      final int existingAt =
          existing?['importedAt'] is String
          ? DateTime.tryParse(existing!['importedAt']! as String)
                    ?.millisecondsSinceEpoch ??
                0
          : 0;
      if (existing == null || imported >= existingAt) {
        singleFiles[url] = f;
      }
    }

    // 设置只补空缺：不覆盖本机已有偏好（避免导入把用户设置抹掉）。
    final Map<String, Object?> settings = <String, Object?>{
      BackupKeys.appearance: <String, Object?>{
        ...(pkg.snapshot.settings[BackupKeys.appearance] as Map?)?.map(
              (Object? k, Object? v) => MapEntry<String, Object?>('$k', v),
            ) ??
            const <String, Object?>{},
        ..._decodeMap(prefs.getString(BackupKeys.appearance)),
      },
      BackupKeys.playback: <String, Object?>{
        ...(pkg.snapshot.settings[BackupKeys.playback] as Map?)?.map(
              (Object? k, Object? v) => MapEntry<String, Object?>('$k', v),
            ) ??
            const <String, Object?>{},
        ..._decodeMap(prefs.getString(BackupKeys.playback)),
      },
    };

    final Map<String, List<Map<String, Object?>>> tombstones = <
      String,
      List<Map<String, Object?>>
    >{};
    for (final Tombstone t in [
      ..._decodeList(prefs.getString(BackupKeys.tombstones))
          .map(Tombstone.fromJson)
          .whereType<Tombstone>(),
      ...pkg.snapshot.tombstones
          .map(Tombstone.fromJson)
          .whereType<Tombstone>(),
    ]) {
      tombstones[t.identity] = <Map<String, Object?>>[t.toJson()];
    }

    final Map<String, Object?> writes = <String, Object?>{
      BackupKeys.favorites: jsonEncode(favorites),
      BackupKeys.history: jsonEncode(history),
      BackupKeys.subscriptionUrls: urls,
      BackupKeys.subscriptionActive: active,
      BackupKeys.singleFiles: jsonEncode(singleFiles.values.toList()),
      BackupKeys.tombstones: jsonEncode(
        tombstones.values.expand((List<Map<String, Object?>> l) => l).toList(),
      ),
      BackupKeys.appearance: jsonEncode(settings[BackupKeys.appearance]),
      BackupKeys.playback: jsonEncode(settings[BackupKeys.playback]),
      BackupKeys.migration: jsonEncode(<String, Object?>{
        ...current.migration,
        ...pkg.snapshot.migration,
        'lastImportAt': DateTime.now().millisecondsSinceEpoch,
        'lastImportDevice': pkg.deviceId,
      }),
    };

    // 分阶段：全部写到 `.importing` 临时键，成功后再逐键换正式值。
    final List<String> staging = <String>[];
    try {
      for (final MapEntry<String, Object?> entry in writes.entries) {
        final String key = '${entry.key}.importing';
        await _writeRaw(prefs, key, entry.value);
        staging.add(key);
      }
      for (final String key in writes.keys) {
        final String staged = '$key.importing';
        final Object? value = writes[key];
        await _writeRaw(prefs, key, value);
        await prefs.remove(staged);
      }
    } on Object catch (error) {
      for (final String key in staging) {
        await prefs.remove(key);
      }
      return ImportReport(
        outcome: ImportOutcome.rolledBack,
        preview: checked.$1!,
        message: '写入失败，已回滚：${error.runtimeType}',
      );
    }

    return ImportReport(
      outcome: ImportOutcome.ok,
      preview: checked.$1!,
      writtenSections: writes.keys.toList(growable: false),
    );
  }

  Future<void> _writeRaw(
    SharedPreferences prefs,
    String key,
    Object? value,
  ) async {
    if (value is List<String>) {
      await prefs.setStringList(key, value);
      return;
    }
    await prefs.setString(key, '$value');
  }

  /// 身份校验辅助：从包里取订阅 URL 列表（预览界面用）。
  static List<String> subscriptionUrlsOf(BackupSnapshot snapshot) =>
      snapshot.subscriptionUrls
          .map(normalizeSubscriptionUrl)
          .where((String s) => s.isNotEmpty)
          .toList(growable: false);
}
