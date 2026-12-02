# P4 — 站源诊断页的「进行中」状态：不能把 null 写成结论

> 现场：真机打开「站源运行时诊断」，三条探针是**顺序**跑的。
> 内核探针回话后、JS 探针还在跑的那几秒里，卡片写着
> 「这份订阅里没有 JS 站源（api 不是 .js / js: 形态），无需探针。」
> 而同一时刻日志里 `JS_PROBE site=demo_js ok=true fetches=2` 已经跑出来了。
> 这是**把「还没跑完」当成「没有这类源」**，属于会误导排障方向的错。

## 1. 根因

`_JsProbeCard` / `_LiveProbeCard` 用 `result == null` 同时表示两件事：

1. 探针跑完了，但确实没有这类站源（返回 null）；
2. 探针**还没开始/还没跑完**（状态字段仍是初始 null）。

页面只区分了「有没有 result」，没区分「跑没跑完」，于是第 2 种情况走到了第 1 种的文案。

## 2. 修法（`lib/ui/settings/site_runtime_view.dart`）

1. 新增两个运行态字段：

```dart
/// JS 探针是否正在跑。…不区分「还在跑」与「没有 JS 源」会把
/// 「正在执行」写成「这份订阅里没有 JS 站源」，是真机上真骗过人的那种错。
bool _jsProbing = false;

/// 直播探针是否正在跑（同一个坑：null 既可能是「没有直播源」也可能是「还没跑完」）。
bool _liveProbing = false;
```

2. `_probe()` 一开始把三条探针都标记为运行中，各条自己的 `try/finally` 再关掉：

```dart
setState(() {
  _probing = true;
  _jsProbing = true;
  _liveProbing = true;
});
```

3. 两张卡片按 `error → probing → null → 结论` 的顺序判定，运行态各有独立文案：

- `正在用 Dart 侧 QuickJS 跑站源脚本（req() 缺响应会自动补取后重放）…`
- `正在拉取订阅里的直播源（M3U / TXT）并解析频道…`

## 3. 测试（`test/p4_kernel_probe_view_test.dart`，11 passed）

新增两条，注入「永不完成」的 Future 来稳定复现中间态：

| 用例 | 断言 |
|---|---|
| JS 探针还没跑完时不能写成「没有 JS 站源」 | 运行中文案存在、`这份订阅里没有 JS 站源` **不存在**；放行后该文案才出现 |
| 直播探针还没跑完时不能写成「没有直播源」 | 同上口径 |

`pumpView` 增加 `liveProbe` 注入参数，页面三条探针都可替换。

## 4. 真机取证（APK 2289，SM-W9025 内屏 707×823 dp）

| 状态 | 界面 | 证据 |
|---|---|---|
| 探针运行中（进入页面后约 2–4 秒） | JS 卡「正在用 Dart 侧 QuickJS 跑站源脚本…」；直播卡「正在拉取订阅里的直播源（M3U / TXT）并解析频道…」 | `p4_30_probe_running_states_2289.png` |
| 探针结论 | `demo_js 已由 Dart 侧 QuickJS 执行成功：homeContent 返回：{"class":[{"type_id":"demo",…}]… （Dart 侧补取并重放 2 次）`；直播卡回到「这份订阅里没有直播源（lives 为空）」 | `p4_31_probe_conclusions_2289.png` |

日志（`p4_32_probe_log_2289.txt`）：

```
JS_PROBE site=demo_js    ok=true  fetches=2 action=homeContent detail=homeContent 有返回 · 分类 demo 2 条
JS_PROBE site=demo_js_b  ok=true  fetches=2 action=homeContent detail=homeContent 有返回 · 分类 demo 2 条
JS_PROBE site=file_axios_min ok=false fetches=0 action=homeVod detail=homeContent 报错：{"__error":"缺少方法：homeContent"}
```

APK **2288**（只修 JS 卡）：`40,108,604 B` / `899986F8…374C`；
APK **2289**（JS + 直播两卡都修，装机版）：`40,108,448 B` / `EF6BF58F…C509`。

## 5. 顺带确认的事实

同一页上 JS 探针的结论本身是可信的，且**分类探针拿到了内容**：
`homeContent 有返回 · 分类 demo 2 条` —— 说明 JS 站源的 `homeContent → class` 链路可用，
分类接口（`categoryContent`）有真实 tid 可用；此前 P4 分类探针的 PARTIAL 是真实公网站源 home 返回空
`class: []` 导致的，不是解析器问题。

## 6. 结论

- **PASS**：运行态与结论态在真机上可区分；运行态不再断言「没有这类站源」；两条新单测锁住回归。
- **PARTIAL**：运行态文案无法精确到「当前第几个站源」（探针是整批跑的，结论才带 siteKey）。
- **NOT TESTED**：订阅里 JS 站源很多（>8）时的探针耗时与中途退出行为。
