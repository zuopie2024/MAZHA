# M3CatVod｜UI-2C-5：Cinema × Expressive 全态视觉精修与设计还原报告

- 代码基线：`bb8fc55`（UI-2C-4-CONTINUE 收口）
- 设计基准：UI-1 定稿 `bf4f5a7`（`lib/dev/player_proto/`）
- 设备：SM-W9025（W25 / Fold6，Android 15，1856×2160 @2.63，`com.m3catvod`）
- 测试源：巴士动漫（Dm84）
- 阶段性质：**视觉精修**（不改内核 / Media3 / PlayerFacade / PlayerController / 站源 / QuarkTvAuth / 历史结构 / 折叠识别规则）

---

## 0. 判定总表

| 编号 | 项 | 判定 | 依据 |
|---|---|---|---|
| A-1 | 合盖 A 态 Cinema（新度量 + 新动效） | **PASS** | 真实合盖：`w=368 h=905 posture=UNKNOWN layout=A(folded-heuristic)`；`UI2C5_20_A_folded_dark.png`（结束态）、`UI2C5_22_A_playing_dark.png`（重播后播放中） |
| B-1 | B 态窗口（横屏 + 侧栏放不下） | **NOT TESTED（窗口条件不存在）** | 本机展开横屏 822×707dp，`railWidthFor(822)=360` → 走 D；按任务书不得用 `wm size` 造证据 |
| B-2 | B 布局本身（三层结构 + 控件视觉） | **PASS** | C 态沉浸复用同一个 `PlayerLandscapeLayout`：`UI2C5_16_C_immersive_dark.png`、`UI2C5_17_C_immersive_chrome_dark.png` |
| C-1 | C 态信息层次（title1 / callout 1.55 / caption1 展开） | **PASS** | `UI2C5_04_C_state.png`（浅色，154 集真实网格） |
| C-2 | C 态剧集网格（96×44 / r16 / 当前集按 episodeId） | **PASS** | 同上，第 154 集高亮；日志 `PLAYER watch map … entries=0`（无历史 → 不画已看标记，未伪造） |
| C-3 | C 态空态（无 Vod，历史路由） | **PASS** | `UI2C5_13_C_dark.png`：「剧集 0 集 / 该线路没有返回剧集」 |
| D-1 | D 态侧栏（`railSurface` + hairline + `railWidth` 列数） | **PASS** | `UI2C5_05_D_state.png`、`UI2C5_06_D_chrome.png`；360dp → 3 列（`((360-40)/82).floor()`） |
| D-2 | D 态视频主区中性黑 | **PASS** | `UI2C5_05_D_state.png` 信箱为纯黑，深浅主题都不外溢 |
| E-1 | 深浅主题 | **PASS** | 浅：`UI2C5_04_C_state.png`/`UI2C5_05_D_state.png`；深：`UI2C5_13_C_dark.png`/`UI2C5_15_D_dark_chrome.png` |
| E-2 | 动态色（主题色变更） | **PASS** | 四种组合实拍：浅色+琥珀 `UI2C5_54`、深色+琥珀 `UI2C5_42/43`、深色+蓝 `UI2C5_56`、深色+蓝（已看完态）`UI2C5_57`；播放器全部取 `ColorScheme.primary/secondaryContainer`，本次未新增硬编码色 |
| F-1 | 窗口切换不重建会话 | **PASS** | C↔D 往返 logcat 无 `stage create` / `init ok` / `page create` / `stage dispose`；位置 00:19 → 01:12 连续推进 |
| F-2 | 控制层显隐动效（可核实记录） | **PASS（录屏）** | `UI2C5_30_motion_A.mp4`：A 态 10 秒实录，单击显控、再点隐控，`enter 220 / exit 160 + slide 14` |
| F-3 | 面板收放 / 窗口切换动效 | **PASS（录屏）** | `UI2C5_46_motion_panel.mp4`（18s：选集面板展开→下滑收起→再展开→返回收起）、`UI2C5_50_motion_window.mp4`（14s：D→C→D 窗口切换）；日志两处 `PLAYER episodes sheet … total=154` 与两处 `PLAYER window … layout=C/D` 同段采集 |
| G-1 | 物理铰链避让 | **BLOCKED** | 该机型 `FoldingFeature.bounds` 恒 0×0（UI-2C-4-R1 结论，未变） |

---

## 1. 5A 审计结论（详见独立文档）

`docs/P2_S12_P_UI-2C-5A_视觉差距审计.md`：11 个模块逐条给文件/行号/截图依据，
根因是「度量与动效没有统一层」——`PlayerTokens` 只有颜色，形状/尺寸/间距/动效各自硬编码。

---

## 2. 5B：度量与动效收敛成唯一来源

### 2.1 新增 `PlayerMetrics`（`lib/ui/player/player_theme.dart`）

| 令牌 | 值 | 取代的散落数字 |
|---|---|---|
| `radiusPanel` | 28 | 选集面板 `AppRadius.top(28)`（保留语义，改为引用） |
| `radiusCard` | 20 | 运输条 `AppShape.all(20)` |
| `radiusControl` | 16 | 剧集格 `AppRadius.all(14)` / 12 |
| `radiusChip` | 999 | 胶囊 |
| `touchPrimary` / `touchMin` | 56 / 48 | 顶栏图标键 44 |
| `timelineHeight` | 38 | 时间轴 34 |
| `gutter` / `gapS` / `gapM` / `gapL` | 20 / 8 / 12 / 20 | 顶栏 8 / 6、底栏 20/12、面板 14/10 |
| `centerPrimary` / `centerSecondary` / `centerGap` | 72 / 48 / 36 | 76 / 52 / 28 |
| `episodeTileWidth` / `episodeTileHeight` | 96 / 44 | max-extent 92/108 + ratio 2.0/2.1 |

### 2.2 扩展 `PlayerMotion`（对齐 UI-1 九组时长 + 四条曲线）

新增 `sheetIn 340`、`sheetOut 280`、`line 220`、`episode 180`、`playMorph 180`、
`speed 200`、`buffering 240`、`window 320`；新增 `curveSheet = easeOutQuint`、
`curveEmphasis = easeOutBack`。

### 2.3 新增三个语义色（`PlayerTokens`）

- `scrimBottom`（深色画面下压渐变，`0xE6000000`）——B/D 底栏不再借用 `scrimTop`；
- `hairline`（分隔线，深色 `0x1FFFFFFF` / 浅色 `outlineVariant@0.5`）；
- `railSurface`（D 侧栏底，深色 `#14171A` / 浅色 `surfaceContainerLow`）。

### 2.4 组件对齐

| 组件 | 改动 |
|---|---|
| `player_center_controls.dart` | 48 / 72 / 36；`playMorph + curveEmphasis` 按压 |
| `player_top_bar.dart` | 内边距 `gutter(20)`；图标键 `touchMin(48)`；间距 `gapM` |
| `player_bottom_controls.dart` | 底栏渐变改 `scrimBottom`；左右 `gutter` |
| `player_transport_bar.dart` | 卡片圆角 `radiusCard`；时间文字 `caption1` + tabular；间距 `gapM` |
| `player_timeline.dart` | 命中高度 38，轨道中线随 `timelineHeight/2` |
| `player_info_panel.dart` | C 态片名 `title1`；简介 `callout/1.55`；展开 `caption1 emphasized` + 上下 8dp |
| `player_episode_grid.dart` | 圆角 `radiusControl`；新增 `railWidth` 入参按侧栏宽度算列数 |
| `player_split_layout.dart` | 侧栏底色 `railSurface` + `hairline`；`gutter/gapL` 留白；把 `railWidth` 传给网格 |

---

## 3. 5C：面板与组件精修

- `panels/player_episodes_sheet.dart` 重写为 Cinema 面板：
  - 抓手条 + `radiusPanel(28)` + `pageSurface` 底；
  - 线路胶囊与信息区同款（stadium、`accentContainer` 选中、`dLine 220`）；
  - **剧集格显示真实观看状态**（已看勾 / 观看中细进度条 / 未看不标记 / 未知不冒充），
    数据来自 `PlayerStage._episodeWatches`（新增入参），当前集仍只按 `episode.url` 匹配；
  - 网格尺寸改为 `PlayerMetrics`。
- 网格与面板的状态色统一走 `tokens`，不再混用 `SurfaceLevel` / `colorScheme` 两套。

---

## 4. 5D：Cinema Motion

- **窗口切换**（`player_stage.dart`）：`AnimatedSwitcher(duration: window=320ms)` +
  `KeyedSubtree(ValueKey(layout.name))`，只做淡入淡出，整幅画面不缩放；
  `layoutBuilder` 叠放旧/新两层，避免切换瞬间露黑底。
- **面板**：`showModalBottomSheet(sheetAnimationStyle: AnimationStyle(340/280, easeOutQuint))`。
- 控制层显隐沿用 `enter 220 / exit 160 + slide 14`；状态层 `status 180`。
- 未新增任何「延迟播放操作」的动画：播放/暂停、seek、倍速仍是即时调用。

---

## 5. 5E：主题与自适应验证

- 浅色：`UI2C5_04_C_state.png`（C，154 集网格 + 当前集高亮）、`UI2C5_05_D_state.png`（D，3 列侧栏）。
- 深色：`UI2C5_13_C_dark.png`、`UI2C5_15_D_dark_chrome.png`、`UI2C5_16_C_immersive_dark.png`、`UI2C5_17_C_immersive_chrome_dark.png`。
- 主题切换路径：我的 → 主题 → 深色（`UI2C5_11_theme.png` → `UI2C5_12_dark_theme.png`）。
- 视频画面在两种主题下都是中性黑 + 黑色信箱，无染色、无高饱和遮罩。
- 窗口变化：C→D（旋转）、D→C 往返，logcat 仅出现 `PLAYER window … layout=D(posture)`，
  无会话重建；位置 00:19 → 01:12 → 02:31 连续。

---

## 6. 5F：构建与产物

- `flutter analyze lib/ui/player` → **No issues found!**
- Release（arm64-v8a，split-per-abi）：**16,984,039 B**
  SHA-256 **`64870D5DE38A246A759703C0A7D66BD4FAF8B09D314711CC7AB54C0C9337A0A4`**
- `adb install -r` → Success（包 `com.m3catvod`，替换设备上同包名正式包）。
- 代码改动：**12 files, +418 −126**，Diff `docs/P2_S12_P_UI-2C-5_代码Diff.patch`（75,728 B）。

---

## 7. 真机交互记录（本构建）

| 操作 | 日志/现象 |
|---|---|
| 打开 C 态 | `PLAYER page create site=Dm84 flag=线路1 vod.len=13 ep.len=3 id.len=18` → `layout=C(posture)` 707×822dp |
| 观看状态 | `PLAYER watch map flag=线路1 entries=0 watched=0` → 网格不画已看标记（未伪造） |
| 旋转到横屏 | `layout=D(posture) rail=360R`；无 `stage create` |
| 旋转回竖屏 | `layout=C(posture)`；位置 00:19→01:12 连续 |
| C 沉浸 | `PLAYER immersive on layout=null`（沿用既有入口），复用 B 布局 |
| 深色切换 | 深色下 C/D 全部可读，视频未染色 |

---

## 8. A 态合盖验收（真实物理折叠）

用户在本构建上完成一次真实合盖，全程未重启 App、未改 `wm size`：

```
12:49:39.705 PLAYER window w=368 h=905 orient=portrait phys=368x905 posture=UNKNOWN(window-manager)@no-folding-feature layout=A(folded-heuristic) rail=0 hinge=no-usable-hinge
12:49:39.970 PLAYER save pos=82618 dur=206571
12:50:29.372 PLAYER save pos=4224 dur=206571   （点「重播」后从 0 重新推进）
```

折叠前的中间态（同一采集窗口）：

```
PLAYER window w=707 h=822 portrait phys=707x822 posture=HALF_OPEN(window-manager) layout=C(window-fallback) rail=0
PLAYER posture UNKNOWN src=window-manager features=0 max=707x822 disp=0 onLargest=null displays=1 hinge=-
PLAYER window w=707 h=822 portrait phys=707x822 posture=UNKNOWN(window-manager)@no-folding-feature layout=C(window-fallback)
```

会话连续性复核（带时间戳）：`page create` / `stage create` 均发生在 **12:42:17.637**（进入播放页时），
折叠发生在 **12:49:39.705**，其后到 12:50:29 无任何 `stage create` / `stage dispose`。
| 字段 | 合盖后取值 | 说明 |
|---|---|---|
| 窗口 | 368×905dp / portrait | 外屏真实尺寸 |
| layout | **A** | 合盖唯一布局（UI-2C-4-CONTINUE 规则） |
| layoutSource | `folded-heuristic` | 外屏不派发 FoldingFeature，按记忆展开宽 707×0.7=494.9 判定（368 命中） |
| posture | `UNKNOWN` | 系统事实，未伪造 |
| railWidth | 0 | 合盖不出侧栏 |
| 会话 | 无 `stage create`/`init ok`/`page create` | 未重建 |

- 结束态：`UI2C5_20_A_folded_dark.png`（「播放结束 / 重播」，顶栏 + 底栏全为 5B 新度量）。
- 点击「重播」→ `PLAYER save pos=82618 → 0 → 4224 dur=206571`，位置从 0 重新推进，
  证明 A 态下重播链路真实可用；播放中：`UI2C5_22_A_playing_dark.png`（00:05 / 03:26 被动提示）。
- 深色主题下 A 态画面为中性黑 + 视频信箱，无浅色面板漏底。

---

## 9. 未完成 / 未覆盖（如实标注，不当成 PASS）

1. **B 态真机窗口**：本机横屏必进 D（822dp ≥ 800 且侧栏放得下）→ **NOT TESTED（窗口条件不存在）**；
   布局本身由 C 沉浸复用验证（PASS）。
2. **物理铰链避让**：`bounds` 恒 0×0 → **BLOCKED**（与 UI-2C-4-R1 一致）。
3. **动态色**：已覆盖浅色/深色 × 琥珀/蓝 四组；色板其余 8 个颜色未逐个实拍（机制同源，不额外造证据）。
4. **动效录屏口径**：录屏为 A 态控制层 10s、面板 18s、窗口 14s 三段；`screenrecord` 采样 720×618，
   画面比例与真机一致但分辨率降采样，不作为像素级验收依据。

---

## 10. 证据索引（本轮补充）

### 10.1 F-3 交互录屏

| 文件 | 时长 | 内容 | 同段日志 |
|---|---|---|---|
| `UI2C5_46_motion_panel.mp4` | 18s | 选集面板展开（sheet 340ms）→ 下滑收起（280ms）→ 再展开 → 返回键收起 | `12:59:56.022` / `13:00:04.029` `PLAYER episodes sheet flag=线路1 current=/p/6219-1-130.html matched=true index=24 total=154` |
| `UI2C5_50_motion_window.mp4` | 14s | D → C → D 窗口切换（320ms `AnimatedSwitcher`） | `13:00:36.127 layout=C(posture)` / `13:00:41.276 layout=D(posture) rail=360R` |
| `UI2C5_30_motion_A.mp4` | 10s | A 态控制层显隐（220/160 + 滑动 14dp） | — |

窗口切换由系统旋转触发（`settings put system user_rotation`），**窗口尺寸仍为设备真实尺寸**，
未改 `wm size`、未造 B 态条件。

### 10.2 动态色四组

| 组合 | 截图 | 检查点 |
|---|---|---|
| 浅色 + 琥珀 | `UI2C5_54_C_light_amber.png` | 浅底深字可读；`播放结束` 卡片用浅面板色；重播/主键/进度条同色 |
| 深色 + 琥珀 | `UI2C5_42_C_grid_dark.png`、`UI2C5_43_C_chrome_dark.png`、`UI2C5_45_sheet_open.png` | 当前集高亮=accentContainer；已看进度条；面板 28 圆角 |
| 深色 + 蓝 | `UI2C5_56_C_dark_blue.png` | 154 蓝底白字（对比度足够）；主键蓝底深色图标；辅助信息 `154 · 线路1 · 已看 93%` 可读 |
| 深色 + 蓝（已看完态） | `UI2C5_57_C_dark_green.png`（文件名沿用旧名，实为蓝） | 154 带 ✓、副标题「已看 93%」，accent 换色后状态标记仍可辨 |

### 10.3 组件前后对照

| 面 | 精修前（基线 `bb8fc55`） | 精修后（本阶段） | 变化 |
|---|---|---|---|
| A 合盖 | `UI2C4D_10_A_folded_heuristic.png` | `UI2C5_20_A_folded_dark.png`、`UI2C5_22_A_playing_dark.png` | 顶栏留白 8→20、图标键 44→48、时间轴 34→38、底栏渐变改 `scrimBottom` |
| C 竖屏 | `UI2C4C_40_A_folded.png`（旧 A/C 混用同套控件） | `UI2C5_04_C_state.png`、`UI2C5_42_C_grid_dark.png` | 片名 `title3→title1`、简介 `footnote/1.45→callout/1.55`、网格 r14→r16 + 96×44 |
| D 分栏 | `UI2C4C_21_D_split.png` | `UI2C5_05_D_state.png`、`UI2C5_44_D_chrome_dark2.png` | 侧栏新增 `railSurface + hairline`、列数按 `railWidth` 计算（3 列）、留白 `gutter/gapL` |
| B 沉浸 | `UI2C3_31_B_playing.png` | `UI2C5_16_C_immersive_dark.png`、`UI2C5_17_C_immersive_chrome_dark.png` | 中央键 52/76/28→48/72/36、按压 `easeOutBack`、状态层统一 `PlayerStatusOverlay` |
| 面板 | 旧 `player_episodes_sheet.dart`（无观看状态） | `UI2C5_45_sheet_open.png` | 抓手 + 28 圆角 + 线路胶囊统一 + 已看勾/观看中进度条 |
| 动效 | — | `UI2C5_30/46/50_*.mp4` | 控制层 220/160、面板 340/280、窗口 320 |

---

## 11. 回滚

```bash
git checkout bb8fc55 -- lib/ui/player
```
即恢复 UI-2C-4-CONTINUE 收口的播放器视觉；本阶段未触碰任何业务层文件。
