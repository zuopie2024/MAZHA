# P5-3-3 音轨与字幕面板 Expressive 迁移

> 阶段：P5-3-3（用户任务书 m185145）｜基线 `0b1f818`｜本轮新增两个面板 + 舞台接线
> 结论速览：音轨 **PASS**（真实切换、三态、语义、触觉、竞态）；字幕 **PASS / 能力边界如实标注**
> （内嵌字幕在播放内核层面不存在，见 §3）；TalkBack **NOT TESTED**（真机语义树读不到，见 §9）。

---

## 1. 基线（开工实测）

| 项 | 值 |
|---|---|
| HEAD | `0b1f81856575f0603f667bfad932ab0d2eb8de6a` |
| origin/main | 同 SHA（P5-3-2 已推送） |
| ahead / behind | `0 / 0` |
| 工作区 | `git status --short` 23 行（**全部为 P9 未提交改动**） |
| P9 清单 | `C:\pt\p4\p9_manifest_before.txt` 27 条 → `same=25 / diff=2` |

两个 diff 仍是已知载体（`lib/ui/player/widgets/player_stage.dart`、
`lib/ui/player/stage_v2/ref_player_stage.dart`）：文件因**已提交的 P5 代码**整体变化，
P9 未暂存改动本身完整（提交时用 hunk 隔离，见 §8）。

---

## 2. 审计结论：迁移前的真实链路

### 2.1 音轨

- 入口：`lib/ui/player/widgets/player_stage.dart` `_openTracks(audio: true)` →
  自研侧滑 `_sidePanelRoute(fromLeft: false)` + `PlayerTrackSheet`
  （`lib/ui/player/panels/player_track_panel.dart`）。
- 数据 100% 真实：`readPlayerTracks(controller)` → `PlayerTracks{audio: List<PlayerTrackOption>}`，
  选中位来自内核 `selected`；切换 `selectAudioTrackById(controller, id)` 返回**切换后的真实快照**。
- 缺陷：Material `InkWell` + radio 图标（与 MAZHA 体系不一致）；无 `selected` 语义；
  切换中只有 0.6 透明度；失败只写一行文本、无危险色；行本身不发触觉、`_select` 里直接
  `unawaited(ExpressiveHaptics.selection())`（禁用态也会响）。

### 2.2 字幕（全链路）

| 能力 | 现状 |
|---|---|
| 内嵌字幕 | **底层不存在**：`video_player` 及其 android/ios/web/platform_interface 全部版本 grep `subtitle` **0 命中**，内核没有字幕轨 API |
| 外部字幕 | 存在：`SubtitleService.search()` → `List<SubtitleOffer>`；`load(offer)` → `SubtitleTrack{cues}`；`SubtitleOverlay` 自渲染 |
| 关闭字幕 | 迁移前**没有关闭入口**（只能切源/退出） |
| 样式（字号） | `SubtitleNotifier.fontScale` 0.7–1.8，步进 0.1 |
| 同步（延迟） | `SubtitleNotifier.delayMs` ±30000ms，步进 500ms |
| 翻译 | 不存在（无字段、无 provider） |
| 位置 | 不存在（固定底部） |
| 检索页 | 整页 `MaterialPageRoute` + `Scaffold` + `AppBar`（`SubtitlePicker`），0 触觉 |
| 切源 | `SubtitleCarry` 记住手选字幕，但**没有 forget** → 切源会残留上一源的选择 |
| 加载失败 | `SubtitleException(code, detail)`，检索页自带错误文本 |

---

## 3. 设计决定

1. **统一外壳**：两个面板都走 `showPlayerPanel()`（P5-3-1 唯一入口 → `showMazhaSheet` +
   `MazhaSheetSurface`），单抓手、单圆角、单关闭行为。旧的 `_sidePanelRoute` 与整页
   `SubtitlePicker` 不再被生产调用（守卫 C5/C6）。
2. **能力边界如实写**：面板里用 `PlayerPanelNote` 写明「内嵌字幕：当前内核不提供字幕轨
   接口，只能加载外部字幕」；不出现「翻译 / 位置 / 颜色」这类没有实现入口的开关（守卫 B14）。
3. **三态由播放器持有**：`PlayerView` 维护 `_confirmedEpisodeUrl / _pendingEpisodeUrl /
   _failedEpisodeUrl / _switchError`（P5-3-2 已建），本阶段只把「当前字幕语言 + 条数 +
   关闭回调」下发给舞台，再进面板 —— 面板是**纯输入驱动**，不新增第二套状态机。
4. **测试缝而非假实现**：音轨面板接受可选的 `readTracks` / `selectTrack` 注入缝，
   生产不传即走真实 `readPlayerTracks` / `selectAudioTrackById`；测试里注入的假内核
   必须返回**和真 API 同形状**的 `PlayerTracks`，UI 不知道数据来自哪里。
5. **真实关闭**：`PlayerView._disableSubtitle()` 清 `_subtitle` / `_subtitleTried`，
   并调 `SubtitleCarry.forget()`，避免切源后残留（守卫 C8）。

---

## 4. 修改文件与规模

| 文件 | 变化 | 说明 |
|---|---|---|
| `lib/ui/player/panels/player_audio_panel.dart` | 新增 299 行 | 音轨面板（唯一入口 + 真实切换） |
| `lib/ui/player/panels/player_subtitle_panel.dart` | 新增 561 行 | 字幕面板（检索 / 直链 / 关闭 / 字号 / 延迟 / 语言） |
| `lib/ui/player/panels/player_panel.dart` | +8 | `PlayerPanelRow` 补 busy 指示（否则挂起只有语义没有视觉） |
| `lib/ui/player/controller/subtitle_carry.dart` | +12 | 新增 `forget()` |
| `lib/ui/player/player_view.dart` | +38/−9 | `_disableSubtitle()`、舞台传 `subtitleLanguage`/`onDisableSubtitle`、换 import |
| `lib/ui/player/widgets/player_stage.dart`（P9 载体） | +26/−31 | 音轨/字幕改走统一面板，删 `_subtitleStatusSection` |
| `lib/l10n/player_option_strings.dart` | +126 | 新增 `player.p94`–`p111` 共 18 个 key × 7 语言 |
| `test/p5_3_3_track_subtitle_test.dart` | 新增 1029 行 | 35 条用例（音轨 12 / 字幕 15 / 外壳 4 / 守卫 4） |
| `test/p5_3_panel_test.dart` | +4/−1 | 白名单加入两个新面板（播放器内部入口） |
| `test/player_option_l10n_test.dart` | +2 | `player.p96/ja` 同形允许项 |

---

## 5. 音轨面板：能力完成度

| 要求 | 实现 | 状态 |
|---|---|---|
| 统一 `showPlayerPanel` | `showPlayerAudioPanel()` → `showPlayerPanel<void>` | PASS |
| 去旧外壳 / 双圆角 / 双拖拽 | 旧 `_sidePanelRoute` 不再被音轨调用（守卫 C5） | PASS |
| 真实音轨数据 | `readPlayerTracks`（或注入缝），行来自内核 `PlayerTrackOption` | PASS |
| 当前音轨 selected 语义 | `PlayerPanelRow(selected:)` → `Semantics(selected: true)`（用例 A1） | PASS |
| 真实语言信息 | `track_text.dart` 的 `audioTrackLabel/detail`（`zh · 2ch`），A11 | PASS |
| 编码/声道/采样率 | 只在 `detail` 里出现内核给的内容；没给就不出现（A11 断言「采样率」不存在） | PASS |
| pending 状态 | 目标行 spinner + 语义「正在加载」，其它行禁用并说明（A3） | PASS |
| 成功以真实回包更新 | `_tracks = result`（内核返回的快照），A2 | PASS |
| 失败不伪造成功 | 保留切换前列表 + 危险色原因（A4）；异常也兜住（`try/catch` + sanitize） | PASS |
| 快速连点竞态 | `_opSeq` 序号 + `_pendingId` 闸门（A5） | PASS |
| 触觉统一 | 行本身 `MotionPressable(hapticLevel: toggle)`，面板内不再自己发（A10 + 守卫 C5） | PASS |
| 空 / 不支持 / 读失败 | 三种 `PlayerPanelNote` 文案（A6/A7/A8），单轨源额外说明（A9） | PASS |
| 面板销毁 | `_disposed` + 序号丢弃回包（A12） | PASS |

## 6. 字幕面板：能力完成度

| 要求 | 实现 | 状态 |
|---|---|---|
| 整页 → 统一面板 | `showPlayerSubtitlePanel()` → `showPlayerPanel<void>`（守卫 C6） | PASS |
| 区分内嵌/外部 | 顶部「当前字幕」行 + 能力说明 note + 「外部字幕」分节 | PASS |
| 真实关闭字幕 | 「关闭字幕」行 → `onDisable` → `PlayerView._disableSubtitle()`（B3 + 守卫 C8） | PASS |
| 当前字幕 selected 语义 | 当前行 `selected: true` + 条数 trailing（B1） | PASS |
| 加载中/成功/失败/空 | 检索 spinner（B5）、候选列表（B4）、`sanitizeErrorText` 脱敏（B6）、空态文案（B7） | PASS |
| 切换真正作用于播放器 | `onPick(offer)` 是 `PlayerView` 的真实加载回调；成功后关面板（B4/B9） | PASS |
| 切源不残留 | `SubtitleCarry.forget()`（守卫 C8） | PASS |
| 样式/同步保留 | 字号步进（B11）、延迟步进带方向（B12），写同一批 provider | PASS |
| 不伪装未实现能力 | 无翻译/位置/颜色开关；无 `onPick` 时候选禁用并说明原因（B15） | PASS |
| 快速两次检索 | `_searchSeq` 序号，旧回包不覆盖（B10） | PASS |
| 语言偏好 | 4 档写 `subtitleSettingsProvider`（B13） | PASS |
| 内嵌字幕 | **底层不存在**，面板只写这一事实（B14） | PASS（如实标注） |

---

## 7. 测试

- 新增 `test/p5_3_3_track_subtitle_test.dart` **35 passed**：
  - 音轨 A1–A12：初始/selected 语义、真实切换、pending、失败、连点、不支持、读失败、空、单轨、触觉、detail 真实性、销毁。
  - 字幕 B1–B15：当前行、无字幕、关闭、检索成功/中/失败/空、非法直链、合法直链、竞态、字号、延迟、语言、能力边界、无 onPick。
  - 外壳 C1–C4：单抓手拖动关闭、深浅色、1.6 字号不溢出、Reduced Motion。
  - 守卫 C5–C8：无第二套外壳/拖拽/圆角、整页检索不再被生产调用、舞台接线、真实关闭 + forget。
- 受影响 9 个文件合跑 **98 passed**（`ref_player_ui`、`p8n_subtitle_picker`、`p8o_subtitle_url`、
  `p5_3_panel`、`p5_3_2_episodes_panel`、`p9_bunpod_convergence`、`player_option_l10n`、
  `p5_2_motion`、`p5_1_icon_button`）。
- 修测试过程中的四个真实缺陷（不是改断言凑绿）：
  1. 选中行被写成 `enabled: false` → 读屏报「不可用」；改成 `enabled: pendingId == null` +
     `onTap: option.selected ? null : …`。
  2. `PlayerPanelRow` 的 `busy` 只有语义没有视觉 → 补 `ExpressiveLoadingIndicator`。
  3. 内核在**切换失败**时也会带 `audioError`，旧分支把整个列表吞掉 → 只有
     `audioError.isNotEmpty && audio.isEmpty` 才是「没有音轨信息」。
  4. `_select` 没有 try/catch → 真切换抛异常时 pending 永不消除。

---

## 8. 静态分析

| 命令 | 结果 |
|---|---|
| `flutter analyze lib --no-pub` | **364 issues / 0 error**（= P5-3-1/P5-3-2 基线） |
| `flutter analyze lib test --no-pub` | **513 issues / 0 error**（= P5-3-2 基线） |

新文件自身 0 条 issue；过程中新测试一度带来 1 条 `await_only_futures`（`GuardSources.load` 非 Future），已修。

---

## 9. 真机验收（Samsung Galaxy Z Fold6 / SM-W9025 / Android 15）

（详见 §9.1 APK 与证据；TalkBack 与失败注入如实标注）

### 9.1 APK

| versionCode | 大小 | SHA-256 | 说明 |
|---|---|---|---|
| 2441 | 40,481,476 B | `68BB9173C1E977D273F369F414EDD681191F266578025546BA7D7F9C35DCB3AC` | 首轮真机，暴露单轨提示文案错误（见 9.4） |
| **2442** | **40,481,640 B** | **`343922EF4A580C4B46AE3A618558296DEEE9D720869762B80E45DB6104A55D3A`** | 修文案后重装，本阶段验收版本 |

### 9.2 证据清单（`docs/evidence/p5/`）

| 文件 | 证明什么 |
|---|---|
| `p5_3_3_more_2441.png` | 更多面板五组行（选集/比例/倍速 + 字幕「无外挂字幕」+ 音轨）+ 单抓手单表面 |
| `p5_3_3_audio_panel_2442.png` | 音轨面板：标题「音轨」、摘要「专线」、真实轨「音轨 1 / und · 立体声 · mp4a.40.2」带 ✓、单轨说明行 |
| `p5_3_3_subtitle_panel_2442.png` | 字幕面板打开态：还没有字幕 / 关闭字幕 / 内嵌字幕能力说明 / 外部字幕检索框 / 检索中态 / 从链接加载 / 字号 / 延迟 |
| `p5_3_3_subtitle_results_2442.png` | 检索**真实失败**：`加载失败：subtitle-network: search status=0`（危险色，脱敏） |
| `p5_3_3_subtitle_invalid_link_2442.png` | 直链校验：`只支持 http(s) 链接`，输入保留、面板不关 |
| `p5_3_3_subtitle_style_2442.png` | 字号 1.1× → 1.3×（连点两次真实生效） |
| `p5_3_3_subtitle_language_2442.png` | 字幕语言四档、当前「自动（优先中文）」带 ✓，滚动后抓手仍在 |
| `p5_3_3_source_log_excerpt_2442.txt` | 应用内诊断日志摘录（见 9.3） |

### 9.3 应用内诊断日志（真机，`source_03_b.log`）

```
2026-12-10T23:05:10.165210 SOURCE_03_B player.audio_panel load supported=true count=1 error=
2026-12-10T23:12:34.957157 SOURCE_03_B player.audio_panel load supported=true count=1 error=
2026-12-10T23:13:29.100194 SOURCE_03_B player.subtitle panel open kw=鬼影战士 pickable=true
2026-12-10T23:13:56.398843 SOURCE_03_B player.subtitle_panel search fail code=subtitle-network detail=search status=0
```

- `supported=true count=1` = 内核确实报告了音轨能力，且该片源只有 1 条轨道（与界面「只有一条音轨」一致）。
- `pickable=true` = 当前集有可应用的播放回调，面板据此启用候选（与 B15 一致）。
- 检索失败是**真实的网络/接口失败**（`status=0`），不是 UI 造出来的假错误。

### 9.4 真机发现并修复的缺陷

| # | 现象 | 根因 | 修复 |
|---|---|---|---|
| 1 | 音轨面板单轨提示写「这条片源只提供单一清晰度」 | 沿用旧 `player.p51` 的清晰度口径 | 七语改音轨口径（「这个片源只有一条音轨，没有可切换的轨道」），2442 复验 |

### 9.5 NOT TESTED / PARTIAL

| 项 | 状态 | 原因 |
|---|---|---|
| TalkBack 实际播报 | NOT TESTED | 该 build 的 Flutter 语义树对 `uiautomator` 不可见（dump 仅 3.6KB），只能用 widget 语义断言替代 |
| 真机音轨**切换成功**路径 | NOT TESTED | 本次验的三条片源都是单音轨（`count=1`），没有可切的第二条；切换/失败/竞态由 A2/A3/A4/A5 用真实 `PlayerTracks` 形状覆盖 |
| 真机字幕**成功加载** | NOT TESTED（本阶段） | 本次检索接口真实失败（`status=0`），历史日志有 `SUBTITLE ok … cues=1299` 说明链路本身可用；成功路径由 B4/B9 覆盖 |
| 字体放大真机 | NOT TESTED | 仅 1.6× widget 用例（C3），未在系统字体设置下复测 |
| 浅色面板 | PARTIAL | 面板固定深色是设计决定（视频语境），仅验证渲染不崩（C2） |
| 外屏 / 半折叠 | NOT TESTED | 本阶段不涉及布局改动，留 P5-5 |
