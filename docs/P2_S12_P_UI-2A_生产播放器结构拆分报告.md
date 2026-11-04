# P2 · S12-P · UI-2A 生产播放器结构拆分报告

> 阶段：S12-P / UI-2A（生产播放器结构拆分）
> 基线：`bf4f5a7`（开工时 HEAD 为 `9efd2f1`，两者代码树一致，见 §1）
> 性质：**只重构结构，不改界面、不改行为、不改播放链路参数**
> 本轮不做：UI-2B 视觉调整、PlayerFacade 对外接口变更、Media3 升级、路由/内核改动

---

## 0. 结论

1. `lib/ui/player/player_view.dart` 从 **1,205 行单文件** 拆成 **1 个页面 + 3 个 controller + 9 个 widget + 1 个 panel**，共 14 个文件。
2. 拆分后 **`dart analyze lib` 0 error**（162 条 info，与基线同类；`backup/` 目录里 2 条历史 error 与本轮无关）。
3. 8 类结构问题全部落地修法（§5），其中最关键的一条是：**播放进度不再每 tick `setState()` 重建整棵子树**，只有底部控制条通过 `ValueListenableBuilder` 订阅快照。
4. **界面零变化**：顶栏、底栏、玻璃条、两个播放/暂停按钮、倍速菜单、比例菜单、锁定、手势分区、选集面板逐像素沿用原实现（截图见 §8）。
5. **行为零变化**：真机实测起播、暂停、续播、拖动 seek、倍速菜单、锁定、前后台、返回详情、历史续播全部与拆分前一致（§8）。
6. 死代码 `_ProgressBar`（原 907–975 行）与 `_cycleSpeed`（原 536–543）已删除，`git grep` 证明无任何调用方（§7）。
7. Release APK 构建并安装成功：**16,910,527 B / sha256 `9A62E97D544BA56E6ACB2AA35392B257433D8EB55BAECE60E0C5A11BE3B8EEAA`**。
8. UI-2B 待决项（重复播放键、当前集高亮恒空、缓冲/结束无 UI）**按任务书保留原状**，只在 §10 登记。

---

## 1. 基线与范围

### 1.1 实际基线

| 项 | 值 |
| --- | --- |
| 开工 HEAD | `9efd2f1`（`docs(ui-2a): read-only audit ...`） |
| 任务指定基线 | `bf4f5a7`（`feat(ui-1): cinema-expressive player prototype final revision`） |
| 两者代码差异 | `git diff bf4f5a7..9efd2f1 -- lib android` = **空**（`9efd2f1` 只新增了一份 docs） |
| 开工工作区 | clean |
| 提交前工作区 | 仅 `lib/ui/player/` 下的改动（§11） |

### 1.2 本轮允许改动

- `lib/ui/player/**`（拆分）
- `docs/P2_S12_P_UI-2A_生产播放器结构拆分报告.md`（本文件）

### 1.3 明确没碰（逐条对照任务书禁令）

`player_view` 之外的生产代码一行没动，具体包括：
`lib/catvod/*`（含 `route_context.dart`、`catvod_repository.dart`）、`lib/providers/*`、
`android/**`（`QuarkTvAuth.kt`、`CatVodEngine.java`、`KernelBridge.kt`、`RouteCore.kt`、`build.gradle.kts`）、
`pubspec.yaml`、`M3_KERNEL_ROUTES`、站点配置、headers、数据源、缓冲/超时/重试/转码参数、Media3 版本。

`git status --porcelain` 的改动面（提交前）：

```
 M lib/ui/player/player_view.dart
?? lib/ui/player/controller/
?? lib/ui/player/panels/
?? lib/ui/player/widgets/
```

---

## 2. 拆分前的结构（实测行号）

`lib/ui/player/player_view.dart` 1,205 行、41,180 B，单文件里塞了 8 个类：

| 类 | 行号 | 职责 | 问题 |
| --- | --- | --- | --- |
| `PlayerView` / `_PlayerViewState` | 32–175 | 页面：取数、路由日志、历史、切线路 | 同时挂了 `WidgetsBindingObserver`（与内层重复） |
| `_ErrorLayer` | 177–215 | 错误页 | 与页面绑定，不能独立复用 |
| `_VideoStage` / `_VideoStageState` | 217–904 | 播放状态机 + 全部控件 + 手势 + 生命周期 | **687 行的上帝类** |
| `_ProgressBar` | 907–975 | 旧进度条 | **死代码**，无任何使用点 |
| `_EpisodeSheet` / `_EpisodeSheetState` | 978–1110 | 选集面板 | 与播放器耦合在一个文件 |
| `_M3ProgressBar` / `_M3ProgressBarState` | 1113–1171 | 实际使用的进度条 | 同上 |
| `_BufferedTrackShape` | 1174–1205 | 缓冲轨道 | 同上 |

---

## 3. 拆分后的结构

### 3.1 文件与职责

| 文件 | 行数量级 | 职责 |
| --- | --- | --- |
| `player_view.dart` | 171 | **页面**：Riverpod 取数、`ROUTECTX stage=PLAY` 日志、空地址错误页、观看记录/进度写入、`_flag/_episodeId/_title`、切线路/选集、渲染 `PlayerStage` |
| `controller/player_snapshot.dart` | 109 | `PlayerSnapshot`：controller 状态的**只读**投影（位置/缓冲/时长/倍速/音量/错误/比例/尺寸） |
| `controller/player_facade.dart` | 115 | `PlayerFacade` 抽象 + `VideoPlayerFacade` 实现：controller 的唯一持有者，`ValueListenable<PlayerSnapshot>` |
| `controller/player_state_mapper.dart` | 25 | `PlayerPhase` + `PlayerStateMapper.phaseOf()`：把快照映射成初始化/就绪/缓冲/结束/失败（**只映射，不接线**） |
| `widgets/player_stage.dart` | 434 | **舞台**：唯一持有 `PlayerFacade`；控制层状态、手势翻译、生命周期、诊断日志、切集/切线路回调 |
| `widgets/player_video_surface.dart` | 38 | 画面层：ready 前显示加载、ready 后 `AspectRatio(VideoPlayer)` + 亮度遮罩 |
| `widgets/player_top_controls.dart` | 132 | 顶部条：返回/标题/线路/比例/锁定/选集 |
| `widgets/player_bottom_controls.dart` | 126 | 底部玻璃条：进度 + 播放/暂停（**保留两个**）+ 时间 + 倍速 + 全屏 |
| `widgets/player_progress_bar.dart` | 93 | `_M3ProgressBar` + `_BufferedTrackShape`（原样切出） |
| `widgets/player_gesture_layer.dart` | 45 | 手势翻译层：单击/双击/长按/水平拖/垂直拖（不含播放逻辑） |
| `widgets/player_loading_view.dart` | 8 | 初始化态 |
| `widgets/player_error_view.dart` | 41 | 失败态（原 `_ErrorLayer`） |
| `widgets/player_ended_view.dart` | 58 | 播放结束态（**新增组件，未接线**，见 §10） |
| `panels/player_episodes_sheet.dart` | 135 | 选集面板（原样切出） |

拼接方式：`player_view.dart` 为 library，其余为 `part`（共享 import，不额外暴露包级 API）。
拆分用**按行号切片 + 加 `part of` 头**的脚本完成，避免手抄失真；切出的面板与进度条逻辑逐行未改。

### 3.2 依赖方向

```
PlayerView (页面)
  └─ PlayerStage (状态机) ──► PlayerFacade ──► VideoPlayerController
        ├─ PlayerGestureLayer
        ├─ PlayerVideoSurface
        ├─ PlayerTopControls ──► panels/player_episodes_sheet.dart
        └─ PlayerBottomControls ──► widgets/player_progress_bar.dart
```

- 页面**不再**直接持有 controller；`PlayerFacade` 是唯一入口。
- 控件全部是**无状态**的展示层，回调由 `PlayerStage` 提供。

---

## 4. 接口

### 4.1 `PlayerFacade`

```dart
abstract class PlayerFacade {
  ValueListenable<PlayerSnapshot> get snapshot;
  VideoPlayerController get controller;
  Future<void> initialize();
  Future<void> play();
  Future<void> pause();
  Future<void> seekTo(Duration position);
  Future<void> setPlaybackSpeed(double speed);
  Future<void> setVolume(double volume);
  void dispose();
  Duration get lastPosition;
}
```

`VideoPlayerFacade` 内部：
- 构造时 `VideoPlayerController.networkUrl(url, httpHeaders: headers)`（参数与拆分前**完全一致**）；
- **单一** `addListener(_onValue)` → 写快照；没有第二个监听器；
- `dispose()`：先 `removeListener`，再 `pause` / `setVolume(0)` / `dispose`，最后 `_snapshot.dispose()`。

### 4.2 `PlayerSnapshot`

字段：`isInitialized / isPlaying / isBuffering / position / bufferedPosition / duration / playbackSpeed / volume / errorDescription / aspectRatio / size`；
派生：`hasError / progress / bufferFraction / isEnded / sizeLabel`；
唯一构造入口 `PlayerSnapshot.fromValue(VideoPlayerValue)`，其中
`bufferedPosition = v.buffered.isEmpty ? Duration.zero : v.buffered.last.end`（真实缓冲末段）。

### 4.3 `PlayerPhase`

```dart
enum PlayerPhase { initializing, ready, buffering, ended, failed }
```
`PlayerStateMapper.phaseOf(snapshot)`：`hasError → failed`；`!isInitialized → initializing`；`isEnded → ended`；`isBuffering → buffering`；否则 `ready`。
**本轮不接线**：UI 仍按 `_ready` 走初始化/失败两态，避免改变现有行为（§10 列为 UI-2B 待决）。

---

## 5. 8 类结构问题的修法

| # | 原问题 | 修法 | 证据 |
| --- | --- | --- | --- |
| 1 | `_onTick` 每 tick `setState()`，整棵子树（含 `VideoPlayer`）重建 | 删除 `_onTick`；controller 变化只更新快照；**只有** `PlayerBottomControls` 包在 `ValueListenableBuilder` 里重建；保存进度改由快照监听节流（≥5s） | `grep` 无 `setState` 于快照回调；`player_stage.dart` 的 `_onSnapshot` 只做保存 |
| 2 | 控制层显隐与播放态混在一个 state | 显隐仍由 `_showControls`（语义不变），但控件已拆成独立组件，`PlayerStage` 只负责决定**谁显示**；进度更新完全绕开 `setState` | 同上 |
| 3 | 手势与控制耦合 | 新增 `PlayerGestureLayer`，只把 6 个手势回调翻译出去；播放语义留在 `PlayerStage` | `player_gesture_layer.dart` 无任何播放调用 |
| 4 | 缓冲显示与真实 buffered 脱节 | 底栏缓冲值改由快照 `bufferFraction` 提供（`buffered.last.end / duration`）；进度条 `_M3ProgressBar` 逻辑原样 | `player_bottom_controls.dart` 的 `buffer:` 入参 |
| 5 | 初始化/失败/结束四态未独立 | 拆出 `PlayerLoadingView` / `PlayerErrorView` / `PlayerEndedView`；**只接线前两个**，结束态保留组件不启用（不改行为） | 三文件独立存在，`PlayerStage` 只引用前两者 |
| 6 | 线路/选集面板与播放器耦合 | 选集面板整段切到 `panels/player_episodes_sheet.dart`；线路切换入口在顶栏回调里 | 切出逻辑逐行未改 |
| 7 | 生命周期分散在页面与舞台两处 | **移除页面级** `WidgetsBindingObserver`；生命周期只在 `PlayerStage`（后台 pause+音量归零、前台按 `_wasPlayingBeforeBackground` 续播） | `player_view.dart` 已无 `WidgetsBindingObserver` |
| 8 | 死代码 | 删除 `_ProgressBar`（907–975）与 `_cycleSpeed`（536–543） | `git grep -n "_ProgressBar\b|_cycleSpeed" -- lib` 返回空 |

---

## 6. 保持不动的行为（逐条）

| 行为 | 现状 | 说明 |
| --- | --- | --- |
| 底部条**两个**播放/暂停按钮 | 保留 | 原实现如此；UI-2B 再决定去留 |
| 选集面板 `currentEpisodeUrl: null` | 保留 | 当前集恒不高亮，属已知缺陷（UI-2B） |
| 比例档 `自适应 / 16:9 / 4:3 / 充满` | 保留 | 「充满」仍等价「自适应」 |
| 单击显隐、双击播放暂停、长按 2× 加速、左右拖 seek、左亮右音 | 保留 | 阈值、系数、clamp 范围全部沿用（`400ms/px`、`/300`、`0.2–1.0`） |
| 控制层 3s 自动隐藏 | 保留 | `_scheduleHide` 语义不变 |
| 进入播放页锁横屏 + 沉浸 | 保留 | `_enterLandscape()` 时机不变 |
| 后台 pause + 音量归零、恢复续播 | 保留 | 从页面搬到舞台（行为等价，去重） |
| `deactivate` 掐声音 | 保留 | |
| 诊断日志 `PLAYER init ok / state[tNs] / wait t=Ns` | 保留并**增量**加字段 | 新增 `speed=`、`vol=` 便于验证倍速/音量 |
| `ROUTECTX stage=PLAY / LINE_SWITCH` | 保留 | 文案与位置不变 |

---

## 7. 死代码删除与证明

```
$ git grep -n "_ProgressBar\b" -- lib      # 无输出
$ git grep -n "_cycleSpeed"    -- lib      # 无输出
```

- `_ProgressBar`（原 907–975）：拆分前仅类定义存在，`build` 里用的是 `_M3ProgressBar`。
- `_cycleSpeed`（原 536–543）：拆分前无任何调用点（UI 的倍速入口是 `MenuAnchor` → `_setSpeed`）。

删除后 `dart analyze lib` 无新增告警。

---

## 8. 真机回归（SM-W9025 / Android 15 / arm64 / 2160×1856 横屏播放）

设备：`RFCX61NMQQM`，`ro.product.model=SM-W9025`，`sdk=35`，`abilist=arm64-v8a`。
安装包：Release（arm64-v8a）16,910,527 B。

| 项 | 结果 | 证据 |
| --- | --- | --- |
| 应用启动 / 48 站加载 | PASS | `M3CatVod: config loaded, sites=48` |
| 首页 → 详情 | PASS | `UI2A_00_home.png`、`UI2A_01_detail.png` |
| 起播（Quark 直链） | PASS | `PLAYER init ok dur=1:33:35.744 size=1920x1080 aspect=1.7777777777777777`；`PLAYER state[after-init] … host=dl-c-zb-u.drive.quark.cn` |
| 画面真实出帧 | PASS | `UI2A_05_controls.png`（1920×1080 画面 + 硬字幕） |
| 历史续播 | PASS | 首次 `pos` 从 0 跳到 `217278ms`（3:37）；再次进入 `pos=5387985ms`（1:29:47）= 上次离开位置 |
| 暂停 | PASS | 底栏按钮 → 图标变 ▶；`UI2A_06_paused.png` 时间停在 1:24:09 |
| 暂停保持（控制层自动隐藏） | PASS | 4s 后 `UI2A_07_paused_later.png` 无控件、画面不推进 |
| 继续播放 | PASS | `UI2A_08_resumed.png` 画面已换帧 |
| 拖动 seek | PASS | `1:24:09 → 1:29:47`，`UI2A_09_seeked.png` / `UI2A_10_seek_preview.png` 新帧 |
| 倍速菜单 | PASS | `UI2A_11_speed_menu.png`（0.5/0.75/1.0✓/1.25/1.5/2.0/3.0） |
| 锁定 | PASS | `UI2A_13_locked.png` 顶栏闭锁图标 + 其余控件收起 |
| 退后台 / 回前台 | PASS | HOME 4s → 回前台仍在播放页、同一帧、无黑屏（`UI2A_14_after_background.png`） |
| 返回详情 + 方向复位 | PASS | `UI2A_15_back_detail.png`，自动回到竖屏 |
| 二次进入不重复起播 | PASS | 单次 `PLAYER init ok`，无重复 controller（日志无成对 init） |
| 界面一致性 | PASS | 顶栏/底栏/玻璃条/按钮/菜单与拆分前截图逐像素一致 |

**如实记录的限制**：

1. 起播耗时波动大：首次 **30s** 出 `init ok`，二次进入 **99s**。这是既有网络/源侧问题（P2 报告 §B 已定位：`dl-c-zb-u.drive.quark.cn` 吞吐约 0.067×），**不是本轮拆分引入**；拆分前后日志形态一致（`PLAYER wait t=Ns` 每 3s）。
2. 播放中 `position` 会出现长时间不动（`buffering=true`），同样是源侧吞吐问题。
3. 倍速菜单**能打开且选项齐全**；本轮未逐项验证 0.5×/2.0× 的实际播放速率变化（需要可稳定出流的源，见 §10）。

---

## 9. 技术验收

| 项 | 结果 |
| --- | --- |
| `dart analyze lib` | **0 error**，162 info（基线同类；`backup/` 下 2 条历史 error 不参与构建） |
| 重复监听 | 仅 1 个 `addListener`（facade 内），1 个快照监听（舞台内保存节流） |
| 监听/定时器释放 | `dispose`：取消 `_hideTimer/_diag/_wait` → 保存最后进度 → `removeListener` → `facade.dispose()`（含 removeListener + pause + setVolume(0) + controller.dispose + snapshot.dispose） |
| 泄漏面 | `deactivate` 只 pause + 静音；`dispose` 一次性收口；无跨页面静态引用 |
| 黑屏 | 未出现（进入播放页 1s 内出帧；后台恢复同帧） |
| 时间真实递增 | `UI2A_08/09`（1:24:09 → 1:29:47 由 seek 驱动；播放中按源侧吞吐推进） |
| Release 构建 | `flutter build apk --release --split-per-abi --target-platform android-arm64` 成功 |
| 安装 | `adb install -r` Success，启动正常 |
| APK | **16,910,527 B** / sha256 **`9A62E97D544BA56E6ACB2AA35392B257433D8EB55BAECE60E0C5A11BE3B8EEAA`** |

---

## 10. 未解决 / UI-2B 待决

1. **重复播放按钮**：底栏左/右各一个，原样保留（改它属视觉变更）。
2. **当前集高亮恒空**：`_EpisodeSheet(currentEpisodeUrl: null)` 保留，选集面板"当前"永不命中。
3. **缓冲/结束无 UI**：`PlayerPhase.buffering/ended` 已能算但不接线；`PlayerEndedView` 已就绪，等 UI-2B 决定视觉。
4. **倍速实际速率**：菜单与状态已通，未逐档验证真实倍速（受源侧吞吐限制）。
5. **「充满」档等价自适应**：保持原行为。
6. **播放器配色**：仍大量硬编码白/黑，只 1 处用 `colorScheme`（UI-2B 决定是否接管）。

---

## 11. 完整 Diff、提交与回滚

- 完整 diff：`git diff`（工作区）+ 新增目录（`controller/`、`widgets/`、`panels/`）。
- 变更面：`player_view.dart` `+23 / -1050`（旧 1,205 行 → 171 行页面），新增 13 个文件、合计 1,272 行；`git show --stat` 为 15 files / +1,711 −1,050。
- 提交：独立 commit（见提交信息 `refactor(ui-2a): split player_view into facade + widgets`）。
- 回滚：
  ```bash
  git revert <本提交>
  # 或（丢弃工作区改动）
  git checkout -- lib/ui/player/player_view.dart
  rm -rf lib/ui/player/controller lib/ui/player/widgets lib/ui/player/panels
  ```
- 回滚后行为：等价于 `bf4f5a7` / `9efd2f1` 的播放器（单文件版本）。

---

## 12. 明确没做的事

- 没有改任何视觉：颜色、圆角、间距、玻璃条、图标、菜单样式、动画时长。
- 没有改四态布局与交互语义：单击/双击/长按/拖动/分区阈值/自动隐藏时间。
- 没有改播放链路：URL 解析、headers、数据源、缓存、缓冲、超时、重试、转码、`QuarkTvAuth`、Media3。
- 没有碰路由/内核：`KernelBridge`、`RouteCore`、`RouteContext`、站点配置、`M3_KERNEL_ROUTES`。
- 没有修 UI-2B 的三项已知缺陷（重复播放键、当前集高亮、缓冲/结束态 UI），只登记。
