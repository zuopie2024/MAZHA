# SOURCE-P3-2 统一影视详情与资源中心 —— 实施报告

> 基线：`main` @ `5bad6b7`（P3-1 代码在 `350ca17`）
> 分支：`main` ｜ 改动前 `git status --porcelain` 为空
> 真机：SM-W9025 / Android 15 / `versionName=0.1.0`

---

## 1. 结论

1. 聚合搜索的结果现在进入 **MAZHA 自己的统一详情页**：TMDB 资料（可缺省）+ 站源资料 + 多站源「资源中心」，点资源行回到该站源的线路/选集/播放。
2. 影视详情 **不再使用抽屉**：抽屉版 `DetailView` 已改造为整页的「单站源资源页」，`openDetail()` 改为整页路由；原抽屉的视觉与动效资产被复用到新的 **关于页**。
3. TMDB 与站源 **完全解耦**：未配置、请求失败、匹配不确定都只降级为「仅显示站源资料」，不阻塞资源与播放。
4. P3-1 遗留的 N2（前台预算被误记成站源超时 → 30 源掉到 20）与 N3（来源弹层直接显示网盘分享链接）已修复，并有单测与真机日志佐证。
5. 新增 22 条单测；`flutter analyze lib` 0 error；真机走通「搜索 → 统一详情 → 资源 → 原站详情 → 选集 → 播放 → 切集」与「我的 → 关于」。

## 2. 基线

| 项 | 值 |
| --- | --- |
| HEAD | `5bad6b7221aa801e4d8392ac8c24ef841687a409` |
| 工作区 | clean |
| 基线 APK | `17,130,931 B` / `739FDB6D2C72951DFCB6559DF20B2B304CA17CD38C94BD6C19021D147EF133AB` |
| 基线装机 | `lastUpdateTime=2026-11-11 20:12:32` |
| 本轮 APK | `17,161,147 B` / `0F25B41F2D219473E4BB2A9526A853FBC410BEBD4B0DEC57569F15C88352DA8C` |
| 本轮装机 | `lastUpdateTime=2026-11-11 20:46:45` |

## 3. 改动清单

### 3.1 新增

| 文件 | 行数 | 作用 |
| --- | --- | --- |
| `lib/catvod/vod_ref.dart` | 37 | `describeVodRef()`：站源资源引用的展示收敛（URL → `host · N 位`） |
| `lib/metadata/tmdb_models.dart` | 71 | `TmdbKind / TmdbPerson / TmdbInfo / TmdbCandidate` |
| `lib/metadata/tmdb_match.dart` | 128 | `TmdbQuery / normalizeWorkTitle / scoreCandidate / pickBestCandidate`（保守匹配） |
| `lib/metadata/tmdb_client.dart` | 248 | dio 客户端：`/search/multi` → `pickBestCandidate` → `/movie\|tv/{id}?append_to_response=credits` |
| `lib/metadata/tmdb_settings.dart` | 28 | 密钥持久化（`tmdb_api_key_v1`） |
| `lib/providers/tmdb_providers.dart` | 25 | `tmdbApiKeyProvider / tmdbClientProvider / tmdbInfoProvider` |
| `lib/ui/detail/unified_detail_view.dart` | 552 | 统一详情页（主视觉 / 资料 / 简介 / 人物 / 资源中心） |
| `lib/ui/about/about_view.dart` | 214 | 关于页（Logo 预留 / 简介 / 支持） |
| `lib/ui/settings/tmdb_section.dart` | 134 | 设置里的 TMDB 密钥卡片 |
| `test/vod_ref_test.dart` | 46 | 6 例 |
| `test/tmdb_match_test.dart` | 151 | 13 例 |
| `test/aggregate_search_n2_test.dart` | 92 | 3 例 |

### 3.2 修改

| 文件 | 增/删 | 说明 |
| --- | --- | --- |
| `lib/ui/detail/detail_view.dart` | +23 / −120 | 抽屉 → 整页资源页；`openDetail` 改整页路由；删 `_BackdropSnapshot` 与模糊依赖 |
| `lib/ui/search/search_view.dart` | +46 / −13 | 结果卡改为进入统一详情页（`_openUnified`），stale 结果拦截 |
| `lib/catvod/aggregate_search_coordinator.dart` | +32 / −1 | N2：前台预算标 `ForegroundBudget`，健康度只留痕；`_isSiteTimeoutError` |
| `lib/ui/mine/mine_view.dart` | +5 / −28 | 「关于 MAZHA」入口改为 `AboutView` |
| `lib/ui/theme/theme_center_view.dart` | +5 / −0 | 设置页挂 `TmdbSection` |

## 4. 统一详情页

```
SliverAppBar(expandedHeight: 320)
  └ _Hero：TMDB backdrop（缺失→渐变）/ 海报（TMDB poster → 站源 vodPic）
_TitleBlock：标题 / 原名 / 年份·地区·时长·类型 chips / TMDB 评分
_Note：未配置 TMDB ｜ 未匹配到可信资料 ｜ 正在加载（三态各一句，明确「仅显示站源资料」）
_Section('剧情简介')：TMDB overview → 站源 vodContent（去标签）→ 「该作品暂无简介」
_PeopleSection：导演 / 编剧 / 主演 / 制作公司 / 播出平台（TMDB 缺失回退站源字段，空则不渲染）
_ResourceCenter：`N 个资源 · M 个来源`
  └ 每行：站源标题 + 来源 chip + 年份 / remarks / describeVodRef(vodId)
     点行 → openDetail(siteKey, vodId, vodName) → 原站线路 / 选集 / 播放
```

设计取舍：

- **不伪造资料**：TMDB 拿不到就明确写「仅显示站源资料」，不显示空评分、不猜年份。
- **来源必须可见**：每一行资源都带来源 chip，用户始终知道这条资源来自哪个站。
- **匹配宁缺毋滥**：`pickBestCandidate` 要求片名归一化命中 + 年份差 ≤1 + 类型不冲突，且最高分与次高分差 ≥2；不满足返回 `null`。

## 5. TMDB 接入

- 设置 → 工具·主题 → **TMDB 影视资料**：填写 API Key（v3 key 或 `eyJ…` 的 v4 token），保存后显示掩码。
- `TmdbClient`：`eyJ` 前缀走 `Authorization: Bearer`，否则作 `api_key` 查询参数；8 s 超时；任何异常都返回 `null`（页面走降级）。
- 语言 `zh-CN`；海报 `w500`、背景 `w780`；`credits.crew` 取 Director / Writer / Screenplay / Story，`cast` 取前 12。

## 6. 页面职责调整（本轮新增指令）

- **影视详情 = 整页**：`openDetail()` 使用 `PageRouteBuilder`（Slide 0.06→0 + Fade，260/200 ms），不再 `opaque:false`，也不再有任何抽屉手势。
- **关于页**：`我的 → 关于 MAZHA` 打开 `AboutView`：
  - 300 px 主视觉渐变 + `_LogoSlot`（虚线框，文案「Logo 预留」，**未生成任何临时 Logo**）；
  - 标题「简介」+ 三段定位文案（本地优先聚合 / 一次搜索统一详情 / 解析与播放都在本机）；
  - 满宽「支持」按钮：仅视觉与位置，点击提示「支持入口尚未开放」，未接任何支付、捐赠或外链。
- 复用：`GlassIconButton`、`SurfaceLevel`、`AppTextStyle`、`AppRadius` 等既有视觉资产；抽屉的模糊快照代码删除（不再需要）。

## 7. N2 / N3 修复

### 7.1 N2：前台预算 ≠ 站源超时

- Java 侧调度器 6 并发 + quick 失败再试一次（单站最坏 ~20 s），Dart 侧 20 s `TimeoutException` 常只是排队。
- 改动：`on TimeoutException` 标 `errorType='ForegroundBudget'`；`_recordHealth(..., errorType)` 遇到该值改记 `HealthOutcome.unknown`（只留痕）。
- 真正站源超时（`源站 N 秒没有响应` / `SiteTimeout`）仍映射 `SourceSearchStatus.timeout` 并计入降级阈值。
- 单测：`test/aggregate_search_n2_test.dart` 3 例（预算到点不降级、真超时计故障、连续 3 次仍降级）。

### 7.2 N3：来源引用不再泄露分享链接

- `describeVodRef()`：普通 ID 原样；URL 收敛为 `host · 路径末段长度`，查询串（含 `pwd`/`fid`/`sign`）一律丢弃。
- 应用点：统一详情页资源行 + 搜索页来源弹层副标题。
- 单测：`test/vod_ref_test.dart` 6 例（含 `?pwd=SECRET123` 不进入文本）。

## 8. 测试与已知问题

- 新增 22 例全部通过；`aggregate_search_coordinator_test.dart` 26 例回归通过。
- 全量 `flutter test`：**309 passed / 5 failed**。5 条失败均为**既有问题**：
  - `test/app_smoke_test.dart`（`WebViewPlatform.instance` 未注入，基线即失败）；
  - 4 条健康度用例属**日期脆弱**（把 `2026-11-10 12:00Z` 写死为基准，真实时钟已越过 `kHealthHalfOpenAfter=24h`，`canParticipate` 由 false 变 true）。本轮未改这些测试（超范围），记为 N1。
- `flutter analyze lib`：169 issues / **0 error**（基线 168 / 0，新增 1 条 info）；本轮改动文件单独分析 `No issues found!`。

## 9. 真机验收（SM-W9025）

| 项 | 结果 | 证据 |
| --- | --- | --- |
| 聚合搜索多源真实请求 | `AGG plan src=30`、`AGG summary hit=4 empty=10 timeout=1 auth=1 n=26 ms=10433` | `p32_logcat_search.log`、`ui_search_results.png` |
| 统一详情页 | 标题/海报/年份/简介 + 资源中心（1 资源 · 1 来源） | `ui_unified_detail.png`、`ui_unified_series.png` |
| TMDB 未配置 | 「未配置 TMDB…当前仅显示站源资料」 | `ui_unified_detail.png` |
| TMDB 已配置未命中 | 掩码 `testke••••`；页面「未匹配到可信的 TMDB 资料」 | `ui_tmdb_saved.png`、`ui_unified_tmdb_unmatched.png` |
| 资源 → 原站详情（整页） | 线路 1/2/3 + 选集网格 + 立即观看 | `ui_resource_detail.png`、`ui_detail_episodes_p32.png` |
| 播放（第 1 集） | `PLAYER init ok dur=0:23:24.608 size=1280x720` | `ui_playback.png` |
| 切集（第 2 集） | `PLAYER page create site=Dm84 flag=线路1` + `dur=0:23:03.275` | `ui_play_ep2.png` |
| 播放器内选集面板 | 线路1·578 集 / 线路2·720 / 线路3·720 | `ui_episodes_p32.png` |
| 关于页 | Logo 预留 + 简介 + 支持（点击提示未开放） | `ui_about.png`、`ui_about_support.png` |
| N2 设备侧 | `AGG fg_wait=0`、`err=ForegroundBudget=0`、`err=SiteTimeout=1`；`src` 未从 30 收缩到 20 | `p32_logcat_search.log` |
| N3 设备侧 | 来源弹层副标题为「备注 · 资源引用」，非 URL 原样 | `ui_chooser_n3.png` |

补充观察（不隐藏）：

- 「巴士」的《博人传》第 1/2 集播放失败（`Video player had error zx: Source error`）——是该站源资源失效，换「Dm84《火影忍者》」后第 1 集与切集均正常。
- 来源弹层中带 `://` 的网盘分享链接本轮未在真机遇到，该形态由 `test/vod_ref_test.dart` 覆盖。

## 10. 保护范围与状态

- 未改：站源配置 / 配置指纹 / 健康度阈值与存储 / Spider Scheduler / 播放器与代理底层 / 聚合白名单取值。
- 未做：TMDB 之外的外部资料源、首页改版、导航重构。
- 保护范围 diff：

```
git diff --stat 5bad6b7..HEAD -- android pubspec.yaml spider
（应为空）
```

- 交付物：本报告 + `docs/evidence/source_p3_2/`（17 项：基线、测试、真机日志与截图）。
