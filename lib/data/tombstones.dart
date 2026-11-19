import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/data/data_identity.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 本地删除墓碑（C3）。
///
/// 纪律（任务书 §5）：
/// * **删除先写墓碑，再做视图删除**，不允许只做物理删除。
/// * 墓碑优先级**按逻辑版本号**判定，不按设备本地时间 —— 设备时钟不可信。
/// * 清理条件：所有参与设备都已确认（`confirmedBy` 覆盖活跃设备集合），
///   或者设备退役/同步范围变更。单设备上传成功不算清理条件。
@immutable
class Tombstone {
  const Tombstone({
    required this.identity,
    required this.kind,
    required this.deletedAt,
    required this.deviceId,
    required this.rev,
    this.confirmedBy = const <String>{},
    this.synced = false,
  });

  /// 被删对象的稳定身份（`DataIdentity.value`）。
  final String identity;
  final DataKind kind;

  /// 删除发生时刻（毫秒）。**只用于展示与审计**，冲突判定看 [rev]。
  final int deletedAt;
  final String deviceId;

  /// 逻辑版本：删除时 `max(本地版本, 已知远端版本) + 1`。
  final int rev;

  /// 已确认这次删除的设备集合（含发起设备自己）。
  final Set<String> confirmedBy;

  /// 是否已被某次同步带上远端（仅用于「还没同步过」的提示）。
  final bool synced;

  bool get pendingUpload => !synced;

  Tombstone copyWith({
    int? rev,
    Set<String>? confirmedBy,
    bool? synced,
  }) => Tombstone(
    identity: identity,
    kind: kind,
    deletedAt: deletedAt,
    deviceId: deviceId,
    rev: rev ?? this.rev,
    confirmedBy: confirmedBy ?? this.confirmedBy,
    synced: synced ?? this.synced,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'identity': identity,
    'kind': kind.code,
    'deletedAt': deletedAt,
    'deviceId': deviceId,
    'rev': rev,
    'confirmedBy': confirmedBy.toList(growable: false),
    'synced': synced,
  };

  static Tombstone? fromJson(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    final Object? identity = raw['identity'];
    if (identity is! String || identity.isEmpty) {
      return null;
    }
    final DataKind kind =
        DataKind.byCode(raw['kind'] as String? ?? '') ?? DataKind.favorite;
    final Object? confirmed = raw['confirmedBy'];
    return Tombstone(
      identity: identity,
      kind: kind,
      deletedAt: raw['deletedAt'] is int ? raw['deletedAt'] as int : 0,
      deviceId: raw['deviceId'] as String? ?? '',
      rev: raw['rev'] is int ? raw['rev'] as int : 1,
      confirmedBy: confirmed is List
          ? confirmed.whereType<String>().toSet()
          : const <String>{},
      synced: raw['synced'] == true,
    );
  }

  /// 合并两条墓碑：取更大 `rev`，确认集合取并集。
  ///
  /// 同一对象两边都删过是最常见的情形，必须收敛成一条，而不是产生两条墓碑。
  static Tombstone merge(Tombstone a, Tombstone b) {
    final bool aWins = a.rev >= b.rev;
    final Tombstone base = aWins ? a : b;
    return base.copyWith(
      confirmedBy: <String>{...a.confirmedBy, ...b.confirmedBy},
      synced: a.synced || b.synced,
    );
  }

  /// 墓碑是否压过一条本地数据：删除优先。
  ///
  /// `dataRev > rev` 时说明「删除之后又被改过」——这种情况下**仍然保持删除**
  /// （防复活是硬要求），但会记一条冲突由界面提示用户。
  bool overrides(int dataRev) => rev >= dataRev;
}

/// 墓碑集合的结果：合并后的墓碑 + 需要提示用户的冲突。
@immutable
class TombstoneMerge {
  const TombstoneMerge({required this.tombstones, required this.conflicts});

  final List<Tombstone> tombstones;
  final List<String> conflicts;
}

class TombstoneStore extends Notifier<List<Tombstone>> {
  static const String storeKey = 'tombstones.v1';
  static const String deviceKey = 'sync_device_id.v1';

  SharedPreferences? _prefs;

  @override
  List<Tombstone> build() {
    return const <Tombstone>[];
  }

  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    final String? raw = _prefs!.getString(storeKey);
    if (raw == null || raw.isEmpty) {
      state = const <Tombstone>[];
      return;
    }
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! List) {
        state = const <Tombstone>[];
        return;
      }
      state = decoded
          .map(Tombstone.fromJson)
          .whereType<Tombstone>()
          .toList(growable: false);
    } on FormatException {
      state = const <Tombstone>[];
    }
  }

  Future<void> _persist() async {
    _prefs ??= await SharedPreferences.getInstance();
    await _prefs!.setString(
      storeKey,
      jsonEncode(state.map((Tombstone t) => t.toJson()).toList()),
    );
  }

  /// 本机设备 id：首次生成后固定，作为同步时的参与者标识。
  Future<String> deviceId() async {
    _prefs ??= await SharedPreferences.getInstance();
    final String? existing = _prefs!.getString(deviceKey);
    if (existing != null && existing.isNotEmpty) {
      return existing;
    }
    final String generated =
        'dev-${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}';
    await _prefs!.setString(deviceKey, generated);
    return generated;
  }

  Tombstone? byIdentity(String identity) {
    for (final Tombstone t in state) {
      if (t.identity == identity) {
        return t;
      }
    }
    return null;
  }

  /// 记录一次删除。已经存在墓碑时抬高 `rev`，不产生第二条。
  Future<Tombstone> record({
    required DataIdentity identity,
    required int dataRev,
    String? deviceId,
  }) async {
    final String device = deviceId ?? await this.deviceId();
    final Tombstone? existing = byIdentity(identity.value);
    final int rev = (existing != null ? existing.rev : 0) > dataRev
        ? (existing!.rev + 1)
        : dataRev + 1;
    final Tombstone tombstone = Tombstone(
      identity: identity.value,
      kind: identity.kind,
      deletedAt: DateTime.now().millisecondsSinceEpoch,
      deviceId: device,
      rev: rev,
      confirmedBy: <String>{device},
      synced: false,
    );
    state = <Tombstone>[
      ...state.where((Tombstone t) => t.identity != identity.value),
      tombstone,
    ];
    await _persist();
    return tombstone;
  }

  /// 合并远端墓碑：同一身份收敛成一条（`rev` 取大、确认取并集）。
  Future<TombstoneMerge> mergeRemote(Iterable<Tombstone> remote) async {
    final Map<String, Tombstone> merged = <String, Tombstone>{
      for (final Tombstone t in state) t.identity: t,
    };
    for (final Tombstone incoming in remote) {
      final Tombstone? local = merged[incoming.identity];
      merged[incoming.identity] = local == null
          ? incoming
          : Tombstone.merge(local, incoming);
    }
    state = merged.values.toList(growable: false);
    await _persist();
    return TombstoneMerge(
      tombstones: state,
      conflicts: const <String>[],
    );
  }

  /// 身份迁移时整体替换墓碑集合（旧身份 → 新身份重绑）。
  ///
  /// 只由 `favorite_migration.dart` 调用：迁移必须把墓碑一起搬，
  /// 否则旧身份墓碑对新身份无效，同步时旧数据会把删掉的条目复活。
  Future<void> replaceAll(List<Tombstone> next) async {
    state = List<Tombstone>.unmodifiable(next);
    await _persist();
  }

  /// 标记墓碑已同步（上传成功）。
  Future<void> markSynced(Iterable<String> identities) async {
    final Set<String> ids = identities.toSet();
    state = state
        .map(
          (Tombstone t) =>
              ids.contains(t.identity) ? t.copyWith(synced: true) : t,
        )
        .toList(growable: false);
    await _persist();
  }

  /// 某设备确认了一条删除。
  Future<void> confirm(String identity, String deviceId) async {
    state = state
        .map(
          (Tombstone t) => t.identity == identity
              ? t.copyWith(confirmedBy: <String>{...t.confirmedBy, deviceId})
              : t,
        )
        .toList(growable: false);
    await _persist();
  }

  /// 清理：只有**所有活跃设备都确认过**的墓碑才允许删除。
  ///
  /// 返回被清理的身份列表，便于写审计日志。`activeDevices` 必须来自同步状态，
  /// 不能是「本机自己」。
  Future<List<String>> purgeConfirmed(Set<String> activeDevices) async {
    if (activeDevices.isEmpty) {
      return const <String>[];
    }
    final List<String> removed = <String>[];
    final List<Tombstone> kept = <Tombstone>[];
    for (final Tombstone t in state) {
      final bool covered = activeDevices.every(t.confirmedBy.contains);
      if (covered && activeDevices.length > 1) {
        removed.add(t.identity);
      } else {
        kept.add(t);
      }
    }
    if (removed.isEmpty) {
      return const <String>[];
    }
    state = kept;
    await _persist();
    return removed;
  }

  /// 旧备份导入时用：用墓碑裁掉已删除的条目，避免「导入把数据复活」。
  Future<List<String>> applyToIds(Iterable<String> identities) async {
    final Set<String> deleted = state
        .map((Tombstone t) => t.identity)
        .toSet();
    return identities.where(deleted.contains).toList(growable: false);
  }
}

final NotifierProvider<TombstoneStore, List<Tombstone>> tombstonesProvider =
    NotifierProvider<TombstoneStore, List<Tombstone>>(TombstoneStore.new);
