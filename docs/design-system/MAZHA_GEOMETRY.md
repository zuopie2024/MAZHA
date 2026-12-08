# MAZHA Expressive Geometry（P3-3）

> 本文件是几何语言的**唯一权威说明**：形状分组、按压形变、按钮圆角、分组列表圆角。
> 代码入口：`lib/ui/expressive/expressive_geometry_profile.dart`。
> 与 `MAZHA_DESIGN_TOKENS.md`（颜色 / 字阶 / 间距 / 时长）和
> `MAZHA_MOTION_LANGUAGE.md`（弹簧 / Reduced Motion）并列，互不重复。

## 0. 一句话

几何 = **形状（哪一枚） + 圆角（多大） + 按压（收多少）**。
三者都必须有代码里的唯一来源、有可验证的数学定义、有守卫测试；
页面只调用语义接口，不自造数值。

## 1. 与 BunPod 的实际差异（先说清楚，再谈映射）

任务书里的两组数字在 BunPod 里**不是**同名概念，逐条实测如下：

| 任务书概念 | BunPod 里的实际事实 | 文件位置 |
|---|---|---|
| 28 / 4 / 2 形状分组 | 是**分组列表的圆角律**：首尾外圆角 28、中间内圆角 4、瓦片间隙 2（dp） | `lib/features/menu/widgets/menu_section.dart:8-10` |
| 68 / 36 / 20 按压三档 | 是**一个 CTA 的三个几何量**：高 68dp、静止圆角 36dp、按压圆角 20dp；逐帧公式 `r = 36 − 16·t` | `lib/features/versionarte/widgets/expressive_action_button.dart:46-66` |
| 按钮圆角等级 | 没有成体系的六档表；播放按钮另有 `pressedRadius = 16`、`pausedRadius = roundRadius × 0.42` | `lib/features/player/widgets/play_button.dart:26,42-46` |

因此 MAZHA 的做法是：

1. **按任务书建立自己的语言**：34 枚形状分成 28 / 4 / 2 三组（用途分类，不改形状几何）；
2. **按压三档用比例而不是 dp**：68 / 36 / 20 作为刻度名称，含义是「相对静止圆角被移除的比例」的百分比（68% / 36% / 20%），无单位、与控件尺寸无关；
3. **把 BunPod 的两个原意作为独立的律保留下来**：`68/36/20` 的 CTA 锚点（`referenceShortestSide/RestCorner/PressedCorner`）与 `28/4/2` 的分组圆角律（`ExpressiveGroupGeometry`）。

结论：两组数字在 MAZHA 里**各自有明确定义**，且不与 BunPod 的原意冲突 —— 只是同名不同义，代码注释与本文都已写明。

## 2. 规则 A：34 枚形状的 28 / 4 / 2 分组

分组的判据是「**用在哪里**」，不是形状本身长什么样：

* **基础形状体系（28 枚）** —— 几何语汇的底料：空态插画、装饰、自定义绘制的备选；
* **重点表达形状（4 枚）** —— 承载强调交互与空态主视觉；
* **特殊品牌表达形状（2 枚）** —— MAZHA 的品牌标记，即 P3-1 的封面律 / 焦点律。

| # | 形状 | 分组 | 现状用途 |
|---:|---|---|---|
| 1 | square | 基础 | 底料 |
| 2 | slanted | 基础 | 底料 |
| 3 | arch | 基础 | 底料 |
| 4 | semiCircle | 基础 | 底料 |
| 5 | oval | 基础 | 底料 |
| 6 | arrow | 基础 | 底料 |
| 7 | fan | 基础 | 底料 |
| 8 | diamond | 基础 | 底料 |
| 9 | clamShell | 基础 | 底料 |
| 10 | pentagon | 基础 | 底料 |
| 11 | gem | 基础 | 底料 |
| 12 | sunny | 基础 | 空态插画（`lib/ui/null_status.dart`） |
| 13 | verySunny | 基础 | 空态插画 |
| 14 | cookie6Sided | 基础 | 空态插画 |
| 15 | cookie9Sided | 基础 | 空态插画 |
| 16 | cookie12Sided | 基础 | 空态插画 |
| 17 | clover8Leaf | 基础 | 空态插画 |
| 18 | softBurst | 基础 | 空态插画 |
| 19 | boom | 基础 | 空态插画 |
| 20 | softBoom | 基础 | 空态插画 |
| 21 | flower | 基础 | 空态插画 |
| 22 | puffy | 基础 | 空态插画 |
| 23 | puffyDiamond | 基础 | 空态插画 |
| 24 | ghostish | 基础 | 空态插画 |
| 25 | pixelCircle | 基础 | 空态插画 |
| 26 | pixelTriangle | 基础 | 空态插画 |
| 27 | bun | 基础 | 空态插画 |
| 28 | heart | 基础 | 收藏 / 喜欢语义的备选 |
| 29 | cookie4Sided | **重点表达** | 空态主插画（morph 目标） |
| 30 | circle | **重点表达** | 所有 Morph 的起点（P3-1 `morphPath` 左端点） |
| 31 | burst | **重点表达** | 成功 / 强调反馈 |
| 32 | pill | **重点表达** | 胶囊控件的多边形原型 |
| 33 | clover4Leaf | **品牌** | 封面律（`ExpressiveShapes.cover`） |
| 34 | cookie7Sided | **品牌** | 焦点律（`ExpressiveShapes.focused`） |

代码位置：

* 分组枚举 `ExpressiveShapeGroup`（`count` / `label`）；
* 注册表 `ExpressiveShapeCatalog`（`foundational` / `expressive` / `brand`，`of` / `groupOf` / `countOf` / `isComplete`）；
* **没有删除任何形状**：34 枚全部保留，分组只做分类；所有条目与 `ExpressiveShapes.all` 是同一批实例（测试用 `identical` 校验），因此 P3-1 的路径 / Morph 缓存对三组通用。

## 3. 规则 B：68 / 36 / 20 的数学定义

### 3.1 三个数字是什么

| 数字 | 几何量 | 单位 | 计算基准 |
|---|---|---|---|
| 68 | 档位刻度名（完整表达） | **无量纲**（名称） | 锚定 BunPod CTA 的高度 68dp，仅作来源说明，运行时不用 dp |
| 36 | 档位刻度名（中等表达） | 无量纲 | 锚定该 CTA 的静止圆角 36dp |
| 20 | 档位刻度名（轻量表达） | 无量纲 | 锚定该 CTA 的按压圆角 20dp |

**真正的运算量是百分比**：三档分别表示「相对静止圆角被移除的比例」为 **68% / 36% / 20%**。

```
pressed = rest × (1 − level.squaring)
        = rest × keep
下限     = max(rest × 0.25, 2dp)
逐帧     = rest + (pressed − rest) × t      , t ∈ [0,1] 由弹簧驱动
```

* `rest` 是控件圆角（dp，逻辑像素）；`pressed` 同单位；
* 只会更方（`pressed ≤ rest`），不会更圆；
* `0.25` 与 `2dp` 是**可见性下限**：再小就等于没有圆角；
* 与控件尺寸无关 —— 同一个 36% 作用在 16dp 与 28dp 上得到 10.24dp 与 17.92dp（测试钉住这两个值）。

### 3.2 为什么是这三档

BunPod 的 CTA 收缩量是 16dp / 68dp ≈ **23.5% 的高度**，对应「静止圆角的 44.4%」；
MAZHA 旧实现 `ExpressiveTokens.pressedCornerOf` 固定收缩 **40%**（最接近 36% 档），
所以：

* 36% 定为**默认档**，保证既有页面观感不跳变（与旧律差 ≤1dp，守卫测试逐个半径验算）；
* 68% 用于主操作按钮 / 浮动按钮（收角最明显）；
* 20% 用于大卡片、封面、标签（面积大，收一点就够）。

### 3.3 参考锚点常量

| 常量 | 值 | 含义 |
|---|---|---|
| `referenceShortestSide` | 68 | BunPod CTA 高度（dp @ M3 参考刻度） |
| `referenceRestCorner` | 36 | 该 CTA 静止圆角（dp） |
| `referencePressedCorner` | 20 | 该 CTA 按压圆角（dp） |
| `referenceStepRatio` | 16/68 ≈ 0.23529 | 收缩量占高度比例 |
| `referenceRestRatio` | 36/68 ≈ 0.52941 | 静止圆角占高度比例（> 0.5，超椭圆允许溢出；MAZHA 一律夹到 0.5h） |

## 4. 按压映射表

| 控件 | 静止圆角来源 | 按压档位 | 依据 |
|---|---|---|---|
| 小型图标按钮 | 最短边 / 2（圆形） | light 20% | 圆形再收会显得方，只做轻微反馈 |
| 标准按钮 | `AppCorner.md` 16（小控件降为 `AppCorner.fit`） | medium 36% | M3 标准按钮档，默认表达 |
| 胶囊按钮 | 最短边 / 2 | medium 36% | 保持胶囊感 |
| 大型主操作按钮 | 最短边 / 2（药丸上限） | full 68% | BunPod CTA 的观感是满半径药丸，按压时明显收方 |
| 浮动按钮 | `AppCorner.fit`（≤ 28） | full 68% | FAB 面积大，需要可见反馈 |
| 特殊品牌按钮 | P3-1 品牌形状（不是圆角） | 形变走 Morph | 品牌轮廓不能被圆角表吞掉 |
| 卡片 | `min(AppCorner.lg 20, AppCorner.fit)` | light 20% | 大面积只收一点 |
| 封面 | `min(AppCorner.md 16, AppCorner.fit)` | light 20% | 海报边缘不能被吃掉 |
| 标签 / 角标 | `min(AppCorner.sm 8, 最短边/2)` | light 20% | 小控件，收角空间本来就小 |
| Dock 项 | 最短边 / 2 | medium 36% | 镜片是药丸，按压需要可见收角 |

## 5. 规则 C：六类按钮圆角

| 类别 | 静止圆角 | 说明 |
|---|---|---|
| 小型图标按钮 | `h / 2` | 圆形；40dp 高 → 20dp |
| 标准按钮 | `min(16, AppCorner.fit(h))` | 48dp 高 → 16dp；24dp 高降到 8dp |
| 胶囊按钮 | `h / 2` | 48dp 高 → 24dp |
| 大型主操作按钮 | `h / 2` | 68dp 高 → 34dp（BunPod 是 36dp，超药丸半径，MAZHA 不采用溢出值） |
| 浮动按钮 | `AppCorner.fit(h)` | 48dp 高 → 16dp；56dp 及以上 → 18.67→20 / 24 |
| 特殊品牌按钮 | P3-1 品牌形状 | 边框走 `ExpressiveShapes.coverBorder(t)` |

全部来自 `AppCorner` 刻度或几何计算，页面不得写 `BorderRadius.circular(36)` 这类字面量（守卫测试拦截）。

## 6. 分组列表圆角律（BunPod 的 28 / 4 / 2 原意）

`ExpressiveGroupGeometry`：

| 常量 | 值 | 含义 |
|---|---|---|
| `outerCorner` | `AppCorner.xxl` = 28 | 首尾瓦片的外圆角 |
| `innerCorner` | `AppCorner.xs` = 4 | 中间瓦片的内圆角 |
| `tileGap` | 2 | 相邻瓦片间隙 |

`borderRadiusFor(index, length)` 返回纵向圆角：首片外上 / 内下、中间内上内下、末片内上外下；`length == 1` 时四角都是外圆角；越界索引夹取。

## 7. API

```dart
// 形状分组
ExpressiveShapeGroup { foundational(28), expressive(4), brand(2) }
ExpressiveShapeCatalog.of(group) / groupOf(shape) / countOf(group) / isComplete

// 按压形变
ExpressivePressLevel { full(0.68), medium(0.36), light(0.20) }
ExpressivePressGeometry.pressedFrom(rest, {level, minPressed, maxPressed})
ExpressivePressGeometry.cornerAt(rest, t, {level, minPressed, maxPressed})
ExpressivePressGeometry.levelForShortestSide(h)

// 语义几何
ExpressiveSurfaceKind { iconButton, standardButton, capsuleButton,
                         heroButton, floatingButton, brandButton,
                         card, poster, chip, dockItem }
ExpressiveControlGeometry.restCornerOf(kind, h)
ExpressiveControlGeometry.pressLevelOf(kind)
ExpressiveControlGeometry.pressedCornerOf(kind, h)
ExpressiveControlGeometry.borderOf(kind, h, {t})
ExpressiveControlGeometry.borderRadiusOf(kind, h, {t})

// 分组列表
ExpressiveGroupGeometry.borderRadiusFor(index, length)
```

## 8. 测试

| 文件 | 条数 | 覆盖 |
|---|---:|---|
| `test/p3_3_geometry_profile_test.dart` | 33 | 34 枚分类完整性、28/4/2 数量与唯一性、68/36/20 数值/单位/基准/映射、按压前后边界连续性、六类按钮圆角、与 P3-1 Morph / P3-2 Spring 兼容、Reduced Motion 不跳变、分组圆角律 |
| `test/p3_3_geometry_guard_test.dart` | 9 | 形状注册表唯一、几何层不复制形状数据、页面不得写 BunPod 字面量、按压只认档位、旧 0.6 律与新档位 ≤1dp 一致、34 枚全部归组、无第二套几何 API、两个 28/4/2 已写明同名不同义、依赖方向单向 |
| `test/p3_3_geometry_gallery_test.dart` | 1 | 真实渲染可视化图并断言尺寸/字节数 |

## 9. 视觉验证

* 图：`docs/evidence/p3_3/p3_3_geometry_gallery.png`（1680×1980，真实引擎渲染，非手绘）
* 内容：A 段 34 枚形状按三组着色（蓝 28 / 橙 4 / 绿 2）；B 段三档按压在 t=0/0.25/0.5/0.75/1 的圆角实测值；C 段六类按钮在 h=68 的静止圆角；D 段同一控件在 160/320/480 宽度下圆角恒定（证明是比例而不是固定值）。
* 局限：图形只用 ASCII 标签（字体不含 CJK，中文标签会渲染成方框）；本图只验证几何规范，**未接入任何正式业务页面**。

## 10. 未做 / NOT TESTED

* 页面视觉迁移：本阶段明确不做，`ExpressiveTokens.pressedCornerOf` 的旧 0.6 律原样保留；
* 真机截图：**NOT TESTED**（本轮可视化是离屏渲染，不是设备截图）；
* 性能：几何计算是纯算术，没有新增动画或重建；帧耗时 **NOT TESTED**；
* 34 枚形状在页面上的实际使用率：只做了引用审计（`null_status.dart` 24 处 + 组件的 3 处索引），未做「哪些形状从未被用到」的删除建议（等 P4 页面迁移后再定）。

## 11. 守卫

`test/p3_3_geometry_guard_test.dart` 钉住：

* `class ExpressiveShapeCatalog` 全仓唯一；页面不得手抄 34 枚清单；
* 几何层不 import `package:expressive_shapes` / `package:motor` / tokens（避免双源与循环）；
* 页面不得出现 `BorderRadius.circular(36)` 或 `36 - 16 *` 这类 BunPod 字面量；
* 按压系数不得散落在 `lib/ui/` 的页面里（`rest * 0.6` 只允许 token 内部）；
* 34 枚形状全部可归组、三组数量锁死 28 / 4 / 2；
* 几何层的依赖方向只能是 页面 → 几何。
