# M3CatVod｜UI-2C-5A：Cinema × Expressive 视觉差距审计

- 审计性质：**只读**（不改代码，只读 Git 与已存在的真机截图）
- 设计基准：UI-1 定稿 `bf4f5a7`（`lib/dev/player_proto/`）
- 生产基线：`bb8fc55`（UI-2C-4-CONTINUE 收口）
- 设备：SM-W9025（W25 / Fold6，Android 15，1856×2160 @2.63）
- 测试源：巴士动漫（Dm84）

审计目的：把「页面能显示」和「视觉到位」之间的差距逐条落到文件与组件上，供 5B–5F 按优先级收敛。
不允许以「整体还可以」替代——每行都给出具体文件、行号或真机截图为依据。

---

## 0. 结论摘要

- 四态结构与真实数据接线已经齐备（UI-2C-4-CONTINUE），**缺口集中在「度量与动效没有统一层」**：
  `PlayerTokens` 只有 18 个颜色字段，形状/尺寸/间距/动效全部散落在组件里硬编码，
  于是同一套 Cinema 语汇在不同组件里出现了 44 / 48 / 20 / 14 / 12 / 10 / 8 等各写一套的数字。
- 直接后果（真机可见）：
  1. 中央控制键 52 / 76 / 28（UI-1 为 48 / 72 / 36）→ D 态视频主区只有 462dp 宽时显得过挤；
  2. 顶栏左右内边距 8dp（UI-1 为 24dp）→ 标题与返回键几乎贴边（见 `UI2C4C_21_D_split.png`）；
  3. 底栏用 `panelSurface` 实底 + `scrimTop` 渐变（UI-1 用 `scrimBottom`）→ B/D 底栏与顶栏的渐变方向、透明度不对称；
  4. 面板圆角 `AppShape.all(20)` / `AppRadius.all(14)` / `AppRadius.top(28)` 三种并存（UI-1 是 panel 28 / card 20 / control 16 三档语义）；
  5. C 态片名用 `title3`（UI-1 用 `title1`），简介 `footnote/1.45`（UI-1 `callout/1.55`），「展开全部」`caption2/w600`（UI-1 `caption1 emphasized` + 上下 8dp）；
  6. 剧集格固定 max-extent 92/108，D 态侧栏不会按 `railWidth` 变列数（UI-1 是 `((railWidth-40)/82).floor()`）；
  7. 选集面板不显示观看状态（UI-1 面板与网格同款状态标记）；
  8. 窗口 A/B/C/D 切换是硬切，没有 `dWindow` 过渡；面板没有 `dSheetIn/Out` 与 `cSheet` 曲线。

以上 8 条即 5B–5D 的实施清单。

---

## 1. 差距清单（11 个模块）

| 模块 | UI-1 定稿要求 | 当前生产实现 | 差距 | 优先级 |
|---|---|---|---|---|
| **A 合盖 Cinema** | 合盖唯一布局；视频贴顶、顶栏/中央/底栏三层；控件自动隐去；被动时间左下 | `lib/ui/player/layouts/player_portrait_layout.dart:141-260`（`expanded=false` 分支）：视频 `AspectRatio` + `_PortraitVideoTopBar` + `_PortraitPlayButton` + `_PortraitMiniTimeline`，信息区只放选集入口 | A 态用的是「竖屏专用小控件」，与 B/D 的 `PlayerTopBar`/`PlayerCenterControls`/`PlayerCinematicBottomBar` **不是同一套**（图标尺寸、边距、渐变都不同）；真机 `UI2C4D_10_A_folded_heuristic.png` 可见顶栏与底栏层级偏弱 | P0 |
| **B 横屏 Cinema** | 顶部渐变 + 标题/线路 chip；中央 48/72/36；底部 `scrimBottom` + 时间轴 + 入口行 | `player_landscape_layout.dart` + `player_top_bar.dart` + `player_center_controls.dart` + `player_bottom_controls.dart` | 结构对；数字不对：`player_center_controls.dart:29-55` 用 52/76/28；`player_top_bar.dart:83-88` 左右 8dp；`player_bottom_controls.dart:196` 用 `scrimTop` 而不是 `scrimBottom` | P0 |
| **C 展开竖屏** | title1 片名、caption1 副信息、callout 简介 1.55、caption1 emphasized 展开、剧集网格 96×44 | `player_portrait_layout.dart:213-257` + `player_info_panel.dart` + `player_episode_grid.dart` | 信息层级降了一档（`title3`/`footnote/1.45`/`caption2`）；网格 `maxCrossAxisExtent 108`、`childAspectRatio 2.1`、圆角 14；真机 `UI2C5_04_C_state.png` 标题权重不足、网格顿挫 | P0 |
| **D 展开分屏** | 视频主区中性黑 + `railWidth` 决定侧栏 + 侧栏内真实信息与网格 | `player_split_layout.dart:120-235` | 侧栏底色用 `panelSurfaceStrong`（不是 `railSurface`），描边用 `panelBorder`；列数不随 `railWidth` 变（固定 max-extent）；真机 `UI2C5_05_D_state.png` 列宽偏大、行距不均 | P0 |
| **顶部信息区** | 返回 44、标题 title3、副信息 caption1、线路 chip、集数 chip、锁 44 | `player_top_bar.dart` | 左右留白 8dp（应为 `gutter=20`/24）；chip 与图标间距 6/8 混用；锁定态只留解锁键（合理，保留） | P1 |
| **播放控制区** | 主 72 / 次 48 / 间距 36；时间轴 38 高；倍速/比例/全屏入口一致 | `player_center_controls.dart`、`player_timeline.dart:146`、`player_transport_bar.dart` | 52/76/28；时间轴 34；时间文字 `caption2`（UI-1 `caption1` with tabular）；底栏 `AppShape.all(20)` | P1 |
| **选集网格** | 96×44、圆角 16、选中 `accentContainer`、已看勾、观看中细进度条 | `player_episode_grid.dart:132-259` | 尺寸/圆角/比例与 UI-1 不一致；**选集面板 `player_episodes_sheet.dart` 完全不显示观看状态**（与网格不同源） | P1 |
| **线路切换** | 胶囊 stadium、选中容器色、未选中 6% 面板底、`dLine 220` | `player_info_panel.dart:181-228`、`player_episode_grid.dart:75-119`、`player_episodes_sheet.dart`（`ChoiceChip`） | 三处实现三种（`_LineChip` / 内联 chip / M3 `ChoiceChip`），选中色与描边不统一；时长写死 `PlayerMotion.enter` | P1 |
| **设置与比例面板** | 圆角 28 面板、抓手、统一遮罩、真实状态 | `player_episodes_sheet.dart`（半径 28 已对）+ `player_transport_bar.dart` 倍速 `MenuAnchor` | 面板缺抓手；无 `dSheetIn/Out`；倍速菜单项与面板视觉不同源 | P1 |
| **深浅主题** | 视频恒中性黑、控件随 `ColorScheme`、面板随明暗、无硬编码色 | `player_theme.dart`（`PlayerTokens.of`） | 令牌本身正确（`UI2C5_13_C_dark.png` / `UI2C5_15_D_dark_chrome.png` 验证：视频未染色、深色下文字可读）；**缺 `scrimBottom` / `hairline` / `railSurface` 三个语义色**，导致同色系在不同组件各写一遍 | P1 |
| **Cinema Motion** | 9 组时长 + 4 条曲线 | `player_theme.dart:PlayerMotion`（只有 enter/exit/status + 2 曲线 + slide） | 缺 `sheetIn 340 / sheetOut 280 / line 220 / episode 180 / playMorph 180 / speed 200 / buffering 240 / window 320`、`curveSheet(easeOutQuint)`、`curveEmphasis(easeOutBack)`；窗口切换无过渡（`player_stage.dart:762` 硬切） | P1 |

---

## 2. 证据索引（审计阶段已存在的真机截图）

| 截图 | 证明什么 |
|---|---|
| `UI2C5_04_C_state.png` | C 态：片名权重不足、简介行高偏紧、网格列宽偏大 |
| `UI2C5_05_D_state.png` | D 态：侧栏列数不随宽度变化、行距不均 |
| `UI2C5_06_D_chrome.png` | D 态控制层：顶栏贴边、中央键偏大、底栏与顶栏渐变不对称 |
| `UI2C5_13_C_dark.png` | 深色 C 态：面板与页面同黑，底栏缺少层次分隔 |
| `UI2C5_15_D_dark_chrome.png` | 深色 D 态：侧栏底色与视频画布几乎同色，边界靠 1px 描边撑住 |
| `UI2C5_16_C_immersive_dark.png` / `_17_..._chrome_dark.png` | B 布局（C 沉浸复用）：三层结构与控件可读性 |

---

## 3. 实施顺序（与任务书一致）

1. **5B** 先补 `PlayerMetrics` + 扩展 `PlayerMotion`（度量与动效的唯一来源），再把四态组件对到 UI-1 数值。
2. **5C** 组件与面板精修：选集面板状态标记、线路胶囊统一、侧栏列宽、时间轴三态。
3. **5D** Cinema Motion：窗口切换过渡、面板 `sheetIn/Out`、按压回弹。
4. **5E** 主题与自适应验收：深/浅/纯黑、动态色、窗口变化。
5. **5F** 真机截图与交付：A（合盖）/ B（代码路径 + C 沉浸等效）/ C / D，交互记录，APK 与提交。

---

## 4. 审计期未覆盖（不得当作 PASS）

- **B 态真机窗口条件**：本机展开横屏是 822×707dp（`railWidthFor` 给 360dp → 走 D），
  UI-1 的 B 需要「横屏但侧栏放不下」。本阶段**不用 `wm size` 造窗口**，
  B 只能以「C 沉浸复用的同一布局」+ 代码路径证明，真机窗口记为 **NOT TESTED**。
- **物理铰链避让**：该机型 `FoldingFeature.bounds` 恒为 0×0（UI-2C-4-R1 已结论），仍为 **BLOCKED**。
