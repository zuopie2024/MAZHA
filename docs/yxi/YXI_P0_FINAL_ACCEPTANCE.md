# YXI-P0 最终补充验收：订阅源恢复 / 图片三态 / 图片手动探针

基线：`6145368`、`abf18fd`。本轮新增代码提交 `121c1e8`，文档与证据提交见文末。
设备：SM-W9025（Galaxy Z Fold6）/ Android 15 / 420dpi，内屏 707.0×822.9 dp。

## A. 订阅源状态修复（PASS）

| 动作 | 结果 |
|---|---|
| 加回 `http://tvbox.xn--4kq62z5rby2qupq9ub.top/` | 「已保存的源」**5 条**，该地址回到列表第 5 位 |
| active 切回 `http://www.xn--sss604efuw.cc/tv` | 页面显示「当前使用」，toast「已切换到 http://www.xn--sss604efuw.cc/tv」 |
| 站点数量 | 恢复后首页正常出内容；解析结果提示 **已订阅 235 条 / 解析耗时 1888 ms** |
| 内核状态 | 我的页「内核 已就绪」 |
| 未做 | 未恢复 2026-11-20 整包备份；未改收藏 / 历史 / 外观 / 播放设置 / 网盘凭证；未关 TLS；未替换任何地址 |

证据：`A_sources_restored_2124.png`、`A_sites_after_restore_2124.png`。

## B. 图片三态（NOT TESTED —— 无法在详情页取值，根因如下）

三个构建都成功、装机、运行，但**图片基址在该路径上不产生可观测差异**，原因有两条，均已取证：

1. **发现页的海报 URL 在解析订阅源时就已经拼成绝对地址**（feed 里带的是完整
   `https://image.tmdb.org/…` 字符串），后续再改基址不会回改已解析的卡片。
   证据：`B_bad_base_discover_still_ok_2125.png` —— 2125（基址故意设成
   `https://img.invalid.example/t/p/`）上，发现页 hero、海报墙、片名 Logo **全部正常加载**。
2. **详情页需要 TMDB 匹配成功才会走 `TmdbPicture`**。本轮用三个真实样本尝试：
   首页《不装了，摊牌后满朝文武跪求我登基为皇！》、搜索《蜘蛛侠：崭新之日（4K 偷跑）》、
   历史《Z 指环王：力量之戒 系列》（点了直接进播放器，`播放失败 / 源站没能提供可播放的视频流`）。
   前两个详情页都显示「**未匹配到可信的 TMDB 资料，当前仅显示站源资料**」，海报区根本不走 TMDB 图片链路。
   证据：`B_detail_no_tmdb_match_2125.png`、`B_history_resume_player_2125.png`。

结论：三态在**详情页**无法取证，如实记 **NOT TESTED**，并给出可行前置条件（不擅自扩大改动范围）：
需要一条 **TMDB 匹配成功的详情页入口**（例如按 TMDB id 直达，或提供一条确定能匹配的样本标题），
才能看到「显式失败卡片 → 默认基址恢复 → 真实图片 + 站源 fallback」三态。

已产出的三个构建（可复用，无需重建）：

| 版本 | 图片基址注入 | 大小 | SHA256 |
|---|---|---|---|
| 2125 | `TMDB_IMAGE_BASE=https://img.invalid.example/t/p/` | 37,643,894 B | `5F95C8CA89E62D89F93C6326CCD551037AF3BC60C489075B30429718194A485F` |
| 2126 | 未注入（清空 → 官方默认） | 37,643,538 B | `FF1D8D3555BF8F06C27D0C3BC534374D13B8879C9A9DDDC366F0F4AE409CC475` |
| 2127 | `TMDB_IMAGE_BASE=https://image.tmdb.org/t/p/` | 37,643,490 B | `1CC1BA7AF842A41939DE30C20A26CFCBBBE9428601D6EF047705FF1934604CDD` |

`tmdbImageBaseProvider` 的编译期回落（`TMDB_IMAGE_BASE`）只在该偏好**从未写过**时生效，
不写偏好、不改官方逻辑；正常构建没有这个 define，行为不变。

## C. 图片手动探针（PASS，A/B 同一 URL）

入口：我的 →「TMDB image probe (diag)」（`--dart-define=TMDB_PROBE_UI=true` 才渲染，正常构建无此行）。
实现：`TmdbNetProbe.probeImageManually()` → 与自动探针共用 `dart:io` HEAD 逻辑，
区别只有「不受诊断开关限制」和「不占用自动探针的去重名额」；
**不写图片缓存、不经过图片组件、不改 fallback、不改请求行为、不强制代理、URL 脱敏落盘**。

固定 URL（两轮完全相同）：`https://image.tmdb.org/t/p/w185/ajNaPmXVVMJFg9GWmu6MJzTaXdV.jpg`

| 轮次 | 构建 | VPN | layer | 状态码 | 耗时 | 最终 URL | 原始日志 |
|---|---|---|---|---|---|---|---|
| 关闭 | 2125 | 关（`tun0` 计数 0，`ping api` 100% 丢包） | `ok` | **200** | **957 ms** | 无重定向 | `C_manual_probe_vpn_off_2125.jsonl` |
| 开启 | 2127 | 开（`tun0` 在默认路由，`ping api` 0% 丢包 / 0.61 ms） | `ok` | **200** | **1109 ms** | 无重定向 | `C_manual_probe_vpn_on_2127.jsonl` |

原始记录：

```json
{"at":"2026-11-27T10:47:55.312921","channel":"image","layer":"ok","status":200,"elapsedMs":957,"url":"https://image.tmdb.org/t/p/w185/ajNaPmXVVMJFg9GWmu6MJzTaXdV.jpg","label":"manual"}
{"at":"2026-11-27T11:04:34.862020","channel":"image","layer":"ok","status":200,"elapsedMs":1109,"url":"https://image.tmdb.org/t/p/w185/ajNaPmXVVMJFg9GWmu6MJzTaXdV.jpg","label":"manual"}
```

结论：**图片 CDN 在 VPN 关闭与开启两种状态下都可用（200，957 / 1109 ms）**，
与 API 的「关闭必失败、开启 205–1030 ms」形成对照 —— TMDB 元数据 API 是硬依赖，图片不是。

## D. 测试与静态分析

- 新增/修改测试：`test/tmdb_net_probe_test.dart` 扩到 **18 条**（本轮 +4：固定 URL 形态、
  `force` 在关闭态仍落库、无 `force` 时关闭零记录、手动探针不占自动去重名额），全过。
- 全量 `flutter test`：**1051 passed / 17 failed**（17 条与基线同源：`app_smoke`、
  `l10n_coverage`、`l10n_keys`、`player_tracks` 等既有失败，0 新增）。
- `flutter analyze lib --no-pub`：**265 issues / error 0**（基线 264，差值来自新增诊断行的 lint 提示）。

## E. 本轮涉及的文件

| 文件 | 改动 |
|---|---|
| `lib/metadata/tmdb_net_probe.dart` | `record/probeImage` 增 `force`；新增 `manualImageUrl` 常量与 `probeImageManually()` |
| `lib/providers/tmdb_image_providers.dart` | 新增 `_envImageBaseDefault`（`TMDB_IMAGE_BASE`），仅在偏好未写时生效 |
| `lib/ui/mine/mine_view.dart` | 新增「TMDB image probe (diag)」行，只由 `TMDB_PROBE_UI` 控制是否渲染 |
| `test/tmdb_net_probe_test.dart` | +4 条手动探针用例 |

未触碰：播放器、导航、网盘授权、`CloudDriveStore`、订阅源运行时。

## B. TmdbPicture 三态真机验收（Inception / TMDB 27205）

样本：\UnifiedDetailView(title: '盗梦空间', year: '2010', hits:[AggregateHit(site: TvBoxSite(key:'diag_tmdb', …), vod: Vod(vodId:'27205', …))])\，
入口为 \--dart-define=TMDB_PROBE_UI=true\ 才出现的「我的 → TMDB detail (Inception 27205)」，正式构建不含该入口。

| 态 | 构建 | 图片基址 | 图片请求实际 URL | 结果 | 证据 |
| --- | --- | --- | --- | --- | --- |
| B1 错误基址 | 2131 | \https://img.invalid.example/t/p/\ | \img.invalid.example/t/p/w1280…\、\w500…\、\original…\ | \layer=tls\、\HandshakeException\、115–132 ms；backdrop/poster/Logo 全部空白占位 | \B1_bad_base_detail_2131.png\、\B1_bad_base_log_2131.jsonl\ |
| B2 清空基址 | 2132 | 空（回落官方） | \image.tmdb.org/t/p/w1280…\、\w500…\ | 200 / 913 ms、1087 ms；backdrop + poster + Logo 正常 | \B2_empty_base_detail_2132.png\、\B2_empty_base_log_2132.jsonl\ |
| B3 正常基址 | 2133 | \https://image.tmdb.org/t/p/\ | 同上 | 200 / 911 ms、1022 ms；显示正常 | \B3_normal_base_detail_2133.png\、\B3_normal_base_log_2133.jsonl\ |

### 期间发现并修复的缺陷（B1 首次不成立的原因）

2128（错误基址）首测时图片仍走官方域名。根因：\	mdbImageBaseProvider\ 是 \FutureProvider<String>\，
而 \TmdbImageService.activeImageBase\ 只在 \	mdbImageServiceProvider\ 被 watch 时才同步；详情页首帧解析 JSON 时
基址还没就绪（\alue ?? ''\），poster/backdrop/logo 的绝对 URL 已按官方域名拼好并随 \TmdbInfo\ 缓存，之后再也不会回改。

修法（最小）：\lib/providers/tmdb_providers.dart\ 的 \	mdbInfoProvider\ 在 \esolve(query)\ 前先
\wait ref.watch(tmdbImageBaseProvider.future)\ 并写回 \TmdbImageService.activeImageBase\，保证"先有基址、再拼 URL"。
未改详情页业务逻辑、未改匹配算法、未改超时/重试/缓存/fallback 语义。

### 说明

- 人物头像（credits profile）为绿色首字母占位：这些 URL 来自 \profile\ 字段，头像链路走的是首字母 fallback，
  不属于本次三态对象；三态只针对 poster / backdrop / logo。
- 诊断入口只在 \TMDB_PROBE_UI\ 构建存在，Release 正式包不含。
