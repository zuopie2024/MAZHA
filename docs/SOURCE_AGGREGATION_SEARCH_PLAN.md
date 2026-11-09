# 全站聚合搜索规划（SOURCE-AUDIT-01 · 规划稿）

> 本文件只做架构与实施顺序，不写实现代码，不起草 UI。

## 1. 目标

把 48 条站源从"逐站浏览"提升为"一次关键词，全站并发搜索，结果可回溯到来源"。核心不是堆并发，而是**来源身份不丢**与**单站失败不拖垮全局**。

## 2. 现有基础

| 能力 | 现状 | 位置 |
| --- | --- | --- |
| 站点表 | 48 条（`sites` + 6 条 `lives` + 0 条 `parses`） | 运行时 `TvBoxConfig` |
| 单站搜索 | 已实现 `search(site, keyword, quick)` 通道 | `catvod_api.dart` / `CatVodBridge.kt` |
| 可搜索标记 | 模型含 `searchable` / `quickSearch` 字段 | `TvBoxSite` |
| 超时 | 搜索 20000 ms | `app_config.dart:23` |
| 结果模型 | `VodItem`（含 `vodId / siteKey`） | `catvod_models.dart` |
| 详情/选集 | 已有 `detail` + `EpisodeGroup`，按 `flag` 定位 | `catvod_models.dart:76-86` |

结论：**不需要新内核**，需要一层调度与一个带来源的结果模型。

## 3. 调度架构

```
搜索页输入关键词
  ▼
SearchCoordinator（新增，Dart 层）
  ├─ 站点筛选：searchable == true 且 type != live
  ├─ 并发池：maxParallel（默认 6，可按站点健康度动态调整）
  ├─ 单站隔离：每个 site 独立 Future + 自己的 20s 超时，超时即标记并继续
  ├─ 增量回传：每完成一站就 push 一次部分结果（Stream<List<SearchHit>>）
  └─ 取消：用户改词/退出即 cancel 全部在飞请求
```

要点：

- **不并发全部 48 站**：先跑"健康站 + 基准站"，再按需扩展，避免被 48 路超时拖住首屏；
- **失败只降级该站**：单站异常写入 `SiteSearchStat{failCount, lastError}`，连续失败 2 次则本轮跳过；
- **不缓存跨站结果**：搜索结果带时效，缓存只保留站内分页。

## 4. 结果模型（来源身份保护）

```dart
class SearchHit {
  final String siteKey;      // 站源 key，必填
  final String siteName;     // 展示用
  final String vodId;        // 站内 ID，必填
  final String vodName;
  final String vodPic;
  final String vodRemarks;
  final int type;            // 站源 type，0/1/3/4/live
  final String? quickFlag;   // 是否来自 quickSearch
  final int costMs;          // 该站耗时，便于排序与诊断
}
```

硬约束：

1. `siteKey + vodId` 是后续 `detail` 的唯一入参，**不得合并去重后丢失**；
2. 去重只按 `(siteKey, vodId)` 精确去重，**不做跨站同名合并**；
3. 进入详情时携带 `flag/episodeId` 的组合仍走现有 `playerProvider(query)` 协议，不改播放链路；
4. 结果列表 UI 必须显示站源名，禁止把多站结果混排成"同一部剧的不同线路"。

## 5. 去重与排序

| 维度 | 策略 |
| --- | --- |
| 精确去重 | `(siteKey, vodId)` |
| 展示排序 | 默认「相关度 → 站源健康度 → 耗时」，相关度先用名称包含/前缀匹配 |
| 同名聚合 | 仅做**视觉分组**（同一 `vodName` 折叠成一组，展开仍按站分列），不合并数据 |

## 6. 失败与可观测

- 每站记录：发起时间、耗时、返回条数、错误类型（A–I 分类）；
- 页面底部展示「48 站中 32 站已返回 · 6 站超时 · 3 站报错」，点击可看明细；
- 日志沿用 `SOURCE_03_B` 前缀，新增 `search.fanout` / `search.site` 两类事件，便于后续审计复用。

## 7. 实施顺序（后续阶段，不在本轮）

1. **P1 站点健康基线**：跑一遍全站 `home`，产出健康度表（本审计执行阶段的产物直接复用）。
2. **P2 单站搜索回归**：对 `searchable` 站逐站跑关键词，记录 PASS/PARTIAL/FAIL。
3. **P3 SearchCoordinator**：并发池 + 超时隔离 + 增量回传（纯 Dart，无内核改动）。
4. **P4 结果页**：分组展示 + 站源标识 + 失败面板。
5. **P5 详情回跳**：从结果进入详情，校验 `siteKey` 不串源。
6. **P6 压力与降级**：48 站全开、弱网、单站挂死三种场景。

## 8. 不做什么

- 不改播放内核与 `playerProvider` 协议；
- 不动 Quark 授权、玩偶哥哥网盘链路、历史身份；
- 不引入第三方聚合服务（保持纯本地调度）；
- 不在本阶段写 UI 代码。
