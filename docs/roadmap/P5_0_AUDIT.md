# P5-0 播放器审计：现状、死代码台账与 16 项差距矩阵

> 只读审计（未改代码）。三路并行：布局/自适应、控件层、面板层。
> 基线：`HEAD 37cc6c4`（P4-6-R1），`origin/main a0ff32f`，ahead 16，工作区 23 行 P9。

## 0. 一句话结论

生产播放器**只有一条活跃链路**：`PlayerStage` → `RefPlayerStage`（`stage_v2/`）。`stage_v2` 之外的
`layouts/`、`player_top_bar`、`player_hud_bar`、`player_timeline`、`player_progress_bar`、
`player_center_controls`、`player_top_controls`、`player_bottom_controls`、`player_option_sheets`、
`player_library_panel`、`player_episode_grid`、`player_info_panel`、`controller/player_hud_actions`
合计约 **2 900 行不可达 UI**，是「同一能力多套实现」的根因。

P3/P4 的共享控件在播放器里**几乎没接上**：`ExpressiveEmptyState` 0 处、
`ExpressiveRefreshIndicator` 0 处、`ExpressiveChip` 仅选集面板 1 处、`ExpressiveButton` 面板层 0 处、
`showMazhaSheet` 仅选集 1 处、`ExpressiveControlGeometry` 0 处。

## 1. 活跃调用链（唯一）

| 能力 | 入口 | 落点 |
|---|---|---|
| 选集 | `player_stage.dart:1389 onSettings` → `:1172 _openRefMore()` → `:1201 RefMoreAction.episodes` | `:793 _openLibrary()` → `:810 showPlayerEpisodesSheet`（`RefPlayerStage` **无选集直达键**） |
| 更多 | `ref_player_stage.dart:337` | `player_stage.dart:1177 showModalBottomSheet` → `:1183 RefMoreSheet` |
| 音轨 | `ref_player_stage.dart:508` | `:1998 _openTracks` → `:2009 _sidePanelRoute` → `:2012 PlayerTrackSheet` |
| 字幕 | `ref_player_stage.dart:501` | `:2026 _openSubtitlePicker` → `:2044 MaterialPageRoute` → `SubtitlePicker`（**整页**） |
| 信息 | 无 | `player_view.dart:975` 构造 `PlayerMediaInfo`，唯一消费方是死分支 |
| 比例/倍速 | 更多面板内成行 | `ref_more_sheet.dart:78/85` |
| 进度/拖动预览 | `ref_progress.dart:22 RefProgressBar` | `player_stage.dart` 的 `_refStage` 内 |

窗口态分支：`player_stage.dart:1496 switch (window.layout)` 四个 case **全部**返回 `_refStage(window)`；
`_legacyStack`(`:1614`)、`_cinematicStage`(`:1738`)、`_portraitStage`(`:1851`)、`_splitStage`(`:1929`)
均无调用方。

## 2. 死代码台账（本轮不动，登记为 P5-6 清理项）

| 文件 | 行数量级 | 唯一引用 |
|---|---|---|
| `lib/ui/player/layouts/**`（landscape/portrait） | ~900 | 仅被四个 legacy builder 调用 |
| `lib/ui/player/widgets/player_top_bar.dart` | ~120 | 无 |
| `lib/ui/player/widgets/player_hud_bar.dart` + `controller/player_hud_actions.dart` | ~260 | 仅死 layout |
| `lib/ui/player/widgets/player_timeline.dart` | ~200 | 无 |
| `lib/ui/player/widgets/player_progress_bar.dart` | ~120 | 无 |
| `lib/ui/player/widgets/player_center_controls.dart` / `player_top_controls.dart` / `player_bottom_controls.dart` | ~380 | 死 layout |
| `lib/ui/player/panels/player_option_sheets.dart` | ~830 | `_openMore`(`:2075`) 死方法 |
| `lib/ui/player/panels/player_library_panel.dart` | ~330 | 零引用 |
| `lib/ui/player/widgets/player_episode_grid.dart` | ~200 | 零引用 |
| `lib/ui/player/widgets/player_info_panel.dart` | ~200 | 死 layout |
| `player_stage.dart:1614-1988` 四个 legacy builder | ~380 | 自身 |

约束：`player_stage.dart` 同时被 P9 未提交改动占用 → 清理必须逐 hunk 隔离，登记为 **P5-6**，
不在 P5-1..P5-5 顺手删。

## 3. 布局与自适应审计

| 检查项 | 实况 | 结论 |
|---|---|---|
| 半折叠判定 | `player_layout_decision.dart:175 resolvePosture`：windowSize + insets(`:179-182`)、`foldingState`、`foldingLineOrientation`(`:230-233`)、系统 `splitRatio`(clamp 0.35–0.7, `:183`) + 加速度计 | PASS |
| 铰链几何 | `hingeBounds` 只参与 validHinge/confidence(`:194-195`)，**不参与切分**；缺几何时 `hingeAssumed:true`(`:266-283`) | PARTIAL |
| 机型/设备 ID | 生产路径 0 命中（仅注释、日志 `player_stage.dart:643`、`aliyun_qr_login_view.dart:97` UA 串、`lib/dev/**`） | PASS |
| 镜面 | `ref_mirror.dart:47-59` 同一 video widget 二次挂载 + `Transform.flip(flipY)` + `scale 1.04` + `ImageFiltered(blur sigma 16, TileMode.decal)`；遮罩渐变 `0→dim*0.85` stops `[0,0.72,1]`(`:62-75`)；参数 `blurSigma 16 / dim 0.42 / fadeStart 0.02 / fadeEnd 0.72 / scale 1.04`(`:17-21`) | PASS（参数写死、无暂停降档） |
| Logo 尺寸 | `ref_logo.dart:232 kPlayerLogoBarFraction = 1/3`、`:235-238 playerLogoVisibleWidth(barWidth) => barWidth/3`；`barWidth` 是进度条 Expanded 实测宽（差值 >0.5dp 才更新） | PASS |
| Logo 锚点 | `ref_player_stage.dart:394-403` `Align.centerLeft` + `Padding(left:2,bottom:6)` → **左上**，任务要求右上 | 待改（P5-5） |
| 进度条取色 | `ref_progress.dart:203-205` `LinearGradient[primary, tertiary]`，轨道 `0x38FFFFFF`（自研 palette，非 M3 动态色） | PARTIAL（P5-4） |
| 无 Logo 配色 | `PlayerPalette.white`；注释「海报取色已经从播放器彻底移除」→ **「无 Logo 用海报主色」当前不存在** | 待补（P5-5） |
| 横屏独立 | `RefStageMode.full`(`:187-233`) 与 `split`(`:122-185 Expanded flex=splitRatio*1000`) 并列分支，非旋转 | PASS |
| 短高度/外屏 | `_Controls` 固定 `fromLTRB(8,6,8,0)`、底部 18/0/18/8；高度 ≲360dp 会压画面 | PARTIAL（P5-5） |
| 侧栏死代码 | `player_window.dart:414 const double rail = 0;` | 记录 |

## 4. 控件层审计

- `_IconButton`(`ref_player_stage.dart:585`)：`Semantics` + `MotionPressable(restRadius: touch/2, pressedRadius 字面量, haptic:true)` + `AnimatedSwitcher(Fade+Scale 0.86→1)`；`Semantics` 与 `semanticLabel` **双份 label**；无 disabled/selected/loading；`compact ? 40 : 48`。→ P5-1 已换 `ExpressiveIconButton`。
- 触觉合规：播放器内 30 处，23 处已 `unawaited`；活链路缺口 `ref_progress.dart:86 snap()`、`:88 selection()`、`player_stage.dart:736`（`_startBoost` press）→ P5-4。
- 无障碍硬伤：进度条命中高 `ref_progress.dart:147 height: 28`（<48）且无 `Semantics`；`_PlayerLevelHud`(`player_stage.dart:2307-2380`) 无语义；`player_timeline.dart:133-177` 无语义。
- Material 残留（多在死链）：`player_top_controls.dart:55/84/92`、`player_bottom_controls.dart:51/69/82/97`、`player_progress_bar.dart:37/54`、`player_hud_bar.dart:87`、`player_error_view.dart:155`、`player_stage.dart:1177 showModalBottomSheet`、`:2044 MaterialPageRoute`。

## 5. 面板层审计

| 面板 | 文件:行号 | 打开方式 | 共享控件 | 结论 |
|---|---|---|---|---|
| 选集（生产） | `panels/player_episodes_sheet.dart:9` | `showExpressiveSheet:21 → showMazhaSheet`；`DraggableScrollableSheet 0.52/0.26/0.92` | `ExpressiveChip(role: choice)`:125、`MotionPressable`:157、已看细条 `:193`、`ExpressiveHaptics.press()`:20 | **KEEP**（全播放器唯一 Chip 调用点） |
| 音轨 | `panels/player_track_panel.dart:9` | `_sidePanelRoute`(`player_stage.dart:820`) | Material `InkWell` 行 `:215`；三态裸 `Text`(`:135-174`)；`selection()`:71 | **ADAPT**（P5-3） |
| 字幕 | `widgets/subtitle_picker.dart:18` | `MaterialPageRoute`(`:2044`)，`Scaffold`+`AppBar` | Material `TextField` + `FilledButton.tonal('加载')`:188、`ExpressiveLoadingIndicator`:199、自绘 `_hint:225`、**无 haptic** | **REWRITE**（P5-3） |
| 更多（生产） | `stage_v2/ref_more_sheet.dart:32` | `showModalBottomSheet`(`:1177`) | 自绘行 `MotionPressable`:202；硬编码色 `0xF2101012`/`0x14FFFFFF`/`0xF2FFFFFF`:54-59；`haptic:true`:207,296 | **ADAPT**（P5-3） |
| 倍速 | `ref_more_sheet.dart:78`（死实现 `player_option_sheets.dart:486` 有 0.5–3x 胶囊） | 更多面板内成行 | 自绘行 | **ADAPT**（P5-3：档位胶囊） |
| 画面比例 | `ref_more_sheet.dart:85` | 同上 | `MotionPressable`:202 | **KEEP**（缺档位列表） |
| 清晰度 | 无面板 | 无入口 | `player_hud_actions.dart:101` 仅有 `qualityLabel` 字符串 | **ADD/VERIFY**（需视频轨接口，P5-3） |
| HDR | 无面板 | 无入口 | `kHudReasonHdrAwaitB3`(`:57`) 恒 disabled | **VERIFY**（等内核探测） |
| 信息 | `widgets/player_media_info.dart:14` | 无（唯一消费方已死） | `ExpressiveStatusPill`:150 | **ADD**（P5-6） |
| 旧更多 | `panels/player_option_sheets.dart:11` | `_openMore` 死方法 | `_SheetChip`:486 等自绘 | 删除（P5-6） |
| 片库/选集网格/简介 | `player_library_panel.dart:11`、`widgets/player_episode_grid.dart:11`、`player_info_panel.dart:11` | 零引用或死 layout | `GestureDetector` 手拼 chip | 删除（P5-6） |

## 6. 假功能 / 静默失效清单

| 位置 | 现象 |
|---|---|
| `player_episodes_sheet.dart:17-19` | `groups.isEmpty` 直接 `return`，无空态 |
| `player_stage.dart:2029-2031` | `onPickSubtitle == null` 静默 return |
| `player_stage.dart:795-801` | `_openLibrary` 条件不满足只 `sourceLog` 后 return |
| `player_stage.dart:1187` | `hasEpisodes` 恒 `true` → 「选集」行假可用 |
| `player_view.dart:796 _openEpisodeSheet` | 零调用点 |
| `player_view.dart:975` | `PlayerMediaInfo` 每帧构造，现网永不显示 |
| `player_hud_actions.dart:99-111` | 清晰度只是字符串、HDR 恒 disabled（诚实禁用） |
| `lib/ui/player/**` | `SnackBar`/`ScaffoldMessenger` **0 命中** → 问题表现为「静默无响应」 |

## 7. 16 项差距矩阵（决策与归属子阶段）

| # | 项 | 现状 | 决策 | 子阶段 |
|---|---|---|---|---|
| 1 | 页面结构 / 控制层 | `RefPlayerStage` 单层 Stack，控件两档（compact/正常） | ADAPT | P5-2 / P5-5 |
| 2 | 全部按钮及反馈 | 图标键自绘 `_IconButton`；中央三键 15s | REWRITE→已 REUSE `ExpressiveIconButton`，seek 改 10s | **P5-1（本轮）** |
| 3 | loading/disabled/selected/pressed | 三者缺失 | ADD（三态 getter） | **P5-1（本轮）** |
| 4 | Sheet / Drawer / 菜单 | 三种路由并存 | ADAPT（收敛 `showMazhaSheet`） | P5-3 |
| 5 | 进度条拖动预览 | 有预览气泡实现，命中高 28dp、无语义 | VERIFY + ADAPT | P5-4 |
| 6 | 亮度/音量/进度手势 | 已有状态机，触觉未 `unawaited` | VERIFY | P5-4 |
| 7 | 锁定/解锁 | 有键，无 selected 语义 | ADAPT | **P5-1（选中态）/ P5-6** |
| 8 | 半折叠 ↔ 横屏 | 两模式独立；Logo 锚点左上 | ADAPT | P5-5 |
| 9 | 字幕 | 整页路由、Material 控件、无 haptic | REWRITE | P5-3 |
| 10 | 音轨/清晰度/HDR/比例 | 音轨可用（Material 行）；清晰度无入口；HDR 禁用；比例循环 | ADAPT/ADD/VERIFY | P5-3 |
| 11 | 选集/切源/刷新 | 选集 KEEP；刷新（重解析）存在 | VERIFY | P5-3 / P5-6 |
| 12 | 播放/解析/网络失败 | 有 `player_error_view`，走 Expressive 按钮 | VERIFY | P5-6 |
| 13 | Loading / 空 / 错误 | 面板层各写各的 | ADAPT（`ExpressiveEmptyState`） | P5-3 / P5-6 |
| 14 | 播放记忆/跳片头尾/倍速/PiP/投屏 | 记忆与倍速真实；片头尾存在；PiP/投屏无实现（不得造假） | VERIFY / NOT EXIST | P5-6 / P5-7 |
| 15 | 触觉与 Reduced Motion | 30 处触觉；`reduceMotionOf` 已用于 stage 动画 | VERIFY | P5-2 / P5-7 |
| 16 | 深浅色/动态色/无障碍 | 播放器用自研 palette；进度条命中不足 | ADAPT | P5-4 / P5-5 / P5-7 |

## 8. 本轮（P5-1）实际改动边界

- 新建 `lib/ui/expressive/expressive_icon_button.dart`（唯一图标按钮入口，三态 getter + Geometry + 触觉语义）。
- `lib/ui/player/stage_v2/ref_player_stage.dart`：`_IconButton` 改为薄适配层；中央三键 seek 15→10；锁定键 `selected`。
- `lib/ui/player/stage_v2/ref_glyph.dart`、`ref_more_sheet.dart`：15s 字形改 10s。
- `test/ref_player_ui_test.dart` 相应断言更新；新增 `test/p5_1_icon_button_test.dart`。
- 不做：面板重写（P5-3）、进度条（P5-4）、布局（P5-5）、死代码删除（P5-6）。
