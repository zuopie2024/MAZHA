# MAZHA 播放器 UI 完整审计

> 审计对象：`lib/ui/player/**`（27 个文件，全部 `part of` / 依赖 `lib/ui/player/player_view.dart`）
> 审计性质：**只读审计，不含设计提案，不改任何 UI 代码**。文中的「M3 Expressive 方向」只描述该交互在现有设计语言下应当如何演化，不构成本轮改动。
> 配套文档：能力编号、状态与差距见 `docs/MAZHA_EXISTING_CAPABILITY_GAP_MATRIX.md`（该文档 §5 是本文件与矩阵的唯一交叉引用表，**同一编号在两处的状态必须一致**）。
> 证据分级沿用矩阵 §0：L0 代码存在 / L1 生产调用链 / L2 单测通过 / L3 真机通过 / L4 真实外部服务。本文件里「真正可用」= 至少 L1+L3；「待真机验证」= L1+L2 但无 L3。

## 0. 结论速览

| 维度 | 结论 |
|---|---|
| 代码规模 | 27 文件；`player_view.dart` 707 行（页面与状态机宿主），`player_stage.dart` 约 1300 行（控制层 + 手势 + 计时器） |
| 架构 | 单个 `Stack`：底层视频面 + 控制层 + 手势层 + 侧栏 rail，**同一 Route 内兄弟层**，没有用 Overlay |
| 真正可用 | 10 项交互（播放/暂停、进度拖动、音量、亮度、单集循环、选集网格、线路面板、方向策略、锁定、失败重试 401） |
| 待真机验证 | 5 项交互（倍速含长按、画面比例 4 档、音轨面板、自动下一集、续播）—— 实现链完整，但阶段 C 真机**从未有一次成功起播**，效果类行为无 L3 证据（GAP-MATRIX-REVIEW-1 校准） |
| 只有 UI | 4 项（解码模式、HDR、字幕、更多面板内的画质/音效占位） |
| 只有底层 | 3 项（续播位置键与迁移、时间轴绘制器、`PlayerEndBehavior` 行为枚举的部分分支） |
| 存在缺陷 | 3 项（横屏无全屏键、横屏未锁定时无锁定键、折叠 D 态 rail 宽度为 0） |
| 未接线 | 12 项（画中画、投屏收发、弹幕、片头片尾、睡眠定时、下载、预加载、次字幕、字幕偏移、自定义手势、截屏录屏、双引擎） |
| 死代码 | 3 处（`_M3ProgressBar`、`_legacyStack`、`PlayerBottomControls`/`PlayerTopControls`） |

---

## 1. 页面结构

### 1.1 播放器主页结构

| 项 | 事实 | 证据 |
|---|---|---|
| 宿主 | `PlayerView` 是整页；`build` 里先算 `initialPosition`，再把 `playerProvider(query).when(...)` 的 data 分支包成 `stage` 渲染 | `lib/ui/player/player_view.dart:505-707`（`initialPosition` 闭包在 `:520-527`） |
| 层级 | 一个 `Stack`：`PlayerVideoSurface`（底）→ `PlayerGestureLayer`（手势）→ 控制层（`PlayerTopControls` 的替代品，见 1.7）→ 侧栏 rail | `lib/ui/player/widgets/player_stage.dart:12-90`、`lib/ui/player/widgets/player_gesture_layer.dart:33-45` |
| 全屏方式 | 沉浸式（`SystemUiMode.immersiveSticky`），退出时 `_restoreOrientation()` | `lib/ui/player/player_view.dart` 的 `initState/dispose` |
| 状态快照 | `PlayerWatchStatus`（state / positionMs / durationMs / progress），日志行 `state=… pos=… dur=…` | `lib/ui/player/player_watch_status.dart:26-56` |
| 页面锁定 | `CommonPopScope` 拦返回（播放页退出需先解锁） | `lib/ui/pop_scope.dart:7`、`2.6-9` 已完整实现 |

### 1.2 折叠屏内 / 外屏

| 项 | 事实 | 证据 |
|---|---|---|
| 窗口信息 | `PlayerWindowInfo` 汇总宽高/折叠姿态，播放器按它切布局 | `lib/ui/player/player_window.dart:120` |
| 折叠 D 态 | 侧栏宽度被硬编码 `const double rail = 0` → **侧栏在展开态被挤成 0 宽** | `lib/ui/player/player_window.dart:221-226`、`:389-391`；调用处 `player_stage.dart:1258` |
| 影响 | 展开态与折叠态视觉不一致；展开时选集/线路入口需依赖更多面板绕行 | 同左（**存在缺陷**） |

### 1.3 竖屏

| 项 | 事实 | 证据 |
|---|---|---|
| 视频高度 | `(width / aspect).clamp(0, height * 0.52)` —— 竖屏最多占 52% 高，下半屏留给剧情/选集 | `lib/ui/player/layouts/player_portrait_layout.dart:148-149` |
| 手势重复 | 竖屏外层又套了一层 `GestureDetector(onTap: onToggleControls)`，与 `PlayerGestureLayer` 的单击重复 | `lib/ui/player/layouts/player_portrait_layout.dart:170-174`（**潜在双击误触**） |
| 选集 | 竖屏下方直接嵌 `PlayerEpisodeGrid` | `lib/ui/player/widgets/player_episode_grid.dart:11` |

### 1.4 横屏

| 项 | 事实 | 证据 |
|---|---|---|
| 布局 | `PlayerLandscapeLayout`：左视频、右 rail（线路/选集/更多） | `lib/ui/player/layouts/player_landscape_layout.dart` |
| 全屏键 | **没有**：`PlayerLandscapeLayout` 未接 `onToggleFullscreen` | 同文件 `:113`（**存在缺陷**） |
| 锁定键 | **未锁定态下没有锁定入口**（只有已锁定态才有解锁浮层） | 同文件 `:222-250`（**存在缺陷**） |
| 方向恢复 | 退出播放器时按 `PlayerSettings.orientation` 恢复 | `player_view.dart:532 _restoreOrientation()` |

### 1.5 选集面板

| 项 | 事实 | 证据 |
|---|---|---|
| 实现 | `PlayerEpisodeGrid`（网格 + 线路标签），无「倒序」开关 | `lib/ui/player/widgets/player_episode_grid.dart:11`（对应 2.4-2 部分实现） |
| 打开方式 | 控制层按钮 → 底部抽屉（`_openEpisodeSheet`） | `lib/ui/player/player_view.dart:451` 附近（该处多了一个 `@override`，见 §6 缺陷 D-4） |
| 切换语义 | `_switchTo(flag, episode, manual: flag != _flag)`：换线路才记为「手动选线」 | `lib/ui/player/player_view.dart:229` |

### 1.6 线路选择

| 项 | 事实 | 证据 |
|---|---|---|
| 数据 | 线路来自 `vod_play_url` 的 `$$$` / `#` 分段 | `lib/catvod/catvod_models.dart:148 Episode`、`:155 EpisodeGroup` |
| 排序 | `LineRanker` 打分（集数/媒体地址/Range/时延/失败次数/近期成功/手动优先），**只在错误恢复时自动跳**，用户点开面板看到的仍是原始顺序 | `lib/catvod/line_ranker.dart:89`；`player_view.dart:283 _rankNextLine` |
| 面板 | 每条线路显示集数与失败标记，**没有实时延迟/测速** | `2.6-3` 部分实现 |

### 1.7 更多设置面板（`PlayerMorePanel`）

| 分组 | 项 | 状态 |
|---|---|---|
| 播放 | 倍速（0.5–3.0，8 档） | 真正可用 |
| 画面 | 比例（自适应/填充/裁剪/16:9） | 真正可用（矩阵 2.5-11 已完整实现） |
| 声音 | 音轨（`PlayerTrackSheet`） | 真正可用（真机未验切轨生效 → 待真机验证） |
| 能力位 | 字幕 / 解码方式 / HDR | **只有 UI**：`_CapabilityRow` 三态「未接入 / 未知 / 可用」，点击无行为 |
| 缺失 | 画质、音效、弹幕、投屏、画中画、睡眠定时、下载 | 未接线（面板里根本没有这些行） |

证据：`lib/ui/player/panels/player_option_sheets.dart:11 PlayerMorePanel`、`:280-300 _CapabilityRow`；`lib/ui/player/panels/player_track_panel.dart:9 PlayerTrackSheet`。

### 1.8 控制器（自动隐藏）

| 项 | 事实 | 证据 |
|---|---|---|
| 默认可见 | `_showControls = true` | `player_stage.dart:95` |
| 自动隐藏 | 3 秒 `Timer`；锁定态**不排程** | `player_stage.dart:552` |
| 重排时机 | 单击、拖拽、seek 提交、解锁后各重排 3 s | `player_stage.dart:938-943`、`:958-961`、`:975-985`、`:1145` |
| 进度条 | `PlayerTimeline` 自绘（**不是波浪式**）：`_thickness = 4`、`_trackY = 19`、总高 38、三层同心圆头 r=12/6/4.2；拖动只预览、松手才 seek；气泡 `_TimelineBubble` 92×30 | `lib/ui/player/widgets/player_timeline.dart:209-283`、`:222-223`、`:261-275`、`:135-144`、`:92-206` |
| 死代码 | `_M3ProgressBar`、`_legacyStack`、`PlayerBottomControls` / `PlayerTopControls` 均无引用 | `player_progress_bar.dart:37-70`、`player_stage.dart:990-992` |

### 1.9 沉浸式与系统栏

- 进入即 `immersiveSticky`；控制层隐藏时仍保持沉浸；退出播放器恢复方向 + 系统栏。
- 亮度**不写系统亮度**：`IgnorePointer(ColoredBox(Color.fromRGBO(0,0,0,1-brightness)))` 叠一层黑遮罩（`player_video_surface.dart:31-41`），因此退出播放器后「亮度」立刻消失，且**没有 OSD 数值提示**。

### 1.10 播放态 / 错误态

| 态 | 事实 | 证据 |
|---|---|---|
| 加载 | `CommonCircleLoading.page()` 居中 | `player_view.dart:530` |
| 夸克未授权 | 错误页直接给「去扫码授权」，授权成功后按原 `pwdId/fid` 重放 | `player_view.dart:535-542`、`_authorizeQuark` |
| 其它错误 | `PlayerErrorView`：文案 + 「重试」（`invalidate(playerProvider)`）+ 返回 | `player_view.dart:543-548` |
| 错误文案分类 | `describePlaybackError` → 6 类（source/network/format/decoder/permission/unknown） | `lib/ui/player/controller/playback_error_text.dart` |
| 恢复决策 | `RecoveryPlanner` 十类失败 → 六种动作；只有 `switchLine` 允许自动 | `lib/catvod/playback_recovery.dart:275`；`player_view.dart:_onPlaybackError` |
| 缺失 | 没有「同名搜索 / 自动换源」兜底（对应 2.4-4、2.4-6 尚未实现） | — |

---

## 2. 交互 20 项逐项结论

标注词表：`真正可用` / `只有UI` / `只有底层` / `未接线` / `存在缺陷` / `待真机验证`。

| # | 交互 | 入口 | 实现（路径:行） | 标注 | 证据 | 缺口 |
|---|---|---|---|---|---|---|
| 1 | 播放 / 暂停 | 画面单击 → 控制层按钮 | `player_stage.dart:938-943`；facade `play/pause`（`player_facade.dart:74-94`） | 真正可用 | 真机 2054 起播链路（阶段 C 报告） | 无 |
| 2 | 进度拖动 | 进度条拖动 | `player_timeline.dart:135-144`（预览→松手 seek） | 真正可用 | 同上 | 无快进/快退按钮（只有手势） |
| 3 | 音量 / 静音 | 右侧竖滑 / 控制层 | `player_stage.dart:972-985` | 真正可用 | 真机走查 | **音量不持久化**（重启回到默认） |
| 4 | 亮度 | 左侧竖滑 | `player_video_surface.dart:31-41` | 真正可用（实现方式为遮罩） | 真机走查 | 不写系统亮度；无 OSD 数值；退出即失效（产品选择，非缺陷） |
| 5 | 手势集 | `PlayerGestureLayer`（单一入口） | `player_gesture_layer.dart:33-45`；单击/双击/长按/横滑/竖滑见 `player_stage.dart:593-613`、`:947-985` | 真正可用 | 真机走查 | 无双指缩放；阈值全用 Flutter 默认；**竖屏外层重复单击监听**（§1.3） |
| 6 | 锁定 | 控制层锁图标 | `player_stage.dart` 锁定分支；`CommonPopScope` 拦返回 | 真正可用 | 真机走查 | **横屏未锁定态无锁定入口**（§1.4 存在缺陷） |
| 7 | 方向切换 | 控制层旋转图标 / 设置「方向策略」 | `PlayerSettings.orientation` + `_restoreOrientation()` | 真正可用 | `test/player_orientation_test.dart`；真机走查 | 横屏**无全屏键**（存在缺陷） |
| 8 | 选集 | 控制层选集按钮 → 抽屉/竖屏内嵌 | `player_episode_grid.dart:11`、`player_view.dart:229` | 真正可用 | 真机 2054 选集切换 | 无倒序开关（矩阵 2.4-2 部分实现） |
| 9 | 自动下一集 | 播完触发 | `playback_sequencer.dart:21` + `PlayerEndBehavior` | 待真机验证 | `test/player_episode_logic_test.dart` | 真机从未跑到片尾；换集重建 player，黑屏 0.3–1 s（矩阵 2.6-4 尚未实现） |
| 10 | 循环（单集） | 控制层循环图标 | `PlayerEndBehavior` 分支 | 真正可用 | 真机走查 | 无「列表循环」档 |
| 11 | 倍速 | 更多面板 / 长按画面 2× | `player_stage.dart:593-613`（长按）、更多面板 8 档 | 待真机验证 | `test/player_more_panel_test.dart` | 无成功起播，倍速效果未验；无「按片记忆倍速」 |
| 12 | 字幕 | 更多面板「字幕」 | `player_option_sheets.dart:280-300` → 「未接入」 | **只有UI** | `player_facade.dart:73` 注释：`video_player` 2.10 无字幕轨 API；矩阵 2.5-8 | 需换播放内核才能真做，不伪造 |
| 13 | 音轨 | 更多面板「音轨」 | `player_track_panel.dart:9` | 待真机验证 | `test/player_tracks_test.dart`（**基线 1 条失败**）；矩阵 2.5-7 | 真机未验证切轨生效 |
| 14 | 解码器 | 更多面板「解码方式」 | `player_option_sheets.dart:280-300` → 「未接入」 | **只有UI** | 矩阵 2.5-3 | 无 RenderersFactory，无法真切硬/软解 |
| 15 | HDR | 更多面板「HDR」 | 同上 → 「无 HDR 能力接口」 | **只有UI** | 矩阵 2.5-5 | 无隧道模式/直通 |
| 16 | 投屏 | — | 无实现 | 未接线 | grep 全 `lib/**` 无 cast/DLNA | 矩阵 2.6-7、2.6-8 |
| 17 | 画中画 | — | 无实现 | 未接线 | 同上 | 矩阵 2.6-6 |
| 18 | 睡眠定时 | — | 无实现 | 未接线 | 同上 | 矩阵 2.6-9 邻近能力缺失 |
| 19 | 片头片尾跳过 | — | 无实现 | 未接线 | 同上 | 矩阵 2.6-10 |
| 20 | 失败恢复 | 自动 + 错误页按钮 | `playback_recovery.dart:275`、`line_ranker.dart:89`、`player_view._onPlaybackError` | 真正可用（仅 401 有真机证据） | `test/playback_recovery_test.dart`、`test/line_ranker_test.dart`；真机 2053「去扫码授权」 | 403/410/DNS/超时/解码器/取消**未真机验证**；无「同名搜索」兜底 |

---

## 3. 设置项 ↔ 底层能力映射（「设置项存在」≠「实际支持」）

| 设置项 / 面板行 | 落盘键 | 底层是否真的生效 | 判定 |
|---|---|---|---|
| 倍速（8 档） | `playback_settings` | `facade.setPlaybackSpeed` → mpv/video_player | 待真机验证（无成功起播） |
| 画面比例（4 档） | `playback_settings` | `PlayerAspectMode` → `PlayerVideoSurface` 的 `fit` | 待真机验证（无成功起播） |
| 方向策略（4 档） | `playback_settings` | `SystemChrome.setPreferredOrientations` | 真正可用 |
| 音量 | 内存（不落盘） | `facade.setVolume` | 可用但不记忆 |
| 亮度 | 内存（不落盘） | 只叠黑遮罩 | 可用（语义与「系统亮度」不同） |
| 屏幕常亮 | `playback_settings` | 字段有值，播放层**未消费**（无 `WakelockPlus`） | **只有底层** |
| 字幕 | — | 无 API | **只有UI**（面板显示「未接入」） |
| 解码方式 | — | 无 RenderersFactory | **只有UI** |
| HDR | — | 无接口 | **只有UI** |
| 自动下一集 | `playback_settings` | `PlaybackSequencer` | 待真机验证（未跑到片尾） |
| 单集循环 | `playback_settings` | `PlayerEndBehavior` | 真正可用 |
| 错误自动恢复 | 内存预算 | `RecoveryPlanner` | 逻辑可用（仅 401 真机验过） |
| 设置范围校验 | `playback_settings` | **无 schema 校验**，脏值可落盘 | 存在缺陷（矩阵 2.12-1） |

---

## 4. 六类标注汇总

| 标注 | 数量 | 条目 |
|---|---|---|
| 真正可用 | 10 | 播放暂停、进度拖动、音量、亮度（遮罩语义）、手势集、锁定、方向切换、选集、单集循环、失败恢复（401） |
| 只有UI | 4 | 字幕、解码方式、HDR、更多面板的画质/音效占位 |
| 只有底层 | 3 | 续播位置键与迁移（`player_watch_status.dart` 的 pan 规范键 + legacy 回退）、时间轴绘制器（`_PlayerTimelinePainter`）、`PlayerEndBehavior` 的部分分支（列表循环） |
| 存在缺陷 | 3 | 横屏无全屏键、横屏未锁定态无锁定键、折叠 D 态 `rail = 0` |
| 未接线 | 12 | 画中画、投屏收发、弹幕、片头片尾、睡眠定时、下载、预加载、次字幕、字幕偏移、自定义手势、截屏录屏、双引擎 |
| 待真机验证 | 5 | 倍速、画面比例、音轨切换、自动下一集、续播（实现链与单测都在，缺真实起播下的效果证据） |

> 一致性说明（GAP-MATRIX-REVIEW-1 校准后）：本表「待真机验证」的 5 项在矩阵侧对应 `待验证`（2.5-6、2.5-11、2.5-7、2.6-3、2.6-1），两侧标注已同步；本表的「只有UI / 只有底层」与矩阵 §5 交叉引用表的「审计侧标注」逐条一致；矩阵侧对应状态分别为 `只有UI`（2.5-3、2.5-5、2.5-8）、`待验证`（2.5-7 音轨、2.6-1、2.6-3、2.5-6、2.5-11）、`部分实现`（2.6-2 迁移）/ `存在缺陷`（2.12-1 设置校验）。凡矩阵状态为 `尚未实现` 的条目，本表统一记 `未接线` —— 两者语义相同（**无生产调用链**），只是表述按各自文档的词汇表。

---

## 5. 与能力矩阵的编号对照

完整 42 行对照见 `docs/MAZHA_EXISTING_CAPABILITY_GAP_MATRIX.md` §5（含 2.4-\*、2.5-\*、2.6-\*、2.10-7、2.12-1 每一行的矩阵状态与本章节号）。本文件不自建第二份对照表，避免两处漂移。

---

## 6. 现存缺陷清单（只记录，本轮不修）

| ID | 缺陷 | 位置 | 影响 | 建议 |
|---|---|---|---|---|
| D-1 | 横屏无全屏键 | `lib/ui/player/layouts/player_landscape_layout.dart:113` | 横屏用户无法一键切回竖屏全屏布局，只能靠旋转手势 | 接 `onToggleFullscreen`（复用竖屏同一回调） |
| D-2 | 横屏未锁定态无锁定键 | `lib/ui/player/layouts/player_landscape_layout.dart:222-250` | 横屏最容易误触，却偏偏没有锁定入口 | 在控制层右侧加锁定按钮，与竖屏共用同一锁定状态 |
| D-3 | 折叠 D 态 rail 宽度 0 | `lib/ui/player/player_window.dart:221-226`、`:389-391`（`player_stage.dart:1258` 传入） | 展开态侧栏消失，选集/线路入口要绕「更多」面板 | 用实际可用宽度计算 rail，最小 72dp |
| D-4 | `player_view.dart:451` 多一个 `@override`，`:489 build` 缺 `@override` | `lib/ui/player/player_view.dart` | 不影响运行，但污染 analyze 输出 | 清理注解（属既有问题，非本阶段引入） |
| D-5 | 竖屏外层重复 `GestureDetector(onTap:)` | `lib/ui/player/layouts/player_portrait_layout.dart:170-174` | 与 `PlayerGestureLayer` 的单击重复，双击时可能触发两次控制层切换 | 移除外层 `onTap`，统一走手势层 |
| D-6 | 死代码三处 | `player_progress_bar.dart:37-70`、`player_stage.dart:990-992`、`PlayerBottomControls`/`PlayerTopControls` | 阅读成本 + 误改风险 | 后续清理（本轮不动） |

---

## 7. M3 Expressive 方向（只描述演化方向，不含实施）

| 交互 | 现状 | Expressive 方向 |
|---|---|---|
| 进度条 | 4dp 细线 + 三层圆头 + 气泡 | 保留细线骨架；seek 时让圆头「呼吸」放大、气泡带轻微弹性进场（去静态给生命），不使用波浪 |
| 控制层 | 3 s 定时淡出 | 淡出前 300 ms 做一次极轻的「下沉」暗示（去死板给激进），锁定态完全不排程（现状已对） |
| 选集面板 | 网格 + 线路标签 | 网格卡片加基于 `PosterPalette` 的柔光底，选中态用液态高亮（保留 GlyphIcon / AppTextStyle） |
| 错误态 | 文案 + 一个按钮 | 错误文案分层（一句人话 + 一行诊断），动作按钮用现有 `AppCorner` 形状；不新增插画 |
| 更多面板 | 分组行 | 「能力位」行保持三态诚实标注（未接入/未知/可用），**不要用假开关伪装支持** |

---

## 8. 审计边界

1. 本文件**没有**改动任何业务代码、UI 代码、依赖或构建配置；只新增本文件与能力矩阵两份文档。
2. 「真正可用」均以代码路径 + 已有真机证据为准；**没有真机证据的交互一律降级为「待真机验证」**，不因单测通过而升级。
3. 播放器相关的 4 项真机遗留（真实 CDN 起播与首帧、真实 Range 与请求头、401/410/DNS/超时/解码器恢复、两条可播线路择优）仍按阶段 E 登记表处理，本文件不改变其状态。
