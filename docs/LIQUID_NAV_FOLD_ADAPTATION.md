# 液态导航栏折叠屏纵向适配（FOLD-NAV 1.0）

合盖保留原版横向液态导航；展开内屏时，同一套组件转为纵向，外层胶囊稳定、内层液态镜片居中并包裹图标。

## 1. 原版组件与复用

| 角色 | 位置 |
| --- | --- |
| 外壳与定位 | `lib/ui/navigation_dock.dart` · `NavigationDock`（:307 起） |
| 液态栏本体 | 同文件 · `FloatingNavigationBar` |
| 液态表面 | `_DockSurface` / `dockShadows` |
| 镜片与玻璃 | `_Lens`、`_GlassLens`、`_LensClip`、`_LensContent` |
| 折射着色 | `_LensTint` / `_RenderLensTint`（沿 x 自绘，纵向不启用） |
| 弹性反馈 | `_Spring`、`_PressTransform`、`ElasticPress` |
| 命中扩展 | `_HitSlop`（`_onSpine` 把落点收敛到中轴） |

纵向复用同一组组件，没有第二套 Dock，没有复制导航实现；`axis` 默认 `Axis.horizontal`，横向路径的算术、绘制与命中逻辑一行未改。

## 2. 内屏判定

`lib/ui/shell/app_shell.dart` 订阅 `EventChannel('m3catvod/fold_probe_events')` 并读取 `MethodChannel('m3catvod/fold_probe').invokeMapMethod('snapshot')`：

```dart
final flat = posture == 'FLAT';
final forced = const bool.fromEnvironment('M3_FORCE_INNER_DOCK');
final inner = forced || flat;
```

只用 `posture`，不用像素宽度、不用 `foldCount`（本机两屏都报过折叠特征，按宽度判会把外屏误判成内屏）。`--dart-define=M3_FORCE_INNER_DOCK=true` 仅供无法展开的设备验证，正式包关闭。

## 3. 几何模型

`VerticalDockGeometry.at(double collapse, int count)` 单一进度驱动全部尺寸：

| 量 | 公式 | t=1 | t=0.8 | t=0.62 |
| --- | --- | --- | --- | --- |
| `iconSize` | `lerp(20, 28, ramp)` | 28 | 25.6 | 20 |
| `edgeGutter` | `lerp(3, 4, ramp)` | 4 | 3.7 | 3 |
| `innerGutter` | `lerp(6, 15, ramp)` | 15 | 11.7 | 6 |
| `thickness` | `icon + 2*(edge + inner)` | 66 | 56.8 | 38 |
| `lensThickness` | `thickness - 2*edge` | 58 | 49.4 | 32 |
| `itemExtent` | `icon + label + gap + 2*pad` | 70.5 | 43.1 | 32 |
| `lensExtent` | `itemExtent + 2*lerp(2,6,ramp)` | 82.5 | 49.5 | 36 |
| `barLength` | `2*padding + n*item + (n-1)*spacing` | 346 | 220.8 | 162 |

选中位置由 `lensStartAt(double position)` 连续求值（`position` 夹在 `[0, count-1]`），`verticalLensRect` 只做有界微调：尺寸弹性 ±12%（`_lensElasticity`）、jelly ±2dp、非有限值回落、矩形夹在 `[0, barLength]`。

## 4. 本轮（R3-E）根因

1. **内胶囊不居中**：纵向 `SizedBox` 的宽度被写成 `_shadowRoom + geometry.thickness`，而横向偏移 `(thickness - lensThickness)/2` 是按 `thickness` 算的——镜片中心 34dp、胶囊中心 38dp，**横向偏 4dp**；同时外层盒子重复计入 `_shadowRoom`，胶囊被拉宽。
2. **镜片成了小液态块**：`lensThickness = thickness - 2*edgeGutter` 里 `edgeGutter` 取到 11dp，镜片只剩 46/76 ≈ 60% 宽，包裹感消失。
3. **收缩态胶囊不缩**：外层 `Padding` 给子级的是**紧约束**，内层 `SizedBox(width: geometry.thickness)` 被夹回满宽，收缩时只有内容缩小、胶囊仍是展开宽度，图标与镜片被挤到一侧。
4. **液态切换消失（R3-D 已修）**：镜片矩形曾用 `_selectedIndex` 离散索引，一帧跳槽；改回 `_lens.value` 连续 position。

## 5. 修复

- 纵向 `Padding` 内改为 `Align(alignment: Alignment.centerRight, child: SizedBox(width: geometry.thickness, …))`：胶囊可以按几何变窄，尾端锚定不动。
- 外层宽度改为 `_shadowRoom + _verticalFullThickness + _trailingMarginOf(context)`（`_verticalFullThickness = _iconSize + 2*(4+15) = 66`），不再重复叠加。
- 内层宽度只算 `geometry.thickness`，与镜片的居中公式同源。
- 前两档留白改为 `edgeGutter = lerp(3,4,ramp)`、`innerGutter = lerp(6,15,ramp)`：镜片贴近栏壁（4dp），图标四周留 15dp —— 镜片成为包住图标的液态区域，而不是被压在里面的小方块。

## 6. 自动化

`test/vertical_dock_geometry_test.dart`，**34 例全过**：

- 三档真实 RenderBox：栏高＝`barLength`、图标布局尺寸＝绘制尺寸、图标同列、槽距＝`itemExtent+spacing`、命中槽高＝绘制 `itemExtent`、标签在 `labelExtent<=0` 时退出布局。
- 中心线：`verticalLensRect` 的 `center.dx == thickness/2` 且左右留白相等（t=1/0.8/0.62）；每个槽位 `rect.center.dy == itemStart+itemExtent/2`。
- 包裹比例：`lensExtent >= itemExtent`、`lensThickness > iconSize*1.5`、图标到镜片 ≥5.9dp、镜片到栏壁 ≥2.9dp。
- 连续性：0.01 进度的栏长/图标/镜片增量有上限；`position=0.5` 恰好落在两槽中点。
- 弹性：stretch 极大时高度限制在 ±13%；jelly 仍位移 ≤3dp；越界 position 与 NaN/Infinity 全部落回合法矩形；2/3/6/8 项极端配置不越界。

`flutter analyze lib` → **169 issues / 0 error / 0 warning**（与基线一致）。

## 7. 真机

设备 SM-W9025（RFCX61NMQQM），展开内屏 1856×2160：

| 项 | 结果 | 证据 |
| --- | --- | --- |
| 展开态外层胶囊 | PASS（宽 66dp，圆角自然） | `R3E_expanded.png` |
| 展开态内层镜片 | PASS（横向居中、明显包裹图标） | `R3E_expanded.png` |
| 展开态液态切换 | PASS（弹簧连续位移，R3-D 连拍 + 本版真机点击） | `R3D_travel_frames.png` |
| 收缩态外层胶囊 | PASS（38dp，尾端锚定不漂移） | `R3E_collapsed.png` |
| 收缩态内层镜片 | PASS（32dp，圆形贴合图标、居中） | `R3E_collapsed.png` |
| 收缩态首次点击切页 | PASS（点击即切页并展开） | 运行日志 + `R3C_collapsed_tap.png`（R3-C 版） |
| 四选中位展开/收缩定格截图 | **NOT_TESTED**：设备随后进入熄屏，`screencap` 连续返回空白帧（27KB 级），只剩展开/收缩各一张有效图 | — |
| 展开→切换→收缩→恢复连续录屏 | **NOT_TESTED**：本版 `screenrecord` 抓到的是冷启动 loading 帧，未记录到导航操作，已删除无效文件 | — |
| 黑带与遮挡 | PASS（内容满宽，导航悬浮其上） | `R3E_expanded.png` |

外屏（display 1，968×2376）**NOT_TESTED**：副屏处于关闭状态，远程无法合盖。

## 8. 构建与安装

- APK：`build/app/outputs/flutter-apk/app-arm64-v8a-release.apk`
- 大小 **16,965,347 B**
- SHA-256 **`0B6F6C0435A4113BD2DD74B8727F848830CC1EA427AA6AA7C947BE1304867B1D`**
- `adb install -r` Success，装机后 `am force-stop` → 冷启动验证

构建期可用 `--dart-define=M3_FORCE_INNER_DOCK=true` 在无法展开的设备上验证纵向形态。

## 9. Git

- 代码：`feat(nav): 纵向镜片居中并恢复原版包裹比例`
- 文档：`docs(nav): R3-E 内外胶囊居中与包裹比例记录`
- 工作区：提交后 clean

## 10. 遗留

1. 四选中位定格与连续录屏未取到（设备熄屏、截图空白），需在设备亮屏稳定后补齐。
2. 外屏合盖未经实机验证。
3. 纵向未启用 `_LensTint` 折射放大（沿 x 自绘），镜片靠尺寸与弹性表现包裹感。
4. 折叠判定依赖 `posture == FLAT`；若某机型合盖也报 FLAT，需要改用 display id 或原生 cover 标志。

## 11. R3-F 动态液态表现

### 11.1 原版动态链路（只读审计）

| 环节 | 原版横向 | 纵向（R3-E 及之前） |
| --- | --- | --- |
| `_lens` | `_Spring`，`_travelSpring`(400ms, bounce .15) 行程、`_followSpring`(1024/0.9) 拖拽跟手 | 保留连续 position ✔ |
| `_swell` | 按下 `springTo(1, _pressSpring)`，`_PressTransform` 缩放整条栏 | 保留（轴感知 pull）✔ |
| `_stretch` | 横向拖拽橡皮筋，`pull=Offset(stretch,0)` | 保留（纵向 `Offset(0,stretch)`）✔ |
| `_jelly` | 由 `_lens.velocity` 与制动量算出，喂给 `_lensRect(stretch:)`：宽 `×(1+s)`、高 `×(1-s*1.4)` | **被压到 ±0.12 且只作用于沿轴，横轴固定不动** ✘ |
| `_lift` | `growth = _lensGrowth*2*lift` → 镜片长宽都外扩，是"按下膨胀"的主要来源 | **完全没有传入镜片** ✘ |
| 折射/Tint | `_LensTint` 沿 x 自绘 + `_LensClip` 裁剪内容 | 纵向 `lensRefraction: !vertical` = false，未启用（沿 x 自绘，纵向需重写绘制） |

结论：纵向保留了"位置"和"按压整体缩放"，丢掉了"镜片本体的膨胀"（`_lift`）与"形变幅度"（jelly 被压到 12% 且横轴不动）。

### 11.2 修复（最小改动）

- `verticalLensRect` 新增 `lift` 参数，与横向同源：`growth = _lensGrowth * 2 * lift`，横轴与沿轴同时外扩。
- 弹性系数 `_lensElasticity` 由 `0.12` 改为 `_jellyStretch`(0.20)，与横向 jelly 幅度一致。
- 横轴厚度改成横向的镜像：`(lensThickness + growth) * (1 - elastic * _jellyAspect)`，夹在 `[24, thickness]`——移动时收窄、按下时膨胀，始终不越出胶囊。
- 调用点传 `lift: _lift.value`；命中区域仍由 `VerticalDockGeometry` 决定，动态只改绘制矩形。

### 11.3 自动化

`test/vertical_dock_geometry_test.dart` → **37 例全过**，新增：

- 按下 `lift=1` 时横轴 +6dp 以上、沿轴 +10dp 以上，且不超过胶囊宽度；
- `jelly=1, stretch=0.2` 时沿轴变长、横轴变窄（与原版 squash 一致）；
- 弹簧归零后逐项回到 `lensThickness / lensExtent / lensStart`；
- 弹性仍然有界（沿轴 0.8–1.2 倍），越界位置、NaN、Infinity 仍安全。

`flutter analyze lib` → **169 issues / 0 error / 0 warning**。

### 11.4 真机（内屏 1856×2160）

| 项 | 结果 | 证据 |
| --- | --- | --- |
| 静止展开态（R3-E 比例保持） | PASS | `R3F_static.png` |
| 点击选中出现明显膨胀 | PASS（镜片在按下瞬间撑满胶囊宽度并包裹图标） | `R3F_press.png` |
| 连续滑动 / 松手回弹 / 快速跨项 | PASS（录屏 2–9s 段：镜片连续移动、过冲后收敛） | `R3F_motion.mp4` |
| 收缩态点击的液态反馈 | **NOT_TESTED**：录屏 10s 之后设备熄屏，尾部为全黑帧；收缩态首次点击切页本身已在 R3-E 验证 | — |
| 黑带与遮挡 | PASS | `R3F_static.png` |
| 外屏 | **NOT_TESTED**（display 1 关闭，无法远程合盖） | — |

### 11.5 构建

- APK **16,966,011 B / SHA-256 `F01561FDB2BF35FD5A7FD3E7A6CC8C742650375047933F625AE43AC57FFD3F73`**
- `adb install -r` Success

### 11.6 未做

纵向仍未启用 `_LensTint` 折射（该着色沿 x 轴自绘，纵向需要独立绘制实现），本轮只补尺寸与形变，不改绘制管线。
