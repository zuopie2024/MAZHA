import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 一次同步里见过的设备。
///
/// 墓碑清理（`purgeConfirmed`）要求「所有参与设备都已确认」，因此必须有一个
/// **真实的设备清单来源** —— 以前 `activeDevices` 只能由调用方凭空构造，
/// 生产代码里没人敢调用，于是清理永远不会发生。这里把「见过哪些设备」持久化。
@immutable
class SyncDevice {
  const SyncDevice({
    required this.id,
    required this.label,
    required this.firstSeen,
    required this.lastSeen,
    this.retired = false,
  });

  final String id;
  final String label;
  final int firstSeen;
  final int lastSeen;

  /// 设备退役（换机/明确移除）：不再参与墓碑清理的等待集合。
  final bool retired;

  SyncDevice copyWith({String? label, int? lastSeen, bool? retired}) =>
      SyncDevice(
        id: id,
        label: label ?? this.label,
        firstSeen: firstSeen,
        lastSeen: lastSeen ?? this.lastSeen,
        retired: retired ?? this.retired,
      );

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'label': label,
    'firstSeen': firstSeen,
    'lastSeen': lastSeen,
    if (retired) 'retired': true,
  };

  static SyncDevice? fromJson(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    final Object? id = raw['id'];
    if (id is! String || id.isEmpty) {
      return null;
    }
    return SyncDevice(
      id: id,
      label: raw['label'] as String? ?? '',
      firstSeen: (raw['firstSeen'] as num?)?.toInt() ?? 0,
      lastSeen: (raw['lastSeen'] as num?)?.toInt() ?? 0,
      retired: raw['retired'] == true,
    );
  }
}

class DeviceRegistry extends Notifier<List<SyncDevice>> {
  static const String storeKey = 'sync_devices.v1';

  SharedPreferences? _prefs;

  @override
  List<SyncDevice> build() => const <SyncDevice>[];

  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    final String? raw = _prefs?.getString(storeKey);
    if (raw == null || raw.isEmpty) {
      return;
    }
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! List) {
        return;
      }
      state = <SyncDevice>[
        for (final Object? item in decoded)
          if (SyncDevice.fromJson(item) case final SyncDevice d) d,
      ];
    } on Object {
      // 存储脏数据不影响同步主流程：当作没有设备记录。
    }
  }

  Future<void> _persist() async {
    await _prefs?.setString(
      storeKey,
      jsonEncode(<Object?>[for (final SyncDevice d in state) d.toJson()]),
    );
  }

  /// 记录/刷新一台设备（同一 id 不重复插入）。
  Future<void> remember(
    String id, {
    String label = '',
    int? nowMs,
  }) async {
    final String device = id.trim();
    if (device.isEmpty) {
      return;
    }
    final int now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    final int index = state.indexWhere((SyncDevice d) => d.id == device);
    if (index < 0) {
      state = <SyncDevice>[
        ...state,
        SyncDevice(
          id: device,
          label: label,
          firstSeen: now,
          lastSeen: now,
        ),
      ];
    } else {
      final SyncDevice old = state[index];
      state = <SyncDevice>[
        for (int i = 0; i < state.length; i++)
          if (i == index)
            old.copyWith(
              label: label.isEmpty ? old.label : label,
              lastSeen: now,
            )
          else
            state[i],
      ];
    }
    await _persist();
  }

  /// 设备退役：不再等它确认墓碑。
  Future<void> retire(String id) async {
    state = <SyncDevice>[
      for (final SyncDevice d in state)
        if (d.id == id) d.copyWith(retired: true) else d,
    ];
    await _persist();
  }

  /// 参与墓碑清理的设备 id（不含退役设备）。
  Set<String> activeIds() => <String>{
    for (final SyncDevice d in state)
      if (!d.retired) d.id,
  };
}

final NotifierProvider<DeviceRegistry, List<SyncDevice>> deviceRegistryProvider =
    NotifierProvider<DeviceRegistry, List<SyncDevice>>(DeviceRegistry.new);
