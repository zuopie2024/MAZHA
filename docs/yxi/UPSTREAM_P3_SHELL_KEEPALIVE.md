# P3 · 主页面切换连续性（IndexedStack 保活，移植自 MisaTV）

## 1. 上游来源

| 项 | 值 |
| --- | --- |
| 仓库 | `yagami-hue/MisaTV`（224★，Flutter 重写的 TVBox 客户端） |
| 本地路径 | `C:\pt\up\MisaTV` |
| 上游文件 | `lib/ui/shell/app_shell.dart`（517 行，第 240 行 `final pages = IndexedStack(`）、`lib/ui/immersive/immersive_shell.dart:248` 同款 |
| 上游注释 | `immersive_shell.dart:252` 明确写着「非当前 Tab 的页面仍然在 IndexedStack 里保活」 |
| 许可证 | GPL-3.0（与 MAZHA 一致） |
| 移植方式 | **直接移植**：同样用 `IndexedStack` 常驻子树，转场动画与安全区包装保留 MAZHA 自己的做法 |

另：MarcoMovie（`Pilipala9919/MarcoMovie`，1526★）也已克隆并通过许可证核查（GPL-3.0），暂未从中取代码。

## 2. MAZHA 改前的问题

`lib/ui/shell/app_shell.dart` 原来是：

```dart
final Widget pageBody = KeyedSubtree(
  key: ValueKey<int>(index),   // ← 每次切 tab 换 key
  child: _pages[index],
);
```

外层再套 `AnimatedSwitcher(320ms, fade+scale)`。换 key 意味着**整页重建**：滚动位置、分类选择、搜索框内容、折叠状态全部归零；这也解释了「切回来像新开一页」的观感。

## 3. 改后实现

```dart
final Widget pageBody = IndexedStack(
  index: index,
  sizing: StackFit.expand,
  children: <Widget>[
    for (int i = 0; i < _pages.length; i++)
      _LazyTab(
        active: i == index,
        child: i == 1
            ? MediaQuery.removePadding(context: context, removeTop: true, child: _pages[i]) // 发现页不吃顶部安全区
            : SafeArea(bottom: false, child: _pages[i]),
      ),
  ],
);
```

- 五个主页面常驻，切 tab 不销毁、不重建。
- 转场改为 `_pageEnter`（220ms，`FadeTransition` + `ScaleTransition 0.99→1`），只重跑动效层。
- 新增私有 `_LazyTab`：**首次访问才构建、之后一直保留**。必要性来自实测——`IndexedStack` 会让所有子页在第一帧构建，而 `lib/ui/pan/quark_web_host.dart:25` 的常驻夸克 WebView 宿主在构建期就会取 `WebViewPlatform.instance`，单测环境直接抛断言；懒构建把首帧成本与这类平台依赖一起避掉。

## 4. 验证

| 项 | 结果 | 证据 |
| --- | --- | --- |
| 新增单测 `test/p3_shell_keepalive_test.dart` | PASS | 断言切走再切回后 `ScrollableState` 是**同一个对象**、`position.pixels` 不变 |
| 全量 `flutter test --no-pub` | **1105 passed / 18 failed**（基线 1097/18，失败同源） | — |
| `flutter analyze lib` | 0 error / 294 issues | — |
| 真机：滚动首页 → 切「发现」→ 切回 | PASS | `p3_1`（切前）/ `p3_2`（发现）/ `p3_3`（切回），`p3_3` 与 `p3_1` 字节级相同 |

`p3_1` 与 `p3_3` 的 SHA-256 完全一致，等于「切走再切回，页面回到了同一个像素状态」。

## 5. 已知问题（基线既有，非本轮引入）

- `test/app_smoke_test.dart` 等 18 条基线失败里，有若干是单测环境没有 `WebViewPlatform` 实现导致的断言（`lib/app.dart:87` 根部的常驻 `QuarkWebHost`）。本轮新测试因此**直接挂 `AppShell`** 而不是整个 app，避免被这条环境依赖干扰；该基线问题本身未修（属测试基建，单独处理）。
- 首帧构建 5 个页面中的「已访问」子集，内存占用随之上升；这是保活的代价，与上游一致。

## 6. 产物

- APK **2195**：`37,862,074 B`，SHA-256 `43E78FB3C3F6040B5DAFEB52780FB1C73AA8756D35BC812681C11C67DCDF38E7`，`versionCode=2195`，装机 Success。
- 证据：`docs/evidence/upstream_p3/`（3 张）。
