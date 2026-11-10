/// 健康度持久化（SOURCE-P2-06-2.2）。
///
/// 目标：应用重启后**自动健康度不归零**，而人工隔离永远是人工的事——
/// 两类数据在存储结构、生命周期和恢复规则上完全分开：
///
/// - `auto`：搜索/详情的成功与失败计数、能力标记、`unhealthy` 起始时间、播放等级等。
///   它绑定在**配置指纹**上：指纹变了（`ext`/`type`/`api` 改了、启用集合变了）
///   就不再套用，恢复时整段丢弃；
/// - `manual`：人工隔离（原因、时间、来源）。它**不绑指纹**，配置变化、自动恢复、
///   记录清零都不得解除它。
///
/// 存储格式（单键、单次原子写，避免"写了一半"的半截状态）：
///
/// ```json
/// {
///   "v": 1,
///   "fingerprint": "fp2:…",
///   "savedAt": 1762…,
///   "manual": {"玩偶": {"r": "人工观察", "at": 1762…, "src": "operator"}},
///   "auto": {"视界": {"st": "verified", "sv": true, "dv": true, …}}
/// }
/// ```
///
/// 三条硬约束：
/// 1. **不写敏感信息**：只存状态、计数、时间戳、关键词（关键词是用户在搜索框里
///    输入过的片名，不含 Token/COOKIE/完整 ext）；
/// 2. **读失败就安全降级**：JSON 损坏、版本不认识、字段类型不对，一律当作"没有记录"，
///    绝不让进程崩；
/// 3. **写失败不影响内存状态**：落盘失败只打日志，内存里的 unhealthy 不会被"恢复成好"。
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 当前数据版本。升级数据结构时 +1，并在 [SourceHealthStore.restoreFromJson]
/// 里增加对应的迁移/丢弃分支——**旧版本不猜测、不混用**。
const int kHealthSchemaVersion = 1;

/// SharedPreferences 的存储键。
const String kHealthStorageKey = 'agg_source_health_v1';

/// 自动健康记录的保留期：超过这个时间没更新的记录会被清理。
const Duration kHealthRecordTtl = Duration(days: 30);

/// 自动健康记录的条数上限（防止无界增长）。
const int kHealthRecordLimit = 64;

/// 写入节流：连续记录时只落盘一次（避免每个搜索源都触发一次磁盘写）。
const Duration kHealthSaveDebounce = Duration(milliseconds: 400);

/// 持久化抽象：测试用内存实现，生产用 SharedPreferences。
///
/// 只暴露"读一段字符串 / 写一段字符串"，具体格式由 Store 决定，
/// 这样换存储（文件、数据库）不需要动状态机。
abstract class HealthPersistence {
  Future<String?> load();

  Future<void> save(String payload);

  Future<void> clear();
}

/// 生产实现：SharedPreferences 单键。
class SharedPrefsHealthPersistence implements HealthPersistence {
  SharedPrefsHealthPersistence({SharedPreferences? prefs}) : _injected = prefs;

  final SharedPreferences? _injected;

  Future<SharedPreferences> get _prefs async =>
      _injected ?? await SharedPreferences.getInstance();

  @override
  Future<String?> load() async {
    try {
      return (await _prefs).getString(kHealthStorageKey);
    } catch (error) {
      debugPrint('AGG health persist load failed: ${error.runtimeType}');
      return null;
    }
  }

  @override
  Future<void> save(String payload) async {
    final prefs = await _prefs;
    final ok = await prefs.setString(kHealthStorageKey, payload);
    if (!ok) {
      debugPrint('AGG health persist save rejected (bytes=${payload.length})');
    }
  }

  @override
  Future<void> clear() async {
    await (await _prefs).remove(kHealthStorageKey);
  }
}

/// 测试实现：可控的"磁盘"。
///
/// - [failOnSave] 模拟写盘失败；
/// - [corruptPayload] 模拟"写了一半"或外部损坏；
/// - [saveCount] 用来断言节流确实生效。
class MemoryHealthPersistence implements HealthPersistence {
  MemoryHealthPersistence({this.payload});

  String? payload;
  bool failOnSave = false;
  int saveCount = 0;

  /// 让下一次 `load()` 抛异常，模拟存储不可用。
  bool failOnLoad = false;

  @override
  Future<String?> load() async {
    if (failOnLoad) {
      throw StateError('storage unavailable');
    }
    return payload;
  }

  @override
  Future<void> save(String value) async {
    saveCount += 1;
    if (failOnSave) {
      throw StateError('disk full');
    }
    payload = value;
  }

  @override
  Future<void> clear() async {
    payload = null;
  }

  /// 把内容改成损坏的 JSON（模拟部分写入）。
  void corrupt() {
    final current = payload;
    payload = current == null || current.length < 8
        ? '{"v":1,"auto":'
        : current.substring(0, current.length ~/ 2);
  }
}
