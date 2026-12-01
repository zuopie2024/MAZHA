# P2K1B 主次按钮与相连组的对比度纠偏

- 基线：`35a6441037a06595cd4ff9037c81252db603b510`（去掉描边那一版）
- 目标：主按钮第一眼可见、次按钮清晰可辨、相连组整体明确、选中态一眼可识别，同时保留海报色相。

## 1. 问题

去掉描边后，`ConnectedButtonGroup` 三档全是「accent 低透明度铺底」：

```dart
// 旧
final Color bg = on
    ? (selectedFill ?? scheme.primary.withValues(alpha: 0.16))
    : (unselectedFill ?? scheme.surfaceContainerHigh.withValues(alpha: 0.62));
```

后果（见 `p2k1b_0_before_2190_*`）：
- 主按钮与次按钮同为实心同色（`selected: hits>1` 的「换源」直接复用了主按钮填充）；
- 未选中段与页面底色几乎同色，只剩图标浮在背景上；
- 浅色下 `alpha 0.16` 的红在米色底上几乎不可见。

## 2. 新增的语义角色（全部经对比度校验，不是 accent 直涂）

`DetailDynamicColors` 新增 5 个角色：

| 角色 | 用途 | 生成规则 |
| --- | --- | --- |
| `buttonPrimary` | 主按钮实底 | `_emphasis(base, pageTop)`：色相沿用海报，明度压到 浅色 0.26–0.38 / 深色 0.58–0.78，循环微调直到 **与页面底亮度差 ≥ 0.12** 且 **自身前景对比 ≥ 4.5** |
| `onButtonPrimary` | 主按钮前景 | `_onEmphasis()`：在白 / `#14131A` 中取对比更高者 |
| `segmentIdle` | 相连组未选中表面 | `_idleSurface()`：`alphaBlend(accent @ 0.18/0.26, pageTop)`，不足 0.05 亮度差时继续叠 6% 黑/白 |
| `segmentSelected` | 选中段实底 | `_emphasis(..., midTone: true)`：中等明度（浅色 0.46–0.58 / 深色 0.62–0.76），与主按钮形成「深实心 → 中实心」两级 |
| `onSegmentSelected` | 选中段前景 | 同上按对比挑选 |

对比度实现（`detail_dynamic_colors.dart`）：

```dart
static double _contrast(Color a, Color b) { /* WCAG (L1+0.05)/(L2+0.05) */ }
static Color _onEmphasis(Color bg) => _contrast(white, bg) >= _contrast(dark, bg) ? white : dark;
static Color _emphasis(Color seed, Color page, {required bool dark, bool midTone = false}) {
  // 饱和度夹到 0.42–0.95；明度按档位夹紧；循环 30 次直到
  // |lum(fill) - lum(page)| >= 0.12 且 contrast(on, fill) >= 4.5
}
```

## 3. 相连组三档落地

`ConnectedAction` 新增 `primary`；`_Segment` 改为三档：

```dart
final bool strong = action.primary && action.enabled;
final Color fg = ... strong ? onPrimaryFill : on ? onSelectedEmphasis : idleFg ...;
final Color bg = !enabled ? onSurface@0.10
               : strong  ? primaryFill      // 主操作：深实心
               : on      ? selectedEmphasis // 选中：中实心
               :           idleFill;        // 未选中：独立表面
```

详情页把「播放 / 搜索片源」标记为 `primary: true`；换源、追剧、日历、站源、季、查看集数走选中/未选中两档。

## 4. 真机结果（2189 → 2191）

| 样本 | 主按钮 | 次按钮（选中） | 未选中段 |
| --- | --- | --- | --- |
| 红《泥面人》浅色 | 深砖红实心 + 白字 | 亮红实心 + 白字 | 暖灰表面（可辨） |
| 绿《第五名发家》浅色 | 深绿实心 + 白字 | 中绿实心 | 浅绿表面 |
| 绿《第五名发家》深色 | 亮绿实心 + **近黑字**（自动换前景） | 中绿实心 | 深灰绿表面 |
| 橙《沙丘3》浅色 | 深棕实心 + 白字 | 橙实心 | 浅暖灰 |

三档在同屏内的明度差稳定 ≥ 0.12（主 vs 页底）、≥ 0.08（选中 vs 主），选中的不是「微弱色差」，未选中的也不是「透明背景上的文字」。

## 5. 仍未覆盖

- 按下 / 焦点态的**独立配色**只做了 `pressed` / `focus` 角色存在与 `InkWell` 涟漪，没有单独截图取证 → NOT TESTED。
- 禁用态：`!enabled` 走 `onSurface@0.10` 底 + `onSurface@0.32` 前景（「查看集数」在选集 0 时可见），有截图但未单独拉近取证 → PARTIAL。
- 三张海报均为浅色 + 一张深色；第三种深色未取 → PARTIAL。
