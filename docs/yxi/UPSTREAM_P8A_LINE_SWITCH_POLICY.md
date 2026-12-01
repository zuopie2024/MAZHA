# P8 第一片：自动换线与低速换路的判定层（纯 Dart，可单测）

## 1. 为什么先做这一层

P8 的完整目标是「双播放内核（ExoPlayer/Media3 + MPV）+ 字幕/音轨/音效/失败分类/线路恢复」。其中**播放引擎切换**必须动 `lib/ui/player/**`，那是最需要真机逐帧验证的部分，先做会把风险全压在一处。

上游把这类判断都写成了**纯函数/纯策略类**，与播放器解耦：

- `MisaTV/lib/services/player/auto_line_switch.dart`（72 行）：集名归一、目标集在新线路里的定位、候选线路顺序、片名归一
- `MisaTV/lib/services/player/drive_slow_switch.dart`（41 行）：网盘直链持续低速 → 换壳内 `/chunk` 取流
- `MisaTV/lib/services/player/network_speed_smoother.dart`（EWMA 平滑）

许可：三者都在 GPL-3.0 仓库内，与本项目同协议 → 逐条移植，文件头标注来源。

## 2. 落地

### `lib/catvod/auto_line_switch.dart`

| 函数 | 作用 | 与上游的差异 |
| --- | --- | --- |
| `episodeSignature(String)` | `第16集` / `S01E16` / `【16】` / 日期型综艺 都归一到同一签名 | 无 |
| `episodeSignatureViaNormalizer(String)` | 先走 P5a 的 `normalizeEpisodeInfo`，解析不出集号再退回文本归一 | **新增**（把 P5a 的归一化接到换线上） |
| `matchEpisodeIndex(List<String> names, String target, int fallback)` | 目标集在新线路的下标；目标是明确集号但对方没有 → `-1` | 入参从 `List<Episode>` 改成 `List<String>`，避免播放层模型反向耦合 |
| `nextLineCandidates(List<String> flags, String current)` | 当前线路之后循环一圈，不回头、不含自己 | 无 |
| `titleSignature(String)` | 去尾部 `(2024)`/`【2024】` 与标点，**保留季节后缀** | 无 |

硬规则：**目标是明确的第 N 集、对方没有这一集时返回 `-1`，绝不回落成第 1 集**（这是把「第 16 集播成第 1 集」这类事故挡住的地方）。

### `lib/catvod/drive_slow_switch.dart`

- `DriveSlowSwitchPolicy`：`warmup=8s`、`sampleInterval=2s`、`minSamples=4`、`minStallSamples=3`、`minLowSpeedSamples=3`、`lowSpeedBytesPerSecond=2.5 MB/s`；`shouldSwitch(...)` 要求**网盘直链 + jar 蜘蛛 + 未重试过**，否则一律 false。
- `NetworkSpeedSmoother`：EWMA（默认 alpha 0.3）+ 峰值保持，`peakBelowLowSpeed` 用来区分「一直慢」与「偶发卡顿」，非法值按 0。

## 3. 测试

`test/p8_line_switch_policy_test.dart` **22 passed**：

- 签名 4 条（三种写法归一、日期型综艺不误判、空串、归一化兼容层）
- 定位 5 条（按集名命中、目标集缺失 → -1、非明确集号才允许同下标兜底、空列表、fallback 越界）
- 候选线路 3 条（循环不回头、单线路无候选、当前不在列表则全量）
- 片名 2 条（去年份、保季节）
- 低速策略 4 条（该换就换、已重试不再换、非网盘/非 jar 不换、样本不足不判定）
- 平滑器 4 条（首样本、抖动不平滑掉均值、全程低速、非法值与 reset）

全量：`flutter test --no-pub` **1202 passed / 18 failed**（18 条为仓库既存失败）；`flutter analyze lib --no-pub` **0 error**。

## 4. 产物

- 提交：见 git log（`feat(p8a): port auto line switch + drive slow switch policies`）
- APK：本轮**不构建**（纯 Dart 判定层，未接入播放页，无 UI 变化，构建不产生可验证差异）

## 5. 如实标注

- **PASS**：判定逻辑移植完整、行为由 22 条单测锁定。
- **NOT TESTED / 未接入**：这些判定**还没有接进播放页**（`lib/ui/player/**` 是受保护目录，改动需要真机逐帧验证），所以「真机上卡顿自动换路」目前不会发生 —— 下一片才做采样接线与真机验证。
- 上游 `skip_segments.dart`（片头片尾跳过）、`sleep_timer.dart` 本轮未移植。
