# P3B · 详情页进入 / 返回转场（软淡入，移植自 MisaTV）

## 1. 上游依据

| 项 | 值 |
| --- | --- |
| 仓库 | `yagami-hue/MisaTV`（GPL-3.0） |
| 文件 | `lib/core/theme/app_theme.dart:241-272` |
| 关键代码 | `pageTransitionsTheme` 为五个平台统一挂 `_SoftFadePageTransitionsBuilder()`；后者 `buildTransitions` 只返回 `FadeTransition(opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut, reverseCurve: Curves.easeIn), child: child)` |
| 上游原注释 | 「只做透明度过渡，避免整页位移带来的逐帧重绘。」 |
| 移植方式 | **轻量适配**：思路照搬，作用域收窄到详情页（不推翻 MAZHA 全站已有的 SharedAxis 转场） |

## 2. MAZHA 改前

详情页全部是裸 `MaterialPageRoute`，因此走全站 `pageTransitionsTheme`（`lib/theme/app_theme.dart:12` 的 `commonSharedXPageTransitions`，SharedAxis 横向推移）。在大屏折叠设备上，每次进入/返回都要整页横移一屏宽，等于一次全屏重绘；连点进出时体感发飘。勘察到的 5 个详情推入点：

- `lib/ui/detail/unified_detail_view.dart:324`（推荐位）
- `lib/ui/detail/unified_detail_view.dart:1158`（猜你喜欢）
- `lib/ui/detail/unified_open.dart:55`、`:97`
- `lib/ui/discover/discover_view.dart:993`

## 3. 改后

新增 `lib/ui/navigation/soft_fade_route.dart`：

```dart
class SoftFadeRoute<T> extends PageRouteBuilder<T> {
  SoftFadeRoute({required WidgetBuilder builder, super.settings})
    : super(
        transitionDuration: const Duration(milliseconds: 240),
        reverseTransitionDuration: const Duration(milliseconds: 200),
        pageBuilder: (context, _, _) => builder(context),
        transitionsBuilder: (context, animation, _, child) {
          final curved = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
            reverseCurve: Curves.easeInCubic,
          );
          return FadeTransition(
            opacity: curved,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.985, end: 1).animate(curved),
              child: child,
            ),
          );
        },
      );
}
```

设计取舍：
- **只动透明度 + 0.985→1 的极小缩放**，不做位移，避免整屏重绘（与上游同源理由）。
- 进入 240ms、返回 200ms：返回更快，符合「退出要跟手」。
- 只替换详情页 5 个推入点；其他二级页（个人页/供应商页/数据页/网盘页）保留全站 SharedAxis，不动已验收过的观感。

## 4. 验证

| 项 | 结果 |
| --- | --- |
| 新增 `test/p3_soft_fade_route_test.dart`（2 条） | **PASS**：①转场进行中透明度 <1.0，settle 后 = 1.0；②弹回后来源页 `ScrollableState` 是**同一个实例**、`position.pixels` 仍是 1200 |
| 全量 `flutter test --no-pub` | **1107 passed / 18 failed**（基线 1097/18，失败同源；+2 为本轮新增） |
| `flutter analyze lib` | 0 error / 294 issues |
| 真机：进入详情（`u3.png`）、返回（`v1.png`）、再进再返回（`v2.png`） | `v1` 与 `v2` **SHA-256 完全相同**（`2BF31F517DD1436EBC0AF04B5B020A4B926FAB48DA9F3782A1237B5AFF395626`）→ 进出详情不改变来源页状态 |
| 录屏 | `p3b_transition.mp4`（12s，返回 → 再进 → 返回 的完整过渡） |

## 5. 未做 / 如实标注

- **PARTIAL**：上游还会给海报做 `Hero(tag: ...)` 共享元素过渡（`lib/ui/widgets/poster_card.dart:222`、发现页 `ImmersiveHero`），MAZHA 还没有统一的卡片 Hero tag 约定，本轮**没有**做海报飞入，只统一了整页转场。
- **NOT TESTED**：外屏 / 半展开 / 横屏下的转场；慢放逐帧比对（`dumpsys gfxinfo` 帧耗时）未采。
- 抽屉与弹层（`showModalBottomSheet`）不受该路由影响，其连贯性属 P3 后续项。

## 6. 产物

- APK **2196**：`37,857,658 B`，SHA-256 `87E87DA650008AA45AD96D68D91689D54CDF140A0029D795953C3AA02EC68BD9`，`versionCode=2196`，装机 Success。
- 证据：`docs/evidence/upstream_p3/`（`p3b_1_detail_entered_2196.png`、`p3b_2_source_after_back_2196.png`、`p3b_3_source_after_second_back_2196.png`、`p3b_transition_2196.mp4`）。
