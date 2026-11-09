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

## 9. 基于实测数据的可行性修订（2026-11-09）

### 9.1 可搜索站源（当前真实情况）

| 分组 | 数量 | 是否可用于聚合搜索 |
| --- | --- | --- |
| 首页有内容 + 详情可返回 | 4（玩偶、Dm84、新6V、点我切源） | 可进入 P1 试点（需补 `searchContent` 实测） |
| 实例化成功但首页为空 | 20 | 暂不可用；先确认是否依赖 jar 数据 |
| 缺类（jar 未加载） | 17 | 不可用，依赖 P0 修复 |
| 源站无响应/实现异常 | 6 | 不可用 |
| JS 源未验证 | 3 | UNKNOWN |

**结论：当前可用于聚合搜索的站源上限是 4，且这 4 站的 `searchContent` 尚未实测** —— 现在实现全站聚合搜索会得到"48 站扇出、44 站超时空转"的结果。

### 9.2 实施顺序（按证据调整）

1. **P0（阻塞项）**：修 `installSpiderJar` 的 `;md5;` 解析 + md5 校验 → 17 站从"缺类"回到"可实例化"，然后重跑探针重判 20 个空首页站点。
2. **P1**：为 4 个已知可用站点补 `searchContent` 实测，确认搜索可用性与结果质量（这决定聚合是否值得做）。
3. **P2**：补 `categoryContent` / `searchContent` 的统一探针、并发上限与单站超时隔离（现为串行 8 s，48 站 = 最坏 6 分钟）。
4. **P3**：结果模型扩展为 `SourceRef{siteKey, siteName, type} + Vod + PlayContext`，聚合列表每行保留来源站身份，点击回源到该站详情，播放仍走该站 `playerContent`，不得跨站拼接播放地址。
5. **P4**：搜索调度（有限并发 + 去重 + 排序 + 失败隔离），并在 UI 上显示"来源站"与"该站不可用"的降级提示。

### 9.3 与既有链路的边界

- 巴士动漫（Dm84）、玩偶哥哥是**基准站**，聚合只允许读它们的结果，不允许改它们的解析路径。
- 夸克链路（`QuarkTvAuth` / `_playQuark*` / `pan_identity.dart` / `quark:file:<fid>`）与聚合完全解耦：聚合只产出 `SourceRef + Vod`，网盘播放仍走既有身份与直链逻辑。
- 聚合不得改变历史身份（`siteKey + vodId + flag + episodeId`）——列表项必须携带完整来源身份，否则续播会串集。
