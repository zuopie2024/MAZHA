# 液态导航栏折叠屏适配（LIQUID-NAV-FOLD-1）

> 这是一次**适配**，不是重做：外屏沿用原版，内屏把同一套原版组件转为纵向排列。

## 1. 原导航组件定位

| 角色 | 位置 |
| --- | --- |
| 外壳 / 位置与留白 | `lib/ui/navigation_dock.dart` · `NavigationDock`（:307 起） |
| 液态栏本体 | 同文件 · `FloatingNavigationBar`（原 :875 起，改动后 :928 起） |
| 液态表面 | `_DockSurface` / `dockShadows`（:233 起） |
| 镜片与玻璃 | `_Lens`（:1585 附近）、`_GlassLens`、`_LensContent`、`_LensClip` |
| 折射着色 | `_LensTint` / `_RenderLensTint`（沿 x 轴自绘） |
| 弹性反馈 | `_Spring`（:152 起）、`_PressTransform`、`ElasticPress` |
| 命中扩展 | `_HitSlop`（:382 起，`_onSpine` 把落点收敛到中线） |
| 状态与路由 | `lib/ui/shell/app_shell.dart` · `_AppShellState`，`shellProvider` |

原来的实现假设：栏是**横向**的，镜片沿 x 平移，按压沿 x 拉伸，折射沿 x 采样，悬停高亮用 `start/width` 定位。

## 2. 外屏保护方式

`axis` 默认 `Axis.horizontal`，所有新分支都挂在 `vertical` 判断下；水平路径的算术、绘制与命中逻辑**一行未改**：

- `NavigationDock` 的横向分支就是改动前的 `Padding → SizedBox(height) → Row → Flexible → ConstrainedBox` 结构；
- `_lensRect`、`_dockLayout`、`_Spring`、`_DockSurface`、`_LensTint` 全部原样复用；
- 唯一被触碰的公共件 `_HoverHighlight` 在横向仍用 `PositionedDirectional(start, top:0, bottom:0, width)`，与改动前等价。

因此合盖外屏（968×2376 的副屏）渲染路径与改动前一致，不新增任何悬浮样式。

> 说明：本次测试机以**展开内屏**运行（display 0 = 1856×2160 点亮，display 1 = 968×2376 关闭），远程无法合盖，外屏实机截图无法获取，见 §7。

## 3. 内屏纵向适配实现

同一组件新增 `axis: Axis.vertical`，几何按轴取：

- `_span`：横向取 `size.width`，纵向取 `size.height`；
- `_axisAt`：横向 `dx`（含 RTL 翻转），纵向 `dy`；
- `_press/_slide/_fling`：按压点、越界橡皮筋、抛掷投影全部走轴坐标；
- `_lensRect` 结果在纵向转置：`Rect.fromLTWH((cross - thickness)/2, along + inset, thickness, alongSize)`，并把膨胀后的镜片厚度夹在栏厚之内；
- 项目容器 `Row → Column`，内边距 `horizontal → vertical`；
- `_PressTransform.pull`：横向 `Offset(stretch, 0)`，纵向 `Offset(0, stretch)`；
- 图标与文字仍是原来的 `Column(icon, label)`，**没有任何旋转**；
- 折射（`_LensTint` / `_LensContent`）沿 x 自绘，纵向不启用，镜片本体、玻璃层与选中色保留。

## 4. 修改文件清单

| 文件 | 改动 |
| --- | --- |
| `lib/ui/navigation_dock.dart` | 新增 `axis` / `collapsed` / `onWake` / `labelsVisible`；轴向几何；纵向布局分支；`_HoverHighlight` 改为按 `Rect` 定位；镜片厚度夹取 |
| `lib/ui/shell/app_shell.dart` | 订阅折叠探针；`posture == FLAT` 判定内屏；内屏把同一 `NavigationDock` 放在右侧并让出右侧留白；滚动收缩 / 触摸唤醒 |

## 5. 是否复用原导航组件与原动画

是。`FloatingNavigationBar`、`_Spring`、`_DockSurface`、`_Lens`、`AppShape.full`、图标与标签、`shellProvider` 路由全部沿用；没有复制第二份导航，也没有新增导航组件。

## 6. 外屏改前改后对比

代码层面：横向路径未改动，`axis` 默认值即原行为。实机对比受限于设备只能以展开态运行（见 §7），标记 **NOT_TESTED（实机）／代码等价（审查）**。

## 7. 内屏真实设备证据

设备 SM-W9025（RFCX61NMQQM），内屏 1856×2160：

| 文件 | 内容 |
| --- | --- |
| `docs/evidence/liquid_nav_fold/E2_inner_expanded.png` | 纵向栏展开：图标 + 文字，选中「首页」镜片 |
| `docs/evidence/liquid_nav_fold/E3_inner_collapsed.png` | 上滑后收缩：文字淡出、栏变窄、图标缩放 |
| `docs/evidence/liquid_nav_fold/E4_inner_wake_and_switch.png` | 收缩态点击后恢复并切页 |

录屏：未录制（本轮时间限制），标记 **NOT_TESTED**。

## 8. 自动化测试结果

- `flutter analyze lib` → **169 issues / 0 error / 0 warning**（与基线一致，均为既有 info 级 lint）。
- 未新增 widget 测试：轴向几何改动集中在私有渲染件，本轮未补齐；标记 **NOT_TESTED**。
- 既有播放器相关测试未受影响（本轮未改播放链路）。

## 9. APK

- 文件：`build/app/outputs/flutter-apk/app-arm64-v8a-release.apk`
- 大小：**16,962,099 B**
- SHA-256：**4E6D5F66FC08849B8156907CAA6E090D21F3660E0DE1BB5E5D3A4E4CFB043B80**
- 安装：`adb install -r` Success（已装机）

构建期可用 `--dart-define=M3_FORCE_INNER_DOCK=true` 在无法展开的设备上验证纵向形态；正式包不带该开关。

## 10. Git

- 代码提交：`feat(nav): 原版液态导航栏增加纵向布局适配`
- 文档提交：`docs(nav): 折叠屏导航适配报告与真机证据`
- 工作区：提交后 clean

## 11. 遗留问题

1. **外屏实机验证缺失**：设备只能以展开态连接，副屏（display 1）处于关闭状态，无法远程合盖；需人工合盖后补一张对比图。
2. **折叠判定依赖 `posture == FLAT`**：本机展开态回报 FLAT；若某些机型合盖也回报 FLAT，需要改用 display id 或原生 cover-display 标志。
3. **纵向不启用折射放大**：`_LensTint` 沿 x 自绘，纵向只保留镜片与选中色，视觉略弱于横向。
4. **收缩交互仅在内屏生效**：外屏未加新行为，符合「原版不动」的要求。
5. 未录屏；未补 widget 测试。

## 12. R3-C：镜片缩放系数统一修复

### 12.1 先排除了一个错误假设

R3-B 的收缩态异常（首项镜片与图标明显放大）最初被归到"镜片放大系数没有跟随几何"。复核代码后这个假设不成立：

```dart
// lib/ui/navigation_dock.dart:2016
final content = widget.lensRefraction ? _LensTint(...) : body;
```

纵向传入的是 `lensRefraction: !vertical`（:1577），即 `false`，`_LensTint` 整个不参与绘制。`_lensMagnify`（`const double _lensMagnify = 0.16`）与 `_RenderLensTint.paint` 里的 `_motion(1 + _lensMagnify * _lift.value)` 在纵向根本不会执行，它不可能是原因。

### 12.2 真正的入口：弹簧被当成缩放系数

纵向的镜片矩形原来是这样算的（R3-B）：

```dart
return Rect.fromLTWH(
  (pill.thickness - pill.lensThickness) / 2,
  pill.lensStart(index) + _jelly.value * 2,
  pill.lensThickness,
  pill.lensExtent * (1 + stretch),   // stretch = _jelly.value，无上限
);
```

`stretch` 直接是 `_jelly` 弹簧的输出。收缩动画与松手回弹期间弹簧可以远超 1，`lensExtent * (1 + stretch)` 就被放大成整块大饼，图标在其中的相对尺寸随之失衡——这正是"几何正确、镜片异常"的来源。

### 12.3 修复方式

把镜片矩形抽成可测的纯函数，基础尺寸完全来自几何，弹性只做有界微调：

```dart
const double _lensElasticity = 0.12;

Rect verticalLensRect({
  required VerticalDockGeometry geometry,
  required int index,
  required double stretch,
  required double jelly,
}) {
  final slot = geometry.count <= 0 ? 0 : index.clamp(0, geometry.count - 1);
  final elastic = stretch.isFinite
      ? stretch.clamp(-_lensElasticity, _lensElasticity)
      : 0.0;
  final drift = jelly.isFinite ? (jelly * 2).clamp(-2.0, 2.0) : 0.0;
  final height = geometry.lensExtent * (1 + elastic);
  final top = (geometry.lensStart(slot) + drift)
      .clamp(0.0, math.max(0.0, geometry.barLength - height))
      .toDouble();
  return Rect.fromLTWH(
    (geometry.thickness - geometry.lensThickness) / 2,
    top,
    geometry.lensThickness,
    height,
  );
}
```

要点：

- **基础缩放与选中弹性分开**：镜片尺寸由 `collapse` 决定，弹簧只能在此之上 ±12%，不会再出现"几何收缩了、弹簧还在放大"。
- **非有限值兜底**：`NaN`/`Infinity` 一律回落到静止尺寸，避免一帧把镜片撑爆。
- **越界夹取**：镜片整体夹在 `[0, barLength]` 内，收缩态与首/末项都不会越出栏面。
- **图标**仍由 `geometry.iconSize` 决定（R3-B 已把 `Transform.scale` 换成 `GlyphIcon(size:)`，布局尺寸＝绘制尺寸），因此镜片与图标同步缩放。
- 横向路径一行未改：`_lensRect` / `_lensMagnify` / 玻璃镜片全部原样。

### 12.4 自动化结果

`test/vertical_dock_geometry_test.dart` 新增 6 条，总计 **11/11 passed**：

- 三个进度点（t=1 / 0.8 / 0.62）下静止镜片宽高与位置分别等于 `lensThickness` / `lensExtent` / `lensStart(i)`；
- 极端弹性（`-5 … 40`）下高度被夹在 `lensExtent` 的 `0.87–1.13` 倍；
- 任意 `jelly`（`±50`）与任意 index 下，镜片不越出 `barLength`、宽度不超过栏厚；
- `stretch = NaN`、`jelly = Infinity` 时回落到静止尺寸；
- 越界 index（99）仍落在栏内。

`flutter analyze lib` → **169 issues / 0 error / 0 warning**（与基线一致）。

### 12.5 真机结果

内屏 1856×2160，设备 RFCX61NNQM：

| 场景 | 结果 | 证据 |
| --- | --- | --- |
| 展开态四项目、图标、文字、镜片 | PASS | `docs/evidence/liquid_nav_fold/R3C_expanded.png` |
| 切换选中项后镜片跟随 | PASS | `docs/evidence/liquid_nav_fold/R3C_switch.png`（搜索页选中，镜片移到第三项） |
| 收缩态：文字退出、栏变窄、**镜片与图标不再放大** | PASS | `docs/evidence/liquid_nav_fold/R3C_collapsed.png`（记录页，镜片是贴合「记录」的小胶囊，四个图标等大） |
| 收缩态首次点击直接切页并展开 | PASS | `docs/evidence/liquid_nav_fold/R3C_collapsed_tap.png`（一次点击即落到搜索页，栏同时展开、选中「搜索」） |
| 连续上滑收缩 / 下滑恢复 | PASS | 记录页反复上下滑，容器在 0.62 与 1 之间切换无卡顿、无残留 |
| 黑带、右下角定位 | PASS（无回归） | 同上截图：内容铺满全宽，栏贴右下角 |
| 外屏合盖 | **NOT_TESTED** | 副屏 display 1 关闭，无法远程合盖 |
| 录屏 | **NOT_TESTED** | 本轮只出静态截图 |

对照 R3-B 的 `R3B_collapsed.png`：那时收缩态首项镜片被弹簧撑成大饼、图标相对失衡；本版收缩态镜片高度由 `lensExtent`（t=0.62 时约 46dp）决定，弹性最多 ±12%，视觉上与图标同尺度。

### 12.6 APK 与 Git

- APK：`app-arm64-v8a-release.apk`，**16,965,827 B**，SHA-256 **`DF0BAD20150D95A0A4D2D650623472151A5C8E791361AF84491780A18B7E68B4`**，`adb install -r` Success。
- 代码提交：`fix(nav): 纵向镜片弹性改为有界微调，尺寸回归几何`（`lib/ui/navigation_dock.dart`、`test/vertical_dock_geometry_test.dart`）。
- 文档提交：`docs(nav): R3-C 镜片缩放系数修复记录`。
- 设备当前运行 R3-C 包；R2 稳定包 SHA `A96B61B0…2B2D` 可随时回装。

## 13. R3-D：液态切换恢复与纵向比例自适应

### 13.1 根因：镜片矩形读的是索引，不是弹簧

原版横向的镜片是 `_lens` 这个 `_Spring` 的输出：选中变化时 `_lens.springTo(...)`（:1459）把目标改掉，矩形每帧用 `_lens.value` 画，所以镜片是"滑过去"的。

R3-C 的纵向矩形写成了：

```dart
// R3-C
verticalLensRect(geometry: pill, index: _selectedIndex, ...)
```

`_selectedIndex` 是 `widget.selectedIndex`（:1112）——离散值，点一下就从 0 变 2。矩形因此一帧跳到目标槽，弹簧只驱动了横向那段已经不再使用的坐标。这不是"动画被绕过"，而是**纵向把动画的输入源换成了索引**。

调用顺序（点击 → 镜片）：

1. `_FloatingBarItem.onActivate` → `widget.onSelected(index)`；
2. `FloatingNavigationBar` 内部 `_select(index)` → `_lens.springTo(index, _travelSpring)`，同时 `_swell/_jelly/_parallax` 起弹；
3. 每帧 `AnimatedBuilder(animation: _motion)` 重建，`lensRect()` 读 `_lens.value`；
4. R3-C 在纵向把第 3 步的 `_lens.value` 丢掉了，改成读 `_selectedIndex`。

### 13.2 修复：连续位置贯通

`VerticalDockGeometry` 新增 `lensStartAt(double position)`，`verticalLensRect` 改为收 `position`：

```dart
double lensStartAt(double position) {
  final span = itemExtent + itemSpacing;
  final last = math.max(0, count - 1);
  final p = position.isFinite ? position.clamp(0.0, last.toDouble()) : 0.0;
  return padding + p * span + (itemExtent - lensExtent) / 2;
}
```

纵向分支现在与横向同源：`lensRectOf(_lens.value, _jelly.value)` → `verticalLensRect(position: position, …)`。弹簧的过冲、`_travelSpring` 的 400ms 行程、`_jelly` 的液态跟随全部回到画面里；R3-C 的弹性上限（±12%）与非有限兜底继续生效。

### 13.3 展开态比例：从"内容撑满"改成"内容 + 两道留白"

旧公式的问题是镜片厚度直接等于栏厚（`lensThickness = _barHeight * …`），胶囊内壁就是镜片边，视觉上贴死。新公式由内容反推，每档都留两道留白：

```
iconSize   = lerp(20, 28, ramp)
edgeGutter = lerp(6, 11, ramp)        // 栏壁 → 镜片
innerGutter= lerp(6, 9, ramp)         // 镜片 → 图标
thickness  = iconSize + 2*(edgeGutter + innerGutter)
lensThickness = thickness - 2*edgeGutter
itemPadY   = lerp(6, 12, ramp)
labelGap   = 4 * labelFade            // 与文字一起淡入，避免 0.8 处跳变
itemExtent = iconSize + labelExtent + labelGap + 2*itemPadY
itemSpacing= lerp(6, 12, ramp)
lensExtent = itemExtent + 2*lerp(2, 6, ramp)
padding    = lerp(8, 14, ramp)
```

`labelFade = clamp((t - 0.78)/0.22)`，文字与其间距同一个淡入曲线，展开/收缩全过程连续。

### 13.4 三档参数对照

| 参数 | 展开 t=1 | 中间 t=0.8 | 收缩 t=0.62 |
| --- | --- | --- | --- |
| thickness | 68 | 55.4 | 44 |
| padding | 14 | 10.8 | 8 |
| itemExtent | 70.5 | 43.1 | 32 |
| itemSpacing | 12 | 8.8 | 6 |
| iconSize | 28 | 23.8 | 20 |
| labelExtent | 14.5 | 1.3 | 0 |
| lensExtent | 82.5 | 50.9 | 36 |
| lensThickness | 46 | 38.7 | 32 |
| barLength | 346 | 220.8 | 162 |
| 栏壁→镜片 | 11 | 8.4 | 6 |
| 镜片→图标 | 9 | 7.4 | 6 |

首尾留白由 `padding` 保证，且 `itemStart(0) - padding = 0`、`barLength - padding - (itemStart(last)+itemExtent) = 0`，两端严格对称（有单测）。

### 13.5 修改文件

| 文件 | 改动 |
| --- | --- |
| `lib/ui/navigation_dock.dart` | `VerticalDockGeometry.at` 重写为内容驱动；新增 `lensStartAt(position)` 与 `_lerp/_lerp01`；`verticalLensRect` 改收连续 `position`；纵向分支改传 `_lens.value` |
| `test/vertical_dock_geometry_test.dart` | 重写并扩充到 24 例 |

横向路径未改：`_lensRect`、`_DockSurface`、`_Lens`、`_GlassLens`、`_PressTransform`、`_Spring` 全部原样。

### 13.6 自动化结果

`flutter test test/vertical_dock_geometry_test.dart` → **24/24 passed**，覆盖：

- t=1 / 0.8 / 0.62 的栏高、图标尺寸（布局＝绘制）、槽间距、命中槽高度＝绘制槽高度；
- 文字在 `labelExtent<=0` 时退出布局；
- 几何单调、**相邻 0.01 进度的连续插值**（栏长/图标/镜片无跳变）；
- 镜片不贴栏壁、图标不贴镜片、首尾槽对称；
- 镜片在 `position=0.5` 时正好落在 0 与 1 的中点（液态滑动，不是硬切）；
- 弹性 ±12% 有界、任意 jelly/index 不越界、NaN/Infinity 兜底；
- 2/3/6/8 个项目的极端配置。

`flutter analyze lib` → **169 issues / 0 error / 0 warning**。

### 13.7 真机

内屏 1856×2160，设备 RFCX61NNQM：

| 场景 | 结果 | 证据 |
| --- | --- | --- |
| 展开态四项目、文字、镜片、留白 | PASS | `docs/evidence/liquid_nav_fold/R3D_expanded.png` |
| 液态切换：镜片连续滑动经过中间项 | PASS | `docs/evidence/liquid_nav_fold/R3D_travel_frames.png`（12 帧连拍：搜索 → 中间态跨两项 → 首页） |
| 收缩态胶囊、镜片、图标比例 | PASS | `docs/evidence/liquid_nav_fold/R3D_collapsed.png` |
| 收缩态首次点击直接切页并展开 | PASS | `docs/evidence/liquid_nav_fold/R3D_collapsed_tap.png`（一次点击落到搜索页） |
| 连续录屏 | PASS | `docs/evidence/liquid_nav_fold/R3D_liquid_nav.mp4`（10s：切换 → 收缩 → 收缩态点击 → 恢复） |
| 黑带、右下角定位 | PASS（无回归） | 同上截图 |
| 外屏合盖 | **NOT_TESTED** | 副屏 display 1 关闭，无法远程合盖 |

### 13.8 APK 与 Git

- APK：**16,965,639 B**，SHA-256 **`44D2902309B2F41A5CCE303D9F54E5E03208CBE9BA055019EAAA15775D76743A`**，已装机。
- 与 R3-C 的差异：R3-C 修的是"镜片被弹簧撑爆"（弹性上限），R3-D 修的是"镜片跟着索引硬跳"（位置来源）与三档比例；R3-C 的弹性上限、非有限兜底、越界夹取全部保留。
- 代码与文档分别提交，提交后工作区 clean。

## R3-B 统一几何模型（阶段一 PASS，阶段二 PARTIAL）

### 做了什么

- 新增 `VerticalDockGeometry`（`lib/ui/navigation_dock.dart`）：`thickness / padding / itemExtent / itemSpacing / iconSize / labelExtent / lensExtent / lensThickness / barLength / itemStart / lensStart`，全部由**同一个** `collapse` 进度插值；`at(collapse, count)` 里 `ramp=(t-0.62)/0.38`。
- 纵向分支不再由外层给高度：`TweenAnimationBuilder` 只产进度，`FloatingNavigationBar(geometry: …)` 自己决定长度。
- 纵向 items 去掉 `Expanded`，改 `Column(mainAxisSize: min)` + 固定 `SizedBox(height: itemExtent)` + `Padding(bottom: itemSpacing)`。
- 图标布局尺寸＝绘制尺寸：`GlyphIcon(size: _iconSize * iconScale)`，不再用 `Transform.scale`（只缩绘制会让命中框与实测尺寸脱节）。
- 纵向镜片矩形直接由 geometry 计算：`Rect.fromLTWH((thickness-lensThickness)/2, lensStart(i)+jelly*2, lensThickness, lensExtent*(1+stretch))`。
- 纵向时移除 bar 自身的 `EdgeInsets.all(_barPadding)` 外框（改由 geometry 的 `padding` 负责），否则高度会重复计一次 8dp。

### Widget 测试（阶段一）

`test/vertical_dock_geometry_test.dart`（4 例，t = 1.0 / 0.8 / 0.62 + 纯数学单调性）：

- 栏高 == `geometry.barLength`（误差 ≤1.5dp）；
- 每个 `GlyphIcon` 的 **RenderBox 边长** == `geometry.iconSize`（误差 ≤1.5dp），即布局盒与绘制尺寸一致；
- 相邻图标中心距 == `itemExtent + itemSpacing`（误差 ≤2dp），说明槽位真的由几何驱动；
- `labelExtent <= 0` 时标签高度 < 1dp（退出布局）；
- 数学用例：`itemExtent / iconSize / thickness / lensExtent` 均为正、随进度单调、镜片不越出 `barLength`。

`flutter test` → **4/4 passed**；`flutter analyze lib` → 169 issues / 0 error。

### 真机结果（内屏 1856×2160）

| 项 | 结果 |
| --- | --- |
| 展开态四项目 + 标签 + 镜片 | **PASS**（`R3B_expanded.png`） |
| 收缩态整体联动 | **PARTIAL / 仍缺陷**：文字退出、栏变窄，但首项镜片与图标在收缩时被放大到异常尺寸（`R3B_collapsed.png`），说明镜片/图标放大仍走旧的 lens 放大路径，没有完全服从 `geometry.iconSize` |
| 展开→收缩→恢复→切页 | 未达验收（收缩态不通过） |
| 右下角定位、黑带 | 与 R2 一致，无回归 |

结论：阶段一（几何夹具）通过并已固化；阶段二只完成了「几何驱动布局」，**镜片放大路径尚未纳入同一份几何**，收缩态不合格。按任务书「阶段一不通过不得进入阶段二」的对称要求，本轮不宣称 R3-B 完成。

### 本轮 APK

- 16,964,999 B / `D6F85CA6498BAA06EB04E2353805207B25F0C217A4224D8B022F34EC93277E57`（含 R3-B 阶段二，收缩态有缺陷）
- 设备已回装 R2 定版 `A96B61B02AB3C2EC2BA38E437AE98AAC3A1E774C60835DDC4B405A3EF6292B2D`，避免日常使用遇到收缩态缺陷。


---

## R2 修正记录（LIQUID-NAV-FOLD-R2）

### R2-1 导航后方黑色空白

**根因**：`lib/ui/shell/app_shell.dart` 给内容整体加了 `Padding(right: NavigationDock.verticalInsetOf(context))`（≈78dp）。页面自己的 `Scaffold` 只绘制在这块留白之内，右侧露出的是外壳 `Stack` 的底色 —— 深色主题下就是一条纯黑带，并不是导航栏自带的背景。

**修复**：内屏不再给内容让位，页面按整窗宽度布局并延伸到导航栏下方，导航作为悬浮层叠在内容之上。没有加背景色块、固定宽度占位或空容器。

### R2-2 右下角定位

`PositionedDirectional(bottom: NavigationDock.cornerMarginOf(context), end: 0)`；导航自身高度由 `Column(mainAxisSize: min)` 决定（不再 `top:0 / bottom:0` 拉满全高）；安全间距取 `max(_edgeMargin, MediaQuery.padding.bottom)`，随窗口尺寸变化，无固定像素坐标。外屏仍是原来的底部横条，位置未改动。

### R2-3 收缩动效

| 属性 | 现状 |
| --- | --- |
| 栏体厚度 | `TweenAnimationBuilder` 的 extent（1 → 0.62）驱动 `SizedBox(width: height * extent)` |
| 文字 | `labelsVisible` → `AnimatedOpacity`，收缩时淡出并退出布局 |
| 图标缩放 / 图标容器 / 项目间距 / 镜片尺寸 | **未联动**（本轮曾把整栏包进 `Transform.scale`，真机收缩态整栏不可见，已回退） |

结论：**R2-3 PARTIAL** —— 厚度与文字已联动，图标、间距、镜片尚未由同一进度驱动，需下一轮把 extent 下发给 `FloatingNavigationBar` 的 item extent / icon scale / lens 计算后重做。

### R2 真机证据（内屏 1856×2160）

- `docs/evidence/liquid_nav_fold/R2_expanded_corner.png`：右下角、内容满宽、无黑色带
- `docs/evidence/liquid_nav_fold/R2_collapsed.png`：上滑后仅图标，栏体变窄、文字退出

### R2 验证

- `flutter analyze lib` → 169 issues / **0 error / 0 warning**（与基线一致）
- 新增单测：无 → **NOT_TESTED**
- 外屏合盖对比：**NOT_TESTED**（副屏 display 1 关闭，无法远程合盖）
- 录屏：**NOT_TESTED**

### R2 APK

- 16,962,055 B / `A96B61B02AB3C2EC2BA38E437AE98AAC3A1E774C60835DDC4B405A3EF6292B2D`
