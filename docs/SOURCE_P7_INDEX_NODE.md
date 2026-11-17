# P7 · 多仓索引节点的语义修复（任务 E）

代码提交：`fb81f38`（索引语义 + 汇总口径），随后 `catvod_repository.dart` 把汇总行改为**无条件**输出。

## 1. 问题

`storeHouse` 多仓根节点只有 93 个子仓库地址，没有 `sites`。旧实现用「有非空 sites」判定配置，
于是这个完全合法的索引入口被写成：

```
SOURCE_03_C node depth=0 fmt=urlsIndex ok=false sites=0 child=93
err=配置里没有 sites（不是 TVBox 订阅）
```

用户侧表现为「订阅解析失败」，而实际只是**索引**。

## 2. 语义拆分

`lib/config/subscription_crawl.dart`：

- `SubscriptionNode.index`：`storeHouse` / `urls` / 导航页 → `index: true`，`error: null`（没有 sites 属正常）。
- 真失败只剩两种：既没有 sites、也没有可递归子地址；或内容既不是配置、也没有链接。
- `SubscriptionCrawlResult` 新增：
  - `discoveredChildren`：去重后的子仓库地址数（本轮看到多少个）
  - `childOk` / `childFailed`：已抓子仓库的成功/失败数
  - `skippedChildren`：被 `maxNodes`/预算截断、**没轮到**的子仓库数（不算失败）
  - `indexNodes`：索引节点列表
  - `summaryLine`：`nodes=… fetched=… sites=… deps=… index=… child=… child_ok=… child_fail=… skipped=…`

子地址循环改为「先登记 discovered，再判断 visited」，这样截断数量才可计算；`visited` 仍保证
环形引用只抓一次。

## 3. 汇总行无条件输出

`lib/catvod/catvod_repository.dart`：`crawl.nodes` 非空就打印 `SOURCE_03_C <summaryLine>`，
并对每个索引节点额外打印

```
SOURCE_03_C index_node depth=0 child=93 url=https://cdn.jsdelivr.net/gh/25175/tvyuan@master/tvbox_multi.json
```

理由：以前汇总行写在 `if (crawl.isValid)` 里，一旦本轮没合并出站点（预算被慢子仓吃光），
日志就只剩零散节点行，无法区分「索引正常但预算不足」和「配置真的坏」。

## 4. 真机验证（W25，versionCode 2032）

成功合并一轮：

```
SOURCE_03_C nodes=5 fetched=4 sites=364 deps=203 index=1 child=92 child_ok=3 child_fail=1 skipped=88
SOURCE_03_C index_node depth=0 child=93 url=https://cdn.jsdelivr.net/gh/25175/tvyuan@master/tvbox_multi.json
```

预算被慢子仓吃光的一轮（同一入口）：

```
SOURCE_03_C nodes=2 fetched=1 sites=0 deps=0 index=1 child=92 child_ok=0 child_fail=1 skipped=91
SOURCE_03_C index_node depth=0 child=93 url=https://cdn.jsdelivr.net/gh/25175/tvyuan@master/tvbox_multi.json
```

对照修复前：`ok=false … err=配置里没有 sites（不是 TVBox 订阅）`。

证据：`docs/evidence/source_p7_runtime/device_index_node_2032.txt`。

说明两点：

1. `child=92` 而根节点 `child=93`：有 1 条子仓库地址重复，`discovered` 去重后为 92。
2. 第二轮 `sites=0` 是**预算截断**（`skipped=91`），不是配置错误；这类情况在 UI 上仍会走
   「本轮没解析出站点」的兜底路径，属下一步要改的提示文案（见第 6 节）。

## 5. 测试

`test/subscription_index_node_test.dart`：

- `storeHouse` 根节点 `index=true`、`ok=true`、`children=2`、`childOk=2`、`skipped=0`
- `maxNodes: 1` → `discovered=2`、`skipped=2`、`childFailed=0`，且 `summaryLine` 含 `index=1`/`skipped=2`
- 既无 sites 也无子地址 → `index=false`、`ok=false`、错误文案含「既没有 sites」

`flutter test test/subscription_index_node_test.dart test/subscription_crawl_test.dart` → 19 passed。

## 6. 未完成 / 下一步

| 项 | 状态 |
| --- | --- |
| 索引节点不再误报失败 | PASS（日志 + 单测 + 真机） |
| 子仓库成功/失败/截断计数 | PASS |
| UI 层按「索引 + 截断」给出专用提示（当前仍显示通用解析失败） | NOT_TESTED / 待做 |
| 用提高预算换取更多子仓 | 未做（任务明确禁止无限扩大预算） |
