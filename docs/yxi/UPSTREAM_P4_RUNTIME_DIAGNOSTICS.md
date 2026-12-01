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

## 5. 产物

- `flutter analyze lib --no-pub`：**0 error**（303 issues 均 warning/info）
- APK **2200**：`39,210,446 B` / `SHA-256 EBBAFB299C5C92EB6BE0BE6D5154A431C15C61596E6547B977C6270187DA4D0A`，装机 Success

## 6. 如实标注

- JS 站源当前在矩阵里标为「可执行（runnable=true，依赖 quickjs）」，但**外部 runtime 模块是否真的装了**只有原生探针知道，本页没有接那个探针 → JS 真实可执行性 **PARTIAL**。
- 诊断页不做修复动作（不下载模块、不改订阅），只解释原因。
