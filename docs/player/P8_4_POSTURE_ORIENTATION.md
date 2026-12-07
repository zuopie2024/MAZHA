# P8.4 — 物理姿态、横向半折叠与展开横屏

基线 `a5d07c7`（P8.3）→ 本轮 APK **2392**。设备 SM-W9025 / Fold6 / Android 15，
Flutter 3.47.8 / Dart 3.13.7。

**一句话**：把「方向」从窗口猜改成人怎么拿 —— 加速度计判定物理方向，决策器据此
**要求窗口跟过去**；半折叠横向时窗口变成 `822.9×707.0` 的横向画布，内部仍是上下分区
（上视频 / 下倒影+控件）；完全展开横扫时走独立的 `expandedLandscape`，**不画倒影**。

---

## B. 根因：为什么之前把横向半折叠做成了竖屏布局

1. **只有姿态，没有方向。** P8.2/P8.3 的决策器输入是 `posture + windowSize`，而
   `windowSize` 是**结果**（系统给什么就是什么），不是人怎么拿。系统旋转锁关着时窗口
   一直竖着，于是「半折叠」只能在竖屏画布里上下切一刀 —— 看起来就是竖屏手机界面。
2. **没有任何一处要求窗口旋转。** `player_view.dart` / `player_stage.dart` 在 P8.2 把
   `setPreferredOrientations` 改成空列表「交还系统」后，播放器就再也不管方向了；用户
   把系统自动旋转关掉时，它永远停在竖屏。
3. **概念混用。** 旧代码只有 `MediaQuery.orientation`（窗口宽高关系）和
   `FoldingFeature.orientation`（折叠线方向），没有「物理方向」这一维；三者被同一个
   `landscape` 布尔值代替。
4. 结论：不是某一行判据写错，而是**缺一维输入** —— 只要不加物理方向，任何 if/else
   都只能在同一张竖画布里打转。

## C. 方向识别方案（三层协同，互不顶替）

| 层 | 来源 | 用途 | 不可用时 |
|---|---|---|---|
| 物理姿态 | Jetpack `WindowInfoTracker` → `FoldingFeature.state/orientation/bounds` | 判断折没折、折线相对窗口的方向 | `posture=unknown` → 退到窗口几何（不猜折叠） |
| 物理方向 | **加速度计**（复用 `SensorBridge.kt` 的 `com.m3catvod/sensors`） | 人怎么拿：portrait / landscape / unknown | 记录 `fallbackReason=no-sensor`，方向改由窗口/系统旋转决定，且**不干预**系统方向 |
| 窗口方向 | `MediaQuery` / `Display rotation` | 布局落地的实际尺寸 | 永远可用（兜底） |

传感器处理（`lib/ui/player/player_attitude.dart`，纯函数 + 可单测）：

- `classifyAttitude({x,y,z,previous})`：`|z|` 占主导 → `unknown`（设备平放，**不猜**）；
  `|x|`、`|y|` 各自要压过对方一个 `enterDelta`（默认 2.0 m/s²）才反转 —— **迟滞**；
- `settleAttitude(samples, previous, stableSamples)`：取尾部窗口做**多数票**（N-1 票一致），
  单帧抖动被吃掉，转动过程中不会每帧重建播放器；
- `DeviceAttitudeTracker`：`start()` 才订阅、`dispose()` 必取消；`sensorAvailable` 供上层判降级。

优先级（写进 `PlayerLayoutDecision.resolvePosture` 的注释与日志）：

```
物理方向（可用时） > 系统窗口方向 > 不做决定（不干预方向）
折叠线方向只决定「怎么分区」（横向→上下 / 纵向→左右），不决定「画布多宽」
```

## D. 代码修改

| 文件 | 改动 |
|---|---|
| `lib/ui/player/player_attitude.dart`（新增） | `DeviceAttitude`、`classifyAttitude`、`settleAttitude`、`DeviceAttitudeTracker`（订阅既有传感器通道，迟滞 + 稳定窗口 + 可释放） |
| `lib/ui/player/player_layout_decision.dart` | 新增 `PlayerWindowOrientation`、`PlayerPostureInput`（physicalPosture / attitude / windowOrientation / displayRotationDegrees / insets / foldingState / foldingLineOrientation / isSeparating / hingeBounds / sensorAvailable）与 `resolvePosture()`；决策产物新增 `requestedOrientations` / `fallbackReason` / `confidence` / `attitude`；`resolve()`/`of()` 保留并委托（兼容旧调用面） |
| `lib/ui/player/widgets/player_stage.dart` | `initState` 启动 `DeviceAttitudeTracker` 并监听；`dispose` 释放；`_refStage` 把 `attitude` 喂给决策器，新增 `_applyOrientation()`（结论变了才调 `SystemChrome.setPreferredOrientations`，并落 `POSTURE …` 日志）；`_onAttitudeChanged()` 触发重建 |
| `lib/ui/player/player_view.dart` | 补 `player_attitude.dart` 的 import（`player_stage` 是 `part of`，import 只能写在这里） |
| `test/p8_4_posture_decision_test.dart`（新增） | 11 条：竖/横/平放判定、迟滞、稳定窗口；半折叠横向→`halfFoldHorizontal/splitBottom/mirror/横屏请求`、半折叠竖向→竖屏仍上下分区、纵向折叠线→左右分区**无倒影**、展开横向→独立横屏、展开纵向、合盖、无传感器降级、平放降级、折叠线未知按书本式推定、有几何置信度更高、Insets 扣减 |
| `test/player_layout_decision_test.dart` | 纵向铰链用例按 P8.3 规范改为「不做上下倒影」 |

关键规则（决策器源码注释同步）：

- 半折叠 + 横向使用 ⇒ `requestedOrientations=[landscapeLeft, landscapeRight]`，窗口转横后
  决策自动变成 `form=halfFoldHorizontal / controls=splitBottom / mq=822.9x707.0`；
- 完全展开 + 横扫 ⇒ `expandedLandscape`，`showMirror=false`，控件 `landscape`；
- 物理方向未知 ⇒ `requestedOrientations=[]`（**不抢用户的方向锁**），并在 `fallbackReason`
  写 `no-sensor` / `attitude-flat`；
- 折叠线纵向 ⇒ 左右分区、不画上下倒影（规范变更，已同步旧测试）。

## E. 产物

| 项 | 值 |
|---|---|
| APK | `build/app/outputs/flutter-apk/app-release.apk` |
| versionCode | 2392 |
| 大小 | 40,270,988 B |
| SHA-256 | `2D37367983EECD0E8A4FE301E592987B044865170A1C1AC66D779D444CE9775B` |
| 装机 | `adb install -r` → Success，`versionCode=2392` |

## F. 真机测试矩阵

| 场景 | 状态 | 证据 |
|---|---|---|
| 物理半折叠 + 横向使用（横向画布里的上下分区 + 倒影） | **PASS** | `p8_4_half_fold_landscape_mirror_2392.png`（2160×1856，上半视频、下半倒影）；日志 `form=halfFoldHorizontal controls=splitBottom mirror=true mq=822.9x707.0` |
| 完全展开 + 横屏（独立横屏布局，无倒影） | **PASS** | `p8_4_expanded_landscape_controls_2392.png`（`18:03 / -1:34:59`，控件横屏排布）；日志 `form=expandedLandscape controls=landscape mirror=false` |
| 完全展开 + 竖屏 | **NOT TESTED（本轮）** | 设备当前物理方向读出 `landscape` 且姿态已 `flat`，无法在不扳动机身的前提下转竖；P8.2 有 2388 竖屏证据 |
| 半折叠 + 竖向使用（竖画布上下分区） | **PASS（P8.3 2391）** | `docs/evidence/p8_3/p8_3_half_fold_controls_2391.png` |
| 半折叠 + 纵向折叠线（左右分区） | **NOT TESTED** | 本机铰链恒为 HORIZONTAL，硬件不产生纵向折叠线 |
| 外屏竖 / 外屏横 | **NOT TESTED** | 外屏 state OFF，`screencap -d 1` 失败 |
| 展开⇄半折叠切换不断播 | **PASS（日志级）** | 17:22:38 半折叠 → 17:22:43 摊平，同一 session 未重建（进度从 39:55 续到 18:03 是切换后继续播放） |
| 横竖连续切换 | **PARTIAL** | 本轮只有 竖→横 一次真实切换；反向需扳动机身 |
| 暂停/恢复、快进、拖动、切集、换源 | **NOT TESTED（本轮）** | 与 P8/P8.2 相同链路，未重复测；P8 已有暂停冻结 0.00/0.00 与拖动同步 37.42/16.34 |
| 退出释放 | **NOT TESTED** | P8.1 遗留 |

## G. 原始日志

`docs/evidence/p8_4/p8_4_posture_log_2392.txt`：

```
17:22:38 PLAYERWIN posture=halfOpen … form=halfFoldHorizontal axis=horizontal
         controls=splitBottom assumed=true
         reason=posture=halfOpen + hinge unknown -> assume horizontal (hingeAssumed)
         mirror=true mq=822.9x707.0
17:22:43 POSTURE form=expandedPortrait attitude=portrait orient=portraitUp
         confidence=0.60 reason=posture=flat + hold=portrait -> expanded
         fallback=no-hinge-geometry
17:22:46 POSTURE form=expandedLandscape attitude=landscape
         orient=landscapeLeft,landscapeRight confidence=0.60
         reason=posture=flat + hold=landscape -> expanded
17:22:46 PLAYERWIN posture=flat … form=expandedLandscape axis=horizontal
         controls=landscape mirror=false mq=822.9x707.0
```

`fallback=no-hinge-geometry` 是如实记录：三星只给折线方向、`bounds` 恒为 `(0,0,0,0)`。

## H. 测试与静态分析

| 项 | 结果 |
|---|---|
| `test/p8_4_posture_decision_test.dart` + `player_layout_decision_test.dart` + `player_form_and_time_test.dart` | **40 passed** |
| `flutter analyze lib --no-pub` | 0 error |
| 全量 `flutter test --concurrency=1` | **1889 passed / 9 skipped / 0 failed** |

## J. 尚未完成

1. **完全展开 + 竖屏**本轮没截到（机身物理方向读数为 landscape，不便扳动）；生产代码路径
   由单测与 P8.2 证据覆盖。
2. **纵向折叠线**（左右分区）无法在本机产生，只有单测覆盖。
3. **外屏**两态仍取不到（外屏 display OFF）。
4. 换源/切集/退出释放沿用 P8/P8.1 的未闭合项（P8.1 资源释放仍 NOT TESTED）。
