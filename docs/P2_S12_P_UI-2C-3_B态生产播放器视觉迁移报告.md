# P2-S12-P · UI-2C-3 · B 态（折叠横屏）生产播放器视觉迁移报告

- 日期：2026-11-04
- 设备：SM-W9025（Samsung W25 / Fold6，Android 15，物理 1856×2160 @420dpi，arm64-v8a）
- 基线：`7c90393`（UI-2C-2 收口）／窗口策略 `ea0227b`／视觉依据 `bf4f5a7`（UI-1 定稿）／数据接线 `4f55645`（UI-2C-1）／主题 `8a20bae`（UI-2B-2）
- 范围：**只做 B 态（`PlayerLayoutState.foldedLandscape`）**，A/C/D 保持 UI-2C-2 之后的既有控件不动；不做 UI-2C-4。

---

## §0 结论与判定表

B 态已按 UI-1 Cinema×Expressive 落到真实生产播放页：全部控件挂在 `PlayerFacade` / `PlayerSnapshot` / `PlayerAspectMode` / 真实 `Vod`·`EpisodeGroup`·`RouteContext` 上，没有 `M3_UI_PROTO`、没有 Proto 演示模型、没有假线路/假缓冲/装饰按钮。A/C/D 三态经实测未被污染。

| # | 验收项 | 判定 | 关键证据 |
| --- | --- | --- | --- |
| 1 | B 态新视觉生效 | **PASS** | `UI2C3_21_B_controls.png`、`UI2C3_22_B_seek.png`、`UI2C3_20_B_hidden.png` |
| 2 | 播放/暂停/seek/倍速/比例真实可用 | **PASS** | 日志 `PLAYER phase playing -> paused`、`PLAYER seek relative delta=10000 from=61694 to=71694`、`PLAYER speed want=1.5 got=1.5 ok=true`、`PLAYER aspect want=ratio16x9 got=ratio16x9`、时间轴点按 `PLAYER save pos=6767713 dur=7056768`（95.9%） |
| 3 | 控件显隐与动效 | **PASS** | `PlayerMotion`（220/160ms）+ `_ChromeFade`（AnimatedOpacity + AnimatedSlide ±0.04）；隐藏态只剩左下真实 `pos / dur` |
| 4 | 播放/缓冲/错误来自真实 Snapshot | **PASS（错误）/ PARTIAL（缓冲）** | `PLAYER phase buffering -> paused -> playing`；错误 `vx: Source error` 真实透传到状态层；缓冲胶囊在 B 态画面内有出现，但受网络抖动影响未能稳定截图 |
| 5 | 线路/选集非假数据 | **PASS** | 顶栏「选集 · 1」与底栏「线路 · 线路1」均来自 `vod.episodeGroups` 匹配；无 `episodeGroups` 的历史记录下**入口整条隐藏**（`UI2C3_21_B_controls.png` 无选集胶囊） |
| 6 | 切窗口不重建 Controller | **PASS** | A→B 期间只有 `PLAYER window …` 一条，无 `PLAYER stage create` |
| 7 | 返回详情方向正常 | **PASS** | 退出后无方向锁残留；`UI2C3_09_back_detail.png` 详情页随窗口尺寸 |
| 8 | 巴士动漫实播回归 | **PASS** | `HOME[Dm84] rawLen=9510`、`PLAYER init ok dur=1:32:05.160000 size=1920x800 aspect=2.4`、A 态旧控件与错误卡均正常（`UI2C3_10_A_legacy.png`） |

**不得升级的两条**（沿用 UI-2C-2 结论）：
- 物理折叠（真铰链）**BLOCKED** —— adb 无法驱动铰链，真机 `displayFeatures` 返回空列表，B 态判定走 `size`/ratio 兜底，日志 `folds=unknown`。
- 错误页退出**仍为 PARTIAL** —— UI-2C-3 期间未重新构造“错误页 → 退出 → 旋转”这一条独立复现，结论只来自 UI-2C-2 的真机记录与代码路径。

---

## §1 边界（做了什么 / 没做什么）

**做了**：B 态视觉层新增与接线、三个 P3 修复、真实数据映射、B 态动效与隐藏态。

**没做**（明确声明）：
- 未改 A/C/D 的控件与布局；
- 未改播放源、解析、HTTP/headers、Quark、Kernel、`M3_KERNEL_ROUTES`、站点配置、Legacy、数据源/缓存/缓冲/转码/重试；
- 未新建 `ThemeData`，未引入第二套色板；
- 未改窗口驱动方向策略（全仓仍只有两处 `setPreferredOrientations(const [])`：`player_stage.dart` dispose、`player_view.dart` 错误页）；
- 未开放 Debug 原型入口，未依赖 `M3_UI_PROTO`。

---

## §2 改动清单

### 新增（5 个文件，927 行）

| 文件 | 行数 | 职责 |
| --- | --- | --- |
| `lib/ui/player/layouts/player_landscape_layout.dart` | 258 | B 态布局合成：画面 + 顶栏 + 中央控制 + 拖动预览 + 底栏 + 状态层 + 隐藏态提示；不持有 controller、不发命令 |
| `lib/ui/player/widgets/player_top_bar.dart` | 242 | 顶栏：返回、片名、副标题（集名·线路·观看状态）、比例胶囊、选集胶囊、锁定；锁定态只留解锁 |
| `lib/ui/player/widgets/player_center_controls.dart` | 134 | 中央 -10s / 播放暂停 / +10s，主键用 `ColorScheme.primary` |
| `lib/ui/player/widgets/player_timeline.dart` | 253 | 自绘时间轴：已播/已缓冲/未播三段 + 拖动气泡（真实预览时间）+ 点按提交 |
| `lib/ui/player/widgets/player_status_overlay.dart` | 41 | 状态层：`PlayerPhase` → 缓冲胶囊 / 错误卡 / 结束卡，`AnimatedSwitcher` 180ms |

### 修改（5 个文件，+438 −12）

| 文件 | 变化 | 说明 |
| --- | --- | --- |
| `lib/ui/player/widgets/player_bottom_controls.dart` | +212 | 追加 `PlayerCinematicBottomBar`（时间轴行 + 线路/选集/倍速/全屏）；原 `PlayerBottomControls` 未动（A/C/D 在用） |
| `lib/ui/player/widgets/player_stage.dart` | +153 | `_cinematicStage()` 分支、`_seekRelative`、`_cycleAspect`、`_layoutSubtitle`、`_episodeCount`、`_seekPreviewTimer`；A/C/D 分支原样保留 |
| `lib/ui/player/player_window.dart` | +50 | 三个 P3 修复（见 §5） |
| `lib/ui/player/player_theme.dart` | +27 | 新增 `PlayerMotion` 动效常量，`PlayerTokens` 字段未改语义 |
| `lib/ui/player/player_view.dart` | +8 | `part` 列表登记 5 个新文件 |

`git diff --stat`（已跟踪文件）：5 files changed, 438 insertions(+), 12 deletions(-)。

---

## §3 数据映射（每个元素 → 真实来源，无假数据）

| 界面元素 | 真实来源 | 备注 |
| --- | --- | --- |
| 画面 | `PlayerFacade.controller`（唯一 `VideoPlayerController` 持有者） | B 态只把 controller 传进 `PlayerVideoSurface` |
| 播放/暂停 | `PlayerSnapshot.isPlaying` → `facade.play()/pause()` | 中央主键，A/C/D 底栏键不复用 |
| 时间轴位置 / 时长 | `PlayerSnapshot.position / duration` | `hasDuration` 为假时不画可交互轨道 |
| 缓冲段 | `PlayerSnapshot.bufferFraction`（源自 `value.buffered.last.end`） | 时间轴第二层色，顺序钳制不反向 |
| 拖动预览 | `_seekPreview`（舞台层 state） | 气泡显示真实目标时间，松手 `facade.seekTo` |
| -10s / +10s | `facade.seekTo(position ± 10s)`，clamp 到 `[0, duration]` | 日志 `PLAYER seek relative delta=… from=… to=…` |
| 倍速 | `PlayerSnapshot.playbackSpeed` ← `setPlaybackSpeed` | 菜单 0.5/0.75/1/1.25/1.5/2/3，回读校验 |
| 比例 | `PlayerAspectMode`（`ValueListenable`） | 顶栏胶囊循环 `自适应→16:9→4:3→充满` |
| 片名 / 集名 | `widget.vodName` / `widget.episodeName` | 副标题 `集名 · 线路 · 观看状态`，不拼成一句话 |
| 线路 | `widget.flag`（站点真实 flag） | 底栏「线路 · 线路1」；不再出现「线路 线路1」重复 |
| 选集数 | `vod.episodeGroups` 中 `group.flag == widget.flag` 的集数 | 拿不到就是 0，**入口隐藏**而非显示假数字 |
| 当前集高亮 | `episodeId` → `_EpisodeSheet.currentEpisodeUrl` | UI-2C-1 已修，日志 `matched=true index=0` |
| 观看状态 | `EpisodeWatchInfo`（`watched / inProgress / unwatched / unknown`） | 只在 `progress > 0.005` 时写百分比；`unknown` 不写 |
| 错误文案 | `PlayerSnapshot.errorDescription` | 原样透传（例：`Video player had error vx: Source error`） |
| 锁定 | 舞台层 `_locked` | 锁定态只留解锁键，其余 chrome 全部收起 |

---

## §4 B 态结构

```
PlayerStage.build
└─ window = PlayerWindowInfo.of(size, orientation, folds, physicalSize, source)
   └─ layout == foldedLandscape ?
      ├─ 是 → ValueListenableBuilder<PlayerAspectMode> → PlayerLandscapeLayout
      │        Stack[
      │          video (PlayerVideoSurface, 同一 controller),
      │          if(!chrome) 左下 pos/dur 极简提示,
      │          _ChromeFade(top): PlayerTopBar,
      │          Center(_ChromeFade): PlayerCenterControls（ready && !locked）,
      │          拖动预览胶囊（Alignment(0,-0.45)）,
      │          _ChromeFade(bottom): ValueListenableBuilder<PlayerSnapshot> → PlayerCinematicBottomBar,
      │          PlayerStatusOverlay(phase) ]
      └─ 否 → 既有 Stack（PlayerTopControls / PlayerBottomControls / 胶囊 / 错误卡）
```

- `_persistent = phase ∈ {failed, ended}`：失败/结束时控制层强制常显，避免用户被卡在全屏画面里。
- 动效：`PlayerMotion.enter=220ms / exit=160ms / status=180ms`，曲线 `easeOutCubic / easeInCubic`，位移 ±0.04（约 14dp 视觉量级的百分比写法，避免不同窗口高度下漂移）。
- 折叠沟槽：仅当 `window.hasHinge` 为真时把沟槽宽度对称加到顶栏/底栏内边距；`folds=unknown` 时沟槽为 0。

---

## §5 三个 P3 修复

| P3 | 问题 | 修法 | 证据 |
| --- | --- | --- | --- |
| P3-1 | `fallbackReason` 被 `no-display-feature:window-driven` 覆盖，侧栏诊断丢失 | 拆成两个独立字段：`fallbackReason`（只放侧栏判定，如 `rail-not-fit:span=…`）与 `hingeNote`（放折叠特征缺失说明）；`tag` 同时输出 `rail=`/`hinge=` | 日志 `layout=B rail=0 hinge=no-display-feature:window-driven` |
| P3-2 | 方形窗口判横竖用 `MediaQuery.orientation`，与 UI-1 的 `width >= height` 口径不一致 | `PlayerWindowInfo.of()` 内改为 `final bool landscape = size.width >= size.height;`，`isLandscape` 同步按 size | 1066×609 → `layout=D`；1066×1142 → `layout=C`（与 UI-1 规则一致） |
| P3-3 | 窗口日志无法区分真机与工具改尺寸 | 新增 `source`（`fullscreen` / `inset`）与 `physicalSize`：舞台比较 `View.physicalSize / dpr` 与 `MediaQuery.size`（差 < 1.5 视为 fullscreen） | 日志 `src=fullscreen phys=914x342` |

**局限（写入代码注释）**：Flutter 侧只能判断"窗口是否等于物理屏"，无法区分"真机折叠"与"用 `wm size` 改尺寸"。所以 `src` 是**充分不必要**的辅助信号：真机折叠一定 `folds=hinge`，而工具改尺寸只能伪造尺寸、伪造不了折痕。

---

## §6 主题与"视频不被滤镜影响"

- 复用 `PlayerTokens.of(context)` 的三层策略：画面层（`canvas/scrimTop/onMedia/track`）中性、交互层（`accent/onAccent/accentContainer`）跟随 `ColorScheme`、面板层（`panelSurfaceStrong/onPanel`）随明暗。
- 视频区**零滤镜**：`PlayerVideoSurface` 只有亮度遮罩（纯黑 alpha），B 态没有给画面加任何 decoration/gradient/colorFilter；scrim 只存在于顶栏/底栏渐变内。
- 浅色主题下视频区仍是沉浸黑（`tokens.canvas`），面板层转浅——与 UI-2B-2 的结论一致，未新建第二套 ThemeData。

---

## §7 真机验收记录

设备 `SM-W9025`，包 `com.m3catvod` `versionCode=2001` `arm64-v8a`。窗口通过 `wm size` 切换（`wm size reset` 复位），真机物理尺寸 1856×2160。

### 7.1 窗口与四态隔离

| 场景 | 日志 | 结论 |
| --- | --- | --- |
| A（物理竖屏） | `w=707 h=822 orient=portrait src=fullscreen phys=707x822 folds=unknown layout=A rail=0 hinge=no-display-feature:window-driven` | 旧控件（`UI2C3_10_A_legacy.png`） |
| B（2400×900） | `w=914 h=342 orient=landscape src=fullscreen phys=914x342 layout=B rail=0` | 新 Cinema 控件 |
| C（2800×3000） | `w=1066 h=1142 orient=portrait layout=C rail=0` | 旧控件（`UI2C3_12_C_legacy.png`） |
| D（2800×1600） | `w=1066 h=609 orient=landscape layout=D rail=380R` | 旧控件（`UI2C3_13_D_legacy.png`） |

四态期间**无 `PLAYER stage create`**：A→B 只新增一条 `PLAYER window`，说明 controller 与播放会话未被重建。

### 7.2 B 态真实交互

- 暂停：中央主键 → `PLAYER phase playing -> paused`。
- 快进：`-10/+10` → `PLAYER seek relative delta=10000 from=61694 to=71694`，随后 `PLAYER save pos=71694 dur=5525160`。
- 时间轴点按：`PLAYER save pos=6767713 dur=7056768`（95.9%，与点击位置吻合；拖尾预览气泡显示 `1:52:46`，见 `UI2C3_22_B_seek.png`）。
- 倍速：`PLAYER speed want=1.5 got=1.5 ok=true`，底栏显示 `1.5x`。
- 比例：`PLAYER aspect want=ratio16x9 got=ratio16x9`、`ratio4x3`；B 态下画面出现对应信箱边（`UI2C3_08_B_locked.png` 为 4:3）。
- 选集：`PLAYER episodes sheet flag=线路2 current=/p/6277-2-1.html matched=true index=0 total=1`；无 `episodeGroups` 的历史记录时选集入口隐藏。
- 锁定：锁定后 `UI2C3_08_B_locked.png` 只剩右上解锁键。
- 隐藏态：`UI2C3_20_B_hidden.png`，只剩左下 `pos / dur`。
- 缓冲：`PLAYER phase buffering -> paused -> playing`（seek 触发的真实缓冲）。

### 7.3 退出与回归

- 退出：`PLAYER stage dispose id.len=16 phase=paused`，其后 13s `logcat -s flutter` **零 `PLAYER` 输出**（无残留保存）。
- 返回详情：`UI2C3_09_back_detail.png`，详情页随窗口尺寸，无方向锁。
- 巴士动漫实播：`HOME[Dm84] rawLen=9510` → `PLAYER init ok dur=1:32:05.160000 size=1920x800 aspect=2.4`。

### 7.4 截图索引（`D:\Programs\DeepSeek Harness\ANDMD3\`）

| 文件 | 内容 |
| --- | --- |
| `UI2C3_20_B_hidden.png` | B 态隐藏态（只剩极简 `pos/dur`） |
| `UI2C3_21_B_controls.png` | B 态三区控件（顶栏/中央/底栏），副标题「高清 · 线路1」，无重复比例胶囊 |
| `UI2C3_22_B_seek.png` | B 态时间轴点按后的真实进度 + 预览气泡「1:52:46」 |
| `UI2C3_05_B_speed_menu.png` | B 态倍速菜单（1.0x 命中） |
| `UI2C3_06_B_episodes.png` | B 态选集面板（线路 chips + 当前集高亮） |
| `UI2C3_08_B_locked.png` | B 态锁定后只剩解锁键 |
| `UI2C3_17_B_buffering.png` | B 态播放中 + 真实副标题「高清 · 线路 线路1 · 已看 0%」（旧构建，副标题重复已在本次构建修正） |
| `UI2C3_10_A_legacy.png` / `_12_C_legacy.png` / `_13_D_legacy.png` | A/C/D 仍是既有控件（未污染） |
| `UI2C3_09_back_detail.png` | 退出后详情页随窗口 |
| `UI2C3_15_history.png` / `UI2C3_19_now.png` | 测试路径留痕 |

---

## §8 构建与产物

- `flutter analyze lib/ui/player` → **No issues found!**
- 构建：`flutter build apk --release --split-per-abi --target-platform android-arm64`
- 产物：**16,952,891 B**
- SHA-256：**`01CBA33F78CFB2894BACA701F9E890512EE3B43E64A5C8D42C14562448F5D1C1`**
- 设备安装：`adb install -r` → `Success`；`versionCode=2001`，`primaryCpuAbi=arm64-v8a`
- **回拉校验**：`adb pull /data/app/…/base.apk` → 16,952,891 B，SHA-256 与构建产物**逐字节一致**。
- 设备状态复位：`wm size reset`、`accelerometer_rotation=1`、`user_rotation=0`。

---

## §9 未覆盖与风险

1. **物理折叠（真铰链）BLOCKED**：adb 无法驱动铰链；真机 `displayFeatures` 为空 → `folds=unknown`。B 态判定在真机折叠设备上只会由 `size` 比例兜底，铰链沟槽逻辑仅经代码路径审查。
2. **错误页退出仍 PARTIAL**：本次未独立复现“错误页 → 退出 → 旋转”，沿用 UI-2C-2 结论。
3. **B 态浅色主题截图未补**：配色走 `PlayerTokens`（已由 UI-2B-2 在 A 态验证浅/深切换），B 态未单独再拍一组。
4. **缓冲胶囊未稳定截图**：缓冲由网络抖动触发，日志已证 `phase buffering`，画面内胶囊受时序影响未稳定捕获。
5. **时间轴拖动手势**（按住拖动 vs 点按提交）只验证了点按路径；两者共用同一 `onPreview/onCommit`，但拖动路径未单独实测。
6. `_ChromeFade` 位移用 `AnimatedSlide(±0.04)`（相对自身尺寸），不同窗口高度下绝对位移会略有差异，属设计取舍。

---

## §10 回滚

```bash
git revert <本报告所在提交>
# 或
git checkout 7c90393 -- lib/ui/player
```

回滚后 B 态回到 UI-2C-2 的既有控件，A/C/D 不受影响（本次未改它们的代码路径）。

---

## §11 交付自检

- [x] B 态视觉迁移，A/C/D 未动且实测未污染
- [x] 所有交互打真实 `PlayerFacade` / `PlayerSnapshot`
- [x] 无 `M3_UI_PROTO`、无 Proto 演示数据引用
- [x] 三个 P3 已修，并写清 P3-3 的固有局限
- [x] Release 可构建、可安装、回拉哈希一致
- [x] `flutter analyze lib/ui/player` 0 issue
- [x] 截图与日志索引齐备
- [x] BLOCKED/PARTIAL 未升级
