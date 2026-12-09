# P4-2 Expressive Sheet：统一弹簧、拖动状态机与触觉

> 本文件记录 P4-2 的实测基线、调用点矩阵、状态机约定、P3 接入与验证证据。
> 所有数字都在 `HEAD f450df3` 上现场采集。

## 1. 基线与保护

| 项 | 实测 |
|---|---|
| HEAD（开工） | `f450df35d0c5fa4368975f039b78d315b11579ea`（P4-1） |
| origin/main | `a0ff32fb729a287d9cf8d22879dd058fb44c99fd` |
| ahead / behind | 10 / 0 |
| 工作区 | P9 遗留 23 行 status → 27 个文件 |
| P9 哈希 | 27 条 SHA-256 与 P4-1 快照逐条一致（提交后复核） |

## 2. 调用点矩阵

实测 `showExpressiveSheet` 命中 **12 处 = 10 处生产调用 + 1 处开发预览 + 1 处内部转调**；
任务书里的「14 个调用点」按语法匹配口径把 2 处定义（`expressive_sheet.dart:17`、
`expressive_sheets.dart:23`）也计入。生产调用点如下：

| # | 文件:行 | 内容形态 | 可拖动 | 内部滚动 | 键盘/表单 | 底色 | 关闭方式 |
|---|---|---|---|---|---|---|---|
| 1 | `lib/ui/detail/detail_episode_media.dart:260` | 播出日历 | 抓手 | 否 | 否 | 动态色 `surfaceElevated` | 抓手 / 遮罩 / 返回 |
| 2 | `lib/ui/detail/detail_episode_media.dart:584` | 集数选择 | 抓手 | 否 | 否 | 动态色 | 抓手 / 遮罩 / 返回 |
| 3 | `lib/ui/detail/detail_trailer_card.dart:94` | 预告片卡片 | 抓手 | 否 | 否 | 主题 | 抓手 / 遮罩 / 返回 |
| 4 | `lib/ui/detail/episode_selection.dart:420` | 内嵌 `DraggableScrollableSheet`（0.72/0.4/0.95） | 抓手 + 内层 DSH | 是 | 否 | 主题 | 抓手 / 遮罩 / 返回 / 内层下拖 |
| 5 | `lib/ui/detail/unified_detail_view.dart:1329`（grep 行 1465） | `ListView` + `DetailDynamicColors` | 抓手 | 是 | 否 | 主题 | 抓手 / 遮罩 / 返回 |
| 6 | `lib/ui/discover/discover_modules.dart:204` | 模块排序面板 | 抓手 | 内部滚动容器 | 否 | 主题 | 抓手 / 遮罩 / 返回 |
| 7 | `lib/ui/discover/discover_view.dart:146` | `TmdbSection` | 抓手 | 是（内部） | 否 | 主题 | 抓手 / 遮罩 / 返回 |
| 8 | `lib/ui/mine/mine_view.dart:58` | 语言列表 | 抓手 | 否 | 否 | 主题 | 抓手 / 遮罩 / 返回 |
| 9 | `lib/ui/player/panels/player_episodes_sheet.dart:21` | 播放器选集 | 抓手 | 是（内部） | 否 | 主题 | 抓手 / 遮罩 / 返回 |
| 10 | `lib/ui/shell/source_sheet.dart:21` | 站点列表 | 抓手 | 是（内部） | 否 | 主题 | 抓手 / 遮罩 / 返回 |

开发预览：`lib/dev/expressive_preview/expressive_preview_main.dart:212`（不参与发布）。

没有调用点传 `dismissible: false`，也没有任何弹层包含键盘/表单——因此「键盘弹层」只能
由 Widget 测试的 `viewInsets` 用例覆盖，真机没有这样的界面（见 §8）。

## 3. 状态机与所有权

`MazhaSheetPhase`（`lib/ui/expressive/expressive_sheet.dart`）是**唯一状态字段**：

```
closed ──push──▶ opening ──完成──▶ expanded
                     │                 │
                     └─按下抓手─▶ dragging ──松手过半/快甩──▶ closing ──▶ closed
                                      └──松手回弹──▶ settling ──▶ expanded
```

| 问题 | 约定 |
|---|---|
| 谁拥有拖动状态 | `MazhaSheetRoute`；`MazhaSheetDragHandle` 只把像素位移交给 scope，自己不存状态 |
| 谁负责展开/关闭 | route：`startDrag/dragByFraction/endDrag` + `navigator.pop()`；外部 pop 走 `didPop` → `closing` |
| 内部滚动与拖动 | 拖动只从抓手开始；内容区手势归内层 `Scrollable`，容器不再包一层整页 `GestureDetector` |
| 快速连续操作 | `_popped` 后所有拖动/阶段推导短路；连开合 5 次后必回 `closed`（有用例） |
| 动画中断 | 手指按下时 `controller.value=` 会停掉当前 simulation，进度交给手指；松手重新 `animateWith` |
| 销毁清理 | `dispose` 移除 tick/status 监听并 `phase.dispose()`；关闭动画归零由 `AnimationStatus.dismissed` 落 `closed` |

## 4. 改动文件

| 文件 | 改动 |
|---|---|
| `lib/ui/expressive/expressive_sheet.dart` | 重写（约 560 行）：`MazhaSheetPhase`、`MazhaSheetScope`、`showMazhaSheet`、`MazhaSheetRoute`、`MazhaSheetDragHandle`、`MazhaSheetSurface` |
| `lib/ui/expressive/expressive_sheets.dart` | 只保留一条路径；删除 `showModalBottomSheet` 分支与 `_ExpressiveSheetFrame`（第二条抓手） |
| `pubspec.yaml` / `pubspec.lock` | 移除 `expressive_sheet`（vendored route 自带一套 `MaterialSpringMotion`，属第二套弹簧来源） |
| `test/p4_2_sheet_state_test.dart` | 新增 27 条 |
| `test/support/design_guard.dart` | `_sheetAllow` 从 4 条收口到 3 条（Adapter 已不再调 Material 弹层） |
| `test/p9_legacy_scan_test.dart` / `test/p9_bunpod_convergence_test.dart` / `test/p9_expressive_adapter_test.dart` | 跟随迁移更新：白名单集合、vendored import 断言、route 名称 |

## 5. P3 API 接入

| 需求 | 实现 |
|---|---|
| 弹簧唯一来源 | `ExpressiveSpringProfile.immersive`（0.9/700）用于入场与回弹；`ExpressiveSpringProfile.reduced(immersive)` 用于 Reduced Motion |
| 触觉 | `ExpressiveHaptics.play(snap)` 在松手吸附时一次；`play(expand)` 在首次展开完成时一次 |
| 不重复触发 | `_enterPhase(next,{haptic})` 先比阶段、再写、再发；同一转换只发一次 |
| Reduced Motion | 路由 `transitionDuration 160ms / reverse 140ms`，临界阻尼零过冲；拖动松手直接 `value = 1`，不出现 `settling` |
| 高度来源 | `MediaQuery.sizeOf(context).height * maxHeightFactor`，不按机型/分辨率分支 |
| 形状与外观 | `RoundedSuperellipseBorder` + `ExpressiveTokens.cornerSheet` / `sheetMaxWidth` |

## 6. 测试

`test/p4_2_sheet_state_test.dart` **27 passed**，覆盖：

- 状态机：打开/关闭、拖动过半关闭、小幅拖动回弹、连开合 5 次、拖动中外部关闭、入场中途拖动、重复关闭、多指；
- 所有权：内部列表滚动时弹层不动、抓手拖动有效、`dismissible:false` 不接管；
- 触觉：展开一次 `expand`、松手一次 `snap`、拖动不松手无触觉、销毁后无触觉；
- Reduced Motion：零过冲、拖动直落、关闭不超调、系统 `disableAnimations` 走 reduced 路由；
- Insets：`viewInsets` 变化后内容让位且阶段不变；
- 入口：`showExpressiveSheet` 保留动态底色、只有一个抓手、抓手命中区 ≥48；
- 守卫：lib 内仅 3 处历史 `showModalBottomSheet`、不再 import vendored 包、route 只用 `ExpressiveSpringProfile`。

反向验证 4 条：重复触觉会被断言发现、注释/字符串不误判、真实调用被抓、白名单只放行登记文件。

全量：见 §7。

## 7. 全量测试与静态分析

| 项目 | 结果 |
|---|---|
| `flutter test --concurrency=1` | **2253 passed / 9 skipped / 0 failed**（exit 0；P4-1 基线 2226，+27 = 本阶段新增文件） |
| `test/p4_2_sheet_state_test.dart` | 27 passed |
| `flutter analyze lib test --no-pub` | **0 error / 133 warning / 383 info**（516 issues，与 P4-1 基线逐项持平） |
| `flutter analyze lib --no-pub` | 373 issues / 0 error |
| 删测试 / 跳过 / 降断言 | 无；两处既有用例按新架构重写（`p9_expressive_adapter_test.dart` 名称、`p9_bunpod_convergence_test.dart` 的 vendored import 断言），断言强度不变 |

## 8. 真机

- 设备：`SM-W9025` / Galaxy Z Fold6 / Android 15 / 内屏 1856×2160 px（约 707×823 dp，420 dpi）/ 120 Hz；`RFCX61NMQQM`。
- APK `versionCode=2430`，`40,461,264 B`，SHA-256 `DCF230279D757ED12F75C5D2A61263116C5BD84CCAA54CF2C1EB807ADAB60E17`。
- 取证路径：`adb shell input tap/swipe` 驱动 + `adb shell screencap -p` + `adb pull`（PowerShell `>` 重定向会把 PNG 写坏；`screencap -d` 报 `Status: -2`，必须不带 `-d`）。

| 证据 | 文件 | 说明 |
|---|---|---|
| 语言弹层打开 | `docs/evidence/p4/p4_2_sheet_2430_language.png` | `lib/ui/mine/mine_view.dart:58`；7 种语言全部可见，无裁切 |
| 小拖回弹 | `docs/evidence/p4/p4_2_drag_snapback.png` | 抓手向下拖 120 px 松手，回弹到原位且几何一致 |
| 拖过 50% 关闭 | `docs/evidence/p4/p4_2_after_drag_close.png` | 拖 950 px 松手关闭，回到「我的」 |
| 返回键关闭 | `docs/evidence/p4/p4_2_back_close.png` | `keyevent 4` 直接关闭，无残留遮罩 |
| 换源弹层（含滚动列表） | `docs/evidence/p4/p4_2_source_sheet_2430.png` | `lib/ui/shell/source_sheet.dart:21`；51 个站点 |
| 内部列表滚动 | `docs/evidence/p4/p4_2_source_sheet_scrolled.png` / `..._scrollback.png` | 列表上下滚动，弹层位置不动、未被抢走手势 |
| 滚动列表上拖抓手关闭 | `docs/evidence/p4/p4_2_source_sheet_drag_closed.png` | 列表 sheet 同样可拖关，不误触发 |
| Reduced Motion | `docs/evidence/p4/p4_2_reduced_motion_200ms.png` | `animator_duration_scale=0` 后重启，点开 200 ms 内已稳态、几何一致（逐帧无过冲由 widget 测试覆盖） |

**FrameTiming**（`SurfaceFlinger --latency`，layer `SurfaceView[com.m3catvod/com.m3catvod.MainActivity]@0(BLAST)#51395`，4 次连开合）：

- 采样 127 帧，帧间隔 `max = p50 = p90 = 8.33 ms`（120 Hz 满帧）；
- 超过 16.7 ms 的帧 **0 / 126**，无掉帧；
- `dumpsys gfxinfo com.m3catvod` 的 janky 统计对 Flutter SurfaceView 不计帧（`Total frames rendered: 0`），改用上面的 latency 口径。

## 10. NOT TESTED

- **外屏**（968×2376）与**半折叠**姿态：adb 无法程序化改变折叠姿态，未取证。
- **含键盘的弹层**：现有 11 个调用点没有任何一个包含输入框/表单，`viewInsets` 让位只有 widget 测试覆盖（`p4_2_sheet_state_test.dart` 的 insets 用例），真机无对象可测。
- **真机触觉逐次取证**：`dumpsys vibrator_manager` 可记录，但本阶段未逐交互采集（P3-4 已证桥可用）。
- **Reduce Motion 逐帧过冲**：真机只证明「200 ms 内稳态 + 几何一致」，逐帧可见性由 widget 测试断言（`overshoot == 0`）。

## 9. 白名单收口

- `_sheetAllow`：4 → 3，删掉 `lib/ui/expressive/expressive_sheets.dart`（它已不再调用 Material 弹层）。
- `p9_bunpod_convergence` 的 vendored import 表：删掉 `expressive_sheet`，改为断言「弹层不 import 该包、且引用 `expressive_spring_profile`」。
- `p9_legacy_scan` 的 `showModalBottomSheet` 集合：4 → 3。

## 10. NOT TESTED

（提交前按实际填写。）
