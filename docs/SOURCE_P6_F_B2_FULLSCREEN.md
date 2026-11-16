# SOURCE-P6-F 第 5 项 · 全屏入口与横竖屏

基线 `main @ cf28f1d`；代码提交 `3956338`。

## 1. 「屏幕 / 竖屏」chip 的真实语义（逐层读码，不按文字推断）

| 问题 | 结论 |
| --- | --- |
| 它原本设计做什么 | 是 `PlayerOrientationControl`：**方向策略选择器**（follow 跟随 / freeze 冻结 / lockLandscape / lockPortrait），不是全屏开关 |
| 点击后执行什么 | `onSelect` → `_selectOrientation(policy)` → `_orientation.selectPolicy(next)` → `_apply(preferLandscape:)` → `SystemChrome.setPreferredOrientations(...)` |
| 是否只是切比例/缩放 | 不是。比例由另一颗 `aspectLabel` chip 负责（`自适应 / 16:9 / 4:3 / 充满`，走 `_cycleAspect` / `setAspectMode`） |
| 为什么没触发 `orient apply=landscape` | ①它本身不是全屏入口；只有策略选中 `lockLandscape` 才下发横屏。②`_apply()` 有去重早退：`if (_appliedLandscape == preferLandscape) return;`，同向重复请求不再打印也不重发。③真机那轮窗口在合盖/展开间切换（`dumpsys window` 出现 968×2376 配置、`wm size` 仍 1856×2160），方向请求可能与窗口布局互相抵消 |
| 是否存在「全屏状态变了但方向没同步」 | **是**：`_fullscreen` 是 `PlayerStage` 内部状态，横屏只在 `_toggleFullscreen()` 成对设置；而**竖屏布局此前没有全屏按钮**，入口只在 ⋮ 菜单的「全屏」。用户在竖屏点的那颗 chip 改的是 policy，不会改 `_fullscreen`，于是出现「看起来点了全屏、方向没动」 |

## 2. 修改（只补全屏，不动播放/选集/线路）

`lib/ui/player/layouts/player_portrait_layout.dart`
- `PlayerPortraitLayout` 与内部 chrome 增 `required VoidCallback onToggleFullscreen`，并透传；
- 顶栏在「更多」左侧新增独立全屏按钮 `Icons.fullscreen_rounded`（tooltip「全屏」）。

`lib/ui/player/widgets/player_stage.dart`
- 竖屏 `PlayerPortraitLayout(...)` 传入 `onToggleFullscreen: _toggleFullscreen`。

`_toggleFullscreen()` 保持原语义（未改）：`_fullscreen` 取反 → `lockLandscape/lockPortrait` → `immersiveSticky/edgeToEdge`；`PlayerOrientationController.dispose()` 仍用空列表交回系统，不留横屏锁。原「方向策略」chip 与比例 chip 均未改动，无回归。

## 3. 验收

| # | 场景 | 结果 |
| --- | --- | --- |
| 1 | 播放页默认竖屏 | **PASS**（`PLAYER orient apply=portrait policy=lockPortrait`，前一轮真机） |
| 2 | 点全屏入口进入全屏 | **NOT_TESTED**（本轮构建已含新入口，但设备被系统/夸克登录页反复抢前台，未取得点按后现场） |
| 3 | 出现 `orient apply=landscape` | **NOT_TESTED**（同上；代码路径已确认成对下发） |
| 4 | 设备实际横屏 | **NOT_TESTED** |
| 5 | 播放不从头开始 | **NOT_TESTED**（`_toggleFullscreen` 不触碰 `_facade` 播放位置，仅方向与系统 UI） |
| 6 | 退出全屏恢复竖屏 | **NOT_TESTED** |
| 7 | 退出后布局/抽屉/状态正常 | **NOT_TESTED** |
| 8 | 连续进出两轮无残留 | **NOT_TESTED** |

代码与静态验证：`flutter analyze lib --no-pub` 220 issues / **0 error**；`player_episode_logic_test` + `detail_section_order_test` **15 passed**。

## 4. 构建

| 项 | 值 |
| --- | --- |
| APK | 17,360,995 B |
| SHA256 | `8E2359DC1B9C5CFEBD9CB17E8B1DB647B6F6DFEF2041AAB1CB94E588A0FEE126` |
| 装机 | 2026-11-16 11:18:05（versionName 0.1.0） |

## 5. 下一轮补测步骤（只需一次可交互窗口）

1. 直链源（巴士 ｜ 动漫）任意作品第 1 集，等首帧出现；
2. 点顶栏右侧「全屏」图标 → 抓 `PLAYER fullscreen on`、`PLAYER orient apply=landscape`、`mDisplayRotation`；
3. 记录播放位置（应继续，不回到 0）；
4. 再点一次 → 抓 `fullscreen off`、`orient apply=portrait`、`mDisplayRotation=ROTATION_0`；
5. 重复第 2–4 步两轮，确认无方向残留。
## 6. 最终真机补验状态（本轮）

环境已按协议准备并核对：APK `8E2359DC…`（对应 `3956338`）已装、`versionName=0.1.0`、`lastUpdateTime=2026-11-16 11:18:05`；VPN 关闭（无 tun/ppp/wg、`http_proxy=null`）；设备展开态（`wm size=1856x2160`，截图 1856×2160）；日志采集已启动到 `C:\pt\logs\p6f_fs.log`。

阻断经过（如实记录，不归因播放器）：

1. 把点播源切到「巴士｜动漫（Dm84）」成功，但该源首页内容未返回，聚合搜索 `friends` 的结果里也没有该源条目 → 本轮取不到巴士直链播放地址。
2. 期间 jar 仍在为「夸父/优汐/嘟嘟」线路弹原生扫码对话框（出现在播放页之外的页面），抢焦点干扰点按；已逐次取消。
3. 因此未取得首帧 → 全屏按钮无可验证对象，2–8 项维持 NOT_TESTED，未用状态位或日志冒充。

日志采集内容为空（0 条 `PLAYER fullscreen` / `orient apply`），说明本轮确实没有发生全屏切换。