# P5b / P4 — 换源端到端：JS 站源跨源合并与换源切换（真机验证）

> 目标：把「同一部作品在多个站源都有结果 → 详情页能换源 → 换源后取到该源自己的线路与集数」这条链路，从
> 「只有单源、永远走不到」变成**真机可复现**。P5b/P5c 长期是 PARTIAL，根因不在换源 UI，而在
> **JS 站源列表解析丢了年份**，导致聚合搜索永远不跨源合并。

## 1. 现场问题

用本地自检站点（`C:\pt\jsdemo`）起两个同名站源：

| 源 | key | 结果片名 | 集数 |
|---|---|---|---|
| 自检 JS 源 A | `demo_js` | 自检片 A | 3 集（`自检样本`） |
| 自检 JS 源 B | `demo_js_b` | 自检片 A | 5 集（`B 站 5 集`） |

首轮真机（APK 2286，旧解析）：

- 搜索 `A` → 结果区出现**两张卡**，各自 `自检 JS 源 A` / `自检 JS 源 B`；
- 进详情 → `选集 3`、线路 `自检 JS 源 A`；
- 点「换源」→ 面板里**只有一项** `自检 JS 源 A`。

## 2. 根因

`lib/catvod/aggregate_search_coordinator.dart:293` 的分组键：

```dart
year.isEmpty ? '$titleKey|$type|\u0000${hit.sourceKey}' : '$titleKey|$year|$type'
```

即：**没有年份就只在本源内合并**。而 `lib/catvod/js/js_vod_parse.dart:7` 的 `parseVodList` 当时只映射
`vod_id / vod_name / vod_pic`，把 `vod_year`、`type_name`、`vod_remarks` 全丢了 —— JS 站源永远无年份，
于是两张卡永远是两个分组，`hits.length` 恒为 1，换源面板自然只有一项。

这不是 fixture 的问题，是所有 JS 站源共有的缺陷（真实订阅里的 JS 源同样换不了源）。

## 3. 修法

`lib/catvod/js/js_vod_parse.dart` 的 `parseVodList` 补齐三个字段，并写明理由：

```dart
// 年份与类型桶要带出来：聚合搜索靠「片名+年份+类型」判断跨源同一个作品，
// 丢了年份就只剩「同源内合并」，同一部片的两个 JS 源永远无法换源。
vodYear: _firstText(map, <String>['vod_year', 'year']),
typeName: _firstText(map, <String>['type_name', 'typeName']),
vodRemarks: _firstText(map, <String>['vod_remarks', 'remarks', 'note']),
```

## 4. 测试

`test/p4_js_vod_year_test.dart`（4 passed）：

1. 列表条目带出年份 / 类型 / 备注；
2. 缺年份仍能解析（只是不参与跨源合并）；
3. 同名同年两源 → `groupAggregateHits(hits)` 只有 1 组、`hits` 2 条（换源前提）；
4. 无年份 → 按源分成 2 组（回归保护，避免把所有无名条目硬合成一组）。

连同 `p4_js_site_client_test.dart`(11) 与 `p4_js_http_replay_test.dart`(8)：**23 passed**。

## 5. 真机取证（APK 2287，SM-W9025 内屏 1856×2160 / 420dpi ≈ 707×823 dp）

| 步骤 | 屏幕 | 日志 |
|---|---|---|
| 搜索 `A` | 一张卡 `自检片 A · 2 源 · 2026 · 自检 JS 源 B / 自…` | `js.search site=demo_js_b … hits=1` + `site=demo_js … hits=1` |
| 进详情 | `选集 3`（第1/2/3集）、线路 `自检 JS 源 A`、简介「本地自检样本…」 | `js.detail site=demo_js has=true lines=1 fetches=2`、`DETAIL enrich site=demo_js vod=1001 groups=1` |
| 点「换源」 | 面板两项：`自检 JS 源 B / B 站 5 集`（✓ 当前）、`自检 JS 源 A / 自检样本` | — |
| 选 B | `选集 5`（第1…5集）、线路 `自检 JS 源 B`、简介「B 站样本：同名不同集数…」 | `js.detail site=demo_js_b … vod=2001 groups=1` |
| 再切回 A | `选集 3`、简介回到「本地自检样本…」 | `js.detail site=demo_js … vod=1001` |

证据文件：

- `docs/evidence/upstream_p5/p5b_1_merged_card_two_sources_2287.png`
- `docs/evidence/upstream_p5/p5b_2_detail_source_a_3_episodes_2287.png`
- `docs/evidence/upstream_p5/p5b_3_swap_picker_two_sources_2287.png`
- `docs/evidence/upstream_p5/p5b_4_detail_source_b_5_episodes_2287.png`
- `docs/evidence/upstream_p5/p5b_5_switch_source_log_2287.txt`

APK **2287**：`40,108,112 B` / `SHA256 CADB46E50DCCC056E466DE212114D9D8DE67D53765C0B6F8B211599FD985E6DD`。

## 6. 本地自检站点（可复现）

`C:\pt\jsdemo\server.py`（ThreadingHTTPServer:8899）+ `spider.js` / `spider_b.js` / `config.json`：

- A 站：`/spider.js`、`/api/home|search|detail|player`，`/api/detail` 的 `vod_play_url` 是 `PLAY_A`（3 集）；
- B 站：`/b/spider.js`、`/b/api/*`，`/b/api/detail` 的 `vod_play_url` 是 `PLAY_B`（5 集），`vod_play_from: "B 线路"`；
- **口径**：`$$$` 是**线路**分隔符、`#` 才是集分隔符（首版用 `$$$` 拼集，1 集被解析成 3 条线路）。

真机接法：`adb reverse tcp:8899 tcp:8899` → 订阅页添加 `http://127.0.0.1:8899/config.json`。
改完 `server.py` 必须确认旧进程已退出（`Get-NetTCPConnection -LocalPort 8899`），否则看到的还是旧响应。

## 7. 结论

- **PASS**：JS 站源跨源合并（同名同年聚成一组，卡上显示 `2 源`）；详情页换源面板列出两个真实源；
  切换后集数与简介都取自目标源（3 集 ⇄ 5 集），日志显示两次独立 `js.detail`（`vod=1001` / `vod=2001`）。
- **PARTIAL**：换源时「当前集号保持不变」本次没有单步取证（切换过程中未先选中某集再切换），
  对齐逻辑由 P5c 的 `p5c_episode_season_align_test` 覆盖；JS 站源只验证了本地 fixture，
  真实订阅里的 JS 源未逐个复验。
- **NOT TESTED**：真实公网 JS 站源；`type_name` 不一致（如「电影」vs「动作片」）时是否应按年份也能合并
  （当前分组键含 type，属既有口径，本次未改）。
