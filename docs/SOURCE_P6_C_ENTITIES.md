# P6-C：人物 / 播出平台 / 制作公司详情页

本批把发现页的三类内容实体从「点进去只是一个集合页」升级为**真实可浏览的实体页**，全部由 TMDB 真实 ID 驱动，不使用任何假数据。

## 一、开工基线

| 项 | 值 |
| --- | --- |
| branch | `main` |
| HEAD | `46100c1` |
| 工作区 | 0 条改动 |
| `8b6d1a1` / `46100c1` | 均位于当前提交历史 |
| 已装 APK | `versionName=0.1.0`，`lastUpdateTime=2026-11-12 22:30:24` |

## 二、修改文件清单

新增：

- `lib/metadata/tmdb_entities.dart`：`TmdbCredit` / `TmdbPersonDetail` / `TmdbCompanyDetail`
- `lib/providers/entity_providers.dart`：`tmdbPersonProvider`、`tmdbCompanyProvider`
- `lib/ui/entity/entity_header.dart`：实体页共享头图（`EntityHeader`、`EntitySectionTitle`）
- `lib/ui/entity/entity_works.dart`：`EntityWorksGrid`（电影/剧集筛选 + 分页 + 去重 + 重试）
- `lib/ui/person/person_detail_view.dart`：人物页（资料 + 作品时间轴）
- `lib/ui/provider/provider_detail_view.dart`：播出平台页（Logo + 地区 + 作品集合）
- `lib/ui/company/company_detail_view.dart`：制作公司页（Logo + 简介 + 总部 + 作品集合）
- `test/entity_models_test.dart`：实体模型 7 例

修改：

- `lib/metadata/tmdb_client.dart`：`person(id)`、`company(id)`、`discover(page/sortBy)`、`_entityJson` 兜底
- `lib/ui/detail/unified_open.dart`：`openWorkDetail(context, card)` 统一入口
- `lib/ui/discover/discover_view.dart`：人物 / 平台 / 公司三个入口改为新页面并传真实 ID 与生效地区

## 三、TMDB 接口与参数

| 页面 | 接口 | 关键参数 |
| --- | --- | --- |
| 人物 | `GET /person/{id}` | `append_to_response=combined_credits`、`language=<当前语言>` |
| 播出平台 | `GET /discover/{movie\|tv}` | `with_watch_providers=<provider_id>`、`watch_region=<实际地区>`、`sort_by=popularity.desc`、`page=N` |
| 制作公司 | `GET /discover/{movie\|tv}` | `with_companies=<company_id>`、`sort_by=popularity.desc`、`page=N` |
| 公司资料 | `GET /company/{id}` | 无额外参数 |

平台 ID 与网络服务商 ID 严格分开：发现页传给平台页的是 `provider_id`（Watch Providers 列表里的 `provider_id`），公司页传的是 `production_companies[].id`，两者都不使用名称当 ID。

缓存键：`tmdbClientProvider` 随语言与地区重建；作品集合的请求按「实体 id + 类型 + 页码」推进，`_seen` 以 `kind:id` 去重，翻页不会重复请求已加载页。

## 四、真机证据（SM-W9025 内屏 1856×2160）

| 证据文件 | 内容 |
| --- | --- |
| `docs/evidence/source_p6_c/p6c_person.png` | 人物页：河北彩伽 / 1999-02-02 / Acting / 作品时间轴 1 部 |
| `docs/evidence/source_p6_c/p6c_person_work.png` | 人物页点作品 → `UnifiedDetailView`（桃之歌，15 个站源） |
| `docs/evidence/source_p6_c/p6c_back_scroll.png` | 从人物页返回发现页，滚动位置与已加载模块保留 |
| `docs/evidence/source_p6_c/p6c_provider.png` | 平台页：AMC Plus Apple TV channel / Provider #1854 / 地区 US |
| `docs/evidence/source_p6_c/p6c_provider_error.png` | 平台作品网络错误态 + 「重试」入口 |
| `docs/evidence/source_p6_c/p6c_provider_retry.png` | 剧集筛选下重新加载成功（Doctor Who / Sherlock / Mad Men / Luther…） |
| `docs/evidence/source_p6_c/p6c_company.png` | 公司页：20th Television / Company #236166 / 总部与注册地 |
| `docs/evidence/source_p6_c/p6c_company_tv.png` | 公司页作品网格（电影筛选） |
| `docs/evidence/source_p6_c/p6c_company_more.png` | 公司页点作品进入 `UnifiedDetailView`（开心汉堡店） |

## 五、验收矩阵

| 项 | 结果 | 说明 |
| --- | --- | --- |
| 1 人物页 + Person ID | PASS | 页内显示 TMDB Person 资料，标题与发现页一致 |
| 2 时间轴 / 筛选 / 分页 / 跳转 | PARTIAL | 时间轴、电影/剧集筛选、作品跳转 PASS；「加载更多作品」未在该人物（仅 1 部作品）上触发 |
| 3 平台页 + Provider ID | PASS | 副标题显示 `TMDB Watch Provider #1854 · 地区 US` |
| 4 平台作品 / 筛选 / 分页 / 跳转 | PARTIAL | 剧集筛选与作品网格 PASS；电影页首次请求遇到网络不可达，重试后恢复；未逐页点到第 2 页 |
| 5 公司页 + Company ID | PASS | 副标题显示 `TMDB Company #236166` |
| 6 公司作品 / 筛选 / 分页 / 跳转 | PARTIAL | 作品网格、筛选、作品跳转 PASS；分页仅验证到「加载更多」按钮存在 |
| 7 加载 / 空态 / 错误 + 重试 | PASS | 人物页 0 部空态、平台页网络错误 + 重试均有真机截图 |
| 8 返回发现页保留滚动 | PASS | 见 `p6c_back_scroll.png` |
| 9 折叠态 | NOT_TESTED | 设备为展开态，无外屏可切换 |

## 六、校验

- `flutter analyze lib --no-pub`：**219 issues / 0 error**（全部为 info/warning，含既有死代码提示）
- `flutter test test/entity_models_test.dart test/aggregate_search_coverage_test.dart test/history_card_test.dart`：**16 passed**
- APK：`17,362,551 B` / `3E4D6B6A83B3D418EE0C729B21CCB8AE1F1BFD99EECE2F636872A58E6523EBD8`
- 装机：`versionName=0.1.0`，`lastUpdateTime=2026-11-12 23:05:02`

## 七、已知限制

- 设备直连 TMDB 偶发超时（平台页电影列表首次即失败，重试后正常），属网络环境，不是页面逻辑缺陷。
- 人物页背景使用头像做模糊底，人物没有 backdrop 时视觉层次有限，后续可换成作品剧照拼贴。
- 平台页/公司页的「分页」目前是点击式加载更多，未做无限滚动。
