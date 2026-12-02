# P3 导航连续性：2275 版本回归复核

P3 主体已在早期交付（证据 `p3_1_home_scrolled_2195.png`、`p3_2_switched_to_discover_2195.png`、
`p3_3_back_home_scroll_kept_2195.png`、`p3b_*_2196.png`、`p3b_transition_2196.mp4`）。
本文件是**在 P4/P8/P9/P10/P11 三十余个提交之后**的回归复核 —— 因为 IndexedStack 保活、
浮条让位、详情页字号自适应都动过同一棵子树，需要用当前包再确认一次。

## 1. 机制（现状代码）

- `lib/ui/shell/app_shell.dart:186` 的 `IndexedStack(index: index, sizing: StackFit.expand, children: …)`：
  五个主页面常驻同一子树，切 tab 不销毁、不重建；
- 每个 tab 外面包 `_LazyTab(active: i == index, …)`（同文件 `:191`）延迟首帧；
- `lib/ui/keep_scope.dart` 的 `KeepScope` 用 `AutomaticKeepAliveClientMixin` 保活可滚动子页；
- 进入动效只驱动 `_pageEnter` 一层（`app_shell.dart:97` 注释），不再整页重建。

## 2. 本轮真机复核（APK 2275，SM-W9025 内屏 1856×2160 / 420dpi，707dp → 竖挂浮条）

| 场景 | 操作 | 结果 |
| --- | --- | --- |
| 切 tab 再回来 | 点播源滚到「纪录片 / 音乐」→ 点记录 → 再点播源 | 仍在同一位置（同屏同几行） |
| 进详情再返回 | 同位置点一张卡 → 详情页 → 返回一次 | **逐像素一致**：`t5` 与 `t6` 的 SHA256 完全相同（`453DF860D2BFA50349F6B4A7CD4E1359070C09E1C3C343C314831FB68E9FE86A`） |

证据：`p3_1_home_scrolled_before_tab_switch_2275.png`、`p3_2_home_same_position_after_tab_roundtrip_2275.png`、
`p3_3_home_scrolled_before_detail_2275.png`、`p3_4_home_same_position_after_detail_back_2275.png`。

说明：切 tab 的两张截图不是逐像素相同（`E1F5FA53…` vs `A1361707…`），差异只在 dock 高亮与
状态栏时间；滚动偏移本身一致。进详情那组因为两次截图之间没有任何 UI 状态变化，才是逐像素相同。

## 3. 结论

| 项 | 结论 |
| --- | --- |
| 切 tab 保留滚动位置与选择状态 | PASS（2195 首测 + 2275 复核） |
| 进详情返回保留滚动位置 | PASS（2275 逐像素一致） |
| 克制动效（SoftFade 转场） | PASS（`p3b_transition_2196.mp4`，本轮未改） |
| 抽屉/弹层连贯（网盘抽屉、播放器面板） | PASS（P8n/P9 各片已各自取证） |
| 折叠外屏（<600dp 走横向栏）下的连续滚动 | NOT TESTED（本轮只在内屏 707dp 复核） |

## 4. 2026-12-03 复核（APK 2316，同一台 SM-W9025 内屏 707dp）

同一轮里把三件事重新走了一遍，方法仍是**截图 SHA256 逐像素比对**：

| 场景 | 步骤 | 结果 |
| --- | --- | --- |
| 进详情再返回 | 点播源滚到「纪录片 / 音乐」→ 点《缅北电诈覆灭纪实》→ 详情页 → 返回 | 前后两张截图 **SHA256 完全相同**（`E37EAE9E7D04487B91E0AAEA1D5E0EB430DCB8EB209DDA4030C85AC33A99179A`），滚动位置一点没动 |
| 切 tab 再回来 | 同一位置 → 点「我的」→ 回「点播源」 | 滚动位置一致（`DB937BC2…` vs `E37EAE9E…`），差异只在 dock 高亮 |
| 页面内选择状态 | 直播页选「晴彩频道」→ 进一个频道（`晴彩广场舞`，打不开）→ 返回 | 回来仍是「晴彩频道 8」选中（带 ✓）、列表同一组；两张只在时钟 01:10→01:11 上有差异 |

证据：`p3_1_home_scrolled_before_detail_2316.png`、`p3_2_home_same_scroll_after_back_2316.png`、
`p3_3_home_scroll_kept_across_tab_switch_2316.png`、
`p3_4_live_tab_selected_before_channel_2316.png`、`p3_5_live_tab_selection_kept_after_channel_2316.png`。

另外记一条**行为正确**的现场：那个打不开的直播频道，失败卡上**没有**「换一条线路」按钮
（直播没有线路概念），文案也已改成「换个频道或稍后再试」（见 `UPSTREAM_P8_SWITCH_LINE.md` §7）。

结论不变：本轮仍是 PASS ×3 + 「<600dp 折叠外屏」NOT TESTED。

## 5. 2026-12-03 追加：搜索页「进详情 → 返回」不丢查询与结果（APK 2328）

前几轮验证的是首页/直播页的状态保留，**搜索页没测过** —— 而搜索页最容易在返回时被清空
（结果列表是异步聚合出来的，一旦重建就要重新打十几个源）。

| 场景 | 步骤 | 结果 |
| --- | --- | --- |
| 搜索 → 结果 → 详情 → 返回 | 点「本源热词 / 两京十五日」→ 等聚合完成（`10 源有结果 · 12 无结果 · 2 超时 · 5 失败 · 1 原因未知 · 2 需授权 · 1 源忙`）→ 点一张卡进详情 → 左上返回 | 查询词、源筛选 chips、七项统计、结果卡与滚动位置**全部原样保留**；两张整图只差时钟与电量百分比 |

证据：`p3_6_search_results_2328.png`（聚合完成的搜索结果）、
`p3_7_search_result_detail_2328.png`（点进去的统一详情页，`选集 1` + 线路 `玩偶哥哥 | 4K…`）、
`p3_8_search_state_kept_after_back_2328.png`（返回后同一页同一位置）。

机制上没改代码：这是 `lib/ui/shell/app_shell.dart` 的 `IndexedStack` 保活 + 搜索页自己把
`query`/结果留在 `State` 里共同的结果；本轮只是把它**验证下来**，免得以后重构时悄悄退化。

结论：加上这一条，P3 的「页面切换与返回保留状态」在**首页、直播页、搜索页**三处都有真机证据。仍 **NOT TESTED**：`<600dp` 折叠外屏（`wm size` 已覆盖 369dp 的 dock 行为，但整页导航未逐项走）。
