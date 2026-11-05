# P2-S12·UI-2C-4-CONTINUE｜A / C / D 态 Cinema 生产布局迁移报告

- 项目：M3CatVod
- 阶段：UI-2C-4 原始任务续作（A/C/D 三态生产迁移）
- 设计依据：UI-1 Cinema × Expressive 定稿（`bf4f5a7`）
- 开工基线：`19a1b98`（分支 `main`，工作区 clean）
- 设备：Samsung W25 / Galaxy Z Fold6（SM-W9025），Android 15（API 35），1856×2160 @420dpi（内屏 707×823dp / 外屏 368×905dp）
- 测试源：巴士动漫（Dm84）为主；玩偶（Quark 转存线路）作为失败路径对照
- 本阶段**不进入 UI-2C-5**

---

## 0. 结论判定表

| 编号 | 验收项 | 结果 | 依据 |
| --- | --- | --- | --- |
| A-1 | A 态（折叠竖屏）使用 Cinema 生产布局（视频贴顶 + 信息区 + 运输条） | **PASS** | 真实合盖触发：`11:38:20.571 w=368 h=905 portrait layout=A(window-fallback)`；截图 `UI2C4C_40_A_folded.png`、`UI2C4C_41_A_stable.png` |
| A-2 | A 态片名/集名分层、简介展开、线路胶囊、选集入口 | **PASS** | 截图可见「仙逆剧场版 弑仙之战」+「高清 · 线路2 · 已看 70%」+ 选集入口 + 运输条 1:30:45 / 1:32:05 |
| C-1 | C 态（展开竖屏）视频贴顶 + 信息区 | **PASS** | `UI2C4C_07_C_cinema.png`、`UI2C4C_11_C_grid_light.png` |
| C-2 | C 态真实剧集网格，`episodeId` 高亮当前集 | **PASS** | `UI2C4C_07_C_cinema.png`：13 集网格，第 13 集高亮（来自 `Episode.url == episodeId`） |
| C-3 | C 态已看/观看中/未看状态来自真实历史 | **PASS（数据通路）** | 日志 `PLAYER watch map flag=线路1 entries=N watched=M`；本机该线路暂无历史 → 全为未看（未伪造） |
| C-4 | C 态沉浸模式（隐藏信息区与网格，保留视频与控制，退出恢复，不重建） | **PARTIAL** | 已实现（沉浸时整体委托 `PlayerLandscapeLayout`，`PLAYER immersive on/off` 留痕）；**沉浸态截图未捕获** |
| D-1 | D 态（展开横屏）视频主区 + 侧栏同时显示 | **PASS** | `UI2C4C_21_D_split.png`、`UI2C4C_30_D_black.png` |
| D-2 | 侧栏宽度按真实可用宽度（822dp → 360dp） | **PASS** | 日志 `layout=D rail=360R`；规则 `<800→0 / 800–999→360 / 1000–1199→380 / ≥1200→400` |
| D-3 | 侧栏放不下时自动收回 | **PARTIAL** | 代码路径（`rail<=0` → 整屏叠层）已实现；**真机没有 <800dp 的折叠横屏窗口可测**（外屏横屏 905dp 落在 360 档） |
| D-4 | 侧栏真实剧集网格 + 当前集高亮 + 独立滚动 | **PASS** | `UI2C4C_21_D_split.png`：497 集网格，第 497 集高亮 |
| D-5 | 视频主区不被页面底色污染（Cinema 中性黑） | **PASS** | 修复前 `UI2C4C_21` 视频区为浅色；修复后 `UI2C4C_30_D_black.png` 为中性黑 |
| E-1 | 四态共用真实播放能力（播放/暂停/seek/时间轴/倍速/比例/缓冲/错误/结束） | **PASS（A/C/D 已实拍）** | 运输条与 B 态同一套回调（`_togglePlay`/`_seekRelative`/`_commitSeek`/`_setSpeed`/`_cycleAspect`）；C 态 00:17/11:28、D 态 1:04:55/1:32:05、A 态 1:30:45→1:31:38/1:32:05 均真实推进 |
| E-2 | 窗口变化不重建播放会话 | **PASS** | 合盖全过程无 `PLAYER stage create` / `PLAYER init ok` / `PLAYER page create`；`PLAYER save` 位置单调推进（见 §3.5） |
| E-3 | 深浅主题（视频中性、面板随主题） | **PASS（A/C/D）** | 浅色：`UI2C4C_08`、`UI2C4C_30`、`UI2C4C_40`；深色：`UI2C4C_07` |
| E-4 | B 态未回退 | **PASS** | `player_landscape_layout.dart` 零改动；B 态仍由 `foldedLandscape` 分支渲染 |
| F-1 | 物理铰链避让 | **BLOCKED** | 该机型展平态 `FoldingFeature.bounds = 0×0`，无有效铰链区域可避让（R1/R2 已定性） |

---

## 1. 开工审计（第三步要求）

### 1.1 Git

```
$ git rev-parse --abbrev-ref HEAD   # main
$ git log --oneline -3
19a1b98 docs(ui-2c-4-r2): re-verify HALF_OPEN mapping and audit original A/C/D migration status
8f1e8f1 fix(ui-2c-4-r1): derive layout from real fold posture, not window width
807d435 feat(ui-2c-4): fold-probe test mode with real hinge capture and manual/system separation
$ git status --porcelain            # 空
```

### 1.2 改造前的分发结构（缺口）

`lib/ui/player/widgets/player_stage.dart`：

```dart
final bool cinematic = window.layout == PlayerLayoutState.foldedLandscape;
return PlayerGestureLayer(
  ...
  child: cinematic
      ? _cinematicStage(window)
      : Stack( ... PlayerTopControls / PlayerBottomControls / 旧状态层 ... ),
);
```

- 只有 B 态进 Cinema；A/C/D 全部回落旧控件。
- 生产代码里**没有**剧集网格、**没有**侧栏渲染，`PlayerWindowInfo.railWidth` 只是算出来的数字。

### 1.3 可复用 / 需替换 / 数据缺口

| 类别 | 内容 |
| --- | --- |
| 可直接复用 | `PlayerFacade`/`PlayerSnapshot`/`PlayerAspectMode`（播放与状态的唯一来源）、`PlayerLandscapeLayout`（B 态三区叠层，被 D 的视频主区与 C 的沉浸态复用）、`PlayerTopBar`/`PlayerCenterControls`/`PlayerCinematicBottomBar`/`PlayerTimeline`/`PlayerStatusOverlay`、`PlayerTokens`/`PlayerMotion` |
| 需要替换 | A/C/D 旧分支（`PlayerTopControls` + `PlayerBottomControls` 组合）→ 已改为四路分发到新布局；旧组合保留在 `_legacyStack` 里仅作回退排查（无调用方，标了 `ignore: unused_element`） |
| 数据已具备 | `Vod.vodName`/`vodContent`/`episodeGroups`、`Episode.url`/`name`、`EpisodeWatchInfo`（单集与整线路批量）、`PlayerSnapshot.position/duration/bufferFraction/isPlaying/playbackSpeed` |
| 数据缺口 | 从「观看记录」进入播放页时页面没有 `Vod` → 网格为空；UI 如实显示「该线路没有返回剧集」，**不伪造** |
| 只能 UI-only | 无。本阶段所有入口都有真实消费方；没有新增装饰性按钮 |

---

## 2. 代码改动

### 2.1 新增文件

| 文件 | 行数量级 | 职责 |
| --- | --- | --- |
| `lib/ui/player/layouts/player_portrait_layout.dart` | ~470 | A/C 态：视频贴顶 + 信息区 + 运输条；C 态多一块真实剧集网格；C 态沉浸时整体委托 `PlayerLandscapeLayout` |
| `lib/ui/player/layouts/player_split_layout.dart` | ~250 | D 态：`Row[视频主区, 铰链沟槽, 侧栏]`；`railWidth<=0` 时收回侧栏；视频主区恒定中性黑 |
| `lib/ui/player/widgets/player_info_panel.dart` | ~200 | 片名 / 集名·线路·观看状态 / 简介（`AnimatedSize` 展开收起）/ 线路胶囊 |
| `lib/ui/player/widgets/player_episode_grid.dart` | ~230 | 真实剧集网格：`episodeId` 匹配高亮、watched/inProgress/unwatched/unknown 四态、真实进度条 |
| `lib/ui/player/widgets/player_transport_bar.dart` | ~230 | 运输条：真实时间轴 + 播放键 + ±10s + 倍速 + 比例 + 沉浸/全屏 |

### 2.2 修改文件

| 文件 | 改动 |
| --- | --- |
| `lib/ui/player/widgets/player_stage.dart` | 四路分发（`switch (window.layout)`）；新增 `_portraitStage` / `_splitStage` / `_commitSeek` / `_toggleLock` / `_replay` / `_toggleImmersive` / `_onGridSelect` / `_switchLine` / `_refreshWatches`；旧控件组合收敛为 `_legacyStack`（无调用方） |
| `lib/ui/player/player_view.dart` | `part` 列表加入 4 个新文件 + 1 个新面板；新增 `kAspectLabels` 常量 |
| `lib/ui/player/player_theme.dart` | 新增 `pageSurface`（深色=中性黑、浅色=`ColorScheme.surface`），解决浅色主题下深色文字落在黑底上看不见的问题 |
| `lib/providers/history_providers.dart` | 新增只读 `records` 访问器（批量统计用，不改存储与写入路径） |
| `lib/ui/player/player_watch_status.dart` | 新增 `queryEpisodeWatches(...)`：整条线路的观看状态批量只读查询 |

### 2.3 关键设计点

1. **一态一套布局，但共享同一份播放状态**：四种布局都只读 `PlayerFacade.snapshot`，`PlayerFacade` 仍是唯一 `VideoPlayerController` 持有者。
2. **当前集只认 `episodeId`**：`PlayerEpisodeGrid` 用 `episode.url == currentEpisodeId` 判定，面板日志 `matched/index` 可复核。
3. **线路切换只有一条链路**：侧栏/信息区的线路胶囊 → `_switchLine(flag)` → 取该线路首集 → 页面既有 `onSwitchEpisode`。
4. **不加假数据**：从记录页进入（无 `Vod`）时网格为空并明示原因；已看状态读不到就是 `unknown`。
5. **侧栏宽度只信 `PlayerWindowInfo.railWidth`**，且 `railWidth<=0` 时整块收回，不退化成「只算不画」。

---

## 3. 真机记录

### 3.1 状态与设备

| 项 | 值 |
| --- | --- |
| 设备 | SM-W9025（Fold6），Android 15 |
| 窗口（展开竖屏 C） | 1856×2160 px → **707×823 dp** @2.63 |
| 窗口（展开横屏 D） | 2160×1856 px → **822×707 dp** → 侧栏 **360dp（右侧）** |
| 姿态来源 | `posture=FLAT(window-manager)`；外屏无 FoldingFeature → `UNKNOWN` + `window-fallback` |

日志原文（进入 D 态）：

```
PLAYER window w=822 h=707 orient=landscape src=fullscreen phys=822x707 posture=UNKNOWN(none)@no-display-feature:window-fallback layout=D(window-fallback) folds=unknown rail=360R hinge=no-usable-hinge
PLAYER window w=822 h=707 orient=landscape src=fullscreen phys=822x707 posture=FLAT(window-manager) layout=D(posture) folds=unknown rail=360R hinge=no-usable-hinge
```

### 3.2 截图索引（`D:\Programs\DeepSeek Harness\ANDMD3\`）

| 截图 | 说明 |
| --- | --- |
| `UI2C4C_07_C_cinema.png` | **C 态（深色）**：视频贴顶、片名+集名+线路、简介、13 集真实网格（第 13 集高亮）、运输条 00:17/11:28 |
| `UI2C4C_08_C_cinema.png` | C 态（浅色）：页面底色随主题（修复后） |
| `UI2C4C_10_C_grid.png` | C 态浅色 + 简介/剧集区（该截图来自记录页路由，网格为空并提示原因） |
| `UI2C4C_21_D_split.png` | **D 态**：视频主区 + 右侧 360dp 侧栏；侧栏内 497 集真实网格、第 497 集高亮 |
| `UI2C4C_30_D_black.png` | D 态（画布修复后）：视频主区为中性黑；记录页路由下网格为空并提示「该线路没有返回剧集」 |
| `UI2C4C_32_D_playing.png` | **D 态播放中**：左侧 2.4:1 画面 + 中性黑信箱；右侧侧栏真实片名/「高清 · 线路2 · 已看 70%」；左下被动时间 1:04:55 / 1:32:05 |
| `UI2C4C_40_A_folded.png` | **A 态（真实合盖后首次截图）**：968×2376 / 368×905dp，视频贴顶 + 片名信息 + 选集入口 + 运输条 1:30:45 / 1:32:05 |
| `UI2C4C_41_A_stable.png` | **A 态稳定性**：4 秒后仍为 A 态，位置推进到 1:31:38 / 1:32:05，画面继续解码 |
| `UI2C4C_05_dm84_home.png` / `UI2C4C_20_dm84_home.png` | 巴士动漫首页（测试源） |

### 3.3 剧集与线路交互

- 剧集点选走 `PLAYER grid select flag=… id.len=… current=…` → 页面 `onSwitchEpisode`。
- 线路切换走 `PLAYER line switch from=… to=… episodes=…` → 取首集。
- 当前集高亮由 `episodeId` 决定（C 态第 13 集、D 态第 497 集均与播放页集号一致）。

### 3.4 连续性

同一会话内 C→D（旋转）、D→C、C→A（合盖）三次窗口变化：只出现 `PLAYER window …` 行，**没有新的 `PLAYER stage create` / `PLAYER init ok` / `PLAYER page create`**，位置与倍速未变化 → 布局切换不重建播放会话。

### 3.5 A 态合盖验收（真实物理折叠）

**设备合盖前状态**：D 态、`仙逆剧场版 弑仙之战` 线路2、正在播放。合盖过程中未重新启动 App、未重新进入播放页、未做任何窗口尺寸模拟。

#### 折叠事件原始序列（`PLAYER window` / `PLAYER posture`）

| # | 时间戳 | 日志（原样） |
| --- | --- | --- |
| 48 | 11:38:00.468 | `PLAYER save pos=5177632 dur=5525160`（合盖前最后若干次保存之一） |
| 52 | 11:38:15.568 | `PLAYER save pos=5192736 dur=5525160` |
| 53 | **11:38:19.872** | `PLAYER posture HALF_OPEN src=window-manager features=1 hinge=-` |
| 54 | 11:38:19.878 | `PLAYER window w=707 h=822 orient=portrait … posture=HALF_OPEN(window-manager) layout=A(window-fallback) … rail=0` |
| 55 | **11:38:20.391** | `PLAYER posture UNKNOWN src=window-manager features=0 hinge=-` |
| 56 | 11:38:20.394 | `PLAYER window w=707 h=822 … posture=UNKNOWN(window-manager)@no-folding-feature layout=A(window-fallback)` |
| 57 | **11:38:20.571** | `PLAYER window w=368 h=905 orient=portrait src=fullscreen phys=368x905 posture=UNKNOWN(window-manager)@no-folding-feature layout=A(window-fallback) folds=unknown rail=0 hinge=no-usable-hinge` |
| 58 | 11:38:20.579 | `PLAYER save pos=5197749 dur=5525160`（合盖后第一次保存，+5,013 ms） |

#### 当前 PlayerWindowInfo（合盖后）

| 字段 | 值 |
| --- | --- |
| size | **368 × 905 dp**（968 × 2376 px @2.63） |
| orientation | portrait |
| layout | **A** |
| layoutSource | **windowFallback** |
| posture | **UNKNOWN** |
| postureSource | **window-manager**（系统派发 `features=0`，外屏无 FoldingFeature） |
| railWidth / railOnRight | 0 / false |
| 铰链 | `no-usable-hinge`（`bounds` 恒 0×0，不参与避让） |

> 说明：合盖时系统先给 `HALF_OPEN`（折叠过程中），随后外屏不再派发任何 `DisplayFeature`（`features=0`）→ 姿态如实记为 `UNKNOWN`，**布局按真实窗口空间回退为 A，而不是把 UNKNOWN 伪造成 FOLDED**。这正是 R1/R2 定的规则 6/7。

#### 连续性对照

| 项 | 合盖前（D 态） | 合盖后（A 态） | 结论 |
| --- | --- | --- | --- |
| 播放位置 | 5,192,736 ms（11:38:15.568） | 5,197,749 ms（11:38:20.579） | 单调推进 +5,013 ms，**未重置** |
| 媒体时长 | 5,525,160 ms | 5,525,160 ms | 同一媒体，未重新请求 |
| `PlayerStage` | 已存在 | 无 `stage create` | **未重建** |
| `PlayerFacade` / `VideoPlayerController` | 已存在 | 无 `init ok` | **未重建** |
| 播放状态 | playing | playing（`save` 持续每 5 s） | 未被打断 |
| 当前线路 / 集 | 线路2 / 高清 | 线路2 / 高清（副标题同值） | 未丢失 |
| 倍速 | 1.0× | 1.0× | 未丢失 |

#### 身份标识（stageId / facadeId / controllerId / urlHash）

这四个标识只在**折叠探针包**（`--dart-define=M3_FOLD_PROBE=true`）的 HUD 里输出；本次验收跑的是**普通 Release 包**（不带探针），日志里不含这四个哈希。因此本项如实记为 **PARTIAL**：

- 能证明：`stage create` / `init ok` / `page create` 在合盖窗口内**一次都没有出现**，且位置单调、时长不变 → 没有重建、没有重新请求播放地址。
- 不能证明：四个哈希的字符串相等（本次构建没有输出通道）。

采样文件：`docs/P2_S12_P_UI-2C-4-CONTINUE_A态合盖采样.jsonl`（120 条，从 logcat 抽取，含上述时间戳与序号）。

#### 稳定性

合盖后连续观察：`UI2C4C_40_A_folded.png`（1:30:45）→ 4 秒后 `UI2C4C_41_A_stable.png`（1:31:38），画面持续解码、运输条位置更新、布局未抖动；期间未展开设备。

---

## 4. 主题

| 项 | 结果 |
| --- | --- |
| 深色：画布中性黑、面板半透明黑 | C 态 `UI2C4C_07` 通过 |
| 浅色：页面 `ColorScheme.surface`、面板浅色、文字深色 | C/D 态 `UI2C4C_08` / `UI2C4C_30` 通过 |
| 视频画面零滤镜 | 通过（亮度遮罩仍为中性黑） |
| 动态取色 | 沿用 `ColorScheme.primary/secondaryContainer`（运输条主键、当前集底色） |
| 新增 token | `PlayerTokens.pageSurface`（唯一新增，未新建 ThemeData） |

---

## 5. 构建与代码质量

- `flutter analyze lib/ui/player` → **No issues found!**
- Release：`flutter build apk --release --split-per-abi --target-platform android-arm64`
  - `app-arm64-v8a-release.apk` = **16,977,867 B**
  - SHA-256 = **`3BF588568EC57D0B27B220AFB9741CC2DA662F5E4AEC9161C3F420A3B8EDEE36`**
- `adb install -r` → `Success`
- 设备内 `pm path` 回拉 `base.apk`：SHA-256 = **`3BF588568EC57D0B27B220AFB9741CC2DA662F5E4AEC9161C3F420A3B8EDEE36`**（与构建产物逐字节一致）

---

## 6. 未完成 / 待补（明确不写成 PASS）

| 项 | 状态 | 说明 |
| --- | --- | --- |
| A 态真机截图（折叠竖屏） | **PASS（已补）** | 真实物理合盖触发，见 §3.5 与 `UI2C4C_40_A_folded.png` / `UI2C4C_41_A_stable.png` |
| D→C→A 连续性 | **PASS** | 合盖窗口内无 `stage create` / `init ok` / `page create`，位置 5,192,736→5,197,749 单调推进 |
| B 段连续性（B→C→D 全程） | **NOT TESTED** | 本轮只覆盖 D→C→A；B 态窗口切换未在本轮复跑（UI-2C-3 有 B 态连续性证据） |
| stageId/facadeId/controllerId/urlHash 四元组对照 | **PARTIAL** | 这四个标识只在折叠探针包里输出，普通 Release 无日志通道；只能证明「未重建 + 位置单调」 |
| C 态沉浸态截图 | **待补** | 代码已实现并留痕，截图未捕获 |
| 侧栏「放不下自动收回」 | **PARTIAL** | 该机型没有 <800dp 的折叠横屏窗口，只能代码路径审阅 |
| 物理铰链避让 | **BLOCKED** | 展平态 `bounds=0×0`，系统未给有效铰链区域 |

---

## 7. 交付清单（交付时回填）

| 项 | 值 |
| --- | --- |
| 基线 SHA | `19a1b98` |
| 代码提交 SHA | 见文末提交记录 |
| 变更规模 | 10 files / **+1,999 −7**（含 5 个新增文件） |
| Release APK | 16,977,867 B / `3BF588568EC57D0B27B220AFB9741CC2DA662F5E4AEC9161C3F420A3B8EDEE36` |
| 设备回拉 SHA-256 | 同值（一致） |
| 完整 Diff | `docs/P2_S12_P_UI-2C-4-CONTINUE_代码Diff.patch`（142,778 B） |
| 工作区状态 | clean |
| B 态回退 | 无（`player_landscape_layout.dart` 零改动） |
