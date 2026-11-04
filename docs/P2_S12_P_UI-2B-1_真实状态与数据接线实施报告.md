# P2 · S12-P · UI-2B-1 实施报告：真实播放状态与数据接线

> 基线提交：`b97b2e9`（UI-2B 只读审计）
> 生产代码基线：`b3918a5`（UI-2A 结构拆分）
> 设计基准：UI-1 Cinema × Expressive 定稿（本阶段**未**实施其布局）
> 目标设备：Samsung SM-W9025（W25 / Galaxy Z Fold6 中国版），Android 15（sdk 35），arm64-v8a，1856×2160 @420dpi
> 本阶段只做「真实状态 + 数据接线」，不做 UI-2C 视觉替换，未进入 UI-2B-2。

---

## 0. 结论摘要

| # | 任务项 | 判定 | 关键证据 |
|---|---|---|---|
| 1 | `episodeId` 参数断链 | **PASS** | 选集面板第 01 集高亮（旧版永不命中）；点第 02 集后标题变「第02集」 |
| 2 | 进度条边界 | **PASS（代码+静态度量）/ 部分未测** | `hasDuration` 守零时长；`secondaryTrackValue` 仅在 `buffer > value` 时下发；见 §6 未测项 |
| 3 | 倍速真实生效 | **PASS** | `PLAYER speed want=1.5 got=1.5 ok=true` + 底栏显示 `1.5x` |
| 4 | `PlayerPhase` 接线 | **PASS** | `initializing → paused → playing → buffering → paused` 真机日志 + 缓冲角标 |
| 5 | 错误状态接线 | **PASS** | `PlayerErrorView` 显示真实 `Video player had error vx: Source error`；provider 错误页未回归 |
| 6 | 历史保存节流 | **PASS** | 5s 时间戳节流日志；向后 seek 后仍落盘（5520018 → 5386913）；历史页显示 1:29:48/96% |
| 7 | 重复播放按钮 | **PASS** | 底栏只剩一个播放/暂停入口，其余控件位置不变 |

另有一项**新发现**：多播放路由堆叠时，退出后仍能看到 `PLAYER save` 周期性打印（§7 未解决问题 U1）。本阶段不擅自改动导航结构，按「登记 + 待后续阶段」处理。

---

## 1. 基线与提交

- `git log -3`：`b97b2e9`(docs ui-2b) ← `b3918a5`(refactor ui-2a) ← `9efd2f1`(docs ui-2a)
- 开工前 `git status --porcelain` 为空。
- 本阶段改动全部落在 `lib/ui/player/` 下，**没有**触碰：
  - `player_view.dart` 之外的 UI 页面、主题系统、路由/设置页
  - `QuarkTvAuth`、`CatVodEngine`/`LegacyBridge`、`KernelFacade`/`KernelBridge`/`RouteContext`
  - 播放地址、解析、HTTP 头、Cookie/Referer/UA、数据源、缓冲策略、Media3 版本
  - `M3_KERNEL_ROUTES`（保持 off）

---

## 2. 改动清单（12 个文件 / +330 −66）

| 文件 | 变更 | 作用 |
|---|---|---|
| `lib/ui/player/controller/player_snapshot.dart` | +16 −4 | `bufferedPosition` 按 `duration` 截断；新增 `hasDuration` |
| `lib/ui/player/controller/player_state_mapper.dart` | +13 −6 | `PlayerPhase` 六态（含 `playing`/`paused`），全部由快照推导 |
| `lib/ui/player/controller/player_facade.dart` | +6 −2 | 初始化失败时**保留真实** `errorDescription`，只用兜底文案填空 |
| `lib/ui/player/player_theme.dart` | **新增** 62 行 | 播放器颜色 Token 映射（`PlayerTokens.of`） |
| `lib/ui/player/widgets/player_buffering_pill.dart` | **新增** 41 行 | 持续缓冲角标（仅 `PlayerPhase.buffering` 出现） |
| `lib/ui/player/widgets/player_progress_bar.dart` | +37 −19 | 零时长、缓冲越界、反向 secondary 三个边界 |
| `lib/ui/player/widgets/player_bottom_controls.dart` | +11 −9 | 合并重复播放键（保留同宽占位，其它控件位置不变） |
| `lib/ui/player/widgets/player_error_view.dart` | +92 −36 | 双形态：整屏（页面级）/ 居中卡片（舞台级）；空文案不渲染 |
| `lib/ui/player/widgets/player_ended_view.dart` | +6 −4 | 文件头注释更新（已接线，仍不自动下一集） |
| `lib/ui/player/widgets/player_stage.dart` | +86 −22 | `episodeId` 入参、phase 收口、缓冲/错误/结束三态、倍速回读、时间戳节流、保存日志 |
| `lib/ui/player/panels/player_episodes_sheet.dart` | +10 −0 | 记录当前集匹配结果（诊断日志） |
| `lib/ui/player/player_view.dart` | +4 −0 | 传入 `episodeId`；注册新 part / token 文件 |

完整 Diff：`docs/P2_S12_P_UI-2B-1_代码Diff.patch`（26,538 B，`git diff -w` 生成，可 `git apply`）。

---

## 3. 逐项修复说明（修复前后对照）

### 3.1 `episodeId` 参数断链（任务项 1）

**修复前**

```dart
// player_view.dart：构造 PlayerStage 时没有 episodeId 这个概念
PlayerStage(url: …, flag: _flag, title: _title, …)

// player_stage.dart
builder: (_) => _EpisodeSheet(vod: vod, currentFlag: widget.flag, currentEpisodeUrl: null),

// player_episodes_sheet.dart
final bool selected = episode.url == widget.currentEpisodeUrl; // 恒 false
```

**修复后**

```dart
// player_view.dart
PlayerStage(… episodeId: _episodeId, …)

// player_stage.dart
builder: (_) => _EpisodeSheet(vod: vod, currentFlag: widget.flag,
                              currentEpisodeUrl: widget.episodeId),
```

当前集身份来自详情页/内核给出的真实 `episode.url`（与切集时 `_episodeId` 同一来源），**没有**用固定字符串或 URL 前缀猜轨道。面板同时打印：

```
PLAYER episodes sheet flag=<flag> current=<url> matched=<bool> index=<n> total=<n>
```

### 3.2 进度条边界（任务项 2）

**修复前**

```dart
final total = widget.duration.inMilliseconds <= 0 ? 1 : widget.duration.inMilliseconds; // 1ms 当分母
secondaryTrackValue: widget.buffer.clamp(0.0, 1.0),   // buffer < progress 时反向绘制
onChangeEnd: (v) => widget.onSeek(Duration(milliseconds: (v * total).round())) // 零时长也会 seek
```

**修复后**

```dart
final bool hasDuration = total > 0;
final double progress = hasDuration ? (position/total).clamp(0.0, 1.0) : 0.0;
final double value    = (_drag ?? progress).clamp(0.0, 1.0);
final double buffered = hasDuration ? widget.buffer.clamp(0.0, 1.0) : 0.0;
final double? secondary = buffered > value ? buffered : null;   // 不反向
onChangeEnd: (v) { …; if (!hasDuration) return; widget.onSeek(…); }
```

数据侧同步收紧：`PlayerSnapshot.fromValue` 对 `buffered.last.end` 按 `duration` 截断（部分后端会越过总时长），`bufferFraction` 再 clamp 一次。

### 3.3 倍速真实生效（任务项 3）

**修复前**：`_setSpeed` 只 `setState(() => _speed = speed)`，UI 读本地字段，控制器是否生效无人验证。

**修复后**：界面只读 `PlayerSnapshot.playbackSpeed`；下发后回读校验：

```dart
Future<void> _setSpeed(double speed) async {
  await _facade.setPlaybackSpeed(speed);
  await Future<void>.delayed(const Duration(milliseconds: 150));
  final double got = _facade.snapshot.value.playbackSpeed;
  debugPrint('PLAYER speed want=$speed got=$got ok=${(got-speed).abs()<0.01}');
}
```

真机：`PLAYER speed want=1.5 got=1.5 ok=true`，底栏同步显示 `1.5x`。

### 3.4 `PlayerPhase` 接线（任务项 4）

**修复前**：`PlayerStateMapper`/`PlayerPhase` 全仓零引用；初始化与持续缓冲共用同一个无限转圈；结束无判定。

**修复后**：

```dart
enum PlayerPhase { initializing, playing, paused, buffering, ended, failed }
// hasError → failed；!isInitialized → initializing；isEnded → ended；
// isBuffering → buffering；否则 isPlaying ? playing : paused
```

`_onSnapshot` 只在**阶段变化时** `setState`（不随每帧重建），并打印 `PLAYER phase A -> B`。舞台据阶段挂载：

- `buffering`：右上角 `PlayerBufferingPill`（复用 `PlayerTokens`），与初始化整屏加载层分离；
- `ended`：`PlayerEndedView`（只有「重播」，**不自动下一集**）；
- `failed`：错误卡片（见 3.5）；
- `playing/paused`：由底栏播放键图标反映。

真机日志：`initializing -> paused -> playing -> buffering -> paused`。

### 3.5 错误状态接线（任务项 5）

**修复前**：`errorDescription` 不进 UI；初始化异常时 `_ready=false` 且 `onError` 只打日志 → 用户看到永久转圈。

**修复后**：

- `VideoPlayerFacade.initialize()` 失败时 `_emit` 保留 `c.value.errorDescription`（真实原因），空才用「初始化失败」；
- 舞台 `failed` 用 `PlayerErrorView(dense: true)`：居中卡片、**不遮顶栏**，用户还能换线路/选集再试；
- 页面级（地址为空 / provider 抛错）仍用整屏形态，行为不变；
- 文案为空时只显示标题，不编造原因。

真机：`PLAYER phase initializing -> failed err=Video player had error vx: Source error`，卡片文案即该字符串；另用夸克分享失败复测了 provider 错误页（`Bad state: 夸克返回：视频文件找不到`）仍正常。

### 3.6 历史保存节流（任务项 6）

**修复前**：`_lastSaved` 记的是**位置差值**，向前 `position - _lastSaved >= 5000` 才保存 → 向后 seek 后差值为负，长时间不落盘。

**修复后**：改用**时间戳**（距上次保存 ≥5s），不区分方向；并打印 `PLAYER save pos=… dur=…`。历史数据结构（`WatchRecord` 字段与归属）未改。

真机序列（同一会话）：

```
PLAYER save pos=0        dur=5615744
PLAYER save pos=5393018  dur=5615744   ← 从 1:29:53 续播
PLAYER save pos=5520018  dur=5615744   ← 前跳后
PLAYER save pos=5386913  dur=5615744   ← 后跳（旧逻辑会漏掉这次）
```

历史页显示「杀或救 · own · 看到 1:29:48 / 1:33:35 · 96%」。

### 3.7 重复播放按钮（任务项 7）

**修复前**：底栏 Row 里两枚 `IconButton.filledTonal` 绑同一个 `onTogglePlay`（同一屏两个播放键）。

**修复后**：保留左侧唯一入口，把第二枚替换为 `SizedBox(width: 48, height: 48)` 占位——**倍速、全屏、时间码的位置与尺寸一律不动**，界面只少一个重复按钮。真机截图确认底栏只剩一个播放键。

### 3.8 主题 Token 映射（仅建基础，按要求不全面替换）

新增 `lib/ui/player/player_theme.dart`：

| Token | 取值来源 | 对应视觉 |
|---|---|---|
| `canvas` | `#000000` | 播放页画布（视频未铺满处） |
| `scrimTop` | `0xCC000000` | 顶部控制条渐变起点、缓冲角标底 |
| `panelSurface` | `0x66000000` | 底栏非玻璃态底色 |
| `overlayScrim` | `0xCC000000` | 错误/结束状态遮罩 |
| `onMedia` | `#FFFFFF` | 画面上主文字/图标 |
| `onMediaMuted` | `0xCCFFFFFF` | 线路、时长等次级文字 |
| `track` | `0x3DFFFFFF` | 进度条未播放轨道 |
| `trackBuffered` | `0x8AFFFFFF` | 已缓冲轨道 |
| `accent` | `ColorScheme.primary` | 交互高亮（动态取色在此体现） |

本阶段只有**新增的状态画面**（缓冲/失败/结束）与进度条轨道走 Token；现有 26 处硬编码颜色保持原样，深浅色正式表现留待 UI-2B-2。视频画面不加任何颜色滤镜，亮度仍只走遮罩。

---

## 4. 真机验证记录（SM-W9025 / Android 15 / arm64）

| 场景 | 操作 | 结果 |
|---|---|---|
| 当前集高亮 | 光影 · 花朵盛开 · 立即观看 → 选集 | 第 01 集高亮（旧版恒不高亮） |
| 切集 | 点第 02 集 | 标题变「第02集」，重新初始化（该源 `vx:` 协议不可播 → 错误卡片） |
| 倍速 | 0.5…3.0 菜单 → 1.5x | `want=1.5 got=1.5 ok=true`，底栏 `1.5x` |
| 缓冲态 | Quark 直链播放 | `playing -> buffering` + 右上角「缓冲中…」角标 |
| 暂停 | 底栏播放键 | `buffering -> paused`，画面停住 |
| 前进 seek | 进度条右拖 | 位置前进并继续播放 |
| 后退 seek | 进度条左拖 | 位置后退且被 5s 节流落盘 |
| 错误 | 光影 `vx:` 线路 | 居中卡片 + 真实 `Source error`，顶栏仍可操作 |
| 页面级错误 | 夸克分享转存失败 | 整屏错误页（provider 路径）行为不变 |
| 历史 | 退出后重进 | 从上次位置续播（1:29:53 → 1:29:48） |

截图（`D:\Programs\DeepSeek Harness\ANDMD3\`）：`UI2B1_23_episodes_panel.png`、`UI2B1_29_swap.png`（第02集）、`UI2B1_34_buffering.png`、`UI2B1_36_controls_15x.png`、`UI2B1_22_error_card.png`、`UI2B1_40_history2.png`。
日志：`adb logcat` 片段已引用在 §3/§4/§7。

---

## 5. 构建与产物

| 版本 | 大小 | SHA-256 | 说明 |
|---|---|---|---|
| 首轮（修复 1–6 前） | 16,913,959 B | `063656EF5D99C2EE4324D1357EE3B1157D4A1820239C2F4626AE31E65D585337` | 仅用于定位错误态文案被覆盖 |
| 二轮（错误卡片形态） | 16,914,331 B | `9C2741EE3DE1A3DDF2E79A3776340300BE8516374B39F90DBC19CF0A7C6C4766` | 选集面板/错误卡片验证 |
| **最终（含诊断日志）** | **16,916,687 B** | **`88C9E517EFC7FCF8E651B086C080664B8DC6FEDE492941AA3FA022C79DA826DD`** | 本报告全部真机证据来自此包 |

- `flutter analyze lib/ui/player` → **No issues found**；`flutter analyze lib` → 0 error（历史 info 见 UI-2A 报告）。
- `adb install -r` Success，`versionCode=2001`，`primaryCpuAbi=arm64-v8a`。

---

## 6. 未测 / 未做（不推断 PASS）

1. **进度条反向 secondary 的可视验证：NOT TESTED。** 本机可播片源（Quark 直链）吞吐偏低但缓冲始终领先于当前进度，未构造出 `buffer < progress` 的画面；该项只有代码边界与 `hasDuration` 路径的静态核对。
2. **倍速逐档：NOT TESTED。** 只实测 1.5x，其余档位未逐档回读。
3. **自然播完的结束态：NOT TESTED。** 片长 1:33:35，未等到自然结束；`PlayerPhase.ended` 与 `PlayerEndedView` 的接线只有代码路径，无真机触发证据。
4. **「退出后无残留监听器」：PARTIAL。** 单播放器流程退出后未再看到 `PLAYER save`，但多路由堆叠场景观察到保存日志继续（见 U1），未敢判 PASS。代码侧 dispose 顺序为：取消 3 个 Timer → 最后一次保存 → `removeListener` → `facade.dispose()`（内部再 `removeListener` + `pause` + `setVolume(0)` + `controller.dispose()` + `snapshot.dispose()`）。
5. 设备方向：从 provider 错误页退出后，App 仍停在横屏（`PlayerStage` 未创建 → 没走到恢复方向的代码）。**既有行为**，本阶段未改，登记为 U2。

---

## 7. 未解决问题

- **U1（新发现，待查）**：多播放路由堆叠时（连续从不同记录进入播放器再返回），退出后仍周期性出现 `PLAYER save pos=5388743 dur=5615744`。疑为上层导航保留了旧 `PlayerView` 路由（页面未 dispose），或 `AppFrame` 的 KeepAlive 行为；本阶段未改动导航结构，避免越界。建议在 UI-2B-2 前单独定位。
- **U2（既有）**：provider 错误路径退出后横屏残留（见 §6-5）。
- **U3（既有，来自 S12-P）**：Quark 直链吞吐约 0.067×，起播/缓冲慢与转码 `14018` 属播放源问题，不在本阶段范围。

---

## 8. 回滚

```bash
git reset --hard b97b2e9          # 回到 UI-2B 审计提交（含本阶段全部改动丢弃）
# 或只回滚本次提交
git revert <本次提交哈希>
```

设备回滚：安装上一阶段包（16,910,527 B / `9A62E97D544BA56E6ACB2AA35392B257433D8EB55BAECE60E0C5A11BE3B8EEAA`）。

---

## 9. 本阶段明确没做的事

- 未实施 UI-1 A/B/C/D 四态布局、未做 Cinema Motion、未替换播放器视觉；
- 未改播放地址/解析/HTTP 头/Cookie/Referer/UA/数据源/缓冲策略/Media3；
- 未改 `QuarkTvAuth`、`CatVodEngine`、`LegacyBridge`、`KernelFacade`、`KernelBridge`、`RouteContext`；
- 未实现自动下一集、字幕、音轨、弹幕；
- 未改动深浅色策略与 26 处既有硬编码颜色（留 UI-2B-2）；
- 未进入 UI-2C。
