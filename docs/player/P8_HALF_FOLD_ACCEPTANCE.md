# P8 — 播放器半折叠真机专项验收

> 基线：`acb7039`（APK **2382**）→ 本轮修出 **2384**
> 设备：Samsung `SM-W9025`（Galaxy Z Fold6）/ Android 15 / 420 dpi（2.625 px/dp）
> 内屏 1856×2160 px = **707.0 × 822.9 dp**（state ON）；外屏 968×2376 px = **368.8 × 905.1 dp**（state OFF）
> 结论状态只用 **PASS / PARTIAL / NOT TESTED / FAIL**

## 0. 结论摘要

| # | 项目 | 状态 | 依据 |
|---|---|---|---|
| 1 | 真机半折叠（物理） | **NOT TESTED** | adb 无法驱动物理铰链；见 §2 阻塞说明 |
| 2 | 展开态不误触镜像 | **PASS** | 2383 实测误触发 → 修复 → 2384 实测 `mirror=false`（§6） |
| 3 | 外屏横/竖屏不误触镜像 | **NOT TESTED** | 外屏（display 1）处于 OFF，`screencap -d 1` 返回失败 |
| 4 | 剩余时间 / 暂停 / ±15 / 拖动进度 / 更多面板 | **PASS** | 2384 真机截图 §5 |
| 5 | 退出播放器资源释放 | **FAIL（测得增长）** | 3 次进出 PSS +128 MB、Graphics +103 MB（§5.2） |
| 6 | 镜像实时同步 / 暂停冻结 / 切集替换 | **NOT TESTED** | 需物理半折叠（§3） |

**本轮抓到并修掉一个真缺陷**：设备摊平（完全展开）时系统仍报 `FoldingFeature.state = HALF_OPENED`，
旧判据只信姿态 → 给普通全屏播放长出「上半屏视频 + 下半屏倒影」。见 §6。

## 1. 为什么半折叠无法由 adb 完成（阻塞说明）

| 尝试 | 结果 |
|---|---|
| `android.sensor.hinge_angle`（type 36, Samsung） | 存在，但 `dumpsys sensorservice` 里最后一次事件是 **12-05 23:12，值 0.00**，不随 adb 动作变化 |
| `com.samsung.sensor.folding_angle` / `lid_angle_fusion` | 值是 **`[value masked]`**（需要 `com.samsung.permission.SSENSOR`，shell 无权） |
| `cmd -l` / `service list` 里的 fold/hinge 控制面 | **不存在**（只有 `cover` 服务，无铰链驱动） |
| `settings` 里的 fold/flex 开关 | 只有 `flex_mode_panel_enabled` 这类 App 层开关，不改变物理姿态 |
| 外屏 `screencap -d 1` | `Failed to take screenshot. Status: -2`（display 1 state OFF） |

结论：**物理折叠姿态只能由人手改变**。本轮不构造伪姿态（不 `wm size` 冒充、不改 dp），
因此所有「必须真折叠」的项一律标 NOT TESTED，而不是拿仿真结果充数。

已备好一次性取证脚本（人工折叠 60 秒即可补齐）：`docs/player/tools/fold_capture.ps1`
→ 每 1 s 存帧 + 记录 `mDeviceState/mFoldState`，结束自动拉 `PLAYERWIN` 日志。

## 2. 五种姿态记录

| 姿态 | 实际窗口 | 折叠姿态（系统） | 铰链状态 | PlayerWindowInfo 判定 | wantsVideoMirror | 实际渲染 | 状态 |
|---|---|---|---|---|---|---|---|
| ① 完整展开（内屏竖） | 707.0×822.9 dp | `posture=halfOpen`（src=windowManager） | `fold=unknown` `hinge=none` | `layout=expandedPortrait` | **false**（修复后） | 全屏，无倒影 | **PASS** |
| ② 真实半折叠 | — | — | — | — | — | — | **NOT TESTED** |
| ③ 外屏横屏 | 368.8×905.1 dp（外屏物理尺寸，OFF） | — | — | — | — | — | **NOT TESTED** |
| ④ 外屏竖屏 | 同上 | — | — | — | — | — | **NOT TESTED** |
| ⑤ 普通竖屏 | 同① | 同① | 同① | 同① | **false** | 全屏，无倒影 | **PASS** |

证据日志（2383 vs 2384 同一台设备、同一姿态）：

```
# 2383（修复前）—— 摊平却出倒影
PLAYERWIN posture=halfOpen src=windowManager fold=unknown hinge=none layout=expandedPortrait mirror=true  mq=707.0x822.9

# 2384（修复后）—— 同一姿态不再镜像
PLAYERWIN posture=halfOpen src=windowManager fold=unknown hinge=none layout=expandedPortrait mirror=false mq=707.0x822.9
```

## 3. 半折叠重点测试（11 项）

| # | 项目 | 状态 | 说明 |
|---|---|---|---|
| 1 | 上半屏正常播放 | NOT TESTED | 需物理半折叠 |
| 2 | 下半屏倒影实时同步 | NOT TESTED | 同上 |
| 3 | 倒影垂直翻转正确 | NOT TESTED | 同上（组件级有回归：`ref_player_ui_test`「下半屏是镜像而不是纯色面板」） |
| 4 | 高斯模糊 + 渐隐 | NOT TESTED | 同上（`RefMirror` 参数 blur 16 / dim 0.42 / fade 0.02→0.72） |
| 5 | 暂停后倒影冻结 | NOT TESTED | 同一 textureId 复用，理论同帧；未真机取证 |
| 6 | 恢复播放后倒影继续同步 | NOT TESTED | 同上 |
| 7 | 快进 / 快退后倒影同步 | NOT TESTED | 同上 |
| 8 | 拖动进度条后倒影同步 | NOT TESTED | 同上 |
| 9 | 切换集数后倒影替换 | NOT TESTED | 同上 |
| 10 | 切换播放源后无旧画面残留 | NOT TESTED | 同上 |
| 11 | 退出播放器后纹理/资源释放 | **FAIL** | 见 §5.2：测得 PSS 与 Graphics 逐次增长（全屏路径，镜像路径未测） |

## 4. 外屏专项回归

| 检查项 | 状态 | 说明 |
|---|---|---|
| 外屏横屏采用横屏布局 | NOT TESTED | 外屏不可达（display OFF） |
| 外屏不创建镜像渲染层 | **代码判据 PASS / 真机 NOT TESTED** | `wantsVideoMirror` 现在要求「可用 hinge bounds + 横向轴」，外屏既不派发 FoldingFeature 也无 bounds → 恒 false |
| 不额外创建倒影纹理 | **代码级 PASS** | 镜像与主画面共用 `PlayerVideoSurface(controller: _facade.controller)`；`split==false` 时 `RefMirror` 根本不进入 widget 树 |
| 不因窗口窄就判半折叠 | **PASS** | 判据已不再引用 `layout == foldedCinema`；2382 已用 `wm size 968x2160` 验证同尺寸是 full 版式（该手段仅为窗口类别回归，不作为外屏真机结论） |

## 5. 真机操作证据（2384，内屏竖屏全屏）

### 5.1 控件与时间

| 操作 | 结果 | 证据 |
|---|---|---|
| 打开记录 → 进入播放器 | 全屏、无倒影、无黑屏 | `p8_02_unfolded_player_no_mirror_2384.png` |
| 显示控件 | `✕ / 显示模式 / 齿轮`、`⟲15 / ▶ / ⟳15`、`14:28` + `-1:41:19`、锁 / CC / 音轨 | `p8_03_controls_paused_2384.png` |
| ⟳15 | `14:28 → 14:44`，剩余 `-1:41:19 → -1:41:02` | `p8_04_seek_plus15_2384.png` |
| 拖动进度条到 ~55% | `14:44 → 1:02:57`，剩余 `-52:50`，画面跳变 | `p8_05_drag_progress_2384.png` |
| 齿轮 → 更多 | 选集 / 画面比例 自适应 / 播放速度 1.00x / 字幕 无外挂 / 音轨 / 刷新会话 / 重新解析 / 锁定屏幕 | `p8_06_more_sheet_2384.png` |

### 5.2 内存与资源（3 次进入/退出，`dumpsys meminfo`，单位 KB）

| 时间点 | TOTAL PSS | Graphics | Native Heap | Java Heap |
|---|---|---|---|---|
| 播放中（第 1 次） | 828,495 | 478,132 | 149,156 | 53,320 |
| 退出后（第 1 次） | 856,956 | 512,876 | 157,148 | 34,068 |
| 退出后（第 2 次） | 923,644 | 553,044 | 171,392 | 42,380 |
| 退出后（第 3 次） | 956,994 | 581,832 | 167,184 | 49,548 |

- 播放 → 退出 3 次：**TOTAL PSS +128.5 MB**，**Graphics +103.7 MB**，单调上升，未见回落。
- 判定：**退出资源释放 FAIL（测得增长）**；`Graphics` 与 `Native` 同步上涨，指向纹理/解码器未被回收，但**不做猜测**——需要 Profiler 才能定位到具体 holder。
- 该数据采自「全屏（无镜像）」路径；镜像路径的增量**未测**。

## 6. 缺陷 P8-01：摊平状态误触发倒影（已修）

**现象**：完全展开（内屏 707×822.9 dp，铰链≈180°）播放时，屏幕被切成上下两半，下半屏是模糊倒影。

**证据**：`p8_07_playerwin_log.txt` 中 2383 的 `PLAYERWIN ... mirror=true`；截图对比 `p8_02`（修复后全屏）。

**根因**：`PlayerWindowInfo.wantsVideoMirror` 旧实现的第一条判据是
`if (posture == PlayerPhysicalPosture.halfOpen) return true;`。
Fold6 在摊平时仍把 `FoldingFeature.state` 报成 `HALF_OPENED`（日志里 `fold=unknown hinge=none`，
即**没有任何可用分隔带**），于是「姿态」这一条直接把全屏判成半折叠。

**修复**（`lib/ui/player/player_window.dart`，最小改动）：

```dart
bool get wantsVideoMirror {
  if (posture == PlayerPhysicalPosture.flat ||
      posture == PlayerPhysicalPosture.folded) {
    return false;
  }
  if (!hasHinge || hingeAxis != HingeAxis.horizontal) {
    return false;
  }
  return true;
}
```

即：**必须几何上真的存在一条横向分隔带**才镜像；拿不到 bounds 一律不镜像（fail-safe，
错放倒影比少放倒影更糟）。外屏因此永远不会进 split。

**回归**：`test/player_form_and_time_test.dart` 新增
「系统报 HALF_OPENED 但没有分隔带时不要镜像」，并把「真实半折叠要镜像」改为同时给姿态 + 横向 bounds；
`flutter test test/player_form_and_time_test.dart test/ref_player_ui_test.dart` → **23 passed**。

## 7. 证据清单

| 文件 | 内容 |
|---|---|
| `p8_01_unfolded_portrait_home_2384.png` | 展开态首页（姿态①基线） |
| `p8_02_unfolded_player_no_mirror_2384.png` | 修复后同一姿态：全屏无倒影 |
| `p8_03_controls_paused_2384.png` | 控件全览 + 剩余时间 + 暂停态 |
| `p8_04_seek_plus15_2384.png` | +15 秒后的时间与进度 |
| `p8_05_drag_progress_2384.png` | 拖动进度条后的跳转 |
| `p8_06_more_sheet_2384.png` | 更多设置面板全项 |
| `p8_07_playerwin_log.txt` | 2383 / 2384 的 `PLAYERWIN` 判定对照 |
| `p8_08_meminfo_cycles.txt` | 3 次进出 meminfo 原始输出 |

## 8. 未闭合与补齐方式

1. 半折叠 11 项、外屏 2 项：**需要人工折叠 60 秒**。执行
   `powershell -File docs/player/tools/fold_capture.ps1 -Seconds 60 -Out C:\pt\p8\fold`，
   期间把设备从展开缓慢折到约 110° 停 5 秒再展开；脚本会留下逐秒截图 + `PLAYERWIN` 日志。
2. 退出资源释放 FAIL：需 `flutter run --profile` + DevTools Memory 抓 heap/纹理快照才能定位。
3. 录屏：Fold6 上 `screenrecord` 在本轮未取得（外层 home 回落问题未复现验证），半折叠录屏同样依赖人工折叠后补拍。
