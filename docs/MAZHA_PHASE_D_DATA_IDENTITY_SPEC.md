# 阶段 D 数据身份规范（D0）

> 状态：草案已落地为代码（`lib/data/data_identity.dart`）+ 21 例单测。
> 本文是**规则先行**的那份：任何迁移代码都必须按这里写的判定做事，改规则先改本文。

## 0. 一句话结论

MAZHA 的数据身份 = **「类型 + 作用域 + 本地标识」三段式字符串**（`kind:scope:local`），
**不用片名做身份、不用订阅 URL 做永久身份**；历史记录的 `WatchRecord.key` 保持原样不动，
来源只增补 `origin` 字段。

## 1. 五类身份

| 数据 | 身份串 | 说明 |
|---|---|---|
| 观看记录 / 收藏 | `watch:<siteKey>:<vodId>` · `favorite:<siteKey>:<vodId>` | 站点 key + 该站点内的影片 id。同一部片在两条订阅里 = **两个身份**，不合并 |
| 网盘文件 | `pan:<provider>:<fid>` | 夸克 `pan:quark:<fid>`、阿里 `pan:aliyun:<fid>`；provider 进作用域，避免同名 fid 串台 |
| 订阅 | `subscription:<normalizedUrl>:` | URL 归一化（小写 scheme/host、去 fragment、去尾 `/`）后再指纹（sha256 前 12 位）用于**人读与比对**，但身份仍记录全长 URL |
| 单文件站源 | `singleFile:<url>:` | 同上 |
| 设置 | `setting:<key>:` | 键名就是 prefs 键 |

为什么订阅身份要记全长 URL 而不是指纹：指纹会随站点集合变化（多仓换源），URL 变更是
「一条新订阅」，需要人能看懂；指纹只作为**辅助判据**（见 §3 rebind）。

## 2. 不得违反的四条

1. **不得只按片名合并**：`looksLikeSameTitle()` 只用于界面提示，永远不参与合并判定。
2. **不得用 URL 当永久身份**：订阅换地址后，旧记录的 `origin` 会变成「历史来源」，
   它不是身份，只是溯源信息。
3. **不得替换既有历史 key**：迁移只写 `origin` / `originPrev` / `rev`，`key` 原样保留
   （单测 §十场景⑩ 断言 key 与片名都不变）。
4. **不得清空或覆盖旧数据**：迁移前把原始 JSON 备份到 `watch_history.migration_backup.v1`。

## 3. A4-MIGRATION 判定规则

输入：当前 `watch_history` 记录（`key/siteKey/origin`）、已知订阅集合（`url` + 站点 key 集合）、
当前迁移版本号。输出每一行的判定：

| 判定 | 条件 | 动作 |
|---|---|---|
| `alreadyOk` | `origin` 指向当前订阅列表里的某条 | 不动 |
| `fill` | `origin` 为空，且**恰好一条**订阅含该 `siteKey` | 写入该 URL |
| `rebind` | 原地址已不在列表，但 `siteKey` 在当前订阅里**唯一命中**；或原地址仍在列表且站点集合指纹一致 | 写入新 URL，旧值塞进 `originPrev` |
| `ambiguous` | 多条订阅都有该 `siteKey` | **不写**，留给人看 |
| `unmatched` | 当前订阅里没有该 `siteKey`，或记录本身没有 `siteKey` | **不写**，留给人看 |

配套约束：

* **幂等**：`apply` 只在 `origin` 与目标值不同时写，第二次运行返回 `changed=false`（⑨）。
* **可回滚**：写前备份原始 JSON，写后记录 `data_migration.v1{originMigrationRev, appliedAt, rows}`。
* **不删记录**：`apply` 输出长度恒等于输入长度（⑩）。
* **仍能显示来源**：`history_card.dart` 使用的 `originLabelOf()` 对旧记录返回 null（整行不渲染），
  对新记录返回 host。

## 4. 十场景测试矩阵（`test/watch_migration_and_qr_test.dart`）

| # | 场景 | 断言 |
|---|---|---|
| ① | 无 origin + 唯一命中 | `fill`，`toOrigin` 正确，计划阶段 rev 不变 |
| ② | origin 已指向当前订阅 | `alreadyOk`，`hasWork=false` |
| ③ | 订阅换 URL（站点指纹/唯一命中） | `rebind` 到新地址 |
| ④ | 站点 key 变了 | `unmatched`，不写 |
| ⑤ | 同名不同片 | 各自按 siteKey 判定，不按片名合并 |
| ⑥ | 多源同片 | `ambiguous`，不自动合并 |
| ⑦ | 记录缺 siteKey | `unmatched`，不按片名兜底 |
| ⑧ | 有歧义时 apply | 一条都不改，不写 `origin` |
| ⑨ | 重复迁移 | 第二次 `changed=false`；首次写入 `origin` 且 `rev=2` |
| ⑩ | 中途失败恢复 | 记录数、key、片名不变，只动 origin |

## 5. 已知限制（必须如实写进报告）

* 迁移只能对**已解析过的订阅**做判定：`_subscriptionShapes()` 只喂当前 active 源与单文件站源，
  未解析过的订阅不参与匹配（宁可 `unmatched`，也不猜）。
* 站点集合指纹依赖解析结果；多仓递归后 siteKeys 会变，指纹判据因此主要用于「同一地址、站点变化」。
* `ambiguous` / `unmatched` 目前只在「数据与同步 → 观看记录来源迁移」里显示计数，
  没有逐行人工确认 UI（下一步再做）。
