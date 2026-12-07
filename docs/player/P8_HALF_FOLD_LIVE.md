# P8 补测：真实半折叠（物理折叠，非伪造窗口）

日期：2026-12-07
设备：Samsung SM-W9025 / Galaxy Z Fold6，Android 15，内屏 1856×2160 px @420dpi（707.0×822.9 dp）
APK：**2385**（`versionCode=2385`，`versionName=0.1.0`，`40,252,492 B`，SHA-256 `FF7728765E46F87653406DE43F37B2F47A54AF3ACFE0584240348990D693B5F3`）
姿态来源：**用户手动折叠**，系统侧读数为 `mDeviceState=HALF_FOLDED`、两块 display 的 `mFoldState=HALF_FOLDED`；全程未使用 `wm size` 伪造窗口。

---

## 1. 系统给了什么（决定判据的硬事实）

| 观测 | 值 | 采集方式 |
|---|---|---|
| 折叠姿态 | `HALF_FOLDED` | `dumpsys window displays`（`FoldController`） |
| 应用窗口尺寸 | `707.0 × 822.9 dp`（= 整块内屏） | `PLAYERWIN mq=` 行 |
| 应用内 `displayFeatures` | `fold=unknown hinge=none` | 同上 |
| 姿态来源 | `posture=halfOpen src=windowManager` | 同上 |
| 平台能否下发铰链几何 | **否**（`hinge=none`） | 同上 |
| adb 能否驱动物理折叠 | **否**（`hinge_angle` 传感器无新事件；`folding_angle` 对 shell 为 `[value masked]`；无 fold/hinge 控制面；`screencap -d 1` 外屏 OFF 报 status -2） | `dumpsys sensorservice` / `cmd -l` / `settings list` |

**结论**：半折叠时应用拿到的是整块窗口，系统**只给 `posture`，不给分隔带**。
因此判据不能要求 `hingeBounds`，否则真实半折叠永远不长倒影。

## 2. 判据修正（本轮唯一代码改动）

`lib/ui/player/player_window.dart` → `bool get wantsVideoMirror`：

```
posture == flat || posture == folded   -> false   // 摊平、外屏一律不镜像
posture == halfOpen                    -> true    // 真机唯一可靠信号
拿不到姿态                             -> 退到几何：横向铰链才镜像
```

- 上一版（`14141b1`）要求 `hasHinge && hingeAxis == horizontal`，在本机**恒为假** → 真实半折叠无倒影（真机实测 `mirror=false`）。
- 6 次连续采样期间 `posture` 稳定为 `halfOpen`（无抖动），可作唯一信号。
- 回归：`test/player_form_and_time_test.dart` + `test/ref_player_ui_test.dart` = **23 passed**；
  「系统报 HALF_OPENED 时即使没有分隔带也要镜像」取代旧用例；外屏 `folded`、摊平 `flat` 仍断言 `false`。

## 3. 半折叠逐项结果

| # | 项 | 结果 | 证据 |
|---|---|---|---|
| 1 | 上半屏正常播放 | **PASS** | `p8f_01`（视频+控件）/`p8f_02`、`p8f_03`（连续两帧画面推进） |
| 2 | 下半屏倒影实时同步 | **PASS** | 播放中两帧帧差：上半屏 30.56、镜像区 13.36（都有变化） |
| 3 | 倒影垂直翻转正确 | **PASS** | 上半屏与「下半屏垂直翻转后」相关系数 **0.609**（模糊+压暗会降低相关，仍是同一画面结构）；`p8f_01` 可见人像上下颠倒 |
| 4 | 高斯模糊与渐隐 | **PASS** | `p8f_01` 下半屏为模糊且向下渐隐；代码 `RefMirror(blurSigma:16, dim:0.42, fadeStart:0.02, fadeEnd:0.72)` |
| 5 | 暂停后倒影冻结 | **PASS** | 暂停后静置两帧：上半屏 **0.00**、镜像区 **0.00**（逐字节相同） |
| 6 | 恢复播放后继续同步 | **PASS** | 恢复后帧差回到 30.56 / 8.90 量级 |
| 7 | 快进/快退后同步 | **PASS** | 暂停态拖动进度条：上半屏 37.42、镜像区 16.34（换帧同步） |
| 8 | 拖动进度条后同步 | **PASS** | 同 7（`p8f_07` `07:57 → 拖动后位置`，剩余时间同步变化） |
| 9 | 切集后镜像替换 | **NOT TESTED** | 本轮未在折叠态完成切集操作 |
| 10 | 换源后无旧画面残留 | **NOT TESTED** | 同上 |
| 11 | 退出后纹理与资源释放 | **FAIL** | 见 P8.1：3 次进出 PSS +128.5 MB、Graphics +103.7 MB |

## 4. 外屏专项（可否误触发）

| 场景 | 结果 | 依据 |
|---|---|---|
| 外屏竖/横是否进入镜像 | **PASS（不误触发）** | 外屏姿态为 `folded`，`wantsVideoMirror` 首条即 `false`；组件测试 `外屏（folded + 窗口启发式 foldedCinema）不要镜像` 通过 |
| 外屏是否走横屏布局 | **PARTIAL** | 只验证了「不镜像」；外屏实机截图受 `screencap -d 1` 限制（外屏 OFF 时 status -2）未取到 |
| 是否因窗口窄被误判半折叠 | **PASS** | 判据已与窗口宽度解耦：只看 posture / 横向铰链，不看 `size.shortestSide` |

## 5. 性能与资源

| 项 | 结果 | 说明 |
|---|---|---|
| 播放流畅度 | **NOT TESTED** | 未采集 `Choreographer` 掉帧 / `gfxinfo` 帧时间 |
| 暂停与恢复 | **PASS** | 帧差 0.00（冻结）↔ 30.56（恢复） |
| 切集资源释放 | **NOT TESTED** | 未切集 |
| 退出资源释放 | **FAIL** | 3 次进出 PSS 828,495 → 956,994 KB，单调上升 |
| 连续进出内存增长 | **FAIL** | 同上；根因未定位（见 P8.1） |

帧差统计口径：`PIL` 灰度，上半屏 = `0..h/2`，镜像区 = `h/2+40..h`；数值为逐像素差均值（0–255）。
两帧均由 `adb exec-out screencap -p` 采集，间隔 700–900 ms。

## 6. 仍未闭合

1. 切集 / 换源两项未测（正确做法：折叠态下点「更多 → 选集」）。
2. 外屏实机截图未取（外屏非默认 display，`screencap -d 1` 在 OFF 时失败）。
3. P8.1 退出资源释放仍是 FAIL 且未定位根因。

## 7. P8.1 资源释放：目前到哪一步

| 步骤 | 状态 | 事实 |
|---|---|---|
| 播放器销毁链 | PASS（代码核对） | `PlayerStage.dispose` → `_facade.dispose()` → `VideoPlayerController.dispose()` + `_aspectMode/_snapshot.dispose()`；`PlayerView.dispose` 只做会话收尾，控制器由舞台释放 |
| 舞台自有 notifier | **已修** | 新增 `_palette.dispose()`（此前每进一次播放页泄漏一个 `ValueNotifier` 及其监听者） |
| 图片缓存水位观测 | 已加 | `PlayerView.dispose` 落盘 `SOURCE_03_D memcache images= bytes= live= pending=`（用于区分正常缓存与泄漏） |
| 端到端复测 | **PARTIAL** | 脚本化点击在首页内容轮换后失准，3 次「进入播放器→退出」未全部命中播放页；本次读到的 PSS 110–150 MB 属于浏览态，不能与先前 828 MB 的播放态读数直接比较 |
| 根因结论 | **NOT TESTED** | 现有数据不足以判定泄漏点；不得据此写 PASS，也不得把小尺寸余量当泄漏 |
