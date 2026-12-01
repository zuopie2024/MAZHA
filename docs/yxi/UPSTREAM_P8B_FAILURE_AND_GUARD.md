# P8 第二片（更正版）：去掉重复的失败分类层，补齐「直链低速 → 壳内取流」的可落点

## 1. 先承认一个错误

上一版 `feat(p8b)` 里我新建了 `lib/catvod/playback_failure.dart`，定义了自己的
`PlaybackFailureKind` / `PlaybackFailure` / `RecoveryPlan`。**这是重复造层**：

- 仓库里早就有 `lib/catvod/playback_recovery.dart`（390 行），而且**已经接进播放页**
  （`lib/ui/player/player_view.dart:429 _onPlaybackError` 调
  `classifyPlaybackFailure(raw:)` → `RecoveryPlanner().plan(...)`）。
- 既有实现比我的更完整：`unauthorized / forbidden / notFound / gone / network /
  timeout / rangeInvalid / format / decoder / cancelled / unknown` 十一种类型，
  带 `RecoveryBudget`（刷新 2 次、重解析 2 次、换线 2 次、20 秒窗口）与
  「只有换线允许自动执行」的硬约束。
- 我的版本只有 9 种类型、没有预算、没有人工线路固定判定。留着它只会让下一个人
  面对两套同名 `PlaybackFailure`。

**已删除**：`lib/catvod/playback_failure.dart`、`test/p8b_playback_failure_test.dart`
（13 条测试），并把 `playback_guard.dart` 里指向旧文件的注释改成指向
`playback_recovery.dart`。

## 2. 真正缺的那一环：时间域低速采样

`video_player` 不给字节计数，但给 `bufferedPosition`。所以「直链撑不住」在
播放页唯一可观测的形式是：**缓冲前沿每秒只前进 x 秒，而播放每秒要跑
`playbackSpeed` 秒**。

`lib/catvod/playback_guard.dart` 新增：

```dart
PlaybackGuardAction recordBufferedAdvance({
  required Duration buffered,     // 缓冲前沿绝对值
  required Duration elapsed,
  required bool buffering,
  double playbackSpeed = 1,
  required bool isDriveCdn,
  required bool isJarSpider,
  required bool alreadyRetried,
  double lowSpeedRatio = 0.6,     // gain/wall/speed 低于 0.6 判为低速
});
```

语义细节（都进了测试）：

- 首次调用只登记基准，不判定；
- 前沿回退（拖动、换集）**不当作低速**，只重置窗口；
- 前沿完全不动（硬卡住）按增益 0 计，仍走同一套「连续 3 个低速 + 3 个缓冲 + 样本 ≥ 4」；
- 与字节路径共用计数与阈值，但**不混喂**：字节路径喂 `_smoother`，时间域路径不碰它。

## 3. 让「换壳内取流」有真实落点

原来 `MediaPlanBuilder.build` 的 `needsProxy` 只由「有请求头 / HLS / DASH」决定，
网盘 CDN 直链永远直连 —— 判定出「该换壳内 `/chunk`」也没有地方可去。现在：

- `MediaPlanBuilder.build(..., bool forceProxy = false)`：强制代理时 `proxyReason`
  记为 `direct-low-speed`（区别于 `needs-headers` / `hls-rewrite` / `dash-rewrite`）。
- `CatVodRepository.player(..., bool forceProxy = false)` →
  `_finalizePlayback(..., forceProxy:)` / `_directMediaContent(..., forceProxy:)` →
  `MediaPlanBuilder.build(forceProxy:)` 全链路透传。

默认 `false`，所以现有播放行为**零变化**（全量测试数字可证）。

## 4. 验证

- 新增 `test/p8b_buffered_advance_test.dart` **8 passed**（基准登记、0.1 倍速增长触发、
  同步增长不触发、硬卡住触发、回退不误判、三条护栏、`elapsed=0`、`reset` 清基准）。
- `test/p8b_playback_guard_test.dart` **11 passed**（字节路径不变）。
- 签名变更炸出的两处 fake repo 已补参数：`test/pan_provider_test.dart:30/44`、
  `test/provider_retry_policy_test.dart:22`（否则 `_RepoThrows.player` 少命名参数，
  两个文件整体 `loading ... [E]`）。
- 全量 `flutter test --no-pub`：**1221 passed / 18 failed**（18 条与基线完全一致；
  1226 − 13（删掉的重复测试）+ 8（新增）= 1221，数字自洽）。
- `flutter analyze lib --no-pub`：**0 error**。

## 5. 如实标注

- **PASS**：重复层已清除；时间域低速采样与三条护栏有 8 条单测；
  `forceProxy` 全链路可透传且默认关闭（零行为变化）。
- **未接入 / NOT TESTED**：播放页还没有把 `recordBufferedAdvance` 接上采样回调，
  也没有把 `switchToChunk` 映射到一次 `forceProxy: true` 的重取。原因是
  `PlayerQuery` 是 record 类型（`typedef PlayerQuery = ({String siteKey, String flag, String id})`），
  要带 `forceProxy` 必须改这个类型的所有构造与 `ref.invalidate` 点，属于一次独立的
  小步改动。真机「网盘直链持续低速 → 换 `/chunk`」仍未发生。
- 本轮**不构建 APK**：改动是纯判定/管道层且默认关闭，构建不产生可验证差异。
