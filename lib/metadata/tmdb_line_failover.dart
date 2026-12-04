/// TMDB API 线路的自动切换与恢复（P6「不依赖 VPN 的备用线路」）。
///
/// 背景：现在「连接方式」是三档持久选择（直连 / 内置反代 / 自定义），
/// 用户选完就只能**手工**换线。上游 `jo32/tvbox-silicon` 的做法是客户端只认自家
/// Worker 域名（不暴露换线问题），MAZHA 没有那台 Worker，所以需要自己补一层：
/// 主线路连续失败到阈值 → 冷却一段时间 → 期间把请求打到下一条候选线路；
/// 主线路冷却结束后自动回到它（恢复），不用用户再去设置页点一次。
///
/// 这一层是**纯状态机**：不碰网络、不碰 Dio、不读时钟以外的东西，
/// 便于单测；真正的重试用 [TmdbClient] 的拦截器执行。
library;

import 'dart:math' as math;

/// 单条线路的健康记录。
class _LineState {
  int failures = 0;
  DateTime? coolingUntil;

  void reset() {
    failures = 0;
    coolingUntil = null;
  }
}

/// 线路轮换器：按顺序给出一条「当前可用」的线路，并在失败/成功时记账。
class TmdbLineFailover {
  TmdbLineFailover({
    required List<String> lines,
    this.threshold = 2,
    this.cooldown = const Duration(minutes: 5),
    DateTime Function()? clock,
  })  : lines = _dedupe(lines),
        _clock = clock ?? DateTime.now,
        _states = <String, _LineState>{
          for (final String line in _dedupe(lines)) line: _LineState(),
        };

  /// 候选线路，按优先级从高到低（第 0 条是主线路）。
  final List<String> lines;

  /// 连续失败多少次判定这条线路「暂时不可用」。
  final int threshold;

  /// 判定不可用后的冷却时长；冷却结束自动重新参与轮换（即恢复）。
  final Duration cooldown;

  final DateTime Function() _clock;
  final Map<String, _LineState> _states;

  static List<String> _dedupe(List<String> input) {
    final List<String> out = <String>[];
    for (final String line in input) {
      final String value = line.trim();
      if (value.isEmpty) continue;
      if (out.contains(value)) continue;
      out.add(value);
    }
    return out;
  }

  bool get isEmpty => lines.isEmpty;

  /// 当前应当使用的线路：第一条不在冷却期的；全在冷却期时回到主线路
  /// （宁可继续试主线路，也不要在冷却期里彻底不出网）。
  String get current {
    for (final String line in lines) {
      if (!isCoolingDown(line)) return line;
    }
    return lines.isEmpty ? '' : lines.first;
  }

  /// 是否处于冷却期。冷却到期即视为恢复，顺手清掉失败计数。
  bool isCoolingDown(String line) {
    final _LineState? state = _states[line];
    if (state == null) return false;
    final DateTime? until = state.coolingUntil;
    if (until == null) return false;
    if (!_clock().isBefore(until)) {
      state.reset();
      return false;
    }
    return true;
  }

  int failuresOf(String line) => _states[line]?.failures ?? 0;

  /// 记一次失败；达到阈值就进冷却，并返回「本次是否因此切到别的线路」。
  bool reportFailure(String line, {Duration? penalty}) {
    final _LineState? state = _states[line];
    if (state == null) return false;
    final String before = current;
    if (isCoolingDown(line)) {
      // 已经在冷却里了：只累计计数，不延长冷却（避免一次网络抖动被无限放大）。
      state.failures += 1;
      return current != before;
    }
    state.failures += 1;
    if (state.failures >= math.max(1, threshold)) {
      state.coolingUntil = _clock().add(penalty ?? cooldown);
    }
    return current != before;
  }

  /// 记一次成功：清空该线路的失败计数与冷却。
  void reportSuccess(String line) {
    _states[line]?.reset();
  }

  /// 把某条线路立刻标记为不可用（例如探测阶段已知它连不上）。
  void markDown(String line, {Duration? penalty}) {
    final _LineState? state = _states[line];
    if (state == null) return;
    state.failures = math.max(state.failures, math.max(1, threshold));
    state.coolingUntil = _clock().add(penalty ?? cooldown);
  }

  /// 主线路恢复后，下一次 [current] 会自然回到它；这里只做一次显式唤醒。
  void revive(String line) {
    _states[line]?.reset();
  }

  /// 除 [exclude] 之外、当前可用（不在冷却期）的线路，按优先级排序。
  List<String> usableExcept(String exclude) {
    return <String>[
      for (final String line in lines)
        if (line != exclude && !isCoolingDown(line)) line,
    ];
  }
}
