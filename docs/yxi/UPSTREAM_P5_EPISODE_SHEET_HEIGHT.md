# P5 详情页「全部集数」抽屉：高度跟着内容走

## 1. 现场

真机（APK 2323，本地自检源 `自检片 A`，该线路只有 **3 集**）点详情页右上角
「查看集数」：

- 抽屉从屏幕 **13%** 处开始，一直铺到底部，占掉约 **87%** 屏高；
- 里面只有 3 行集卡，第 3 行下面是一大片空白 —— 看起来像「还在加载」或者「数据不全」。

## 2. 根因

`lib/ui/detail/detail_episode_media.dart` 的 `_EpisodePickerSheet`：

```dart
SafeArea(
  child: ConstrainedBox(
    constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.82),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        ...标题区...,
        Flexible(child: GridView.builder(...)),   // ← 这里
      ],
    ),
  ),
)
```

`Flexible` 在 `Column` 里会**吃掉剩余全部空间**：`mainAxisSize: min` 只约束
「不强制占满父级」，但 `Flexible` 自己仍然伸展到约束上限。
于是 3 集的列表也把抽屉顶到 82% 屏高。

## 3. 修法

把 `Flexible` 换成「自身带高度上限的 `ConstrainedBox`」，网格改为 `shrinkWrap: true`：

```dart
ConstrainedBox(
  constraints: BoxConstraints(
    maxHeight: episodePickerGridMaxHeight(MediaQuery.sizeOf(context).height),
  ),
  child: GridView.builder(
    shrinkWrap: true,
    ...
  ),
)
```

高度预算抽成可测的纯函数（同文件，公开）：

```dart
/// 抽屉整体上限是屏高的 82%，扣掉拖拽柄、标题行、`线路 · 站源 N 集` 说明、
/// 可能的季选择条与内边距后，剩下的才是网格可用高度；给一个下限，
/// 避免超小屏 / 多季时算成负数把列表压成一条缝。
double episodePickerGridMaxHeight(double screenHeight) {
  final double budget = screenHeight * 0.82 - 148;
  return budget < 180 ? 180 : budget;
}
```

- 内容少 → 网格只占内容高度，抽屉自然收缩；
- 内容多（几十集）→ 网格吃满预算并保持滚动，不会溢出。

## 4. 验证

`test/p5_episode_picker_height_test.dart` **3 passed**：

| 用例 | 断言 |
| --- | --- |
| 高度预算纯函数 | 852pt → >400；320pt 极矮屏 → ≥180（不会算成负数） |
| 3 集 | 网格高度 < 520（远小于 0.82 屏高 ≈700） |
| 40 集 | 网格高度 ≤ 预算 +1，且 `takeException()` 为空（不溢出、可滚动） |

真机（APK **2324** `40,144,140 B` / `SHA256 E47366F0985E65F77E7BD3CC0484CB14AED5AB9A98320D7EE2A7A1C55E90C77E`）：

| 版本 | 3 集时抽屉 | 证据 |
| --- | --- | --- |
| 2323（改前） | 从屏高 13% 起、占约 87% | `p5_30_episode_sheet_full_height_before_2323.png` |
| 2324（改后） | 从屏高 54% 起、占约 46%，内容下面只剩底部内边距 | `p5_31_episode_sheet_content_height_2324.png` |

截图里 3 行集卡（第1集 / 第2集 / 第3集，两列布局）紧贴抽屉底部内边距，
不再有「空一大片」的观感。

## 5. 结论

- **PASS**：集数少时抽屉按内容收缩；集数多时吃满上限并可滚动；高度预算有下限不会算出负数。
- **PARTIAL**：季选择条出现时（多季作品）预算里只扣了固定 148pt，未按实际季条高度实测；40 集以上的真机长列表滚动只做了单测，没有真机翻页验证。
- **NOT TESTED**：平板 / 桌面宽屏（≥760dp 三列布局）下抽屉的实际观感。
