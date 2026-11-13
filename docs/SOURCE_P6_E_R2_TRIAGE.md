# SOURCE-P6-E-R2 三个异常站源定点诊断（JPan / cc / ZPan）

基线：`main @ 5c94524`，工作区 clean，订阅「豆豆 | 片单」保持原样（未增删改）。本批**未修改任何代码**，仅完成诊断，原因见第 4 节。

## 1. 审计阶段的既有结论（对照材料，非本批结论）

`docs/SOURCE_P6_E_SOURCE_AUDIT.md:42-44`：

| 站源 | siteKey | 类型 | 搜索实测 |
| --- | --- | --- | --- |
| 🦋易搜┃四盘 | `JPan` | csp(JS) | FAIL `PlatformException` 5605ms |
| 请勿信视频中任何广告 | `cc` | csp(JS) | FAIL `PlatformException` 4636ms |
| 🎈盘搜┃四盘 | `ZPan` | csp(JS) | FAIL `PlatformException` 5885ms |

三者都是 `csp_*`（JS 站源），失败耗时都在 4.6–5.9s，说明**脚本确实被加载并执行了**，异常发生在执行期而不是加载期。

## 2. 本批实测（SM-W9025，现有订阅）

### 2.1 聚合搜索里已经看不到它们

```
AGG summary sid=1 kw=friends … src=31 hit=6 empty=11 timeout=0 fail=0 busy=0 isolated=0 unhealthy=13 auth=1 n=99 ms=11877
```

`unhealthy=13` —— 这三个源仍处在 P6-E 记录下来的健康冷却窗口内，聚合调度**按设计不再请求它们**（P6-E-R1 的准入逻辑生效）。因此"再搜一次看异常"无法复现，属于健康管理的正确行为，不是缺陷。

### 2.2 从站点列表单独进入 JPan，抓到真实行为

操作：长按「点播源」→「切换播放源」→ 搜站点名 `JPan` → 点「🦋易搜┃四盘」。

结果：**弹出 Android 原生对话框**（截图 `docs/evidence/source_p6_e_r2/p6e_r2_jpan_dialog.png`）：

```
选择任意网盘扫码后即可播放
  夸父扫码登录
  优汐扫码登录
  嘟嘟扫码登录
  [取消]
```

同时 `adb logcat -s flutter:V` 中**没有任何 `PlatformException` 或 Dart 堆栈**——异常不经过 Dart 的 `FlutterError` 通道。

### 2.3 由此可以确认的两点

1. 这个对话框不是 MAZHA 的 Dart UI（我们只有 `showQuarkTvLogin` 一个夸克登录页，见 `lib/ui/pan/quark_tv_login_view.dart:655`），它是**站源 jar 自己调起的原生 Dialog**（与 P5-6 阶段的判断一致：三大网盘扫码弹窗来自 jar，不在 Dart 侧）。
2. jar 调起 Dialog 需要一个 Android `Activity`/UI 上下文。**搜索发生在后台并发的 csp 调用里，没有前台 Activity 可挂载对话框**，这个调用就会在平台通道上失败——这与"搜索期 5s 左右抛 `PlatformException`、而点进站点却能弹窗"的观测一致。

## 3. 三个源的关系（不合并结论）

- `JPan`（🦋易搜┃四盘）、`ZPan`（🎈盘搜┃四盘）都是「四盘」类网盘搜索源，行为高度相似（都弹同一组「夸父/优汐/嘟嘟」扫码项）；
- `cc`（请勿信视频中任何广告）同为 csp 源但业务不同，**没有证据表明它与前两者同因**。

按纪律，本批**不把三者合并成一个公共问题**；目前只有 `JPan` 拿到了直接证据，`cc`、`ZPan` 仍缺各自的复现。

## 4. 为什么没有进入修复阶段（阻断原因，如实）

要修复，必须先判断是「公共桥接缺陷」还是「单源脚本问题」，而这需要**该源在搜索期抛出异常时的完整堆栈**。当前拿不到，具体阻断：

1. **源被健康系统拦在门外**：三个源都在冷却期内，聚合搜索不会请求它们；要复现只能等冷却到期（30 分钟，P6-E-R1 刚把窗口从 24h 收到 30min），或改动健康记录——后者需要改 `source_health` 的持久化数据（等于绕过刚验证过的机制），本批不做。
2. **Dart 侧没有堆栈**：单独进入 JPan 只看到 jar 的原生对话框，`flutter` 日志为空。`PlatformException` 是在 Dart↔平台通道边界被 catch 后转成状态字符串的，原始 Java 堆栈需 `adb logcat` 全量抓（含 `System.err`/`AndroidRuntime`）才能拿到，而这条路径只有在"搜索期调用"时才触发。
3. **`spider/` 里没有这三个源的源码**：订阅是远程 `csp` 脚本，脚本在运行时下载；本机 `spider/` 只有内置 jar，改不到这三段 JS 的调用点。

在缺少堆栈的情况下改代码，只能靠猜，属于任务书明确禁止的做法。

## 5. 建议的下一步（需你确认其一）

- **方案 A（推荐，不改代码）**：等这三个源冷却到期（≤30 分钟）后，用现网再跑一次聚合搜索，同时 `adb logcat -v time > full.log` 抓全量（不过滤 tag），拿到 `PlatformException` 前后 50 行与 Java 侧异常；据堆栈再判定公共桥接还是单源脚本。
- **方案 B（改一行、可回退）**：临时给 `AggregateSearchCoordinator` 加一个 debug 开关，把 `PlatformException` 的 `details`/`stacktrace` 打进日志（不改变调度语义），重跑一次拿到堆栈后回退该开关。该改动只影响日志，可作为独立小提交。
- **方案 C**：若你确认这三个源属于"网盘类、需要扫码授权才能出结果"，可直接按 `NOT_SUPPORTED` 归档（与 `MDrive` 同类：需要登录态），不再投入修复。

## 6. 本批交付状态

| 项 | 状态 |
| --- | --- |
| 根因报告 | PARTIAL：`JPan` 有直接证据（jar 原生扫码对话框 + 搜索期无 Activity 上下文）；`cc`、`ZPan` 未取证 |
| 代码修复 | 未做（无堆栈，按纪律不猜改） |
| 自动化测试 | 未新增；P6-E-R1 的 16 条与回归 36 条未受影响（本批无代码改动） |
| 真机验收 | NOT_TESTED（初始化/首页/分类/详情/选集/播放均未逐项测，因修复未开始） |
| 工作区 | clean（本批只新增本诊断文档与一张截图） |
| 保护范围 | `android/`、`pubspec.yaml`、`spider/`、健康管理与聚合逻辑均未改动 |
