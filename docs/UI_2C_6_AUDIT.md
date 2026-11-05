# UI-2C-6-0 只读审计报告

- 阶段：UI-2C-6-0（只读审计，**未修改任何代码**）
- 代码基线：`da5dbf1`（UI-2C-5 收口），`git status --porcelain` 为空
- 设计基准：`bf4f5a7`（UI-1 定稿）
- 设备：SM-W9025（Galaxy Z Fold6 / W25，Android 15，1856×2160 @2.63）
- 测试源：巴士动漫（`Dm84`）
- 审计方法：源码逐文件阅读 + `grep` 交叉引用 + 真机日志（`PLAYER …`）比对；未运行任何写操作

判定口径：

| 标记 | 含义 |
|---|---|
| VERIFIED | 已由源码行号 + 真机日志双向确认 |
| PARTIAL | 部分成立：结构存在但不符合目标，或缺一层接线 |
| MISSING | 当前代码中不存在该能力 |
| UNKNOWN | 现有接口无法取得可靠数据，需新增数据源才能判定 |

---

## §0 结论速览

| # | 审计项 | 结论 | 一句话 |
|---|---|---|---|
| A | C 态实际组件树 | **VERIFIED（结构不符合目标）** | 默认是「视频 + 信息 + 网格 + 运输条」的详情页式布局，不是沉浸观影结构 |
| B | D 态实际组件树 | **VERIFIED（结构不符合目标）** | 侧栏宽度是固定档位（本机 360dp，主区 462dp），无双区域比例计算、无收起、无位移动画 |
| C | 上下控制区重复 | **VERIFIED（重复存在）** | C 非沉浸态：时间轴 ×2、播放键 ×2、比例 ×2、沉浸入口 ×2；B/C 沉浸态：选集入口 ×2 |
| D | 沉浸选集内重复功能按钮 | **PARTIAL** | 选集面板自身**干净**（无播放/进度/锁按钮）；重复来自「入口重复 + 底层控制层透出」，不是面板复制控件 |
| E | 方向锁入口/状态/宿主实现 | **MISSING** | 全仓无 `setRequestedOrientation`；`_locked` 的真实语义是**控制层锁定**，与屏幕方向无关 |
| F | 能力边界功能区 | **MISSING** | 无能力 DTO、无能力面板；`PlayerFacade` 仅暴露 9 个方法，多项候选能力无数据源 |
| G | 生命周期与窗口切换状态保持 | **VERIFIED** | `configChanges` 含 `orientation\|screenSize`，旋转不重建 Activity；窗口切换只换布局子树，不重建 Facade |

---

## §1 C 态（展开竖屏）实际组件树

文件：`lib/ui/player/layouts/player_portrait_layout.dart`（584 行）

```
PlayerPortraitLayout.build (L104)
├─ if (expanded && immersive)  → PlayerLandscapeLayout(...)        L107   ← 竖屏复用「横屏」chrome
└─ else ColoredBox
   └─ Column
      ├─ ① 视频区  AspectRatio + SafeArea + Stack
      │     ├─ GestureDetector（单击切控制层 / 双击播放 / 横滑 seek）
      │     ├─ _PortraitVideoTopBar        L169  （返回 + 标题 + 比例胶囊）
      │     ├─ _PortraitPlayButton         L179  （中央播放/暂停）
      │     ├─ _PortraitMiniTimeline       L190  （视频内时间轴，内含 PlayerTimeline）
      │     └─ PlayerStatusOverlay         L198
      ├─ ② Expanded(ListView)
      │     ├─ PlayerInfoPanel             L222  （片名/副信息/简介/线路胶囊）
      │     ├─ _ImmersiveButton            L232  （info panel trailing，进入沉浸）
      │     ├─ PlayerEpisodeGrid           L240  （真实剧集网格）
      │     └─ _OpenEpisodesEntry          L249  （A 态才出现的选集入口，同 sheet）
      └─ ③ PlayerTransportBar             L263  （时间行 + 主键 + ±10 + 倍速 + 比例 + 沉浸/全屏）
```

真机日志（13:03:09.712）：

```
PLAYER window w=707 h=822 orient=portrait src=fullscreen phys=707x822
  posture=FLAT(window-manager) layout=C(posture) folds=unknown rail=0 hinge=no-usable-hinge
```

**问题定位**

1. 视频区与底部运输条**同时**承担播放控制 → 上下两套控件（见 §3 矩阵）。
2. `_immersive` 打开后进入的是 `PlayerLandscapeLayout`（L107）——该布局的尺寸假设是横屏（顶栏左右贴边、底栏左右分栏），在 707×822 竖屏里比例失配。
3. 沉浸态下信息区（简介/线路胶囊/网格）整体消失，用户回不到「选集浏览」，只能开 sheet。

---

## §2 D 态（展开横屏）实际组件树

文件：`lib/ui/player/layouts/player_split_layout.dart`（235 行）

```
PlayerSplitLayout.build (L123)
├─ rail = window.railWidth                       L123
├─ if (rail <= 0) → ColoredBox(canvas) → _overlay(context)      L126-128  （退化为 B 同款整屏）
└─ else Row(children)
   ├─ railWidget = SizedBox(width: rail, child: _PlayerSideRail)  L134-138
   │     └─ _PlayerSideRail (L168)
   │           ├─ 底色 tokens.railSurface + 描边 tokens.hairline  L199
   │           ├─ PlayerInfoPanel(compact)                        L217
   │           └─ PlayerEpisodeGrid(railWidth)                    L228
   ├─ (hingeGutter)                                               L154/157
   └─ main = Expanded → ColoredBox(canvas) → _overlay(context)     L132
```

`_overlay`（L89）与 B/C 沉浸共用 `PlayerLandscapeLayout`：顶栏 + 中央控制 + 拖拽预览 + 底栏 + 状态层。

侧栏宽度来源 `lib/ui/player/player_window.dart:216-227`：

```dart
static double railWidthFor(double width) {
  if (width < 800) return 0;
  if (width < 1000) return 360;
  if (width < 1200) return 380;
  return 400;
}
```

真机日志（13:00:41.276）：`w=822 h=707 landscape … layout=D(posture) rail=360R` → 主区 462dp，实际比例 **56 / 44**，且与窗口宽度无比例关系。

**问题定位**

| 目标（任务书） | 现状 | 结论 |
|---|---|---|
| 播放区 ≈ 50%，选集区 ≈ 50% | 固定 360dp（本机 56/44；窗口 1000dp 时变 62/38，窗口 1200dp 时变 67/33） | MISSING |
| 选集侧栏可收起/推入 | 无收起按钮，`rail > 0` 时侧栏恒定存在 | MISSING |
| 展开/收起位移动画 | `_PlayerSideRail` 是普通 `SizedBox`，无 `AnimatedContainer`/`AnimatedPositioned`/`SlideTransition` | MISSING |
| 收起后画面获得更多空间 | 收起动作不存在 | MISSING |
| 铰链有效时避让 | `hingeGutter` 仅对 `HingeAxis.vertical` 生效，且需 `fold == hinge && hingeBounds != null` | PARTIAL（逻辑在，真机 bounds 恒 0×0，历史上已记 BLOCKED） |

---

## §3 上下控制区「重复」矩阵（具体位置）

| 功能 | 位置 1 | 位置 2 | 是否重复 |
|---|---|---|---|
| 时间轴 | `player_portrait_layout.dart:190` `_PortraitMiniTimeline` → `PlayerTimeline`（定义在 `:443`） | `player_transport_bar.dart:88` `PlayerTimeline` | **重复（C 非沉浸）** |
| 播放/暂停 | `player_portrait_layout.dart:179` `_PortraitPlayButton` | `player_transport_bar.dart:113` `_TransportPrimary` | **重复（C 非沉浸）** |
| 画面比例 | `player_portrait_layout.dart:341-356` 比例胶囊（`_PortraitVideoTopBar` 内，点击在 `:345`） | `player_transport_bar.dart:156-157` `_TransportChip(label: aspectLabel)` | **重复（C 非沉浸）** |
| 进入沉浸 | `player_portrait_layout.dart:232` `_ImmersiveButton`（info panel 尾部） | `player_transport_bar.dart:161-170` 沉浸/全屏图标 | **重复（C 非沉浸）** |
| 选集入口 | `player_top_bar.dart:136`（顶栏 `选集 · N` chip） | `player_bottom_controls.dart:253 / 258`（底栏 `选集 · N` chip） | **重复（B / C 沉浸 / D）** |
| 时间轴（沉浸） | `player_bottom_controls.dart:226` | — | 唯一，正确 |
| 中央播放键（沉浸） | `player_landscape_layout.dart:159` `PlayerCenterControls` | — | 唯一，正确 |

结论：**C 非沉浸态是重复的重灾区（4 组）**；沉浸态只剩「选集入口 ×2」。

---

## §4 沉浸选集内的重复功能按钮

文件：`lib/ui/player/panels/player_episodes_sheet.dart`（283 行）

```
_EpisodeSheet (L9)
└─ DraggableScrollableSheet (L50) 0.62 / 0.4 / 0.92
   ├─ 抓手条
   ├─ 标题「选集 · ${vod.vodName}」+ 集数                     L84
   ├─ 线路胶囊 AnimatedContainer                             L124
   ├─ GridView.builder 网格                                  L152
   └─ _SheetEpisodeTile（当前集 / 已看 ✓ / 观看中进度条）      L194
   └─ 关闭：Navigator.pop((flag, episode))
```

**结论：面板自身不含任何播放、进度、方向、比例、倍速按钮**（无 `PlayerTimeline`、无 `IconButton`、无 `PlayerCenterControls`）——这一点是 VERIFIED 的。

用户感知到的「重复按钮」实际有两个来源：

1. **入口重复**：顶层控制层同时存在顶栏 `选集 · N`（`player_top_bar.dart:136`）与底栏 `选集 · N`（`player_bottom_controls.dart:258`），点任一都弹同一个 sheet。
2. **底层 chrome 透出**：`showModalBottomSheet` 使用默认 0.35 左右的 scrim，sheet 高度 62%，其上方仍能看到顶栏 chip、中央控制、底栏 —— 在深色主题下与 sheet 顶部连成一片，视觉上像「面板里还有按钮」。

→ 处理方向（6-1 实施）：去掉底栏 `选集` chip（或顶栏二选一）、提高 sheet 遮罩对比度/裁掉 sheet 上方控件的可见性；**不新增**控件。

---

## §5 方向锁：入口、状态、宿主实现

| 检查点 | 现状 | 结论 |
|---|---|---|
| Dart 侧真实锁定调用 | 只有 `SystemChrome.setPreferredOrientations(const <DeviceOrientation>[])`：`lib/ui/player/player_view.dart:128`（错误页复原）、`lib/ui/player/widgets/player_stage.dart:612`（`dispose` 复原）。空列表语义 = 交回系统，**不是锁定** | MISSING |
| 锁定 API（Android） | `grep setRequestedOrientation|SCREEN_ORIENTATION|requestedOrientation` 于 `android/app/src/main/kotlin` **零命中** | MISSING |
| UI 上的「锁」图标 | `player_stage.dart:71 bool _locked = false`；`_toggleLock()`（L1099-1102）只做 `setState(() => _locked = !_locked)`；`_locked` 的作用见 L720 / L1027：**锁定后控制层不再自动隐藏、点击只切显隐** | PARTIAL（有视觉，无方向语义） |
| 宿主可用的方向钩子 | `MainActivity.kt`（`android/app/src/main/kotlin/com/m3catvod/MainActivity.kt`）只做 `WindowCompat.setDecorFitsSystemWindows(window,false)` + 透明系统栏；`onCreate/onResume/onPause` 无方向逻辑 | MISSING |
| 方向变化是否重建 | `AndroidManifest.xml:30` 的 `configChanges` 覆盖 orientation / keyboardHidden / keyboard / screenSize / smallestScreenSize / locale / layoutDirection / fontScale / screenLayout / density / uiMode → 旋转不重建 Activity，Dart 状态保留 | VERIFIED |
| 全屏/沉浸系统 UI | `player_stage.dart:461`（`immersiveSticky` 进入）、`:525-526`（全屏切换）、`:612-613`（`dispose` 复原 `edgeToEdge`）；`main.dart:29-30` 全局 `edgeToEdge` | VERIFIED |
| 折叠姿态是否受方向锁影响 | 姿态来自 `FoldProbeBridge`（WindowManager，只读）；`PlayerWindowInfo.of` 只用窗口尺寸 + 姿态 | VERIFIED（不冲突） |

**结论：方向锁当前是「图标 + 控制层锁定」，不是屏幕方向锁，全部 MISSING。**

实施约束（6-3 必须遵守）：

- 新增最小 MethodChannel（建议 `m3catvod/orientation`，方法 `lock` / `unlock` / `state`），宿主侧保存 `activity.requestedOrientation` 原值 → 锁时写 `SCREEN_ORIENTATION_LOCKED` → 解锁时**还原保存值**，不是写死 `UNSPECIFIED`。
- 禁止读写 `Settings.System.ACCELEROMETER_ROTATION` / `USER_ROTATION`（本阶段真机验证时曾用它们造窗口条件，产品代码不得使用）。
- 锁只影响方向请求；窗口尺寸/折叠姿态照旧由 WindowManager 上报 → A/B/C/D 判定不变。
- 页面退出（`player_stage.dispose`、`player_view` 错误页）必须 `unlock` 并恢复进入前的 `requestedOrientation`。

---

## §6 能力边界功能区

### 6.1 现状

- 全仓无能力 DTO：`grep "class .*Abilit|class .*Capab|enum .*Abilit"` 于 `lib/**/*.dart` **零命中**。
- 无能力面板/入口：播放器所有 UI 文件里没有「能力」「Capability」「Abilities」字样。
- `lib/ui/player/controller/player_facade.dart`（157 行）公开面只有：`snapshot`、`controller`、`aspectMode`、`initialize`、`play`、`pause`、`seekTo`、`setPlaybackSpeed`、`setVolume`、`setAspectMode`、`dispose`（L21-47）。注释明确：「字幕、音轨、弹幕、解码档位等底层不存在的能力不在这里伪造」。
- `lib/ui/player/controller/player_snapshot.dart`（128 行）字段：`isInitialized / isPlaying / isBuffering / position / bufferedPosition / duration / playbackSpeed / volume / errorDescription / aspectRatio / size`（L26-38）+ 派生 `hasError / hasDuration / sizeLabel / progress / bufferFraction / isEnded`。
- 引擎：`video_player: ^2.10.0`（`pubspec.yaml:38`）→ `VideoPlayerController`，**不暴露**解码器类型、HDR、音轨、字幕轨。
- 亮度手势是**自绘黑遮罩**：`lib/ui/player/widgets/player_video_surface.dart:37` `ColoredBox(color: Color.fromRGBO(0, 0, 0, 1 - brightness))`；`player_stage.dart:75 double _brightness = 1`、`:759` 拖动改值。→ 不是系统亮度。

### 6.2 候选能力 × 数据来源 × 可判定性

| 能力 | 真实数据来源 | 可判定性 | 初判状态 |
|---|---|---|---|
| 画面比例模式 | `PlayerFacade.aspectMode`（`PlayerAspectMode.auto/16x9/4x3/fill`） | 有 | 已支持 |
| 倍速播放 | `PlayerSnapshot.playbackSpeed` + `setPlaybackSpeed` | 有 | 已支持 |
| 音量 | `PlayerSnapshot.volume` + `setVolume`（引擎音量，非系统音量） | 有 | 已支持（内部音量） |
| 缓冲与网络 | `PlayerSnapshot.bufferedPosition / isBuffering`；`PLAYER state` 日志有 `host=` | 有 | 已支持 |
| 播放线路 | `EpisodeGroup` / `RouteContext`（页面已加载） | 有 | 已支持 |
| 硬件解码 / 软件解码 | `video_player` 无 API；内核 Kotlin 侧无 decode 接口 | 无 | **UNKNOWN**（需新增宿主接口，本阶段不做） |
| HDR / 色彩格式 | 同上；`QuarkTvAuth.kt:292/567` 的 `dolby_vision` 是**夸克请求参数**，与本地解码无关 | 无 | **UNKNOWN**（不得拿它冒充） |
| 音轨切换 / 字幕选择 / 字幕加载 | `VideoPlayerController` 不提供 track API；`PlayerFacade` 无方法 | 无 | **暂不支持** |
| 画中画（PiP） | `AndroidManifest.xml` 无 `supportsPictureInPicture` | 无 | **暂不支持** |
| 投屏（Cast） | 无任何 cast 依赖/通道 | 无 | **暂不支持** |
| 音频输出（耳机/扬声器切换） | 无 AudioManager 桥接 | 无 | **暂不支持** |
| 亮度手势 | 自绘遮罩（`player_video_surface.dart:37`） | 有（但非系统亮度） | 已支持（应用内调光），文案需注明 |
| 当前设备/播放源限制 | 实时可读：`aspectRatio`、`size`、`errorDescription`、`host` | 有 | 已支持（状态展示） |

→ 结论：能力区只能落 **「比例 / 倍速 / 音量 / 缓冲 / 线路 / 调光 / 当前播放参数」= 已支持**，**「音轨 / 字幕 / PiP / 投屏 / 音频输出」= 暂不支持**（写原因，不给开关），**「硬解 / 软解 / HDR」= UNKNOWN**（写「无数据接口」，不写「支持」）。任何「已支持」都必须绑定上面列出的真实字段。

---

## §7 生命周期与窗口切换的状态保持

| 机制 | 位置 | 行为 |
|---|---|---|
| Activity 不重建 | `AndroidManifest.xml:30` | 旋转/尺寸变化走 `onConfigurationChanged`，Flutter 侧只收到 `MediaQuery` 变化 |
| Facade 持有者 | `player_stage.dart`（`late final PlayerFacade _facade`），`dispose` 前保存位置 | 只有 stage 重建才会重建 Facade |
| stage 身份键 | `player_view.dart:216` `key: ValueKey('$saveFlag\|$saveEpisodeId')` | **只有换线路/换集**才重建 stage；窗口变化不重建 |
| 布局切换 | `player_stage.dart:783-788` `switch (window.layout)` + 外层 `AnimatedSwitcher(window 320ms)` + `KeyedSubtree(ValueKey(layout.name))` | 只替换布局子树，Facade/Controller 不变（UI-2C-5 真机已验证：C↔D 无 `stage create`） |
| 播放状态 | `_phase/_showControls/_locked/_immersive/_speed/_aspectIndex/_watch` 等都在 stage State | 窗口切换不丢；stage 重建才重置 |

真机佐证（UI-2C-5 与 UI-2C-4-CONTINUE 记录）：`PLAYER window … layout=C → layout=D` 之间无 `PLAYER stage create` / `init ok` / `page create`，位置单调推进。

结论：6-2 的「侧栏推入/收起」必须在 stage 内部用动画状态实现，**不得**通过重建 stage 或 push 新路由实现。

---

## §8 实施文件清单（6-1 ~ 6-4）

| 子阶段 | 新增 | 修改 |
|---|---|---|
| 6-1 C 态布局纠偏 | — | `lib/ui/player/layouts/player_portrait_layout.dart`（删 `_PortraitMiniTimeline`/`_PortraitPlayButton` 重复层、改为点视频唤出统一控制层）、`lib/ui/player/widgets/player_transport_bar.dart`（比例/沉浸入口去重）、`lib/ui/player/widgets/player_bottom_controls.dart`（去重复「选集」chip）、`lib/ui/player/widgets/player_top_bar.dart`（保留唯一选集入口）、`lib/ui/player/layouts/player_landscape_layout.dart`（竖屏复用时的尺寸适配） |
| 6-2 D 态双区域 | `lib/ui/player/layouts/player_split_layout.dart` 内新增 `_railSlide` 状态/动画（或独立 `widgets/player_rail_panel.dart`） | `player_window.dart`（新增 `railWidth` 的 50/50 计算入口，**保留** `railWidthFor` 作为 B/C 回退档位）、`player_split_layout.dart`（收起/展开 + `AnimatedPositioned`/`SlideTransition`）、`player_stage.dart`（`bool _railOpen = true` + 传参） |
| 6-3 方向锁 | `android/app/src/main/kotlin/com/m3catvod/OrientationBridge.kt`、`lib/ui/player/controller/orientation_lock.dart` | `MainActivity.kt`（attach）、`player_stage.dart`（锁按钮接真实桥 + `dispose` 复原）、`player_top_bar.dart`（锁定态视觉） |
| 6-4 能力区 | `lib/ui/player/controller/player_capabilities.dart`（DTO + 状态枚举）、`lib/ui/player/panels/player_capabilities_sheet.dart` | `player_stage.dart`（入口 + 数据装配）、`player_bottom_controls.dart` 或顶栏（入口按钮）、`player_theme.dart`（状态色语义：ok/na/unknown） |

改动边界：不触碰 `PlayerFacade`/`VideoPlayerFacade` 的实现语义（只加只读 getter 化的能力装配在 stage 层）、不改内核/Media3/站源/Quark/历史结构。

---

## §9 风险与需批准事项

1. **D 态 50/50 与 `railWidthFor` 冲突**：`railWidthFor` 是 UI-1 定稿档位（360/380/400）。若严格 50%，窗口 822dp 时侧栏应为 411dp（现 360）。→ 建议：6-2 用 `railWidth = clamp(size.width * 0.5, 320, 560)`，并在报告中标注「与 UI-1 档位表的差异及理由」。**需确认是否允许覆盖 UI-1 的 `railWidthFor` 结果**。
2. **方向锁的宿主写法**：`SCREEN_ORIENTATION_LOCKED` 在折叠屏上的实际行为需真机验证（合盖/展开是否被系统覆盖）。若系统在合盖时强制切屏，需记录为 BLOCKED 而不是伪造 PASS。
3. **能力区 HDR/硬解**：无接口 → 只能 UNKNOWN。若产品要求「已支持」，需追加宿主接口（超出本阶段授权）。
4. **C 沉浸是否保留**：审计建议去掉「沉浸」这一跳（默认即沉浸、点视频唤控制），但这会移除现有交互入口。**需确认**是保留按钮还是并入默认结构。

---

## §10 审计结论

- 7 项审计全部完成：**VERIFIED 3 / PARTIAL 1 / MISSING 3**。
- 未修改任何代码；未生成 APK；工作区在审计前后均为 clean。
- 等待批准后进入 **UI-2C-6-1（C 态布局纠偏）**，顺序 6-1 → 6-2 → 6-3 → 6-4 → 6-5，每阶段单独提交报告。
