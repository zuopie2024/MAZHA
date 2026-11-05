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
