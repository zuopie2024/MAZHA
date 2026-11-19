// C4：线路择优的**纯逻辑层**。
//
// 现状（阶段 C 开工核对）：MAZHA 的线路列表来自站源 `vod_play_url` 的 `$$$`
// 分段，播放页只提供「用户手点」这一种选择方式；没有任何评估、没有失败记忆，
// 站源返回的顺序就是事实上的优先级。
//
// 这一层补的是「可解释的候选排序」，不替代用户选择：
// 1. 用户手动选过线路后，自动恢复不得覆盖它（`manualPinned`）。
// 2. 同一条线路连续失败到上限后不再自动回到它，避免同一条坏线路无限重试。
// 3. 排序依据必须能讲出来（`reason`），不能只给一个分数。
// 4. 没有实测数据的维度不给假分数：未知就是「未知」，权重按缺省处理。

/// 一条候选线路的已知事实。全部字段都是「能观测到的」，没有猜测字段。
class LineCandidate {
  const LineCandidate({
    required this.flag,
    required this.name,
    this.episodeCount = 0,
    this.hasMediaHint = false,
    this.requiresHeaders = false,
    this.supportsRange,
    this.latencyMs,
    this.failureCount = 0,
    this.lastFailure,
    this.lastSuccessAt,
  });

  /// 站源里的线路标识（`vod_play_from` 的一段，或页码分组名）。
  final String flag;
  final String name;
  final int episodeCount;

  /// 该线路的选集地址看起来是媒体直链/播放页（有 `http`）。
  final bool hasMediaHint;

  /// 该线路需要额外请求头才能播（防盗链）。
  final bool requiresHeaders;

  /// null = 尚未探测过，不能当成「不支持」。
  final bool? supportsRange;

  final int? latencyMs;

  /// 本轮会话内失败次数。
  final int failureCount;
  final String? lastFailure;
  final DateTime? lastSuccessAt;

  LineCandidate copyWith({
    int? failureCount,
    String? lastFailure,
    DateTime? lastSuccessAt,
    bool? supportsRange,
    int? latencyMs,
  }) =>
      LineCandidate(
        flag: flag,
        name: name,
        episodeCount: episodeCount,
        hasMediaHint: hasMediaHint,
        requiresHeaders: requiresHeaders,
        supportsRange: supportsRange ?? this.supportsRange,
        latencyMs: latencyMs ?? this.latencyMs,
        failureCount: failureCount ?? this.failureCount,
        lastFailure: lastFailure ?? this.lastFailure,
        lastSuccessAt: lastSuccessAt ?? this.lastSuccessAt,
      );
}

/// 排序结果：候选 + 分数 + 人话理由。
class RankedLine {
  const RankedLine({
    required this.candidate,
    required this.score,
    required this.reasons,
  });

  final LineCandidate candidate;
  final int score;
  final List<String> reasons;

  String get flag => candidate.flag;
  String get explain => '$flag($score): ${reasons.join('；')}';
}

/// 线路评估器。
///
/// 分数区间大致 -100..100，只用于相对排序；每个加减分都写进 `reasons`。
class LineRanker {
  const LineRanker({
    this.maxLineFailures = 2,
    this.staleSuccessWindow = const Duration(minutes: 30),
  });

  /// 同一条线路失败到这个次数，自动恢复时就不再选它。
  final int maxLineFailures;

  /// 超过这个时间的「曾经成功」不再加分。
  final Duration staleSuccessWindow;

  /// 该线路是否还允许被**自动**选中（用户手动点不受限）。
  bool autoSelectable(LineCandidate c) => c.failureCount < maxLineFailures;

  /// 排序。`manualFlag` 非空时把它顶到第一位（用户的选择优先）。
  List<RankedLine> rank(
    List<LineCandidate> candidates, {
    String? manualFlag,
    DateTime? now,
  }) {
    final DateTime clock = now ?? DateTime.now();
    final List<RankedLine> ranked = <RankedLine>[];
    for (final LineCandidate c in candidates) {
      final List<String> reasons = <String>[];
      int score = 0;

      if (c.episodeCount > 0) {
        score += 10;
        reasons.add('有 ${c.episodeCount} 集');
      } else {
        score -= 20;
        reasons.add('选集为空');
      }

      if (c.hasMediaHint) {
        score += 15;
        reasons.add('选集地址是媒体地址');
      } else {
        score -= 10;
        reasons.add('选集地址不是媒体地址（可能要走解析）');
      }

      if (c.supportsRange == true) {
        score += 20;
        reasons.add('支持 Range');
      } else if (c.supportsRange == false) {
        score -= 5;
        reasons.add('不支持 Range（拖动会退化成整段重下）');
      } else {
        reasons.add('Range 未探测');
      }

      if (c.requiresHeaders) {
        score -= 10;
        reasons.add('需要防盗链请求头（依赖代理）');
      }

      final int? latency = c.latencyMs;
      if (latency != null) {
        if (latency <= 300) {
          score += 20;
          reasons.add('连接 ${latency}ms');
        } else if (latency <= 1200) {
          score += 8;
          reasons.add('连接 ${latency}ms');
        } else {
          score -= 15;
          reasons.add('连接偏慢 ${latency}ms');
        }
      }

      if (c.failureCount > 0) {
        score -= 30 * c.failureCount;
        reasons.add('已失败 ${c.failureCount} 次'
            '${c.lastFailure == null ? '' : '（${c.lastFailure}）'}');
      }

      final DateTime? ok = c.lastSuccessAt;
      if (ok != null) {
        final Duration age = clock.difference(ok);
        if (age <= staleSuccessWindow) {
          score += 25;
          reasons.add('最近成功过');
        } else {
          reasons.add('上次成功已过去 ${age.inMinutes} 分钟');
        }
      }

      if (manualFlag != null && c.flag == manualFlag) {
        score += 1000;
        reasons.add('用户手动选择');
      }

      ranked.add(
        RankedLine(candidate: c, score: score, reasons: reasons),
      );
    }
    ranked.sort((RankedLine a, RankedLine b) {
      final int byScore = b.score.compareTo(a.score);
      if (byScore != 0) {
        return byScore;
      }
      // 同分保持站源原始顺序：不引入无依据的抖动。
      return candidates.indexOf(a.candidate) - candidates.indexOf(b.candidate);
    });
    return ranked;
  }

  /// 自动恢复要换到哪一条：跳过当前线路与已到失败上限的线路。
  RankedLine? pickNext(
    List<LineCandidate> candidates, {
    required String currentFlag,
    String? manualFlag,
    DateTime? now,
  }) {
    for (final RankedLine line in rank(candidates, manualFlag: manualFlag, now: now)) {
      if (line.flag == currentFlag) {
        continue;
      }
      if (!autoSelectable(line.candidate)) {
        continue;
      }
      if (manualFlag != null && line.flag != manualFlag) {
        continue;
      }
      return line;
    }
    return null;
  }
}
