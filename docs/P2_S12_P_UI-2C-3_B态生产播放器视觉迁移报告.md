# P2-S12-P · UI-2C-3 · B 态（折叠横屏）生产播放器视觉迁移报告

- 日期：2026-11-05
- 设备：SM-W9025（Samsung W25 / Fold6，Android 15，物理 1856×2160 @420dpi，arm64-v8a）
- 基线：`7c90393`（UI-2C-2 收口）／窗口策略 `ea0227b`／视觉依据 `bf4f5a7`（UI-1 定稿）／数据接线 `4f55645`（UI-2C-1）／主题 `8a20bae`（UI-2B-2）
- 范围：**只做 B 态（`PlayerLayoutState.foldedLandscape`）**，A/C/D 保持 UI-2C-2 之后的既有控件不动；不做 UI-2C-4。

---

## §0 结论与判定表

B 态已按 UI-1 Cinema×Expressive 落到真实生产播放页：全部控件挂在 `PlayerFacade` / `PlayerSnapshot` / `PlayerAspectMode` / 真实 `Vod`·`EpisodeGroup`·`RouteContext` / `EpisodeWatchInfo` 上，没有 `M3_UI_PROTO`、没有 Proto 演示模型、没有假线路/假缓冲/装饰按钮。A/C/D 三态经实测未被污染。

| # | 验收项 | 判定 | 关键证据 |
| --- | --- | --- | --- |
| 1 | 折叠横屏进入生产播放器显示 B 态新视觉 | **PASS** | `PLAYER window w=914 h=342 … layout=B`；`UI2C3_31_B_playing.png` |
| 2 | 播放/暂停/seek/倍速/比例真实可用 | **PASS** | `PLAYER phase playing -> paused`；`PLAYER seek relative delta=10000 from=61694 to=71694`；`PLAYER speed want=1.5 got=1.5 ok=true`；`PLAYER aspect want=ratio16x9 got=ratio16x9`；时间轴点按 `save pos=6767713 dur=7056768`（95.9%） |
| 3 | 控件自动显隐 + 交互动效 | **PASS** | `PlayerMotion`（enter 220ms / exit 160ms）+ `_ChromeFade`（AnimatedOpacity + AnimatedSlide ±0.04）；隐藏态只剩左下真实 `pos / dur`（`UI2C3_20_B_hidden.png`、`UI2C3_36_B_state.png`） |
| 4 | 播放/缓冲/错误来自真实 Snapshot | **PASS（播放·缓冲）/ PARTIAL（错误）** | 缓冲：`PLAYER phase playing -> buffering` → `UI2C3_34_buf_1.png`（胶囊 + 真实缓冲轨道 + 1:22:12 预览）；暂停：`UI2C3_32_B_paused.png`；**B 态错误卡未捕获**（见 §9） |
| 5 | 线路/选集不用假数据 | **PASS** | 底栏「线路 · 线路2」来自真实 flag；有 `episodeGroups` 时显示「选集 · N」，无 `vod`（从记录直接进播放器）时**入口隐藏**（对比 `UI2C3_03_B_controls.png` 有选集胶囊 / `UI2C3_31_B_playing.png` 无） |
| 6 | 切窗口不重建 Controller | **PASS** | A→B 只新增一条 `PLAYER window`，无 `PLAYER stage create`；seek 后 `pos` 连续 |
| 7 | 返回详情方向正常 | **PASS** | 退出无方向锁残留；详情页随窗口尺寸（`UI2C3_09_back_detail.png`） |
| 8 | 巴士动漫实播回归 | **PASS** | `HOME[Dm84] rawLen=9510`；`PLAYER init ok dur=1:32:05.160000 size=1920x800 aspect=2.4` |

**真机当场发现并修掉的两个缺陷**（本次构建内已复验）：
1. 缓冲胶囊压在中央主键上，挡住播放/暂停 → 改为 `Align(0, -0.42)`，胶囊上移，主键可点。
2. 时间轴**点按**提交后预览气泡不消失（只有拖动路径有 `dragEnd` 收尾）→ 增加 600ms 收尾定时器，点按后气泡自动收起。

**不得升级的两条**：物理折叠 **BLOCKED**（adb 无法驱动铰链，`displayFeatures` 为空 → `folds=unknown`）；错误页退出仍 **PARTIAL**（未独立复现，沿用 UI-2C-2 记录）。

---

## §1 边界（做了什么 / 没做什么）

**做了**：B 态视觉层新增与接线、三个 P3 修复、真实数据映射、B 态动效与隐藏态、两个真机缺陷修复。

**没做**：未改 A/C/D 控件与布局；未改播放源/解析/HTTP·headers/Quark/Kernel/`M3_KERNEL_ROUTES`/站点配置/Legacy/缓存/缓冲/转码/重试；未新建 `ThemeData`；未改窗口驱动方向策略（全仓仍只有两处 `setPreferredOrientations(const [])`：`player_stage.dart` dispose、`player_view.dart` 错误页）；未开放 Debug 原型入口、未依赖 `M3_UI_PROTO`。

---

## §2 改动清单（`git diff --stat 7c90393 -- lib` → 10 files, +1,440 −12）

### 新增（5 个文件）

| 文件 | 行数 | 职责 |
| --- | --- | --- |
| `lib/ui/player/layouts/player_landscape_layout.dart` | 275 | B 态布局合成：画面 + 顶栏 + 中央控制 + 拖动预览 + 底栏 + 状态层 + 隐藏态提示；不持有 controller、不发命令 |
| `lib/ui/player/widgets/player_top_bar.dart` | 254 | 返回 / 片名 / 副标题（集名·线路·观看状态）/ 比例胶囊 / 选集胶囊 / 锁定；锁定态只留解锁 |
| `lib/ui/player/widgets/player_center_controls.dart` | 139 | −10s / 播放暂停 / +10s，主键用 `ColorScheme.primary` |
| `lib/ui/player/widgets/player_timeline.dart` | 284 | 自绘时间轴：已播 / 已缓冲 / 未播三段 + 拖动·点按气泡（真实预览时间）+ 点按自动提交 |
| `lib/ui/player/widgets/player_status_overlay.dart` | 50 | `PlayerPhase` → 缓冲胶囊（上移避开主键）/ 错误卡 / 结束卡，`AnimatedSwitcher` 180ms |

### 修改（5 个文件）

| 文件 | 变化 | 说明 |
| --- | --- | --- |
| `lib/ui/player/widgets/player_bottom_controls.dart` | +212 | 追加 `PlayerCinematicBottomBar`（时间轴行 + 线路/选集/倍速/全屏）；原 `PlayerBottomControls` 一字未动（A/C/D 在用） |
| `lib/ui/player/widgets/player_stage.dart` | +153 | `_cinematicStage()` 分支、`_seekRelative`、`_cycleAspect`、`_layoutSubtitle`、`_episodeCount`、`_seekPreviewTimer`；A/C/D 分支原样 |
| `lib/ui/player/player_window.dart` | +50 | 三个 P3 修复（§5） |
| `lib/ui/player/player_theme.dart` | +27 | 新增 `PlayerMotion` 动效常量；`PlayerTokens` 字段语义未改 |
| `lib/ui/player/player_view.dart` | +8 | `part` 列表登记 5 个新文件 |

---

## §3 数据映射（每个元素 → 真实来源，无假数据）

| 界面元素 | 真实来源 | 备注 |
| --- | --- | --- |
| 画面 | `PlayerFacade.controller`（唯一 `VideoPlayerController` 持有者） | B 态只把 controller 传进 `PlayerVideoSurface` |
| 播放/暂停 | `PlayerSnapshot.isPlaying` → `facade.play()/pause()` | 中央主键，B 态不再出现第二个播放键 |
| −10s / +10s | `facade.seekTo(position ± 10s)`，clamp `[0, duration]` | 日志 `PLAYER seek relative delta=… from=… to=…` |
| 时间轴位置 / 时长 | `PlayerSnapshot.position / duration` | `hasDuration` 假时不画可交互轨道 |
| 缓冲段 | `PlayerSnapshot.bufferFraction`（`value.buffered.last.end`） | 第二层色，`clamp(played, 1)` 不反向 |
| 拖动/点按预览 | 时间轴本地 `_dragFraction` + 舞台 `_seekPreview` | 气泡显示真实目标时间；点按 600ms 后自动收起 |
| 倍速 | `PlayerSnapshot.playbackSpeed` ← `setPlaybackSpeed` | 菜单 0.5/0.75/1/1.25/1.5/2/3，回读校验 `want/got/ok` |
| 比例 | `PlayerAspectMode`（`ValueListenable`） | 顶栏胶囊循环 `自适应→16:9→4:3→充满`；底栏**不再**重复放比例 |
| 片名 / 集名 | `widget.vodName` / `widget.episodeName` | 副标题 `集名 · 线路 · 观看状态` |
| 线路 | `widget.flag`（站点真实 flag） | 「线路 · 线路2」；不再出现「线路 线路2」重复 |
| 选集数 | `vod.episodeGroups` 匹配 `group.flag` 的集数 | 拿不到就是 0 → **入口隐藏**（不显示假数字） |
| 当前集高亮 | `episodeId` → `_EpisodeSheet.currentEpisodeUrl` | 日志 `matched=true index=0` |
| 观看状态 | `EpisodeWatchInfo`（watched / inProgress / unwatched / unknown） | 只在 `progress > 0.005` 时写百分比（`UI2C3_32_B_paused.png` 的「已看 90%」） |
| 错误文案 | `PlayerSnapshot.errorDescription` | 原样透传，不写死「网络异常」 |
| 音量 | **沿用手势**：右半屏纵向拖动 → `facade.setVolume` | B 态未新增音量控件；手势层（`PlayerGestureLayer`）在 B 态同样生效，`vol` 由 `PlayerSnapshot.volume` 回读 |
| 设置入口 | **隐藏** | 生产播放器没有设置面板，也没有设置消费方，按「无消费方的装饰性设置禁止」直接不做 |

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

- `_persistent = phase ∈ {failed, ended}`：失败/结束时控制层常显，用户不会被困在全屏画面里。
- 动效：`PlayerMotion.enter=220ms / exit=160ms / status=180ms`，曲线 `easeOutCubic / easeInCubic`，位移 ±0.04。
- 折叠沟槽：仅 `window.hasHinge` 为真时把沟槽宽度对称加到顶栏/底栏内边距；`folds=unknown` 时沟槽为 0。

---

## §5 三个 P3 修复

| P3 | 问题 | 修法 | 证据 |
| --- | --- | --- | --- |
| P3-1 | `fallbackReason` 被 `no-display-feature:window-driven` 覆盖，侧栏诊断丢失 | 拆成 `fallbackReason`（侧栏判定，如 `rail-not-fit:span=…`）与 `hingeNote`（折叠特征缺失说明）；`tag` 同时输出 `rail=`/`hinge=` | 日志 `layout=B rail=0 hinge=no-display-feature:window-driven` |
| P3-2 | 方形窗口判横竖用 `MediaQuery.orientation`，与 UI-1 的 `width >= height` 口径不一致 | `PlayerWindowInfo.of()` 内改 `final bool landscape = size.width >= size.height;`，`isLandscape` 同步按 size | 1066×609 → `layout=D`；1066×1142 → `layout=C` |
| P3-3 | 窗口日志无法区分真机与工具改尺寸 | 新增 `source`（`fullscreen`/`inset`）与 `physicalSize`：比较 `View.physicalSize / dpr` 与 `MediaQuery.size`（差 < 1.5 → fullscreen） | 日志 `src=fullscreen phys=914x342` |

**局限（写入代码注释）**：Flutter 侧只能判断「窗口是否等于物理屏」，无法区分「真机折叠」与「`wm size` 改尺寸」。`src` 是充分不必要信号：真机折叠一定 `folds=hinge`，工具改尺寸伪造不了折痕。

---

## §6 主题

- 复用 `PlayerTokens.of(context)` 三层策略：画面层（`canvas/scrimTop/onMedia/track`）中性、交互层（`accent/onAccent/accentContainer`）跟随 `ColorScheme`、面板层（`panelSurfaceStrong/onPanel`）随明暗。
- 视频区**零滤镜**：`PlayerVideoSurface` 只有亮度遮罩（纯黑 alpha），B 态没有给画面加 decoration/gradient/colorFilter；scrim 只存在于顶栏/底栏渐变内部。
- 浅色主题下视频区仍沉浸黑（`tokens.canvas`），面板层转浅；未新建第二套 `ThemeData`，动态取色仍走系统主题链路。

---

## §7 真机验收记录

设备 `SM-W9025`，包 `com.m3catvod` `versionCode=2001` `arm64-v8a`。窗口用 `wm size` 切换（`wm size reset` 复位），物理 1856×2160。

### 7.1 窗口与四态隔离

| 场景 | 日志 | 结论 |
| --- | --- | --- |
| A（物理竖屏） | `w=707 h=822 orient=portrait src=fullscreen phys=707x822 folds=unknown layout=A rail=0 hinge=no-display-feature:window-driven` | 旧控件（`UI2C3_10_A_legacy.png`） |
| B（2400×900） | `w=914 h=342 orient=landscape src=fullscreen phys=914x342 layout=B rail=0` | 新 Cinema 控件 |
| C（2800×3000） | `w=1066 h=1142 orient=portrait layout=C rail=0` | 旧控件（`UI2C3_12_C_legacy.png`） |
| D（2800×1600） | `w=1066 h=609 orient=landscape layout=D rail=380R` | 旧控件（`UI2C3_13_D_legacy.png`） |

四态切换期间**无 `PLAYER stage create`**：A→B 只新增一条 `PLAYER window`，controller 与播放会话未重建。

### 7.2 B 态真实交互（本轮构建复验）

- 播放：`UI2C3_31_B_playing.png`（熊出没·年年有熊，副标题 `高清 · 线路1`，底栏 `线路·线路1 / 1.0x / 全屏`，无重复比例胶囊）。
- 暂停：`PLAYER phase playing -> paused`，`UI2C3_32_B_paused.png`（中央 ▶，位置冻结 39:43，副标题带真实「已看 90%」）。
- 快进/快退：`PLAYER seek relative delta=10000 from=61694 to=71694`，随后 `save pos=71694 dur=5525160`。
- 时间轴点按：`save pos=6767713 dur=7056768`（95.9%），与点击位置吻合；1.6s 后气泡已消失（`UI2C3_37_B_after_seek.png`，位置 39:11）。
- 缓冲：`playing -> buffering → paused → playing`，`UI2C3_34_buf_1.png` 显示「缓冲中…」胶囊**位于中央主键上方**，同时显示真实缓冲轨道与 `1:22:12` 预览气泡。
- 倍速：`want=1.5 got=1.5 ok=true`，底栏显示 `1.5x`（`UI2C3_05_B_speed_menu.png` 为菜单态）。
- 比例：`want=ratio16x9 got=ratio16x9`、`ratio4x3`；B 态画面出现对应信箱边（`UI2C3_08_B_locked.png` 为 4:3）。
- 选集：`PLAYER episodes sheet flag=线路2 current=/p/6277-2-1.html matched=true index=0 total=1`（`UI2C3_06_B_episodes.png`）。
- 锁定：`UI2C3_08_B_locked.png` 只剩右上解锁键。
- 隐藏态：`UI2C3_20_B_hidden.png`、`UI2C3_36_B_state.png`，只剩左下 `pos / dur`。

### 7.3 退出与回归

- 退出：`PLAYER stage dispose id.len=16 phase=paused`；其后 13s `logcat -s flutter` 零 `PLAYER` 输出（无残留保存）。
- 返回详情：`UI2C3_09_back_detail.png`，详情页随窗口尺寸，无方向锁。
- 巴士动漫实播：`HOME[Dm84] rawLen=9510` → `PLAYER init ok dur=1:32:05.160000 size=1920x800 aspect=2.4`。

### 7.4 截图索引（`D:\Programs\DeepSeek Harness\ANDMD3\`）

| 文件 | 内容 |
| --- | --- |
| `UI2C3_31_B_playing.png` | B 态播放中（三区控件齐全，副标题 `高清 · 线路1`） |
| `UI2C3_32_B_paused.png` | B 态暂停（中央 ▶，`已看 90%`） |
| `UI2C3_34_buf_1.png` | B 态缓冲（胶囊在主键上方 + 真实缓冲轨道 + 预览气泡） |
| `UI2C3_37_B_after_seek.png` | 时间轴点按后（气泡已按 600ms 收起，进度 39:11） |
| `UI2C3_20_B_hidden.png` / `UI2C3_36_B_state.png` | B 态隐藏状态（只剩极简 `pos/dur`） |
| `UI2C3_05_B_speed_menu.png` | 倍速菜单（1.0x 命中） |
| `UI2C3_06_B_episodes.png` | 选集面板（线路 chips + 当前集高亮） |
| `UI2C3_08_B_locked.png` | 锁定态（只剩解锁键） |
| `UI2C3_10_A_legacy.png` / `_12_C_legacy.png` / `_13_D_legacy.png` | A/C/D 仍为既有控件（未污染） |
| `UI2C3_09_back_detail.png` | 退出后详情页随窗口 |
| `UI2C3_21_B_controls.png` / `_22_B_seek.png` | 熊出没 B 态控件 / 时间轴 seek 结果（1:52:46 气泡） |
| `UI2C3_33_B_buffering.png` | 早期缓冲过渡帧（胶囊淡出瞬间，保留作为时序对照） |

---

## §8 构建与产物

- `flutter analyze lib/ui/player` → **No issues found!**
- 构建：`flutter build apk --release --split-per-abi --target-platform android-arm64`
- 产物：**16,952,895 B**
- SHA-256：**`3D6F880211D7BD55218834FE4D9728E6153DADCEF13AE6CA108AD7DF3B418281`**
- 设备安装：`adb install -r` → `Success`；`versionCode=2001`，`primaryCpuAbi=arm64-v8a`
- **回拉校验**：`adb pull /data/app/…/base.apk` → 16,952,895 B，SHA-256 与构建产物**逐字节一致**
- 设备状态复位：`wm size reset`、`accelerometer_rotation=1`、`user_rotation=0`

（中间迭代包：`01CBA33F…` 16,952,891 B 为「缓冲胶囊上移前」，`CC0288E8…` 16,952,911 B 为「气泡定时器前」，最终以上表为准。）

---

## §9 未覆盖与风险

1. **物理折叠（真铰链）BLOCKED**：adb 无法驱动铰链；真机 `displayFeatures` 为空 → `folds=unknown`。真机折叠设备上 B 态只能由尺寸比例兜底，铰链沟槽仅经代码路径审查。
2. **B 态错误卡截图未捕获（PARTIAL）**：本轮可复现的 `vx: Source error` 线路在 B 态窗口下未稳定命中；错误链路本身已在 A 态实拍（`UI2C3_10_A_legacy.png`，文案原样透传），且 B 态状态层与缓冲共用同一个 `PlayerStatusOverlay` 分支切换，缓冲分支已实拍。**故按 PARTIAL 记录，不升级。**
3. **错误页退出仍 PARTIAL**：未独立复现「错误页 → 退出 → 旋转」，沿用 UI-2C-2 结论。
4. **B 态浅色主题未单独截图**：配色走 `PlayerTokens`（浅/深切换已在 UI-2B-2 的 A 态验证），B 态未再拍一组。
5. **音量只在手势上**：B 态没有独立音量控件，`vol` 由 `PlayerSnapshot` 回读；未做音量条。
6. `_ChromeFade` 位移用 `AnimatedSlide(±0.04)`（相对自身尺寸），不同窗口高度下绝对位移略有差异，属设计取舍。

---

## §10 新旧播放器差异对照

| 维度 | 旧（A/C/D 共用控件） | 新（B 态 Cinema） |
| --- | --- | --- |
| 顶栏 | 单行「片名 · 集名」+「线路：flag」+ 比例文字 + 锁 + 选集图标 | 片名 + 副标题（集名 · 线路 · 观看状态）+ 比例胶囊 + 选集胶囊 + 锁；锁定后只留解锁 |
| 中央 | 无（只有底栏播放键，曾有两个重复键） | −10s / 主键 / +10s，主键 76dp 用 accent |
| 时间轴 | Material `Slider` + 通用 track | 自绘三段轨道（已播 / 已缓冲 / 未播）+ halo 头 + 气泡预览 |
| 底栏 | 玻璃条 + 滑块 + 时间 + 倍速 + 全屏 | 渐变时间轴行 + 入口行（线路 / 选集 / 倍速 / 全屏），不再重复比例与播放键 |
| 状态 | 初始化转圈 + 缓冲胶囊（右上角）+ 错误整屏卡 | 状态层 `AnimatedSwitcher`：缓冲胶囊（主键上方）/ 错误卡（保留顶栏）/ 结束卡 |
| 显隐 | 控制层直接出现/消失 | `_ChromeFade`：Opacity + Slide 组合，进入 220ms / 退出 160ms |
| 隐藏态 | 全黑，无信息 | 左下极简 `pos / dur`（低对比 caption2） |
| 数据 | Facade / Snapshot | 同源，**额外**接 `PlayerAspectMode`、`EpisodeWatchInfo`、`episodeGroups` 真实集数 |

---

## §11 回滚

```bash
git revert <本报告所在提交>
# 或
git checkout 7c90393 -- lib/ui/player
```

回滚后 B 态回到 UI-2C-2 的既有控件；A/C/D 不受影响（本次未改它们的代码路径）。

---

## §12 交付自检

- [x] B 态视觉迁移，A/C/D 未动且实测未污染
- [x] 所有交互打真实 `PlayerFacade` / `PlayerSnapshot`
- [x] 无 `M3_UI_PROTO`、无 Proto 演示数据引用
- [x] 三个 P3 已修，并写清 P3-3 的固有局限
- [x] 真机上发现的两个缺陷（缓冲胶囊遮挡主键、点按气泡不消失）已修并复验
- [x] Release 可构建、可安装、回拉哈希一致
- [x] `flutter analyze lib/ui/player` 0 issue
- [x] 截图与日志索引齐备
- [x] BLOCKED / PARTIAL 未升级
