# 纵向导航几何与约束专项分析（LIQUID-NAV-R3-A）

> 只读分析。基线 `4f5f483`（R2），未改生产代码、未重建 APK。

## 1. 当前 Widget 树与约束来源

### 1.1 纵向模式（内屏）

```
AppShell.build
└─ Stack                                              ← 全窗
   ├─ Positioned.fill → Padding(EdgeInsets.zero)
   │   └─ BottomInsetScope(inset: 0)
   │       └─ AnimatedSwitcher → 页面（整窗宽，不受导航约束）
   └─ PositionedDirectional(bottom: cornerMarginOf, end: 0)   ← 松约束
       └─ _dock(inner: true)
           └─ GestureDetector
               └─ NavigationDock(axis: vertical, collapsed: …)
                   └─ SizedBox(width: _shadowRoom + height + _trailingMargin, height: null)
                       └─ RepaintBoundary → LayoutBuilder
                           └─ Padding(L: _shadowRoom, R: _trailing, T/B: 0)
                               └─ _HitSlop
                                   └─ Listener(onPointerDown → onWake)
                                       └─ TweenAnimationBuilder(extent)
                                           └─ SizedBox(width: height * extent)   ← 唯一受限的横向尺寸
                                               └─ Column(mainAxisSize: min)
                                                   └─ _HitSlop
                                                       └─ ConstrainedBox(maxHeight: _maxExtent)
                                                           └─ FloatingNavigationBar(axis: vertical)
```

约束流：
| 层 | 横向 (cross) | 纵向 (main) |
| --- | --- | --- |
| `PositionedDirectional(bottom,end)` | 松，≤ 窗口宽 | 松，≤ 窗口高 |
| `SizedBox(width: …)` | **紧** = `_shadowRoom + heightOf + trailing` | 传递父级松约束 |
| `TweenAnimationBuilder → SizedBox(width: height*extent)` | **紧** = 62×extent | 松 |
| `Column(min)` | 取最宽子项 | 取子项之和 |
| `ConstrainedBox(maxHeight: _maxExtent)` | 松 | **上限** 4×86+16 = 360 |
| `FloatingNavigationBar` 的 `Padding(all: _barPadding)` | −8 | −8 |
| `LayoutBuilder` | `maxWidth` = 54×extent | `maxHeight` ≤ 352 |

### 1.2 栏内部

```
Listener/MouseRegion → Padding(all: 4) → RepaintBoundary → LayoutBuilder
└─ Stack(clipBehavior: none)
   ├─ _Lens(rect: lensRect())
   ├─ _HoverHighlight(rect: lensRectOf(_hover, 0))
   ├─ _GlassLens(rect: lensRect())
   ├─ items(part)            ← Padding(vertical: layout.inset) → Column → Expanded × N → _FloatingBarItem
   └─ (_LensContent, 仅横向)
└─ _PressTransform(lift: _swell, pull: Offset(0, _stretch))
```

`Stack` 为非定位子项中最宽/最高者决定尺寸；`items()` 是唯一非定位子项（其余为 `PositionedDirectional`）。

## 2. 现有几何计算（纵向）

| 量 | 公式（代码位置） | 由谁决定 |
| --- | --- | --- |
| 栏厚 `cross` | `constraints.maxWidth`（`navigation_dock.dart:1428-1430`） | 父级 `SizedBox(width: height*extent)` **紧约束** |
| 主轴长度 `span` | `constraints.maxHeight`（`:1418`） | `ConstrainedBox(maxHeight: _maxExtent)`，实际上限 360dp |
| pitch | `_dockLayout(span, count)`：`(span − 8)/count`，`_minLensWidth=84` 时退化为 `(span−lens)/(count−1)`（`:135-149`） | span 与 count |
| 镜片长 | `_dockLayout().lens` = `pitch + 8`（或 84 下限） | 同上 |
| 镜片矩形（横向原始） | `_lensRect(...)`：`ltwh((pos+0.5)*pitch − w/2, (cross − h)/2, w*(1+stretch), (h+growth)*(1−stretch*aspect))`（`:114-131`） | pitch / lens / cross / 两个弹簧 |
| 镜片矩形（纵向转置） | `Rect.fromLTWH((cross−thickness)/2, raw.left + inset, thickness, raw.width)`，`thickness = min(raw.height, cross)`（`:1444-1450`） | cross / inset |
| item 尺寸 | `Expanded` 均分 `Column` 的**紧**高度；每个 item ≈ `(352 − 2×inset)/4` | Column 收到的 maxHeight |
| 图标布局尺寸 | `GlyphIcon(size: 28)`，固定；外面包 `Transform.scale`（R2 无） | 常量 `_iconSize` |
| 标签布局高度 | `SizedBox(height: labelHeight)`，`labelHeight = lineHeight`（R2） | 主题字号 |
| 点击区域 | `_HitSlop` 把落点夹到中线；item 自身为整块 `Expanded` 区域 | item 尺寸 |
| `_PressTransform` | `Transform.translate(0, stretch)` + 抬升；**只影响绘制，不影响布局** | 弹簧 |

关键事实：**纵向的"长度"（pitch/镜片长）由 `maxHeight` 决定，"厚度"（cross/镜片厚）由 `maxWidth` 决定**，两者来自不同父级约束。

## 3. 两次失败实验的具体原因

### 3.1 失败 A：`SizedBox(height: slot)`

改动：外层 `Column(min)` 里放 `SizedBox(height: 4×86×(0.66+0.34t)+16)` 包住 `FloatingNavigationBar`，同时把 `collapse` 传给 item（`iconScale`、`labelHeight`）。

现象：整栏缩成底部一个**空胶囊**，四个图标全部消失。

分析（已核对代码）：
1. `SizedBox(height: slot)` 只固定了**主轴**；横向仍是 `62×extent` 的紧约束。
2. `Stack` 尺寸由非定位子项 `items()` 决定，而 `items()` 的 `Column` 在主轴上是 `mainAxisSize.max`，会吃掉 `slot` 的全部高度 → `Stack` 高度 = slot，`_DockSurface` 据此绘制 → 胶囊形状正确。
3. 但 `Expanded` 只解决"高度分配"，**不解决宽度**：`cross` 被压到 `62×0.62 ≈ 38dp` 时，`_FloatingBarItem` 内 `GlyphIcon(28)` 加左右 `_labelInset` 后仍 ≥44dp，超出 38dp 的部分被 `_LensClip`/`Clip` 裁掉。
4. 更关键：把 `iconScale` 注入 `_FloatingBarItem` 后，图标用 `Transform.scale` 缩小**绘制**，但布局盒仍是 28dp；`Column` 的高度预算却按缩小后的 slot 计算 → 内容盒与绘制盒脱节，垂直方向同样越界被裁。
5. 结论：图标"消失"是**裁剪**（宽度不足 + 绘制/布局尺寸分离），不是 item 高度归零。

### 3.2 失败 B：`ConstrainedBox(maxHeight: slot)`

现象：仍是空胶囊，且一个图标跑到屏幕下方。

分析：
1. `ConstrainedBox` 给的是**上限**，不是紧约束。`Column(max)` 在松约束下按子项取尺寸；子项含 `Expanded` → 需要有限主轴，`Column` 会先扩展到 `maxHeight`，再由 `Expanded` 均分——行为与 A 相近。
2. 差异在于 `FloatingNavigationBar` 处于 `Column(min)`（外层）中，`Column(min)` 的高度 = 子项固有高度；`ConstrainedBox` 上限变化时固有高度按 `maxHeight` 变化 → 外层 `SizedBox(width)` 与内层高度**不同步**，`PositionedDirectional(bottom:)` 只钉住底边，高度变化会向上生长，视觉上"跑出屏幕"。
3. 两个实验共同的根因：**尺寸有两个来源（外层 SizedBox 决定 cross，布局求值决定 main），而 item 内部又用 `Expanded` 依赖第三个来源（Column 的 maxHeight）**。只要这三者不同步，就出现裁剪或错位。

### 3.3 为什么 `Expanded` 在这里不可靠

`Expanded` 的语义是"在**给定**的主轴空间里按比例分配"。本组件的场景恰好相反：主轴空间本身要随动画变化，且 `Stack` 的尺寸反过来又由子项决定（`Stack` 取最大非定位子项）。这是一个循环依赖：

```
Stack 尺寸 ← items 的 Column 高度 ← Expanded 分配 ← Column 的 maxHeight ← 父级约束 ← 期望的 Stack 尺寸
```

`Expanded` 让这个环闭不上，于是任何"外层给高度"的尝试都会在某一帧读到 0 或读到旧值。

## 4. 推荐的单一几何模型

引入一个**显式几何记录**，由唯一进度 `t`（1=展开，0.62=收缩）算出，布局、绘制、镜片、命中全部读它：

```
class DockGeometry {
  final double itemExtent;   // 每个项目的纵向槽高（含图标 + 标签 + 间距）
  final double iconSize;     // 图标布局尺寸（同时是绘制尺寸）
  final double labelExtent;  // 标签布局高度（0 表示退出布局）
  final double spacing;      // 项目间距
  final double padding;      // 栏内边距
  final double thickness;    // 栏厚（cross）
  final double lensExtent;   // 镜片沿轴长度
  final double lensThickness;// 镜片厚度 ≤ thickness
  double get barLength => itemExtent * count + spacing * (count - 1) + padding * 2;
  double lensStart(int index) => padding + index * (itemExtent + spacing) + (itemExtent - lensExtent) / 2;
}
```

要点：
- **不使用 `Expanded`**：每个 item 用 `SizedBox(height: itemExtent)` 显式定位；`Column(mainAxisSize: min)` 的高度因此 = `barLength`，无需外部再给高度。
- 镜片用 `lensStart(index)` 直接定位，随 `itemExtent/spacing` 连续移动，天然对准选中项。
- 图标尺寸 `iconSize` 既是布局尺寸也是绘制尺寸（不再用 `Transform.scale` 做绘制缩放）。
- `_HitSlop` 与 item 的命中盒共用 `itemExtent`，动画中不漂移。

## 5. 动画插值方案（t: 1 → 0.62）

```
e = t                                   // 统一进度，来自现有 TweenAnimationBuilder
size  = lerp(1.00, 0.62, e)             // 全局收缩系数
itemExtent    = 86 * lerp(0.72, 1.0, e)
spacing       = 8  * lerp(0.30, 1.0, e)
padding       = 4  * lerp(0.50, 1.0, e)
thickness     = 62 * lerp(0.62, 1.0, e)
iconSize      = 28 * lerp(0.74, 1.0, e)
labelExtent   = 18 * clamp((e - 0.80) / 0.20, 0, 1)   // 0.8 以下退出布局
lensExtent    = itemExtent * lerp(0.82, 1.0, e)
lensThickness = min(thickness + 8 * lerp(0, 1, lift), thickness)
labelOpacity  = clamp((e - 0.82) / 0.18, 0, 1)
```

约束：
- 所有插值下限 > 0（`itemExtent ≥ 62`、`thickness ≥ 38`、`iconSize ≥ 20`），不会出现零/负尺寸。
- 镜片位置由 `lensStart(index)` 计算，与 item 同源，动画中不跳变；`_Spring` 只负责选中切换的过冲，不承担布局。
- 外屏横向：`t ≡ 1` 且几何记录全部取展开值，横向代码路径不变。

## 6. 最小原型实施计划

1. 新增私有 `_DockGeometry` 与 `_geometryFor(t, count, …)`（作用于 `navigation_dock.dart` 内部）。
2. 纵向分支：`Column(min)` + 每个 item `SizedBox(height: g.itemExtent)`（移除 `Expanded`）。
3. `FloatingNavigationBar` 增加 `geometry` 参数，纵向时用它替换 `_dockLayout(span, count)`；横向仍走原路径。
4. 镜片矩形改由 `g.lensStart(index)` / `g.lensExtent` 直接生成，保留 `_Spring` 的 `stretch/jelly` 作为叠加项（乘在 `lensExtent` 上）。
5. 单测：给定 `t` 序列，断言 `barLength` 单调、`lensStart(i)` 始终落在第 i 个 item 的区间内、`labelExtent` 在 `t<0.8` 时为 0。

## 7. 风险与回归范围

| 风险 | 说明 |
| --- | --- |
| 横向回归 | 几何记录只在 `axis == vertical` 生效；横向仍用 `_dockLayout`，需回归外屏截图对比 |
| 命中偏移 | 去掉 `Expanded` 后 item 边界由 `itemExtent` 决定，需验证 `_HitSlop` 与最终 `onSelected` 的索引 |
| 镜片过冲 | `_Spring` 的 `stretch` 会让镜片超出 `lensExtent`，需保留 `thickness` 夹取 |
| 折叠判定 | 不在本次范围，`posture == FLAT` 保持不变 |

**未验证部分**：本文对两次失败的解释基于代码与真机现象对照，尚未用 widget 测试打印实际 `RenderBox` 尺寸逐帧确认；建议原型阶段先加一个只打印 `constraints`/`size` 的临时 widget 测试再改实现。
