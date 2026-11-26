# MAZHA Adaptive Foundation（P0）— 实现与验证报告

基线：`0c180e5`（设计规范与审计已验收）
本轮范围：P0 自适应底座（P0-A 布局决策 / P0-B 折叠环境 / P0-C 任意尺寸模拟视口 / P0-D 测试）
**未做**：任何业务页面迁移（`lib/ui/**` 业务文件 0 改动），未进 P1。

---

## 1. 交付物

| 类别 | 文件 | 说明 |
| --- | --- | --- |
| P0-A | `lib/adaptive/layout_decision.dart` | `decideLayout()`、`LayoutRequirement`、`LayoutDecision`、`DensityTier` |
| P0-B | `lib/adaptive/fold_environment.dart` | `FoldPosture` / `HingeAxis` / `FoldSource` / `FoldEnvironment`（两条解析路径 + `resolve()`） |
| P0-B | `lib/adaptive/fold_environment_scope.dart` | `FoldEnvironmentScope`（InheritedWidget）+ `FoldEnvironmentBuilder` |
| P0-C | `lib/dev/viewport_lab/viewport_preset.dart` | 任意尺寸预设（Fold6 四组样本 + 手机/平板/分屏/极窄 + `custom()`） |
| P0-C | `lib/dev/viewport_lab/simulated_viewport_host.dart` | `SimulatedViewportHost`（`preset == null` 直通；SIMULATED 边框与标签；`viewportLabAllowed()` 门禁） |
| P0-C | `lib/dev/viewport_lab/viewport_lab_page.dart` | 实验页：切换预设/页面需求，实时显示 `LayoutDecision` 与分栏预览 |
| P0-C | `lib/dev/viewport_lab/viewport_lab_main.dart` | 开发入口（`-t lib/dev/viewport_lab/viewport_lab_main.dart`） |
| 测试 | `test/adaptive_layout_decision_test.dart` | 22 条 |
| 测试 | `test/adaptive_fold_environment_test.dart` | 11 条 |
| 测试 | `test/adaptive_viewport_lab_test.dart` | 6 条 |
| 测试 | `test/adaptive_state_retention_test.dart` | 4 条 |

原生桥接**无需新增**：`android/app/src/main/kotlin/com/m3catvod/FoldProbeBridge.kt` 已存在并挂在 `MainActivity.kt:49`
（`m3catvod/fold_probe` / `m3catvod/fold_probe_events`，已返回 `posture` 与 `FoldingFeature` 数组），
本轮只是把它的契约接进 `lib/adaptive`，不改 Kotlin。

---

## 2. P0-A：布局决策引擎

```dart
LayoutDecision decideLayout({
  required Size windowSize,
  required LayoutRequirement requirement,
  EdgeInsets insets = EdgeInsets.zero,
  FoldEnvironment fold = FoldEnvironment.unavailable,
  double shortHeightThreshold = 480,
});
```

输出：`paneCount` / `densityTier` / `gutter` / `hingeAvoidance` / `hingeRegion` / `hingeAxis` /
`shortHeight` / `windowSize` / `insets` / `contentSize` / `paneWidth` / `requirement` / `fold` / `reasons`。

关键规则：

1. 只有 `windowSize`、`insets`、`requirement`、`fold` 四个输入，**函数体内没有任何设备标识**（无 model / displayId / refreshRate）。
2. 栏数用累加式，不套全局断点：第 n 栏成立的条件是 `n × minPane + (n−1) × gutter ≤ 可用宽度`；`maxPanes` 由页面声明。
3. 有竖向可分离铰链时：`gutter` 取铰链厚度（dp），并把「可用宽度」改为「铰链左侧宽度 × 2 + 铰链厚度」，避免栏跨越不可用区域。
4. 横向铰链（桌面式）不拆栏，但标记 `hingeAvoidance` 并在 `reasons` 记录保留区，供页面把次要内容下移。
5. `contentSize` 先扣 Insets；Insets 大于窗口时按比例压回，**不产生负值**。
5.1 横向铰链（桌面式）当前**不改变 paneCount**（栏数仍由宽度决定），只标记避让与保留区——理由：桌面式的主要矛盾是「下半屏不可用」，把内容压到上半区由页面决定，强行改成单栏会把宽屏能力误降级；该取舍已写入 §8。
6. `densityTier` 只描述内容宽度：`compact <600`、`standard 600–899`、`comfortable 900–1239`、`spacious ≥1240`；`shortHeight` 强制 `compact`。
7. `reasons` 是诊断字符串（进实验页与日志），**不参与布局**，也不会回流到任何决策。

页面声明方式（示例，未接入业务页面）：

```dart
final LayoutDecision d = decideLayout(
  windowSize: MediaQuery.sizeOf(context),
  insets: MediaQuery.paddingOf(context),
  requirement: LayoutRequirement.listDetail, // 或 single / threePane / immersive
  fold: FoldEnvironmentScope.of(context),
);
```

---

## 3. P0-B：折叠状态与铰链

- `FoldPosture { unknown, flat, halfOpened, folded }`——`unknown` 是**一等状态**：读不到就是读不到，不补 `flat`。
- 两条解析路径：
  - `FoldEnvironment.fromPlatformSnapshot(Map)`：读 `FoldProbeBridge` 契约（`density` + `posture` + `features[]`），px ÷ density → dp；
  - `FoldEnvironment.fromDisplayFeatures(List<DisplayFeature>)`：读 `MediaQuery.displayFeatures`（退化 bounds 不产生轴向，避免把展平态当铰链）。
- `FoldEnvironment.resolve({platformSnapshot, displayFeatures})`：桥可用优先，其次 MediaQuery，都没有 → `FoldEnvironment.unavailable`。
- 状态变化保存：`FoldEnvironmentScope` 只在 `posture / available / hinge / hingeAxis / separating / occluded / source` 变化时通知；
  模拟宿主只覆盖 `size / padding / viewPadding / viewInsets / displayFeatures`，不重建子树（见 §5 测试）。
- 信息不可用时布局照常：`decideLayout` 对 `unavailable` 走入窗口分支（测试 `折叠信息不可用时仍按窗口给出结论`）。

---

## 4. P0-C：任意尺寸模拟视口

```dart
SimulatedViewportHost(
  preset: ViewportPreset.custom(widthDp: 613, heightDp: 447, insets: ..., posture: ..., hinge: ..., hingeAxis: ...),
  child: page,
)
```

- `preset == null` → **原样返回 child**，不插 MediaQuery、不加包装（测试断言 padding/size 原封不动、无 SIMULATED 标记）。
- 有 preset → `MediaQuery.copyWith(size/padding/viewPadding/viewInsets/displayFeatures)` + `SizedBox` 精确约束 + 1px 边框 + `SIMULATED · <label> · W×Hdp` 标签。
- 只改 Flutter 侧的 `MediaQuery`，**不触碰系统分辨率 / DPI / displayId / 刷新率**（无 `wm size`、无 `settings put`）。
- 门禁：`viewportLabAllowed({releaseMode}) = !releaseMode`；Release 构建里实验页顶部显示「Release 构建：模拟入口不可用」，预设被忽略。
- 退出即恢复：宿主是无状态 widget，移除后子树的 `MediaQuery` 回到真实值；实验页的「模拟」开关关掉即走真实路径。
- 预设清单：Fold6 内屏 707.0×822.9、外屏 368.8×905.1、半展开（书）353.5+24+353.5、桌面式横折痕、普通手机 411×891 / 891×411、平板 800×1280 / 1280×800、分屏 512×768、极窄 320×360。

---

## 5. P0-D：测试报告

命令：`flutter test test/adaptive_layout_decision_test.dart test/adaptive_fold_environment_test.dart test/adaptive_viewport_lab_test.dart test/adaptive_state_retention_test.dart`
结果：**43 passed / 0 failed**。

| 套件 | 数量 | 覆盖点 |
| --- | --- | --- |
| `adaptive_layout_decision_test.dart` | 22 | 小/中/大/超宽/短高度窗口；连续改宽度（280→1400 每 20dp）；连续改高度（300→700 每 10dp）；Insets 变化与 Insets 超窗；同尺寸同结论；折叠不可用仍给结论；单栏页面不被拆；沉浸页不占 gutter；竖向铰链 gutter=厚度；横向铰链保留区；展平不避让；单栏不改 gutter |
| `adaptive_fold_environment_test.dart` | 11 | 无 features→unknown；flat（退化 bounds）；FOLDED；halfOpened；桥 UNKNOWN→available=false；竖向铰链 px→dp 与轴向；横向铰链厚度取高；铰链尺寸变化；无铰链但姿态可用；posture 三态可区分；`resolve()` 桥优先 / 回退 MediaQuery / 都没有；遮挡型折痕 |
| `adaptive_viewport_lab_test.dart` | 6 | Release 门禁；`preset == null` 直通不改 MediaQuery；任意尺寸覆盖 + SIMULATED 标记；自定义 hinge 生成 `DisplayFeature` 并可被折叠环境解析；模拟→退出后真实尺寸不变；预设/自定义参数完整 |
| `adaptive_state_retention_test.dart` | 4 | 窗口尺寸变化 State 同一实例 + 计数保留；折叠↔展开滚动位置保留；播放会话值不被布局变化改写；连续 20 次尺寸变化 State 始终同一实例 |

全量回归（同机、同 Flutter 版本、同一套件）：

| 运行 | 结果 | 说明 |
| --- | --- | --- |
| 基线 `0c180e5`（`git stash -u` 后跑） | **961 passed / 17 failed** | 17 条既存失败（`app_smoke_test`、`l10n_coverage_test`、`l10n_keys_test`、`player_tracks_test` 等，与 P0 无关） |
| 本轮（含 43 条 P0 新增） | **1004 passed / 17 failed** | 新增 43 条全过；失败集合与基线**逐条一致**，无新增失败 |

`flutter analyze lib --no-pub` = **264 issues（error 0 / warning 47 / info 217）**，与基线 `0c180e5` 完全相同（无新增）。

---

## 6. 保护范围

`git diff --stat 0c180e5 -- lib/ui/player lib/ui/navigation_dock.dart lib/ui/discover lib/ui/detail lib/ui/mine` → **空**。

本轮只新增：`lib/adaptive/**`（3 文件）、`lib/dev/viewport_lab/**`（4 文件）、`test/adaptive_*_test.dart`（4 文件）。
业务页面（播放器 / 导航 / 发现 / 详情 / 订阅 / 我的 / 网盘账号 / 数据同步）**一行未改**。

---

## 7. 真机与构建

设备：SM-W9025（Galaxy Z Fold6 国行），Android 15，420dpi。
内屏 707.0×822.9dp / 外屏 368.8×905.1dp（详见 `docs/design-system/MAZHA_DEVICE_REFERENCE.md`）。

构建与截图证据见本文件同目录的提交记录与 `docs/evidence/adaptive_p0/`：

- `p0_lab_fold6_inner.png`：内屏预设（707.0×822.9）下的 `decideLayout` 结论与双栏预览；
- `p0_lab_fold6_outer.png`：外屏预设（368.8×905.1）单栏 + shortHeight；
- `p0_lab_half_opened.png`：半展开（竖铰链 24dp）双栏 + 铰链避让；
- `p0_lab_tabletop.png`：桌面式（横铰链）保留区；
- `p0_lab_tablet_3pane.png`：平板 1280×800 → 三栏；
- `p0_lab_real_path.png`：关掉模拟后回到真实窗口（707.0×822.9）；
- `p0_prod_release_boot.png`：生产 Release（versionCode 2112）启动后的首页，正常工作、无任何模拟入口。

构建产物：

| 用途 | versionCode | 大小 | SHA256 | 装机时间 |
| --- | --- | --- | --- | --- |
| Viewport Lab（profile，含模拟入口） | **2111** | `33,617,255 B` | `3AAEDB1B164FB91E7CB5DD3377B2D4FDF876E9BBFF7040E0F036BC75AE41292B` | `2026-11-26 17:54:32` |
| 生产 App（release） | **2112** | `18,843,648 B` | `9EE0B5661C50608702028EEAE3E7F676954892547EFEAA1AA7CB567EFE6DEB76` | `2026-11-26 17:59:28` |

过程包（已被 2111 取代）：**2107** `33,615,755 B` / `B7527C56…`（首版，标签压住内容）、**2109** `33,616,651 B` / `484988FB…`（标签移出舞台但引入溢出）、**2110** `33,616,279 B` / `F6D6E132…`。

`lib/**` 中只有三个文件提及模拟视口，全部在 `lib/dev/viewport_lab/` 内；`lib/main.dart` 与任何 `lib/ui/**` 页面均无引用 → 生产包不含可操作入口。

---

## 8. 未验证 / 限制（NOT TESTED）

| 项 | 状态 | 说明 |
| --- | --- | --- |
| 真机半展开物理姿态 | NOT TESTED | 需要把设备停在 90°～120°；本轮只验证了「半展开数据 → 布局避让」的模型与实验页渲染（截图均标注 SIMULATED） |
| Lab 在 Release 构建下的门禁截图 | NOT TESTED | 只有代码与单测（`viewportLabAllowed(releaseMode: true) == false`）；未单独构建 Release 版实验页截图 |
| 真机分屏 / 自由窗口 | NOT TESTED | 需要系统多窗口操作；模拟视口已覆盖 512×768 |
| 平板 / 桌面大屏实机 | NOT TESTED | 无设备 |
| `FoldProbeBridge` 事件流驱动 `FoldEnvironmentScope` | NOT TESTED（代码未接） | 当前 `FoldEnvironmentBuilder` 只读 `MediaQuery`；桥的数据路径已实现并有单测，但尚未在 App 根部接入事件流（属 P1 接线） |
| 业务页面接入 `decideLayout` | 未开始 | 本轮明确不做页面迁移 |
| 刷新率相关动效 | NOT TESTED | 与布局无关；P0 不涉及动效 |

---

## 9. 下一步（不在本轮范围）

1. P1：把 `decideLayout` 接到 Shell 与页面（先只读接入 + 诊断日志，不改视觉）。
2. `FoldProbeBridge` 事件流接到根部 `FoldEnvironmentScope`，让真实折叠变化驱动重建。
3. 把 `LayoutDecision.reasons` 接进开发者诊断页，便于线上排查「为什么是两栏」。
4. 待业务页面接入稳定后，再统一用 `view_lab` 预设做跨尺寸回归截图。
