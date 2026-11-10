# SOURCE-P2-04 重点站源专项回归

## 1. 玩偶哥哥（`玩偶`，`csp_WoGGGuard`，ext `{Cloud-drive}`）

| 项 | 结果 | 证据 |
| --- | --- | --- |
| 搜索入口 | PASS | 10 组会话语义上 6/6 有结果，累计 8 条 |
| 结果结构 | PASS | `vod_id` 为**路径式** `/voddetail/134272.html`，原样保留 |
| 聚合定位 | PASS | 结果只带 `siteKey=玩偶`，点开即回该源 |
| 详情回源 | PASS | `detail[玩偶] ids=[/voddetail/134272.html] -> 459B`，`vod_play_from` 含 `轉存原畫#01$$$分享原畫#01$$$…` |
| 线路列表 | PASS | 详情返回多条网盘线路（轉存/分享/代理） |
| 播放入口 | **BLOCKED** | 默认线路为网盘转存，触发 Quark OAuth：`GET /oauth/code http=400 body={"status":-1,"errno":11003,"error_info":"用户未确认授权"}`；本阶段不重新授权，故未拿到播放 URL |
| 网盘/夸克链路 | 未改动 | 未改授权、Token、直链代码，仅读取到未授权状态 |
| 截图 | — | `docs/evidence/source_p2_04/P1_wogg_detail.png`、`P2_wogg_player.png` |

> `PLAY_URL_RETURNED` 未达成，`PLAYER_PREPARED` / `PLAYBACK_STARTED` 均为 NOT_TESTED，不做升级标注。

## 2. 巴士动漫（`Dm84`，`csp_Dm84Guard`，直接点播源）

| 项 | 结果 | 说明 |
| --- | --- | --- |
| 搜索 | PARTIAL | 10 组中 1 次有结果 / 1 次空 / **4 次超时**，其余关键词未命中 |
| 首页 | BLOCKED（探针期） | `源站 8 秒没有响应`；探针结束后首页可正常加载 |
| 详情回源 | NOT_TESTED | 本轮设备端未能稳定复现可点击的巴士结果（关键词未命中/超时） |
| 线路 / 选集 / 播放 | NOT_TESTED | 未取得 `detail[Dm84]` 与 `player[Dm84]` 证据，不标 PASS |
| 截图 | — | `docs/evidence/source_p2_04/P3_dm84_results.png`（搜索页） |

> 历史旁证（不计入本阶段结论）：P2-02/P2-03 曾验证 Dm84 搜索 36 条、`detail` 521 B。

## 3. 专项保护（前后对比，未写任何凭据明文）

| 项 | 阶段开始时 | 阶段结束时 | 结论 |
| --- | --- | --- | --- |
| 夸克登录态 | 未授权（OAuth 400 `用户未确认授权`） | 未授权 | 未改动 |
| 网盘身份 | 未登录 | 未登录 | 未改动 |
| 历史播放记录 | 保留既有条目 | 未清理、未覆盖 | 未改动 |
| 玩偶路径式 ID | `/voddetail/…` | 同样路径式 | 未改动 |
| 巴士线路/选集 | 未采集 | 未采集（NOT_TESTED） | 未改动 |

> 设备 `quark_tv_auth.xml` 大小与 mtime 在本阶段前后未变化（23:25 之前写入，08:2x 之后未再改写）。

## 4. 结论

- 玩偶的"搜索 → 聚合定位 → 详情 → 线路"四段在聚合链路下完整可用，路径式 ID 未被改写。
- 玩偶播放卡在**夸克授权**（用户态问题，不是本轮代码问题），符合"不重新授权、不重构"的边界。
- 巴士只拿到搜索层的部分证据，详情与播放如实标 NOT_TESTED。
