# UI-2C-6-R1 修改计划

基线：`dfbc4ae` + `27b2f9d`（UI-2C-6 统一收口）
目标：合盖/展开竖屏/展开横屏 = **同一套 Cinema 播放器**；选集与线路一个入口；更多在右上；方向控制在右下。

## 一、当前代码审计（R1 前事实）

| 位置 | 现状 | R1 问题 |
| --- | --- | --- |
| `player_window.dart` | 四态 A/B/C/D 由姿态 + 窗口推出；合盖 → `foldedCinema` | 合盖时若窗口是竖的，仍按竖窗口画横屏布局 → 视觉是「竖版播放器」 |
| `player_stage.dart` | 方向完全交给系统（`setPreferredOrientations(const [])`）；`_openEpisodes` / `_openLines` 两个入口；`_openMore` 底栏 ⋯ | 无方向控制；选集/线路两个入口；更多在右下 |
| `player_bottom_controls.dart` | 底栏：`线路 · X`、`选集 · N`、倍速、⋯、全屏 | 三个入口 + 两个右上/右下动作，与 R1 布局冲突 |
| `player_top_bar.dart` | 横屏顶栏：返回、标题、比例、锁定 | 缺「更多」；锁定语义与方向控制重叠 |
| `player_portrait_layout.dart` | C 态信息区常驻简介 + 入口行（选集/线路） | 需收敛为单一「选集 · 线路」入口 |
| `player_episodes_sheet.dart` | 底部弹层（内含线路 chips + 网格） | 动画是「从下往上」，与 R1「从左侧推入」不符 |
| `player_option_sheets.dart` | `PlayerLinesSheet` + `PlayerMoreSheet`（底部大面板） | 更多面板过大；线路面板与选集重复 |
| Android 侧 | `SensorBridge` 已提供 `com.m3catvod/sensors`（accel/gyro），`tilt_sensor.dart` 已封装 `tiltStream()` | 可直接复用，无需新增原生通道 |

## 二、修改文件与影响范围

### 新增
1. `lib/ui/player/controller/player_orientation.dart`
   - `enum PlayerOrientationPolicy { follow, freeze, lockLandscape, lockPortrait }`
   - `PlayerOrientationController`：策略状态、`apply(folded:, landscapeNow:)`、跟随模式下的姿态防抖（复用 `tiltStream()`，阈值 0.55 / 稳定 700 ms）、`dispose()` 恢复系统方向。
2. `lib/ui/player/panels/player_library_sheet.dart`
   - 统一「选集 · 线路」面板：线路区（真实 `EpisodeGroup` + 集数 + 当前 ✓）+ 剧集网格（真实 `Episode.url`、当前集高亮、已看/进度）。
   - 自绘推入动画：横屏从左推入（宽度 `min(0.46W, 460)`）、竖屏从左推入（宽度 `min(0.92W, 520)`）；退出反向位移。

### 修改
3. `player_stage.dart`
   - 合盖 → 强制横屏（`landscapeLeft|landscapeRight`），优先级高于一切策略。
   - `_openEpisodes`/`_openLines` 合并为 `_openLibrary()`；`_openMore()` 改为右侧紧凑面板。
   - 新增方向控制回调 `onPolicySelected`、状态字段；底栏与信息区改为「选集 · 线路」单入口。
4. `player_bottom_controls.dart`
   - 左：`选集 · 线路`（含真实集数）、倍速；右：方向控制（唯一，替代 ⋯/全屏）。
   - 删除底栏的「更多」与「全屏」。
5. `player_top_bar.dart`
   - 右上角唯一「更多」入口；保留比例 chip；移除「锁定」图标（方向控制取代）。
6. `player_portrait_layout.dart`
   - 信息区入口行收敛为 `选集 · 线路` + 更多（右上）；移除简介之外的多余常驻块。
7. `player_landscape_layout.dart` / `player_split_layout.dart`
   - 透传新回调；展开横屏（B/D）统一走同一套 Cinema 层，D 不再默认侧栏。
8. `player_option_sheets.dart`
   - `PlayerMoreSheet` 改为紧凑右侧面板（宽 `min(0.42W, 380)`，高 ≤ 0.72H，分组间距收紧）；删除 `PlayerLinesSheet`（被 library 面板取代）。

## 三、方向控制（三状态）

| 状态 | 语义 | 实现 |
| --- | --- | --- |
| 自动跟随 | 播放器按自身姿态切换横/竖，系统自动旋转关闭也生效 | 订阅 accel，`|dx|>0.55` 且稳定 700 ms 才切换；`setPreferredOrientations` 显式下发 |
| 锁定当前 | 冻结按下时的界面方向 | 记 `freezeOrientation`，下发单方向 |
| 锁定指定 | 固定横屏或竖屏 | 下发 `landscapeLeft|landscapeRight` 或 `portraitUp` |

- 合盖时一切策略让位于「横屏」；菜单中竖屏/跟随项标注不可用原因。
- 退出播放器 `dispose` 恢复 `setPreferredOrientations(const [])`，不改系统全局设置。

## 四、执行顺序（每步真机验证）

1. **P0 合盖强制横屏** → R1-01。
2. **P1 统一选集·线路面板（左推入）** → R1-02/03/04/07。
3. **P2 更多右上 + 紧凑面板 + 右下方向控制** → R1-08/09/10/11/12/13/14。
4. **P3 竖屏信息区收敛 + 横屏去侧栏** → R1-05/06。
5. **P4 回归**：连续性、深浅主题、结束态（R1-15/16/17），产出 APK / Diff / 报告 / 提交。

## 五、不动的部分

`PlayerFacade`、`VideoPlayerFacade`、`PlayerController`、`PlayerSnapshot`、播放会话、FongMi/Media3 内核、`episodeId` 切换链路、播放历史/进度、结束态逻辑、深浅主题 token。
