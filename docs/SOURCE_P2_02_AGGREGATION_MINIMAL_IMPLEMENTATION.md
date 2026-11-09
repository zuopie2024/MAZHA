# SOURCE-P2-02 聚合搜索最小闭环实施

> 目标：用户搜一次 → 多个真实站源并发搜 → 每条结果都知道自己来自哪里 → 点进去不串站 → 去重不丢来源 → 播放上下文不丢。
>
> 本阶段只做**最小闭环**，首批 8 个实际参与源，不扩到 48。

## 0. 基线核对

| 项 | 值 |
| --- | --- |
| 代码基线 | `318d328`（探针七阶段） |
| 审计提交 | `bd1035e`（P2-01 搜索能力分级） |
| 设备 | SM-W9025 / `RFCX61NMQQM`，内屏 1856×2160 |
| 基线 APK | 16,972,551 B / `51246C2D…702C` |
| 本阶段 APK | **17,010,135 B / `CA9FDF4C2A1560D569B5AE73D18342EBCFAA1150E3C2C2E26135F1E1C3138235`** |

## 1. 实施前代码现状（先看不重写）

| 问题 | 事实 |
| --- | --- |
| 搜索页如何触发 | `SearchView._search()` → `aggregateSearchProvider(keyword)`，400 ms 防抖；`HomeView` 的长按换源同用此 provider |
| 参与源如何筛 | 旧实现 `searchableSitesProvider.take(24)`，纯按订阅顺序截断，与"能不能搜到"无关 |
| 31 searchable vs 24 参与 | 差 7 个源被 `take(24)` 直接丢掉，且 UI 不告知 |
| quickSearch 调用 | 走内核 `CatVodEngine.search()`：先 `quick=true` 25 s，空才 `quick=false` 重试；成功路径不打日志 |
| normal 重试 | 同上，仅在 quick 空时才发生，无独立超时/状态 |
| 结果模型 | `AggregateHit{site, vod}` 只有站源对象，没有版本、没有原始结果包装，`Vod` 里没有 `sourceKey` |
| 进详情 | 海报 `GestureDetector` 里直接 `DetailView(siteKey: hit.site.key, vodId: hit.vod.vodId)` |
| 详情定位 Spider | `DetailView` → `detailProvider(DetailQuery(siteKey, vodId))` → `repo.detail(siteKey, ids)`，内核按 siteKey 选 Spider |
| 线路/选集恢复 | 由 `DetailView` 的 flag + episodeId 持有，播放页再传给 `playerProvider` |
| 并发/取消/超时 | **旧实现只有 `Future.wait` + 每源 12 s，无整体预算、无取消、失败静默** |

结论：旧的"聚合"其实是一次性并发打 24 个源、谁也说不清状态。本阶段补的是**协调器 + 来源身份 + 状态可视化**。

## 2. 来源身份模型

`lib/catvod/aggregate_models.dart`

```dart
@immutable
class AggregateHit {
  const AggregateHit({required this.site, required this.vod, this.configVersion = ''});
  final TvBoxSite site;
  final Vod vod;
  final String configVersion;      // 该命中所属订阅版本，用于"旧结果不回错源"
  String get sourceKey => site.key;
  String get sourceName => site.name;
  String get vodId => vod.vodId;   // 原站原始 id，路径式（/voddetail/xxx.html）也原样保留
  String get identity => '$sourceKey|$vodId';
}
```

兼容性：

- 原来 `catvod_providers.dart` 里定义的 `AggregateHit` 被删除，改为 `export` 这一个 —— 现有 `detail_view.dart` 等调用方 import 不用改。
- 序列化：`AggregateHit` 不落盘、不进路由参数（详情页只收 `siteKey/vodId/vodName`），因此无缓存兼容负担。
- 与 P2-01 结论对齐：身份 = `sourceKey + vodId`，**不同站的相同 vodId 不冲突**（`identity` 不同）。

`TvBoxConfig.configVersion`（`lib/config/tvbox_config.dart`）：FNV-1a 32 位，输入是全部 `key|api|searchable;` 拼接，站点增删/换 api 都会变。搜索时把版本写进每条命中。

## 3. 搜索协调器

`lib/catvod/aggregate_search_coordinator.dart`

| 能力 | 实现 |
| --- | --- |
| 并发 | `concurrency = 6`（真机 8 源 9.5 s 跑完，未触顶） |
| 单源超时 | `perSourceTimeout = 9 s` |
| 整体预算 | `overallBudget = 15 s`：到点把仍在 `searching` 的源标 `timeout / BudgetExceeded`，**先发一帧完整结果再关流**，不等慢源 |
| 失败隔离 | 每源独立 try/catch；`TimeoutException → timeout`，其它 → `failed`（带 `errorType`） |
| 空 vs 需授权 | 空列表且 `requiresLogin`（`ext` 含 `Cloud-drive`）→ `needsAuth`，否则 `empty` |
| 取消 | 新会话把 `_active` 指向新 id，旧 worker 的 `alive()` 全部为 false，结果丢弃 |
| 增量 | 返回 `Stream<SearchSession>`，每源完成即 emit 一帧（`done=false`），最后一帧 `done=true` |
| 状态 | `notParticipating / searching / hasResults / empty / timeout / failed / needsAuth` 七态 |

会话对象 `SearchSession` 提供 `count(status)`、`ranked`（有结果按条数降序）、`hitsOf(sourceKey)`、`statusSummary`。

## 4. 参与策略

`catvod_providers.dart` 的 `kAggregateFirstBatch`（12 个，按 P2-01 的 A/B/C 证据挑）：

玩偶、Dm84、海绵、视界、新6V、多多、MTV1、吃瓜、AiDj、奶酪、光影、dr_兔小贝。

`aggregateSourcesProvider` = 这 12 个 **∩** `searchable==1` → 当前订阅里实际 **8 个**（AiDj、Dm84、新6V、光影、海绵、玩偶、视界、奶酪）。

未进白名单的 40 个源**不参与**，也不显示成"无结果"；`notParticipating` 是独立状态，状态行里单独计数。

## 5. 去重与来源保留

`groupAggregateHits()`：

- 归并键 = `normalizeTitleKey(title) + '|' + year`；`normalizeTitleKey` 去空白/全角空格/书名号括号并转小写。
- **缺年份不与任何已知年份合并**（保守策略：宁可多留一条，也不错误合并）。
- 同名同年的多个来源合成一个 `SearchGroup`，组内 `hits` 保留**全部**来源与各自 `vodId`。
- 同名不同年 / 同 id 不同源均不会被覆盖。

UI：网格仍按"当前选中源"展示（保持原视觉结构），多来源的条目在标题右侧显示 `N 源` 角标；点击弹来源选择表，列出「源名 · 备注 · 原始 id」。

## 6. 详情回源与播放上下文

```dart
void _openHit(AggregateHit hit) {
  final version = ref.read(subscriptionProvider).value?.configVersion ?? '';
  if (isHitStale(hit, version)) { /* 提示「订阅已更新，这条结果已失效，请重新搜索」并 return */ }
  final args = detailArgsOf(hit);           // ({siteKey, vodId, vodName})
  Navigator.push(DetailView(siteKey: args.siteKey, vodId: args.vodId, vodName: args.vodName));
}
```

- **不读全局当前站源**：`siteKey` 只来自命中自身。
- 订阅版本不一致的旧命中直接拦下，不静默进错源。
- 详情页之后的线路/选集/播放和原来完全一致（`detailProvider` → `playerProvider`），未改。

## 7. 日志

每源一行 + 每会话一行，只含来源、关键词、版本、耗时、状态、条数、错误类型：

```
AGG search sid=1 src=视界(🌸茉莉┃多线) kw=黑色五叶草 第二季 ver=497e334e dur=705ms status=hasResults n=2
AGG summary sid=1 kw=黑色五叶草 第二季 ver=497e334e src=8 hit=2 empty=3 timeout=1 fail=2 auth=0 n=3 ms=9505
```

关键词截断 40 字；**不打 Cookie / Token / 密码 / 授权头**（有单测守卫）。

## 8. 自动化测试

`test/aggregate_search_coordinator_test.dart` — **17 例全过**：

多站命中（每条带来源身份）、部分命中、单源超时不影响他人、单源异常不影响他人且带 `errorType`、新关键词作废旧会话、网盘源空结果记 `needsAuth`、同名多源合并保来源、同名不同年不合并、缺年份不合并、不同源同 vodId 不冲突、标题归一化、订阅版本失效拦截、结果→详情参数只取自身、按来源取回各自结果（不串源）、整体预算到点保留已完成结果、七态计数摘要、日志不含敏感词。

## 9. 真机验证（内屏 1856×2160）

| 步骤 | 结果 | 证据 |
| --- | --- | --- |
| 搜索「黑色五叶草 第二季」 | 8 源参与，`hit=2 empty=3 timeout=1 fail=2`，3 条结果，9505 ms（Dm84 单源 9 s 超时被隔离） | `S1_results.png`、`aggregate_run.log` |
| 状态行 | 「2 源有结果 · 3 无结果 · 1 超时 · 2 失败」+ 重试 | `S1_results.png` |
| 签名条 | 「🌸茉莉｜多线 2」「👽玩偶哥哥 2」 | `S1_results.png` |
| 多来源角标 | 「北境往事」标题前显示 `2 源` | `S1_results.png` |
| 来源选择表 | 黑色五叶草第二季 · 2 个来源：玩偶 `/voddetail/132347.html`、茉莉 `93964` | `S2_source_sheet.png` |
| 选「茉莉」→ 详情 | `detail[视界] ids=[93964] -> 6904B`，标题/年份/简介完整 | `S3_detail_shijie.png`、日志 |
| 详情 → 播放 | `player[视界] flag=FF有广 id=https://…index.m3u8@ffm3u8@黑色五叶草第二季@01`，返回 920 B | `S4_player_shijie.png`、日志 |
| 超时不等于空结果 | 全源超时时文案为「没有命中；其中 8 个源超时或失败，不代表这些源没有这部片」 | 快速复测截图（会话 sid=2） |
| 玩偶（网盘链路） | 搜索命中 1 条，详情 id 为路径式 `/voddetail/132347.html` | `S2_source_sheet.png` |

补充事实：会话 sid=2 在**后台探针占用同一 Spider 线程**期间发起，8 源全部 9 s 超时——那是线程被 7 阶段探测占满所致，不是协调器缺陷；重启后 sid=1 恢复 9.5 s 完成。这条限制写进 §10。

## 10. 限制与未做

1. **只在首批 8 源上验证**，其余 40 源按 `notParticipating` 处理，未做全量接入。
2. 内核 `searchContent` 无页码参数 → 聚合结果**无分页**，只取各源第一页。
3. 部分源需站点侧前置条件（海绵要验证码、玩偶 `playerContent` 需更多上下文），本阶段只保证"来源与 id 不串"，不修站点。
4. UI 只加了状态行、`N 源` 角标、来源选择表与重试，未改页面结构与 Material 3 视觉。
5. 未接 TMDB、未改夸克/网盘直链/播放器/导航。

## 11. 交付清单

| 类型 | 文件 |
| --- | --- |
| 新增 | `lib/catvod/aggregate_models.dart`、`lib/catvod/aggregate_search_coordinator.dart` |
| 修改 | `lib/config/tvbox_config.dart`（configVersion）、`lib/providers/catvod_providers.dart`（白名单/协调器/会话流）、`lib/ui/search/search_view.dart`（状态行/角标/来源表/回源） |
| 测试 | `test/aggregate_search_coordinator_test.dart`（17 例） |
| 证据 | `docs/evidence/source_p2_02/{S1_results,S2_source_sheet,S3_detail_shijie,S4_player_shijie}.png`、`aggregate_run.log` |

静态分析：`flutter analyze lib` → **168 issues / 0 error / 0 warning**（低于基线 169）。
回归测试：协调器 17 + 播放器/导航既有 80 → **97 全过**。
