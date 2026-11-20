import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:m3_catvod/data/rand_id.dart';

/// 本安装实例的设备身份。
///
/// 为什么单独成文件（D 阶段 P0）：
/// - 之前的 `deviceId` 只有 `TombstoneStore.deviceId()` 一处懒生成，且用的是
///   `dev-<毫秒36进制>`；结果是**没删过东西的设备导出备份时 `deviceId` 为空**，
///   同步侧无法区分对端；
/// - 身份还散落在三处消费：备份包 `deviceId`、`sync_devices.v1` 设备清单、
///   墓碑 `confirmedBy`。三处必须是**同一个值**，所以收束到这里一个来源。
///
/// 取值规则（按优先级）：
/// 1. `device.id.v1` 已存在 → 用它；
/// 2. 只有旧的 `sync_device_id.v1`（历史版本写的）→ 沿用旧值并补写新键，
///    这样已入库的墓碑 `confirmedBy` 不会因为换键而失配；
/// 3. 都没有 → 生成 `dev-<uuid v4>` 并写入（首次启动就写，不等同步/收藏/墓碑）。
///
/// 明确不做的事：
/// - 不用账号 id、订阅 id、`android_id`/序列号等硬件标识冒充设备身份
///   （既不稳定也会把两台机器混成一台）；
/// - 卸载重装 = 新安装实例 = **新身份**，旧身份不自动恢复；旧备份里的
///   `deviceId` 只作为「对端标识」被记录，不会覆盖本机身份。
abstract final class DeviceIdentity {
  /// 主键：本次安装实例的身份。
  static const String key = 'device.id.v1';

  /// 历史键：D 阶段早期版本写在这里。
  static const String legacyKey = 'sync_device_id.v1';

  /// 读取已存在的身份（含旧键），不做生成。
  static String? peek(SharedPreferences prefs) {
    final String? primary = prefs.getString(key);
    if (primary != null && primary.isNotEmpty) {
      return primary;
    }
    final String? legacy = prefs.getString(legacyKey);
    if (legacy != null && legacy.isNotEmpty) {
      return legacy;
    }
    return null;
  }

  /// 取本机身份；不存在则生成并持久化（幂等）。
  static Future<String> ensure(SharedPreferences prefs) async {
    final String? existing = peek(prefs);
    if (existing != null) {
      // 历史值：顺手补写主键，后续只读一处。
      if (prefs.getString(key) != existing) {
        await prefs.setString(key, existing);
      }
      return existing;
    }
    final String generated = newDeviceId();
    await prefs.setString(key, generated);
    return generated;
  }

  /// 生成一个新的设备身份文本。仅测试与「首次安装」路径用。
  @visibleForTesting
  static String newDeviceId() => 'dev-${uuidV4()}';
}

/// 当前设备身份（空串 = 还没初始化）。
class DeviceIdStore extends Notifier<String> {
  @override
  String build() => '';

  /// 初始化：首次启动即调用，保证备份导出、设备清单、墓碑都拿到同一个值。
  Future<String> ensure() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final String id = await DeviceIdentity.ensure(prefs);
    if (state != id) {
      state = id;
    }
    return id;
  }

  /// 已初始化的值（未初始化返回空串）。
  String get current => state;
}

final NotifierProvider<DeviceIdStore, String> deviceIdProvider =
    NotifierProvider<DeviceIdStore, String>(DeviceIdStore.new);
