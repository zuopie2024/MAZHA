# P8 第二片：播放失败分类 + 播放期采样会话（判定层闭合）

第一片交付了「低速才换核内取流」的静态策略（`drive_slow_switch.dart`、`auto_line_switch.dart`），本片把**失败**与**采样**两块补齐，使「下一步接进播放页」只剩接线动作。

## 1. `lib/catvod/playback_failure.dart`

上游没有单独的失败分类文件，这套分支散在 MisaTV `lib/ui/player/*.dart` 与 `lib/services/player/external_players.dart` 的降级路径里。抽出后播放页只上报 `onFailure(Object)`，不判断。

```dart
enum PlaybackFailureKind { network, timeout, dns, forbidden, notFound, codec, unsupported, driveRate, unknown }
enum PlaybackRecovery { retrySame, switchLine, switchToChunk, switchKernel, giveUp }
```

| 失败 | 恢复动作 | 理由 |
| --- | --- | --- |
| network / timeout | `retrySame` | 抖动与超时换线反而更糟，原地重试一次 |
| dns / forbidden / notFound | `switchLine` | 源侧问题（域名不可达、403 防盗链、文件没了），换线最有效 |
| codec / unsupported | `switchKernel` | 当前内核解不了，MPV 往往可以 |
| driveRate | `switchToChunk` | 网盘直链低速，换壳内 `/chunk` |

**判定顺序是刻意的**：先 HTTP 语义（401/403/`防盗链`、404/410）→ 系统级（DNS、超时、socket）→ 解码/容器关键词。否则 `SocketException: Connection reset ... 403 Forbidden` 会先命中 `socketexception` 而被判成网络错误，于是反复原地重试一个已被拒绝的地址。

`PlaybackFailure.recoveryAfterRepeated(int repeats)`：同类失败**第 2 次起**把 `retrySame` 升级为 `switchLine`，其它动作不变（不把「换内核」重复成别的动作）。

## 2. `lib/catvod/playback_guard.dart`

把「采样 → 平滑 → 是否换路」封成会话对象，播放页只要在已有的进度回调里喂增量：

```dart
guard.recordSample(
  bytes: bytesSinceLast, elapsed: sinceLast, buffering: isBuffering,
  isDriveCdn: ..., isJarSpider: ..., alreadyRetried: ...,
);
// → PlaybackGuardAction.none | switchToChunk
```

- 窗口未满 `sampleInterval`（2s）只累计，不计样本；
- `elapsed <= 0` 直接忽略（避免除零）；
- 中途恢复高速会把「连续低速/连续缓冲」计数清零，但**样本总数是累计量** —— 因此打断后重新累计到 3 个低速样本即可触发（与上游策略语义一致，这里已写成测试断言）；
- `reset()` 清空全部计数与平滑器，切线路/切集时调用，避免上一路的低速样本污染下一路；
- `PlaybackGuardSnapshot.of(guard)` 给日志/诊断页用。

## 3. 验证

- `test/p8b_playback_failure_test.dart` **13 passed**：HTTP 语义优先（含 `SocketException ... 403` 的陷阱用例）、DNS/超时/网络、codec/unsupported/unknown、九种映射、detail 透传、重复失败升级、`switchKernel` 不因重复变形。
- `test/p8b_playback_guard_test.dart` **11 passed**：窗口未满、高码率不换、低速+缓冲第 4 样本触发、低速不缓冲不换、非网盘/非 jar/已重试三条护栏、中途高速打断计数、reset、EWMA 平滑、`elapsed=0`。
- 合计 **24 passed**；全量 `flutter test --no-pub` **1226 passed / 18 failed**（18 条为仓库既存失败）；`flutter analyze lib --no-pub` **0 error**。

## 4. 产物

- 提交：`feat(p8b): playback failure classification + sampling guard session`
- APK：本轮**仍不构建** —— 两个文件都是纯 Dart 判定，播放页尚未调用，构建不产生任何可验证的 UI/行为差异。

## 5. 如实标注

- **PASS**：分类与恢复动作、采样与换路判定全部有单测锁定，边界（除零、打断、护栏）都覆盖。
- **未接入 / NOT TESTED**：判定层还没有被播放页调用 —— `lib/ui/player/**` 是受保护目录，接线必须一次做对并真机验证两条路径：
  1. 网盘直链低速 → 换壳内 `/chunk`；
  2. 播放失败（403/404/解码）→ 换线或换内核。
  这两条**尚未在真机发生**，本轮不声称已生效。
