# UI-2C-6-2｜D 态双区域与全屏分离 报告

- 基线：`bf3a7de`（UI-2C-6-1 收口）
- 设计基准：`bf4f5a7`（UI-1 定稿视觉）
- 设备：SM-W9025 / Android 15 / 1856×2160 @2.63
- 测试源：巴士动漫（Dm84）《我只想安静地打游戏 第二季》线路1
- 本阶段范围：**只做 D 态（展开横屏）双区域 + 侧栏推入/收起 + 全屏与沉浸分离**；不做方向锁（6-3）、不做能力区（6-4）、不返工 C 态。

---

## §0 判定表

| 编号 | 验收项 | 判定 | 依据 |
|---|---|---|---|
| D-1 | D 态双区域默认 50/50（`clamp(available*0.5,320,560)`） | **PASS** | 真机 `PLAYER window w=822 h=707 … layout=D(posture) rail=411R`；411 ≈ 822×0.5（clamp 后仍为 411） |
| D-2 | `availableWidth` 取真实可用宽度（扣安全区与有效铰链） | **PASS（代码 + 日志）** | `PlayerWindowInfo.of(..., safeInsets)` 由 `mq.padding.left/right` 传入；真机 landscape 无侧向安全区 → usable=822，日志 `rail=411R` 与计算一致 |
| D-3 | 空间不足不进 D（回退 B） | **NOT TESTED** | 需窄窗口；按裁定禁止用 `wm size` 造窗口，真机无该形态 |
| D-4 | 侧栏可收起，收起后主区变宽，无重建 | **PARTIAL** | 收起已 PASS：`PLAYER rail closed width=411` + `UI2C62_10/11`（收起后视频满宽 822dp）；「无重建」日志侧已无 `stage create`，但**重开与连续切换未复测**（见 §6） |
| D-5 | 侧栏可重新推入（选集按钮 = 收起/推入，不弹面板） | **PARTIAL** | 前一构建实测 `PLAYER rail open`（`27CDEC0F…`）；最终构建（`7282B9A7…`）复测时设备 adb 掉线，未取得日志 |
| D-6 | 推入/收起带位移动画（不重建） | **PARTIAL** | `AnimatedContainer(width, PlayerMotion.window=320ms, curveEnter)` + `ClipRect/OverflowBox` 已落地；动画中间帧未抓到（设备离线） |
| D-7 | 全屏与沉浸分离：进全屏收侧栏、退出恢复 | **NOT TESTED** | `_toggleFullscreen` 已改为「记忆 `_railBeforeFullscreen` → 收侧栏 → 切 `SystemUiMode`」，真机未跑通 |
| D-8 | 全屏不改方向、不重建会话 | **NOT TESTED**（代码面 PASS） | 代码只调 `SystemChrome.setEnabledSystemUIMode`，无 `setPreferredOrientations`/`requestedOrientation` 调用 |
| E-1 | 深浅主题下 D 态视觉不退化 | **PASS** | 深色实拍 `UI2C62_03/09/11/12`；浅色由既有 `UI2C5_05/06` 覆盖（本阶段未改颜色） |
| E-2 | 选集面板不再复制播放控制（D 态不经面板） | **PASS** | D 态选集按钮改为 `onToggleRail`，不再弹 `_EpisodeSheet`；面板本身在 6-1 已确认无播放键/进度条 |

> 结论：**结构与 50/50 已达标（D-1/D-2/E-1/E-2 PASS）**；交互链路（重开、动画、全屏、B 回退）因设备 adb 掉线只拿到部分证据，按 NOT TESTED / PARTIAL 如实记录，不升级。

---

## §1 裁定落实

| 裁定 | 落实位置 |
|---|---|
| D 默认 50%，`clamp(available*0.5,320,560)` | `lib/ui/player/player_window.dart` `railWidthFor()`：`available < 640 → 0`；否则 `(available * 0.5).clamp(320, 560)` |
| 旧 360/380/400 档位不再作默认依据 | 同一函数内三档常量已删除 |
| 真实可用宽度（扣安全区与有效铰链） | `PlayerWindowInfo.of(..., EdgeInsets safeInsets)`；`usable = size.width - safeInsets.horizontal`；`rightSpan/leftSpan` 再扣铰链；`span - want >= 320` 才成立，否则 `railReason='rail-not-fit:…'` |
| 选集按钮收起/推入侧栏 | `lib/ui/player/layouts/player_split_layout.dart`：`onOpenEpisodes: railVisible ? onToggleRail : onOpenEpisodes` |
| 全屏与沉浸分离 | `player_stage.dart` `_toggleFullscreen()`：进全屏记 `_railBeforeFullscreen` 并收侧栏，退出恢复；只切 `SystemUiMode` |

---

## §2 改动清单

`git diff --stat`（相对 `bf3a7de`）：

```
 lib/ui/player/layouts/player_split_layout.dart | 125 ++++++++++++++++-----
 lib/ui/player/player_window.dart               |  61 ++++++-----
 lib/ui/player/widgets/player_stage.dart        |  42 ++++++++-
 3 files changed, 174 insertions(+), 54 deletions(-)
```

要点：

1. **`player_window.dart`**
   - `railWidthFor()` 改为 50% 语义（见 §1）。
   - `of()` 新增 `EdgeInsets safeInsets = EdgeInsets.zero`，侧栏候选按 `usable / span / want` 计算。
2. **`player_split_layout.dart`**
   - 新增 `railOpen`、`onToggleRail`；`_overlay(context, {required bool railVisible})`。
   - 侧栏槽改为 `AnimatedContainer(width: railOpen ? rail : 0, duration: PlayerMotion.window, curve: PlayerMotion.curveEnter)` + `ClipRect(OverflowBox(minWidth: rail, maxWidth: rail, child: SizedBox(width: rail, …)))`：收起过程不重排内容、不重建。
   - `_PlayerSideRail` 顶部新增「收起」胶囊（`Icons.keyboard_double_arrow_right_rounded`，`Haptics.tap()`）。
3. **`player_stage.dart`**
   - 新增 `bool _railOpen = true;`、`bool? _railBeforeFullscreen;`、`_toggleRail()`。
   - `_toggleFullscreen()` 改为全屏语义（记忆 / 恢复侧栏 + 系统栏切换），日志 `PLAYER fullscreen …`。
   - `PlayerWindowInfo.of` 传入 `safeInsets: EdgeInsets.only(left: mq.padding.left, right: mq.padding.right)`。
   - `_splitStage` 传 `railOpen: _railOpen && !_fullscreen`、`onToggleRail: _toggleRail`。
   - 无条件缓存 `_lastWindow`（使 `PLAYER rail` / `PLAYER fullscreen` 日志打印真实宽度与档位）。

---

## §3 交互原则落实（m24620）

| 原则 | 状态 |
|---|---|
| ①四态默认沉浸 | C 已达成（6-1）；D 的控制层仍按 `controlsVisible` 显示/自动隐藏，`_persistent`（失败/结束）保留常显 |
| ②全屏与沉浸彻底分离 | `_toggleFullscreen` 已与 `immersive` 解耦，进全屏收侧栏、退出恢复（真机未验证） |
| ③选集统一按钮调出、D 允许收起/推入 | 已实现；面板不在 D 出现 |
| ④结束页只留「下一集 / 重播」 | **未做**（本阶段范围未含，留 6-5） |
| ⑤复杂功能入「更多」 | 未做（6-4 能力区） |

---

## §4 真机证据（构建 `7282B9A7…`）

```
14:33:00.189 PLAYER window w=707 h=822 orient=portrait  … layout=C(posture) folds=unknown rail=0
14:33:19.416 PLAYER window w=822 h=707 orient=landscape … layout=D(posture) folds=unknown rail=411R hinge=no-usable-hinge
14:33:34.850 PLAYER rail closed width=411
```

- `UI2C62_09_D_rail.png`：D 态 50/50（左视频、右 411dp 侧栏），侧栏含「收起」胶囊、片名、副标题「154 · 线路1 · 已看完」、简介、154 集真实网格（154/130/123 ✓，150/148/147 进度条）。
- `UI2C62_10_D_collapsing.png`：收起动作瞬间（仍为 411，动画起始）。
- `UI2C62_11_D_collapsed.png`：收起后视频满宽 822dp，底栏 `线路 · 线路1 / 选集 · 154 / 1.0x / 全屏`。
- `UI2C62_12_D_reopened.png`：收起态播放中（01:40 → 02:26 持续解码，位置连续）。
- `UI2C62_13_speed_probe.png` / `UI2C62_14_lock_probe.png`：设备掉线前的最后两次点击探测（无响应，见 §6）。

---

## §5 构建

- Release（arm64-v8a split）：**16,984,547 B**
- SHA-256：`7282B9A7663F48055EA6534EFCFDCAE089B2532FACDAC5FB2F48ED1F7F01169D`
- `adb install -r` Success；设备回拉 `base.apk` 与构建产物逐字节一致（同哈希、同字节数）。
- `flutter analyze lib/ui/player` → **No issues found!**

---

## §6 未验证 / 阻塞

设备在一次 `adb reboot` 后进入 `offline`，此后所有点击与取证中断：

1. **D-5 重开侧栏**：最终构建未取得 `PLAYER rail open` 日志（前一构建 `27CDEC0F…` 有 `PLAYER rail open`）。
2. **D-7/D-8 全屏进出**：`PLAYER fullscreen on/off` 与「退出后侧栏恢复」未跑。
3. **D-6 动画中间帧**：收起/推入的 320ms 位移动画未抓到帧。
4. **D-3 回退 B**：需窄窗口，按裁定不用 `wm size` 造条件 → 保持 NOT TESTED。
5. **位置连续性（切换侧栏/全屏）**：仅拿到收起前的播放推进，未做切换前后对照。
6. **无重建证明**：收起动作期间未见 `stage create`，但完整链路（收→开→全屏→退全屏）未跑完。

以上恢复设备后将补测并回填本节与 §0。

---

## §7 回滚

```bash
git checkout bf3a7de -- lib/ui/player
```

回滚后 D 态回到「固定 360/380/400 档位 + 无收起/无全屏分离」的 6-1 行为；C 态与其余三态不受影响。

---

# §8 补验（设备恢复后，2026-11-05 15:0x）

> 本节为**追加记录**。§0 的原始判定保留为当时状态（设备掉线时的记录），补验结论以本节 §8.8 为准；原始截图与日志未删除、未覆盖。

## §8.1 环境与产物核对

| 项 | 结果 |
|---|---|
| `adb devices -l` | `RFCX61NMQQM  device product:q6qzcx model:SM_W9025 device:q6q` |
| 包名 / 版本 | `com.m3catvod`，versionCode 2001，versionName 0.1.0 |
| 设备内 base.apk | `/data/app/~~mIu-Z7CU4m2SkIUuFE00jA==/com.m3catvod-I1wPX12mLu0LIPZ63LJSLw==/base.apk` |
| 大小 | **16,984,547 B** |
| SHA-256 | **`7282B9A7663F48055EA6534EFCFDCAE089B2532FACDAC5FB2F48ED1F7F01169D`** |
| 与构建产物比对 | **逐字节一致**（同哈希、同字节数） |

设备：SM-W9025 / Android 15 / 内屏 1856×2160 @2.63（display 0 为 ON，外屏 968×2376 为 OFF）。测试源：巴士动漫（Dm84）《我只想安静地打游戏 第二季》线路1 第 154 集。

> 方向：用系统旋转设置（`user_rotation`）把窗口转成横屏以进入 D 态；**未使用 `wm size`**，未伪造折叠姿态或铰链。

## §8.2 D-5 侧栏重新推入 —— PASS

从收起态点击底栏「选集 · 154」：

```
15:14:45.676 PLAYER rail closed width=411      ← 收起
15:14:51.261 PLAYER rail open  width=411       ← 重新推入（约 50/50）
```

- 侧栏内容完整：`收起` 胶囊、片名、副标题 `154 · 线路1 · 已看完`、简介、`剧集 154 集` 网格。
- 当前集与观看状态正确：154 高亮带 ✓，130、123 带 ✓，152/150/147 带观看进度条。
- 播放不中断：见 §8.6 位置序列 4,431 → 9,432 → 14,532。
- 无重建：整段日志无 `stage create` / `init ok` / `page create`。
- 截图：`UI2C62_44_step1_collapsed.png`（收起）、`UI2C62_45_step2_reopened.png`（重开）、`UI2C62_51_cont_1_collapsed.png`、`UI2C62_52_cont_2_reopened.png`。

## §8.3 D-6 侧栏动画 —— **PARTIAL：实测是「宽度揭示/裁切」，不是侧向位移**

录屏：`UI2C62_30_rail_motion.mp4`（20 s，720×618，单次录制内完成 收起→推入→收起 三次切换，对应日志 15:08:02.253 / 15:08:06.852 / 15:08:11.482）。

实测与代码一致：

- 实现是 `AnimatedContainer(width: railOpen ? rail : 0)` + `ClipRect` + `OverflowBox(alignment: centerLeft/centerRight, minWidth/maxWidth = rail)`。
- 因此**侧栏内容不移动**：容器变窄时内容被**从右边缘逐帧裁掉**（推入时逐帧露出），视觉上是「宽度揭示 + 边缘裁切」。
- 320 ms / `easeOutCubic` 过渡本身连续，无闪跳、无内容跳变，视频区域随容器宽度同步变化（见录屏）。

**结论**：不能描述为「已验证的侧向滑入」。若要真正的侧向推入，需要把内容层做位移（例如 `AnimatedSlide` / `SlideTransition`，位移量 = 侧栏宽度，配合外层 `ClipRect`），属于**新的视觉改动，未经批准未实施**。

修复建议（待批准）：在 `player_split_layout.dart` 里把 `_PlayerSideRail` 包一层 `AnimatedSlide`（`offset: railOpen ? Offset.zero : Offset(1, 0)`，时长同 `PlayerMotion.window`），外层保留 `ClipRect`，`AnimatedContainer` 只做占位宽度动画；这样内容与容器同速位移，成为真正的推入/滑出。

## §8.4 D-7 进入全屏 —— PASS

```
15:14:57.405 PLAYER fullscreen on rail=closed layout=expandedSplit
```

- 视频扩展到可用窗口（侧栏让位），**侧栏收起**。
- 非必要系统栏隐藏（截图 `UI2C62_53_cont_3_fullscreen.png`：无状态栏/导航栏，仅左下 `00:20 / 03:26`）。
- 未修改设备方向（全程横屏，`sys.user_rotation` 保持 1，日志无 orientation 变更）。
- 无重建：仍无 `stage create`。

## §8.5 D-8 退出全屏 + 侧栏状态恢复 —— PASS

按要求的顺序执行（展开侧栏 → 全屏 → 确认收起 → 退出 → 确认恢复）：

```
15:14:51.261 PLAYER rail open   width=411   ← 侧栏已展开
15:14:57.405 PLAYER fullscreen on  rail=closed   ← 进全屏后侧栏收起
15:15:02.972 PLAYER fullscreen off rail=open     ← 退全屏后侧栏恢复
```

- 退出后回到 D 态 50/50（视频 411dp + 侧栏 411dp），侧栏内容与当前集状态完整（截图 `UI2C62_54_cont_4_restored.png`，播放 00:26）。
- 侧栏「收起前状态」被正确记忆并恢复（`_railBeforeFullscreen`）。

## §8.6 D-9 播放连续性 —— PASS（身份四元组 PARTIAL）

补验采样（`docs/P2_S12_P_UI-2C-6-2_D态补验采样.jsonl`，9 条）：

| seq | 时间 | 事件 | position (ms) | duration |
|---|---|---|---|---|
| 1 | 15:14:44.201 | save（基线） | 4,431 | 206,571 |
| 2 | 15:14:45.676 | rail closed | — | — |
| 3 | 15:14:49.201 | save | 9,432 | 206,571 |
| 4 | 15:14:51.261 | rail open | — | — |
| 5 | 15:14:54.300 | save | 14,532 | 206,571 |
| 6 | 15:14:57.405 | fullscreen on | — | — |
| 7 | 15:14:59.300 | save | 19,530 | 206,571 |
| 8 | 15:15:02.972 | fullscreen off | — | — |
| 9 | 15:15:04.301 | save | 24,528 | 206,571 |

- 位置单调递增：4,431 → 9,432 → 14,532 → 19,530 → 24,528（每 5 s 约 +5 s），跨度内**没有回退、没有归零**。
- `duration` 恒为 206,571 ms；`episodeId` 未变（标题与副标题始终 `154 · 线路1`），播放 URL host 未变（同一次播放会话，日志无新的 `page create` / `init ok`）。
- **无重建**：整段日志无 `stage create` / `stage dispose` / `init ok` / `page create`。
- **身份哈希 PARTIAL**：`stageId` / `facadeId` / `controllerId` / `urlHash` 只在探针构建（`--dart-define=M3_FOLD_PROBE=true`）里输出，正式包没有这些日志；本轮以「无重建日志 + 位置单调 + 同集标题/同 host」作为替代证据，不冒充哈希级证明。

## §8.7 证据清单（本轮新增）

| 文件 | 内容 |
|---|---|
| `UI2C62_43_step0_D.png` | 补验起点（D 态 50/50） |
| `UI2C62_44_step1_collapsed.png` / `UI2C62_51_cont_1_collapsed.png` | 侧栏收起后视频满宽 |
| `UI2C62_45_step2_reopened.png` / `UI2C62_52_cont_2_reopened.png` | 重新推入回 50/50 |
| `UI2C62_46_step3_fullscreen.png` / `UI2C62_53_cont_3_fullscreen.png` | 全屏（侧栏收起、系统栏隐藏） |
| `UI2C62_47_step4_restored.png` / `UI2C62_54_cont_4_restored.png` | 退出全屏后侧栏恢复 |
| `UI2C62_30_rail_motion.mp4` | 侧栏 收起→推入→收起 录屏（20 s） |
| `UI2C62_39_fullscreen_motion.mp4` | 全屏退出→恢复 D 态录屏（11 s，含侧栏恢复） |
| `docs/P2_S12_P_UI-2C-6-2_D态补验采样.jsonl` | 本轮 9 条原始日志（seq / at / line） |
| `UI2C62_33_fs_crop.png` / `UI2C62_36_fs_open_crop.png` | 全屏按钮两种窗宽下的像素级定位（用于点击坐标校准） |

> 说明：全屏**进入**有静帧（`UI2C62_46/53`）与日志（15:14:57.405），录屏覆盖的是「退出全屏 → 侧栏恢复」这一段；进入过程的录屏本轮未取得（点击命中与否受控制层自动隐藏影响）。

## §8.8 补验后判定

| 编号 | 验收项 | §8 判定 |
|---|---|---|
| D-1 | D 态默认 50/50 | **PASS**（rail=411 ≈ 822×0.5） |
| D-2 | 真实可用宽度（扣安全区/铰链） | **PASS** |
| D-3 | 空间不足回退 B | **NOT TESTED**（禁止用 `wm size` 造条件） |
| D-4 | 侧栏可收起、主区变宽、无重建 | **PASS** |
| D-5 | 侧栏可重新推入 | **PASS** |
| D-6 | 侧栏动画 | **PARTIAL**：过渡连续无跳变，但实现为「宽度揭示/裁切」，非侧向位移；修复方案见 §8.3，待批准 |
| D-7 | 进入全屏（扩展、收侧栏、隐系统栏、不改方向、不重建） | **PASS** |
| D-8 | 退出全屏并恢复侧栏状态 | **PASS** |
| D-9 | 播放连续性 | **PASS**（身份四元组 PARTIAL，正式包无该日志） |
| E-1 | 深浅主题 | **PASS**（本节为深色实拍；浅色见 §0） |

**待批准事项（未实施）**：§8.3 的侧向位移修复（`AnimatedSlide` + 现有 `ClipRect`）。未获批准前不改代码、不进 6-3。

---

# §9 D-6 修复：侧栏真实侧向位移（已批准并实施）

> 基线 `d21131c`（含 §8 全部证据），本次只改 D 态侧栏动画，不动 C 态、全屏业务、方向、能力区。

## §9.1 修改内容

文件：`lib/ui/player/layouts/player_split_layout.dart`（唯一改动文件，+28 −17）

```
AnimatedContainer(width: railOpen ? rail : 0)          // 只负责占位宽度
└─ ClipRect
   └─ OverflowBox(minWidth/maxWidth = rail)            // 保持内容固定布局宽度
      └─ IgnorePointer(ignoring: !railOpen)            // 收起后不留不可见点击区
         └─ AnimatedSlide(offset: railOpen ? Offset.zero : Offset(railExit, 0))
            └─ SizedBox(width: rail) → _PlayerSideRail
```

- `railExit = window.railOnRight ? 1 : -1`：位移量为「1.0 个自身宽度」，而子节点是固定 `rail` 宽的 `SizedBox`，因此 1.0 = `rail` px，与容器收缩宽度等量。
- 两处动画同用 `PlayerMotion.window`（320 ms）+ `PlayerMotion.curveEnter`（easeOutCubic），容器宽度与内容位移按同一条曲线同步推进，不存在双重位移或不同步。
- 未改 `Row` 组装、`_PlayerSideRail` 内部结构、`_overlay`、窗口判定、全屏逻辑。

## §9.2 约束自检（任务书 §4 的六项）

| 检查项 | 结论 |
|---|---|
| 位移距离是否基于固定侧栏宽度 | 是：`AnimatedSlide.offset` 是子节点尺寸的比例，子节点固定 `rail` 宽 → 1.0 = 411 px（本机） |
| 容器与内容时长/曲线是否一致 | 是：同 `PlayerMotion.window` + `curveEnter` |
| 打开与关闭是否都完整到位 | 是：`rail open width=411` / `rail closed width=411` 双向记录，静止态截图无残影 |
| 是否双重位移 | 否：`OverflowBox` 只做固定宽度约束，不做位移；`AnimatedContainer` 只改占位宽度 |
| 是否动画期间点击穿透 | 收起方向由 `IgnorePointer` 兜底；展开方向内容随容器进入，命中区与可见区一致 |
| 动画后是否布局残留 | 无：关闭后 `D6_44_collapsed.png` 视频满宽、无面板残影、无不可见可点区 |

## §9.3 真机证据（SM-W9025，巴士动漫《我只想安静地打游戏 第二季》线路1 第154集，deep 主题）

窗口：`w=822 h=707 landscape layout=D(posture) rail=411R`（`15:52:30.683`），50/50 默认分区未变。

| 状态 | 截图 | 说明 |
|---|---|---|
| 侧栏展开（静止） | `D6_39_D_grid.png` / `D6_45_reopened.png` | 411 dp 侧栏完整：`收起` 胶囊、片名、`154 · 线路1 · 已看 61%`、简介、`剧集 154 集` 真实网格（154 高亮、124/130/123 ✓、152/150/147 进度条） |
| 侧栏收起（静止） | `D6_44_collapsed.png` | 视频满宽 822 dp，底栏 `线路·线路1 / 选集·154 / 1.0x / 全屏`，无面板残影 |
| 动画中间态 | `D6_41_frame*.png`、`frames/b_051.png`、`frames/b_052.png` | 面板从右缘逐帧进入（可见宽度递增），视频区同步变窄 |
| 录屏 | `D6_40_rail_slide.mp4`（18 s，720×618） | 单次录制内完成 收起 → 推入 → 再收起，直观看得到内容侧向进出 |

原始日志（`adb logcat -s flutter`）：

```
15:53:36.500 PLAYER save pos=24826 dur=206571
15:53:39.000 PLAYER rail closed width=411
15:53:41.500 PLAYER save pos=29825 dur=206571
15:53:46.600 PLAYER save pos=34924 dur=206571
15:53:48.527 PLAYER rail open width=411
16:02:34.246 PLAYER rail open width=411
16:02:37.321 PLAYER rail closed width=411
```

- 播放位置在收起/推入前后 `24,826 → 29,825 → 34,924`（每 5 s +5 s），`dur` 恒 `206,571`。
- 全程无 `stage create` / `stage dispose` / `init ok` / `page create`；无重新请求播放地址（`host` 未变）。
- 同一 session 内 4 次切换（`15:53` 两次、`16:02` 两次）均稳定。

## §9.4 构建与校验

- `flutter analyze lib/ui/player` → **No issues found!**
- Release（`--split-per-abi --target-platform android-arm64`）：**16,984,959 B / `571A942E1710DDF7EA1DADF6C1DCCDF08DCA74F7B07FC8C84E9660E7362D1439`**；`adb install -r` Success。
- 代码 Diff：`docs/P2_S12_P_UI-2C-6-2-D6_代码Diff.patch`（4,990 B，1 个 diff 头）。

## §9.5 判定

| 项 | 判定 | 依据 |
|---|---|---|
| D-6a 内容真实侧向位移 | **PASS** | 代码层级（`AnimatedSlide` 包裹固定宽度子节点）+ 中间帧 b_051/b_052 + 录屏 |
| D-6b 容器与内容同步 | **PASS** | 同 duration/curve，收起/展开双向均无跳变 |
| D-6c 视频区同步让位/回收 | **PASS** | 收起后 822 dp 满宽（`D6_44_collapsed.png`）、展开后 411 dp（`D6_39_D_grid.png`） |
| D-6d 无不可见点击区 | **PASS** | `IgnorePointer(ignoring: !railOpen)`，收起态点原侧栏位置无响应 |
| D-6e 无重建/无重新请求 | **PASS** | 日志无 create/init，位置单调 |
| 动画曲线量化 | **PARTIAL** | `screenrecord` 720×618 输出帧率不足，无法逐帧量化 offset 曲线；以代码 + 中间帧 + 录屏共同佐证，未伪造逐帧数据 |

## §9.6 限制与说明

- 录屏为 720×618（`screenrecord --size`），且本机 ffmpeg 仅用于抽帧，未对位移曲线做数值拟合。
- 本机 af 无法用 `uiautomator dump` 取控件 bounds（全程返回 `[4,4][4,4]` 零尺寸旧窗口），chip/全屏按钮坐标由截图裁切实测得出；此为环境限制，不影响结论。
- 侧栏网格在本节截图为「真实 154 集 + 观看状态」，来自详情页入口（`vod` 非空）；从「记录」入口进入时 `vod == null`，侧栏显示「该线路没有返回剧集」且 `选集` chip 隐藏，属既有数据边界，未在本节修改。
