# 当前订阅源全局隔离：现状审计（B2 · P0）

- 基线：`092cebb`（B 阶段收口） · 设备 `versionCode=2036`
- 审计对象：订阅 → 配置解析 → 站点/搜索/详情/播放/观看记录 的整条数据通路
- 结论一句话：**启动曾把最多 8 条订阅合并成一份配置交给全应用**，只有「换源面板」读了单源；其余页面全部吃合并结果，因此「当前源」在产品语义上并不存在。

## 1. 审计方法

1. `git grep` 全部 `parsedConfigProvider` / `subscriptionProvider` / `searchableSitesProvider` / `aggregateSourcesProvider` 的读取点；
2. 从 `lib/main.dart` 的启动顺序往下追，确认谁在启动阶段触发解析；
3. 逐个页面核对它的数据来源（首页、站点页、详情、搜索、观看记录、我的）；
4. 对每个读取点判定它应该属于「全局业务数据」还是「订阅管理展示」。

## 2. 审计结果（改前）

| 位置 | 改前行为 | 性质 |
| --- | --- | --- |
| `lib/providers/catvod_providers.dart:46-136` | `parsedConfigProvider` 把 activeUrl 排首位后**最多解析 8 条并 `TvBoxConfig.merge()`** | 全局业务数据源 = 合并结果 |
| `lib/providers/catvod_providers.dart:146-158` | `activeSubscriptionConfigProvider` 另解析一次当前源 | 只被换源面板用 |
| `lib/providers/catvod_providers.dart:162` | `subscriptionProvider` 由 `parsedConfigProvider` 派生 | 连锁污染 |
| `lib/providers/catvod_providers.dart:242` | `searchableSitesProvider` 由 `subscriptionProvider` 派生 | 搜索范围 = 全部源 |
| `lib/providers/catvod_providers.dart:419` | `aggregateSourcesProvider` 由 `searchableSitesProvider` 派生 | 聚合搜索跨全部源 |
| `lib/ui/home/home_view.dart:45` | 首页分类/站点来自合并配置 | 站点混合展示 |
| `lib/ui/home/home_view.dart:149` | 首页「来源」sheet 来自合并配置 | 同上 |
| `lib/ui/home/home_view.dart:164` | 首页站点切换来自合并配置 | 同上 |
| `lib/ui/site/site_view.dart:149` | 站点页线路来自合并配置 | 同名站点可互相覆盖 |
| `lib/ui/detail/unified_open.dart:28` | 详情入口按合并配置找站点 | 站点身份不唯一 |
| `lib/ui/mine/mine_view.dart:71` | 我的页统计来自合并配置 | 统计口径 = 合并 |
| `lib/ui/shell/source_sheet.dart` | 读 `activeSubscriptionConfigProvider`（单源） | 唯一正确的一处 |
| `lib/main.dart:58-61` | 启动只 `load()` 订阅列表/外观/播放设置/观看记录 | 启动阶段没有「恢复当前源」 |
| `lib/providers/history_providers.dart` | `WatchRecord` 无订阅源归属，`key` 仅 `siteKey|vodId|…` | 跨源同名会合并 |

## 3. 三个派生问题

### 3.1 启动即全量解析

`parsedConfigProvider` 一旦被任意页面 watch（首页第一帧就会），就会**立刻**开始解析最多 8 条订阅。于是：

- 启动后必然出现「全部源合并」的一次解析，即便用户只想看当前源；
- 合并解析耗时被算进首屏（真机 `site.initialize` 之后 30–60 s 才稳定）；
- 已有 3 条订阅时，`merge()` 去重还会让「同名站点先到者胜」，掩盖站点身份。

### 3.2 当前源并非唯一事实

「当前使用源」只体现在 `subscriptionListProvider.activeUrl` 和换源面板的副标题上；其余页面并无「当前源」概念，因此切换源时**只能靠 invalidate 让合并配置重算**，页面在重算期间仍显示旧合并结果，切换不具备原子性。

### 3.3 观看记录没有归属

`WatchRecord.key` 不含订阅源，`findEpisode()` 靠 key 字符串命中：两个源里同名同 `vodId` 的影片会落到同一条记录，切换源后继续播放可能用错源。

## 4. 需要补齐的能力清单

1. 唯一当前源状态对象（url / sourceKey / 配置 / 站点 / 阶段 / 版本号）；
2. `switching → loading → ready/failed` 状态机，切换原子、旧结果作废；
3. 所有业务页面改吃当前源，管理页仍可展示全部；
4. 观看记录增加 `sourceKey` 归属、按源过滤、续播还原原源上下文；
5. 切换源时取消旧源未完成的搜索任务；
6. 启动路径只恢复当前源，不做任何「为了统计」的全量解析。

## 5. 与后续文档的关系

- 实施与代码变更见 `ACTIVE_SUBSCRIPTION_GLOBAL_ISOLATION_FIX.md`；
- 性能侧（52 s 输入延迟）见 `B2_MAIN_ISOLATE_PERFORMANCE_AUDIT.md` / `_REPORT.md`；
- 真机证据在 `docs/evidence/source_p7_b2_isolation/`。
