# UI-2C-2 生产播放器窗口与方向策略报告

- 基线：`e2bff2d`（功能提交 `4f55645`，前序审计 `898a57e`，视觉依据 `bf4f5a7`）
- 目标设备：Samsung W25 / Galaxy Z Fold6，Android 15（SDK 35），arm64-v8a，物理分辨率 1856×2160 @420dpi（= 707×822dp）
- 构建：`flutter build apk --release --split-per-abi --target-platform android-arm64`
- 本阶段**不做视觉替换**：顶栏/底栏/进度条/面板布局未动，UI-1 原型未改。
- 本阶段提交：`ea0227b`（代码 6 文件 +222 −31，新增 `lib/ui/player/player_window.dart` 167 行；Diff：`docs/P2_S12_P_UI-2C-2_代码Diff.patch`，13,577 B）

---

## 0. 结论摘要

| 任务 | 结果 | 说明 |
| --- | --- | --- |
| 一 全仓方向审计 | PASS | 7 处方向写入 → 现在只剩 2 处「交还系统」的空列表，无任何横/竖屏锁定 |
| 二 真实窗口模型 | PASS | 新增 `PlayerWindowInfo`，只用 `MediaQuery.size/orientation/displayFeatures` |
| 三 四态识别 | PASS | A/B/C/D 全部在真机或窗口工具下触发，规则与 UI-1 逐条一致（阈值未改） |
| 四 方向策略与生命周期 | PASS | 播放中旋转/改窗口不重建 `PlayerFacade`/Controller、不重新请求地址 |
| 五 窗口变化观测 | PASS | `PLAYER window …` 去重日志，仅状态变化时输出 |
| 六 真机验收（10 项） | 7 PASS / 1 PARTIAL / 2 BLOCKED | 物理折叠两项无法在远程设备上执行，如实登记 |

---

## 1. 任务一：全仓方向控制审计

### 1.1 改动前（审计快照）

| # | 文件:行 | 调用时机 | 作用范围 | 方向值 |
| --- | --- | --- | --- | --- |
| 1 | `lib/ui/detail/detail_view.dart:347` | 详情页点「立即观看」→ push 前 | 全局（Activity） | landscapeLeft/Right 锁定 |
| 2 | `lib/ui/detail/pan_play.dart:54` | 云盘起播 push 前 | 全局 | landscapeLeft/Right 锁定 |
| 3 | `lib/ui/pan/quark_drive_view.dart:81` | 网盘文件点播 push 前 | 全局 | landscapeLeft/Right 锁定 |
| 4 | `lib/ui/player/widgets/player_stage.dart:295` `_enterLandscape()` | 播放页 initState | 全局 | landscapeLeft/Right 锁定 |
| 5 | `player_stage.dart:363` | `_toggleFullscreen()` 进入全屏 | 全局 | landscapeLeft/Right 锁定 |
| 6 | `player_stage.dart:370` | `_toggleFullscreen()` 退出全屏 | 全局 | 空列表（交还系统） |
| 7 | `player_stage.dart:446` | `dispose()` | 全局 | 空列表（交还系统） |
| 8 | `lib/ui/player/player_view.dart:108` | provider 错误页 `_restoreOrientation()` | 全局 | 空列表（交还系统） |

Android 侧：`requestedOrientation` / `screenOrientation` **零命中**（`AndroidManifest.xml` 也未锁方向）。

### 1.2 为什么 UI-2C-0 仍发现「PlayerStage 强制横屏」

UI-2B-2 改的是**恢复**语义（把 `DeviceOrientation.values`（在 Android 上等价 FULL_SENSOR，会无视用户旋转锁）换成空列表），并没有删掉**进入**时的锁定：

- `player_stage.dart:295` 的 `_enterLandscape()` 仍在 `initState` 里调用；
- 更早的三处入口（`detail_view:347`、`pan_play:54`、`quark_drive_view:81`）在 push 播放页**之前**就锁了横屏。

所以「进入即横屏」的强制来自 4 个点，UI-2B-2 只修了第 7/8 条（退出恢复），UI-2C-0 的观察是正确的。

### 1.3 改动后

| # | 位置 | 现状 |
| --- | --- | --- |
| 1–3 | 详情/云盘/网盘入口 | **已删除**，不再预锁 |
| 4 | `_enterLandscape()` | **已删除**，改为 `_enterImmersive()`（只切沉浸式系统栏） |
| 5–6 | `_toggleFullscreen()` | 只切 `SystemUiMode`，**不再改方向** |
| 7 | `stage.dispose()` | 保留空列表（清残留） |
| 8 | `player_view` 错误页 | 保留空列表（清残留） |

最终全仓只剩 2 处 `setPreferredOrientations(const <DeviceOrientation>[])`（`player_stage.dart:439`、`player_view.dart:110`），均为「交还系统」，无任何锁定。

---

## 2. 任务二：真实窗口模型

新增 `lib/ui/player/player_window.dart`：

```dart
enum PlayerLayoutState { foldedPortrait, foldedLandscape, unfoldedPortrait, unfoldedLandscape }
enum FoldPresence { hinge, unknown }

class PlayerWindowInfo {
  final Size size;                 // 当前应用窗口可用尺寸（非屏幕分辨率）
  final Orientation orientation;   // MediaQuery.orientationOf
  final PlayerLayoutState layout;  // A/B/C/D
  final FoldPresence fold;         // hinge / unknown
  final Rect? hingeBounds;         // 折叠特征 bounds（未观测到为 null）
  final double leftPaneWidth, rightPaneWidth;  // 铰链切出的左右可用宽度
  final double railWidth; final bool railOnRight;
  final String fallbackReason;     // 回退原因
}
```

- 数据来源只有 `MediaQuery.sizeOf` / `orientationOf` / `displayFeaturesOf`；
- **不**使用设备型号、屏幕分辨率、宽高比推断「设备是否展开」；
- `FoldPresence.unknown` 明确表示「本次没有拿到折叠特征」，**不代表「确定没有折叠」**：
  真机上本轮 `displayFeatures` 为空列表（`folds=unknown`），只能说明没观测到，不能断言设备是平的。

---

## 3. 任务三：四态识别（规则与 UI-1 一致）

| 状态 | 判定 | 证据（真机/窗口工具） |
| --- | --- | --- |
| A 折叠竖屏 | 竖屏 且 宽度 < 1000dp | `w=707 h=822 orient=portrait layout=A`（真机 A 态） |
| B 折叠横屏 | 横屏 且 宽高比 ≥ 2.0 | `w=914 h=342 orient=landscape layout=B`（窗口工具 2400×900） |
| C 展开竖屏 | 竖屏 且 宽度 ≥ 1000dp | `w=1066 h=1142 orient=portrait layout=C`（窗口工具 2800×3000） |
| D 展开横屏 | 横屏 且 宽高比 < 2.0 | `w=822 h=707 orient=landscape layout=D rail=360R fallback=no-display-feature:window-driven`（真机旋转） |

侧栏规则（UI-1 原样）：`<800 → 0`、`800–999 → 360`、`1000–1199 → 380`、`≥1200 → 400`；且侧栏宽扣掉后视频区必须仍 ≥ 320，否则不放侧栏并把原因写进 `fallbackReason`。
折叠特征存在时，侧栏只放在铰链某一侧，保证内容不跨铰链。

---

## 4. 任务四：方向策略与生命周期

- 播放器**不再设置任何方向**，也不主动锁定竖/横屏；方向完全由系统设置与窗口决定（真机 A 态即竖屏播放）。
- 窗口变化只更新布局模型：`build` 里按 `MediaQuery` 重算 `PlayerWindowInfo`，**不重建** `PlayerFacade`/`VideoPlayerController`（stage 的 key 仍是 `flag|episodeId`，与窗口无关），也**不重新请求播放地址**。
- 播放中旋转实测：
  - `PLAYER window … layout=A` → `layout=D` → `layout=A`，期间**没有新的 `PLAYER stage create`**；
  - 位置连续：`pos=41191 → 46189 → 66293 → 73713 → 81353`（同一会话）；
  - 倍速 1.5 在两次旋转后仍在（`PLAYER speed want=1.5 got=1.5 ok=true` 之后无重建，底栏仍显示 1.5x）。
- 退出/异常退出不留方向锁：退出后详情页随系统旋转（截图 `UI2C2_06_detail_after_exit_rotated.png` 为横屏详情页），因为播放器从未设过方向；错误页路径同样只有「交还系统」。

---

## 5. 任务五：窗口变化观测

- 日志格式：`PLAYER window w=… h=… orient=… folds=…@left+width layout=A|B|C|D rail=… fallback=…`
- 去重：`PlayerWindowInfo.tag` 与上一次比较，**仅变化时输出**；同一窗口状态不会刷屏。
- 不含 URL / 标题 / 账号等敏感信息；Release 下也只有窗口变化时的一行。

---

## 6. 任务六：真机验收（10 项）

| # | 项目 | 结果 | 证据 |
| --- | --- | --- | --- |
| 1 | 折叠竖屏 A | PASS | 真机竖握：`w=707 h=822 layout=A`，竖屏播放正常 |
| 2 | 折叠横屏 B | PASS（窗口工具） | `w=914 h=342 layout=B`；**非物理折叠**，单独标注 |
| 3 | 展开竖屏 C | PASS（窗口工具） | `w=1066 h=1142 layout=C`；**非物理展开** |
| 4 | 展开横屏 D | PASS | 真机旋转 90°：`w=822 h=707 layout=D rail=360R` |
| 5 | 播放中折叠/展开 | **BLOCKED** | 远程 adb 无法驱动物理铰链；设备当前为单一窗口形态，`displayFeatures` 为空列表 |
| 6 | 播放中旋转 | PASS | A→D→A 连续，无 stage 重建，位置连续，倍速保持 |
| 7 | 播放中改窗口大小 | PASS（窗口工具） | B/C 两次 resize，无 stage 重建，位置连续 |
| 8 | 退出回详情页 | PASS | 退出后详情页按系统方向旋转（横屏截图） |
| 9 | 初始化失败后退出 | PARTIAL | 错误路径不设方向（代码核对 + 前序真机验证）；本轮未再复现 `vx:` 失败页截图 |
| 10 | 位置/线路/集数/倍速保持 | PASS | 旋转前后 `pos` 连续、`flag=线路2` 不变、`ep.len=2` 不变、倍速 1.5x 保持 |

**物理铰链实测（必须项）**：本轮**无法执行**。理由是测试机通过 adb 连接、无人手在旁折叠；`wm size` 只能模拟窗口，不能驱动铰链。因此：
- 真机 `displayFeatures` 实测结果：**空列表** → 模型给出 `folds=unknown`，不推断形态；
- A/B/C/D 中 A、D 由真实窗口/真实旋转产生，B、C 由窗口工具产生，二者在报告与日志里分开记录；
- 待人工折叠设备后补测第 5 项与真实铰链 bounds。

---

## 7. 代码改动（本阶段）

| 文件 | 变化 |
| --- | --- |
| `lib/ui/player/player_window.dart` | 新增（窗口模型 + 四态 + 铰链/侧栏判定） |
| `lib/ui/player/widgets/player_stage.dart` | 删除 `_enterLandscape`，改 `_enterImmersive`；全屏只切系统栏；`build` 计算并去重记录 `PlayerWindowInfo` |
| `lib/ui/player/player_view.dart` | 引入 `player_window.dart`；错误页仍只做「交还系统」 |
| `lib/ui/detail/detail_view.dart` | 删除 push 前的横屏锁定 |
| `lib/ui/detail/pan_play.dart` | 同上 |
| `lib/ui/pan/quark_drive_view.dart` | 同上 |

---

## 8. 构建与安装

- APK：`build/app/outputs/flutter-apk/app-arm64-v8a-release.apk`
- 大小 **16,926,155 B**；SHA-256 **`F7AB5B8A4685C74079DA6BC0C3CE04B19793BEFCDAEB7BFE5DD77BDA8B6D81BE`**
- `adb install -r` Success；`config loaded, sites=48`
- `flutter analyze lib`：0 error（22 条 info/warning，均为既有风格提示）

---

## 9. 未覆盖风险

1. **物理折叠/展开未测**（第 5 项）：需要人手在设备旁折叠；`displayFeatures` 在实际折叠时才可能给出铰链 bounds，侧栏避让分支因此只做了代码级校验。
2. 分屏/自由窗口只用 `wm size` 近似，未在真实 One UI 分屏下跑（分屏下 `folds` 也可能为空）。
3. 错误页（provider error）本轮未复现，PASS 依据是代码路径 + 前序真机结果。
4. 竖屏（A）下播放器的**视觉**仍是旧布局（本阶段禁止视觉替换），因此 A 态观感与 UI-1 设计稿不同，属预期。
5. 倍速/音量等状态保持只验证了倍速与位置；音量未单独复测。

---

## 10. 回滚

```
git revert <本阶段提交>
```
或 `git reset --hard e2bff2d`。
