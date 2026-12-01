import 'package:flutter_test/flutter_test.dart';

import 'package:m3_catvod/diag/frame_stats.dart';

/// P11：滚动流畅度的**可复核**口径。
///
/// `dumpsys gfxinfo` 在这个 Flutter/Impeller 组合下读到 `Total frames rendered: 0`
/// （Skia 统计不覆盖 Impeller 的 Vulkan 呈现），所以改用 Flutter 自己的
/// `SchedulerBinding.addTimingsCallback` 采集，并把「怎么算 p90 / 怎么算卡顿」
/// 抽成纯函数，用构造数据钉住语义。
void main() {
  test('空输入返回零值，不死于除零', () {
    final FrameSummary s = summarizeFrames(const <int>[]);
    expect(s.frames, 0);
    expect(s.jankyPercent, 0);
    expect(s.p50Ms, 0);
  });

  test('分位数取排序后的最近秩', () {
    // 1..100 毫秒，一分钟内线性递增。
    final List<int> micros = <int>[for (int i = 1; i <= 100; i++) i * 1000];
    final FrameSummary s = summarizeFrames(micros);
    expect(s.frames, 100);
    expect(s.p50Ms, 51); // index round(99*0.5)=50 → 第 51 个
    expect(s.p90Ms, 90);
    expect(s.p99Ms, 99); // index round(99*0.99)=98 → 第 99 个
    expect(s.worstMs, 100);
  });

  test('超过两帧预算（33.4ms）才算卡顿帧', () {
    final FrameSummary s = summarizeFrames(<int>[
      8000,
      16000,
      33000, // 未超过 33334us
      34000, // 超过
      120000,
    ]);
    expect(s.frames, 5);
    expect(s.janky, 2);
    expect(s.jankyPercent, 40);
    expect(s.worstMs, 120);
  });

  test('预算可覆盖到 120Hz 场景', () {
    // 120Hz 下单帧 8.3ms，两帧 16.7ms。
    final FrameSummary s = summarizeFrames(<int>[
      7000,
      8000,
      20000,
      25000,
    ], budgetMicros: 8333);
    expect(s.janky, 2);
  });

  test('单帧输入也能给出摘要', () {
    final FrameSummary s = summarizeFrames(<int>[12345]);
    expect(s.frames, 1);
    expect(s.p50, 12345);
    expect(s.worst, 12345);
    expect(s.janky, 0);
  });

  test('toString 形如真机日志里的一行', () {
    final FrameSummary s = summarizeFrames(<int>[4000, 6000, 20000]);
    expect(
      s.toString(),
      'frames=3 p50=6.0ms p90=20.0ms p99=20.0ms worst=20.0ms janky=0(0.0%)',
    );
  });
}
