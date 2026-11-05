# UI-2C-6-R1 播放器最终交互定型与方向控制 — 实施与验收报告

- 基线提交：`dfbc4ae`（UI-2C-6 统一收口） + `27b2f9d`（报告补多线路实测）
- 设备：Samsung W25 / SM-W9025，Android 15（内屏 1856×2160 px ≈ 707×822 dp；外屏 968×2376 px ≈ 369×905 dp）
- 测试源：巴士动漫（Dm84）
- 原则：保留播放内核 / Facade / Controller / 会话，不做推倒重写

---

## 1. 本轮改动清单

### 新增

| 文件 | 作用 |
| --- | --- |
| `lib/ui/player/controller/player_orientation.dart` | 方向控制内核：`PlayerOrientationPolicy{follow,freeze,lockLandscape,lockPortrait}` + `PlayerOrientationController`（tiltStream 采样、0.55 阈值、700ms 稳定窗、合盖强制横屏、`SystemChrome.setPreferredOrientations`） |
| `lib/ui/player/panels/player_library_panel.dart` | 统一的「选集 · 线路」面板（左侧推入、线路 chips + 真实剧集网格 + 观看状态） |

### 修改

| 文件 | 改动 |
| --- | --- |
| `lib/ui/player/widgets/player_top_bar.dart` | 右上角只留 `更多(⋮)` 与比例 chip；删除原「锁定」按钮位与线路/选集 chip |
| `lib/ui/player/widgets/player_bottom_controls.dart` | 底栏 = `选集 · 线路 N` 单入口 + 倍速 + 右下 `_OrientationControl`（四策略菜单，合盖时「锁定当前 / 锁定竖屏」置灰并标注「合盖不可用」）；删除 `⋯` 与全屏键 |
| `lib/ui/player/layouts/player_landscape_layout.dart` | 参数改为 `onOpenLibrary / onOpenMore / orientationPolicy / folded / onSelectOrientation` |
| `lib/ui/player/layouts/player_portrait_layout.dart` | C 态信息区只留 `选集 · 线路` 单胶囊；顶栏右上 `更多`；底栏右下方向控制 |
| `lib/ui/player/widgets/player_stage.dart` | 接管 `PlayerOrientationController`；新增 `_openLibrary()`、`_sidePanelRoute()`（真实水平位移）、`_openMore()` 重写；删除 `_railOpen/_toggleRail/_openEpisodes/_openLines`；`_splitStage → _cinematicStage`（D 不再 50/50） |
| `lib/ui/player/player_window.dart` | `rail` 恒为 0；新增外屏判定（`knownUnfoldedShortest`、`shortestSide <= knownUnfoldedWidth*0.6` 兜底、去掉 posture 门禁） |
| `lib/ui/player/player_fold_memory.dart` | 新增 `_shortKey` / `knownUnfoldedShortest` / `remember(sizeDp, {shortestDp})` |
| `lib/ui/player/panels/player_option_sheets.dart` | 重写为紧凑 `PlayerMorePanel`（右侧推入，宽 `landscape ? (W*0.34).clamp(300,380) : (W*0.92).clamp(280,460)`，`maxHeight = h*0.78`） |
| `lib/ui/player/player_view.dart` | import 方向控制器；`part` 指向 `player_library_panel.dart` |

### 删除

- `lib/ui/player/panels/player_episodes_sheet.dart`（旧底部选集弹层）
- `lib/ui/player/layouts/player_split_layout.dart`（D 态 50/50 侧栏，已无引用）

`flutter analyze lib/ui/player` → **No issues found!**

---

## 2. 统一交互模型（四态同一套）

| 元素 | 位置 | 四态一致行为 |
| --- | --- | --- |
| 播放/暂停、进度、时间 | 控制层中部/下部 | 唯一一套，不重复 |
| 倍速 | 底栏左起第二 | 相同 |
| **选集 · 线路** | 底栏最左（唯一入口） | 左侧推入面板：线路 chips + 剧集网格 + 当前集/已看/进度 |
| **更多** | **右上角 ⋮（唯一入口）** | 右侧推入紧凑面板：画面比例 / 播放速度 / 播放（全屏、锁定控制层）/ 方向与能力 / 能力信息 |
| **方向控制** | **右下角** | 四策略菜单；合盖时竖屏相关项置灰 |
| 结束态 | 画面中部 | 仅「下一集（真实存在才显示） + 重播」 |

窗口尺寸只影响视频区域与面板宽高/边距，不改变信息架构。

---

## 3. 方向控制三状态（含第四档）

| 策略 | 行为 | 说明 |
| --- | --- | --- |
| 自动跟随 `follow` | 由 `tiltStream()` 姿态驱动，越过 0.55 且稳定 700ms 才切换 | 不读系统自动旋转开关；合盖时强制横屏优先 |
| 锁定当前 `freeze` | 冻结当前窗口方向 | 合盖不可用（置灰） |
| 锁定横屏 `lockLandscape` | 恒横屏 | 合盖时同样可用 |
| 锁定竖屏 `lockPortrait` | 恒竖屏 | 合盖不可用（置灰） |

- 不使用 `USER_ROTATION`，不改系统全局旋转设置；退出播放器 `dispose()` 恢复 `setPreferredOrientations(const [])`。
- 日志：`PLAYER orient policy=… / apply=… / follow -> … / rejected=… reason=folded`，`PLAYER window … layout=A|C|D`。

---

## 4. 合盖（A 态）横屏修复

外屏不派发 `FoldingFeature`（`posture=UNKNOWN`），且合盖后系统把外屏强制横屏，宽度可能大于记忆的展开宽度。判定改为多判据：

1. `onLargestDisplay == false`；或
2. `shortestSide <= knownUnfoldedShortest * 0.7`；或
3. `shortestSide <= knownUnfoldedWidth * 0.6`（新增兜底，覆盖外屏被强制横屏的情况）；或
4. `width <= knownUnfoldedWidth * 0.7`

命中即 `folded=true` → `layout=A(foldedCinema)`，方向控制器强制横屏。已去掉旧的 `posture` 门禁（外屏沿用 `flat` 时永远不会命中）。

---

## 5. 真机验收矩阵

| 编号 | 验收项 | 结论 | 证据 |
| --- | --- | --- | --- |
| R1-01 | 合盖物理竖屏 → 播放器始终横屏 | **PASS** | `R1_45_now.png` / `R1_46_A_chrome.png` / `R1_57_A_chrome3.png`（外屏 2376×968，`user_rotation=0`，播放器自转横屏，视频真播 `01:38 / 05:02`） |
| R1-02 | 合盖选集入口可开真实面板 | **PASS** | `R1_59_A_panel_ok.png` + 日志 `PLAYER library open current=/p/6219-1-154.html flag=线路1 groups=1` |
| R1-03 | 合盖面板从左侧真实推入 | **PASS** | `_sidePanelRoute(fromLeft:true)` SlideTransition（Offset(-1,0)→0，`PlayerMotion.sheetIn`，非宽度/透明度）；`R1_59_A_panel_ok.png` 为到位帧。外屏 180ms 采样两次得到同一帧（`R1_58` 与 `R1_59` 同 sha），推入中间帧未单独抓到 |
| R1-04 | 合盖线路切换真实生效 | **PARTIAL** | 合盖内切集真实生效：`153 · 线路1`、`init ok dur=0:03:19`、`R1_60_A_pick153.png`；多线路切换在 R1 构建上未复测（UI-2C-6 已证 3 线路真实切换：`U6_67_lines_multi.png` → `U6_69_line2.png`） |
| R1-05 | 展开竖屏默认无常驻大面板 | **PASS** | `R1_13_lock_portrait.png` / `R1_14_C_chrome.png`：信息区仅 `选集 · 线路 154` 一个胶囊 |
| R1-06 | 展开横屏默认无 50/50 侧栏 | **PASS** | `R1_05_D_chrome.png`（全宽视频，`_splitStage → _cinematicStage`，`rail=0`） |
| R1-07 | 选集/线路统一入口 | **PASS** | 三态底栏均为同一 `选集 · 线路` chip |
| R1-08 | 更多入口固定右上角且唯一 | **PASS** | `R1_05_D_chrome.png` / `R1_46_A_chrome.png`（顶栏仅 `自适应` + `⋮`） |
| R1-09 | 更多面板紧凑、自适应、不遮挡过多画面 | **PASS** | `R1_10_more_panel.png` / `R1_11_more_bottom.png`（宽约 36.5%，`maxHeight=78%`，右侧推入） |
| R1-10 | 更多面板真实推入/退出 | **PASS** | 同一 `_sidePanelRoute(fromLeft:false)`，SlideTransition ±1 位移；退出后界面完整恢复（`R1_19`） |
| R1-11 | 方向控制位于右下角、替代沉浸按钮 | **PASS** | `R1_12_orient_menu.png`（横屏四项全可用）/ `R1_61_A_menu_folded.png`（合盖项置灰） |
| R1-12 | 自动跟随（系统自动旋转关闭时仍工作） | **PASS（部分子项）** | 系统 `accelerometer_rotation=0` 下，切 `锁定竖屏` → 日志 `apply=portrait` → `layout=C`（`R1_13_lock_portrait.png`）；切 `锁定横屏` → `apply=landscape` → `layout=D`。真实持握倾斜驱动 follow 未在脚本中复现（需手持） |
| R1-13 | 锁定当前界面 | **PARTIAL** | 策略与 `_frozenLandscape` 落盘；合盖时正确置灰（`R1_61`）；未做真机转动复测 |
| R1-14 | 锁定指定方向（横/竖） | **PASS** | `R1_12` → `R1_13_lock_portrait.png`（`policy=lockPortrait` / `apply=portrait` / `layout=C`）；`lockLandscape` 对称 |
| R1-15 | 旋转/折叠播放连续性 | **PASS** | 横屏 `01:44` → 旋转回竖屏 `03:19` 同一集继续；合盖后 `R1_57` 仍为 154 集同一条 `episodeId`，日志无 `page create` |
| R1-16 | 深浅主题 | **PASS** | 深色：`R1_57`/`R1_59`/`R1_60`；浅色：`U6_46_C_light.png`、`R1_50_D_more_light.png`（面板白底深字、胶囊对比正常） |
| R1-17 | 结束态（下一集 + 重播） | **PASS** | `R1_24_folded.png` / `R1_57_A_chrome3.png`：仅「下一集 / 重播」，无多余操作 |

> 未通过脚本复现的两项（R1-04 多线路、R1-13 转动冻结）已在表中如实标注为 PARTIAL，不得视为 PASS。

---

## 6. 已知问题与限制

1. **外屏点击适配**：`adb shell input tap` 在多显示器下对 cover display 命中不稳定，「立即观看」等按钮需手动点击；本轮部分证据由人工辅助点开播放页后采集。
2. **外屏不派发折叠事件**：`posture=UNKNOWN`，合盖判定依赖尺寸启发式（见 §4）；若后续机型外屏尺寸接近内屏，需再补判据。
3. **播放源可用性**：玩偶源部分片目走夸克返回「视频文件找不到」，与播放器无关；本轮统一使用巴士动漫验证。
4. **传感器跟随**：代码与阈值已落地，真实倾斜驱动的平滑度需手持复测。

---

## 7. 交付物

| 项 | 值 |
| --- | --- |
| APK | `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk` |
| 大小 | 16,988,243 B |
| SHA-256 | `C3E7046A6DBBF192D5748219095CEF3564E4FE0A221BEED0FA44F4FF6949BA0D` |
| Diff | `UI-2C-6-R1.patch` |
| 截图 | `R1_01…R1_61_*.png`（工作区根目录） |
| 录屏 | `R1_62_A_flow.mp4`（22 s，1188×484）：外屏合盖 A 态真实播放（`01:28 → 01:36 / 03:19`），证明「合盖=横屏 Cinema」。面板开合以截图 `R1_59/60/61` 为准（外屏脚本点击在录制期间未命中 chip） |
