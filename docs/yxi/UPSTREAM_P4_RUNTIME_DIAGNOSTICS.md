# P4 收口：站源运行时诊断页（解决「首页加载失败」没有任何解释）

- 这一块不移植上游 UI，而是把上游机制的真实限制**摆到界面上**：JS 源要外部 runtime 模块、Python 没有通道、jar 源要订阅声明 spider jar。
- 落地：`lib/ui/settings/site_runtime_view.dart`、`lib/ui/mine/mine_view.dart` 新增入口「站源运行时诊断」、`test/p4_site_runtime_view_test.dart`（3 条）

## 1. 数据来源（没有任何新猜测）

全部用既有 `lib/catvod/runtime_capability.dart`：

- `runtimeMatrixOf(TvBoxConfig)` 逐站源判定 `SourceRuntime`（jar / javascript / pythonMissing / cmsHttp / liveStream / unknown）、`runnable`、`reason`
- `RuntimeMatrix.counts` / `runnableCount` / `blockedCount` / `jarPresent` / `jarUrl`

页面只是把这些字段渲染成人话，并新增一个翻译函数：

```dart
String runtimeReasonText(RuntimeCapability item) => switch (item.reason) {
  'no-python-runtime' => '缺 Python 运行时，当前内核没有这条通道',
  'jar-missing' => '订阅没有声明 spider jar',
  'unknown-api-shape' => 'api 形态认不出（不是 csp_/js/py/http 站点）',
  _ => item.reason.isEmpty ? '原因未记录' : item.reason,
};
```

约定：**不新增原因码**；未知码原样显示，便于一眼看出漏翻译，而不是显示空白。

## 2. 页面内容

1. 汇总卡：`共 N 个站源 · 可执行 X · 不可执行 Y` + jar/JS/Python/CMS/直播/未知 六个计数胶囊 + spider jar 声明状态。
2. 「运行时的真实约束」四条：JS 需 `com.fongmi.runtime.quickjs` 外部模块包、Python 无通道、jar 需 `csp_` + spider 声明、JS 脚本落盘 6 小时并在断网时优先用旧缓存。
3. 「逐个站源」：站点名 + 运行时标签 + 状态/原因 + api 片段（超 56 字截断）。

## 3. 真机结果（APK 2200）

`SM-W9025` 内屏 1856×2160 / 420dpi，订阅为 51 站源的真实配置：

- 汇总正确：`共 51 个站源 · 可执行 51 · 不可执行 0`，`jar 47 / JS 4 / 其余 0`
- spider jar 声明被读出（地址指向订阅里的 jar 链接）
- 逐站源：`片单 | <修复夸父扫码>` / `我的云盘 | 配置` / `玩偶哥哥 | 4K弹幕` / `荐影 | 预告片` 均为 `Java Spider (jar) · 可执行`，并显示 `csp_DouDouGuard` 等真实类名

截图：`docs/evidence/upstream_p4/p4_3_site_runtime_diagnostics_2200.png`

## 4. 测试

`test/p4_site_runtime_view_test.dart` **3 passed**：

1. 原因码翻人话：可执行 / 三种已知原因 / 空原因 → 「原因未记录」
2. 诊断页渲染：标题、`共 2 个站源`、两个站点名、`可执行`、`缺 Python 运行时`、`com.fongmi.runtime.quickjs` 全部出现
3. 没有订阅时给出「先到订阅里加一份配置」的可操作提示

> 测试踩坑：页面用 `material_ui` 的 `Scaffold/AppBar`，测试必须用 **`material_ui` 的 `MaterialApp`** 才有 `MaterialLocalizations`，用 `flutter/material` 的会报 `No MaterialLocalizations found`。

## 5. 原生路由探针（本轮新增，把「JS 能不能跑」从猜测变成事实）

诊断页上方新增「原生路由探针」卡：走 `KernelRouteClient`（channel `com.m3catvod/kernel`）的 `setMode → applyConfig → probeAll → routes`，把内核真实轨道判定显示出来。

三次真机迭代记录了整条真实的因果链：

| APK | 探针表现 | 结论 |
| --- | --- | --- |
| 2200 | `内核返回 0 条路由结论` | 只读 `routes()`，内核没配置过，必然空 |
| 2205 | `内核探针回执：{"sites":0}` | 证明「空」的原因在内核侧：0 个站点被喂进去 |
| 2206 | `内核已返回 51 条路由结论：LEGACY 40 · DIRECT 11`；回执 `applyConfig={"sites":51,"kernel":0,"legacy":40,"direct":11,"unknown":0,"mode":"probe"}` / `probeAll={"sites":51,"verified":5,"kernel":0,...}` | 补上 `applyConfig(kernelConfigJson(config))` 后内核真的探完了 51 个源 |

**这条回执本身是 P4 最重要的结论**：`kernel` 轨道计数为 **0** —— 当前 51 个站源里没有一个真的由原生内核执行，40 个是 LEGACY（回落 Dart/CatVod 链路）、11 个 DIRECT（直连 HTTP）。也就是说：所谓「JS 站源能不能跑」在本机上的真实答案是「内核不接管，走的是 Dart 侧」，这正是 P4a `flutter_js` 引擎存在的意义。

证据：`p4_4b_kernel_probe_zero_sites_2200.png`、`p4_4c_kernel_probe_receipt_sites0_2205.png`、`p4_4_kernel_probe_51_routes_2206.png`

测试：`test/p4_kernel_probe_view_test.dart` **3 passed**（内核回话显示条数与轨道分布 / 空列表提示 / 抛错写「原生通道没有应答」），页面通过 `SiteRuntimeView({this.routeProbe})` 注入假探针——平台通道在 widget 测试里不会真正应答，注入是唯一能验证这条分支的方式。

## 6. 产物

- `flutter analyze lib --no-pub`：**0 error**
- APK **2200**：`39,210,446 B` / `SHA-256 EBBAFB299C5C92EB6BE0BE6D5154A431C15C61596E6547B977C6270187DA4D0A`
- APK **2206**（含原生探针 + `applyConfig` 下发）：`39,226,646 B` / `SHA-256 D21AEE0F212A2F32750F307F3E88B81C6C6C1A3D57AD973CD8B4A0929BF78B64`，装机 `versionCode=2206` / `lastUpdateTime=2026-12-01 19:34:19`

## 7. 如实标注

- 探针显示的是**内核判定**，不是「这个源一定能出数据」：`LEGACY/DIRECT` 仍然要靠 Dart 链路真的请求成功，页面不做播放验证 → 端到端 PARTIAL。
- 诊断页不做修复动作（不下载模块、不改订阅），只解释原因。

