# P7 · 豆瓣榜单「查看更多」与榜单页（2026-12-03）

> 这一片补的是 P7 主表里长期挂着的 **「加载更多未实现」**：
> 发现页的豆瓣两栏只能放一页 20 条，看不了后面的条目，也没有任何「更多」入口。
> 本片把入口、榜单页、翻页游标与去重做出来，并如实记录**上游接口本身已经给不出第二页**。

---

## 1. 改动清单

| 文件 | 改动 |
|---|---|
| `lib/metadata/douban_client.dart` | `hotList` 增 `int start = 0`，URL 用 `page_start=$offset`（负数按 0）；**永远发 `type=movie`**，`type` 只用于选默认 tag（`tv` → `综艺`）；缓存键 `'$type|$realTag|$limit|$offset'`；新增 `repairDoubanText` 修榜单里的半条字节串标题，并在 `parseDoubanHotList` 的 `title` / `episodes_info` 上生效 |
| `lib/ui/discover/douban_board_state.dart`（新） | 纯函数：`mergeDoubanHot(existing, incoming)`（按 id 去重、保序、id 为空一律保留、空页返回同实例）与 `doubanBoardOutcome({loaded, received, limit})`（满页且有条新增才继续，否则 `exhausted`） |
| `lib/ui/discover/douban_board_page.dart`（新） | 榜单页：网格 + 滚到底按 `start += received.length` 追加 + 失败/空表文案 + 到底显示「已经到底了」+ 日志 `DOUBAN board …` |
| `lib/ui/discover/douban_module_section.dart` | 标题右侧新增「更多」（仅在 `items` 非空且传了 `onMore` 时出现；空表仍是「重试」） |
| `lib/ui/discover/discover_view.dart` | `_openDoubanBoard(...)` 推榜单页；点卡复用原来的 `_openDouban`（片名 → 聚合搜索 → 统一详情） |
| `lib/l10n/discover_strings.dart` | 新增 `discover.more`、`discover.doubanBoardEnd`（7 语言） |

为什么「到底」不只看返回条数：豆瓣推荐流不是严格去重的，整页都可能是已加载过的条目。
若只看 `received.length < limit`，重复页会让页面无限请求同一段内容；因此
`doubanBoardOutcome` 在「满了但一条新的都没有」时也判定 `exhausted`。

---

## 2. 真机验证

设备：Samsung SM-W9025（安卓 15 / 420dpi / 内屏 1856×2160 px = 707×822.9 dp），
字号 1.0，订阅 `http://www.xn--sss604efuw.cc/tv`（51 站）。

| 步骤 | 结果 | 证据 |
|---|---|---|
| 发现页看到「豆瓣热门电影」右侧 **更多** | 出现（空表那一栏仍显示「重试」） | `p7_8_discover_douban_more_button_2351.png` |
| 点「更多」进榜单页（APK 2350） | 标题「豆瓣热门电影」+ 网格 6 张卡 + 底部「已经到底了」 | `p7_10_douban_board_bytes_before_fix_2350.png` |
| 同一页的脏标题 | 「权力的游戏 第 **b'\xe4\xb8\x80'**季」——上游把 UTF-8 字节当 Python repr 塞进 JSON | 同上 |
| 修 `repairDoubanText` 后（APK 2351） | 「权力的游戏 **第一季**」「爱，死亡和机器人 **第一季**」 | `p7_9_douban_board_page_end_2351.png` |
| 日志 | `DOUBAN board kind=movie start=6 got=6 total=6 exhausted=true`（2350、2351 两次一致） | `p7_11_douban_paging_probe_2351.txt` |

APK：2350 `40,211,368 B` / `CDDD3644BDB7B7755B1C8F7B6D3E56B3BA60FD9DAA1A1FA2465D478F49F394D5`；
2351 `40,214,108 B` / `82B9F9D3DB21EB55665FB6AB48436BA6434657AC1462E9A4AD91B6DEB38C4D5D`。

### 2.1 上游接口的真实口径：`type=tv` 已废，剧集要靠 `tag`

第一版把 `kind == 'tv'` 直接发成 `type=tv`，真机上「豆瓣热门综艺」这一栏永远是空的
（文案还写成「接口不可达或被限流」——**把自己的参数错误说成了上游故障**）。
PC 侧逐个 tag 试探后拿到的事实：

| 请求 | 结果 |
|---|---|
| `type=tv&tag=热门` | 0 条（`type=tv` 已废） |
| `type=movie&tag=热门` | 6 条（推荐流被限） |
| `type=movie&tag=综艺` | **20 条**，且 `page_start=20/40` 各 20 条 |
| `type=movie&tag=电视剧` | 20 条 |
| `type=movie&tag=美剧` | 20 条（标题里带 `第b'\xe4\xb8\x80'季`，正好撞上本轮的 `repairDoubanText`） |

因此 `hotList` 改成：**永远发 `type=movie`**，`type` 参数只用来选默认 `tag`
（`tv` → `综艺`，`movie` → `热门`），缓存键带上原始 `type` 与真实 tag。
修完再看真机：综艺栏立刻有 20 条（`p7_12_…2352.png`）。

### 2.2 真机翻页（200 条，翻到底自动停）

`发现 → 豆瓣热门综艺 → 更多`，滚到底连续翻页，日志见
`p7_15_douban_tv_paging_log_2352.txt`：

```
13:33:29 kind=tv start=20  got=20 total=20  exhausted=false
13:33:54 kind=tv start=40  got=20 total=40  exhausted=false
…（每次滚到底追加 20 条）…
13:34:18 kind=tv start=200 got=20 total=200 exhausted=false
13:34:18 kind=tv start=200 got=0  total=200 exhausted=true   ← 空页，停手
```

底部显示「已经到底了」（`p7_14_…2352.png`）。电影那一栏仍是
`start=6 got=6 exhausted=true`——不是逻辑问题，是 `tag=热门` 本身只给 6 条。

### 2.3 「接口失败」不再冒充「没有条目」

原先两件事共用一句空态文案，等于是替上游背锅：豆瓣拒绝我们时用户会以为
「豆瓣这一栏本来就没内容」。改法是把失败标记带出来：

```dart
// lib/metadata/douban_client.dart
Future<({List<DoubanHot> items, bool failed})> hotListFeed({...}) async {
  if (breakerOpen) return (items: const <DoubanHot>[], failed: true);
  final ({int status, Object? body}) res = await _get(...);
  _noteStatus(res.status);
  if (res.status != 200) return (items: const <DoubanHot>[], failed: true);
  final List<DoubanHot> items = parseDoubanHotList(res.body);
  _hotCache[key] = (at: _now(), value: items);
  return (items: items, failed: false);   // 空表才算「真的没有」
}
```

- `lib/providers/douban_providers.dart`：`doubanHotProvider` 改 `FutureProvider.family<DoubanHotFeed, String>`，`DoubanHotFeed{items, failed}` 带 `static const empty`。
- 文案拆开：`discover.doubanUnavailable`（接口不可达或被限流）↔ `discover.doubanEmpty`（这一栏现在没有条目），7 语言齐。
- 榜单页 `_loadMore` 也用 `hotListFeed`：失败时**不推进游标**、不置 `exhausted`，重试重取同一页，日志多一个 `failed=…` 字段。

真机（APK **2353**，飞行模式开关）：

| 时刻 | 现象 |
|---|---|
| 13:51 飞行模式开（状态栏 ✈，Wi-Fi 与数据都没有） | 两栏都写「豆瓣榜单暂时取不到（接口不可达或被限流），这一栏空着，不用 TMDB 数据顶替。」+ 重试（`p7_16`） |
| 13:52 飞行模式关 + 点电影栏「重试」 | 电影栏恢复 6 张卡与「更多」（`p7_17`）；同一帧里综艺栏仍如实显示失败文案 |
| 13:53 点《权力的游戏 第一季》卡片 | 进统一详情：只有 `豆瓣 9.5` +「未匹配到可信的 TMDB 资料」，标题是修好的中文，不是 `b'\xe4\xb8\x80'`（`p7_18`） |

这一档的关键不是「能联网」，而是**断网时界面不说谎**：同样的空栏，断网写
「取不到（不可达或限流）」，联网但上游真的回空写「这一栏现在没有条目」。

### 2.4 榜单页在 369dp 外屏 + 放大字号下的排布

**修的是什么**：榜单页网格原来用固定 `childAspectRatio: 0.52`。卡是「海报 + 两行片名 +
豆瓣分」的竖排，字号一放大，标签区就放不下——片名第二行被下一行海报压掉。
发布包里没有黄条警示（那是 debug 才画的），所以表现为**静默裁切**。

改法（`lib/ui/discover/douban_board_state.dart` 两个纯函数 + 页面 `LayoutBuilder`）：

```dart
// 列数按可用宽度算，不钉死 3 列，也不读机型
int doubanBoardColumns(double availableWidth, {double maxTileWidth = 132, double spacing = 12}) {
  if (!availableWidth.isFinite || availableWidth <= 0) return 1;
  final int columns = (availableWidth / (maxTileWidth + spacing)).ceil();
  return columns < 1 ? 1 : columns;
}

// 单卡高度 = 海报 + 6 + 两行片名（按实际字号）+ 豆瓣分 + 2
double doubanBoardTileHeight({
  required double tileWidth, required double textScale,
  double posterAspect = 2 / 3, double titleFontSize = 12, double scoreFontSize = 11,
  double titleLines = 2,
}) { … }
```

页面侧改成 `SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: columns, mainAxisExtent: …)`，
`textScale` 取自 `MediaQuery.textScalerOf(context).scale(1)`。

**真机对照（369dp 外屏，`wm size 968x2376` + `density 420`）**：

| 图 | 版本 | 现象 |
|---|---|---|
| `p7_19_douban_board_369dp_2_0x_before_fix_2353.png` | APK 2353（修复前） | 片名第二行被下一行海报压掉：`歌手 / 2024`、`大侦探 / 第九季` 的第二行只剩上半截 |
| `p7_20_douban_board_369dp_2_0x_after_fix_2354.png` | APK 2354（修复后） | 海报完整、片名两行完整或省略号收尾、`豆瓣 4.4 / 5.8 / 7.6` 一行不缺；3 列排布不变 |

两张图同一区域（y 900–1600）逐点对比：**84.1% 的采样点不同**——确实换了排布，不是同一帧。

**3.0× 这一档：不是没验成，是到不了**（2026-12-03 查清）。设了 `settings put system font_scale 3.0` 后
`am force-stop` + 重启，截到的 `p7_21_douban_board_scale3_not_applied_2354.png`
与 2.0× 的修复后截图 **整块像素完全相同**（差异 0.0%）。当轮写的是「原因未查清」，
后来在 `lib/ui/text_scale.dart:24` 找到答案：`kMaxCombinedTextScale = 2.0`，
`combinedTextScale(appScale, systemScale)` 把乘积钳在 `[0.8, 2.0]` ——
**系统给 3.0，App 就按 2.0 渲染**，所以两次截图必然逐像素相同（设置生效了，是上限在起作用）。
护栏：`test/p11_text_scale_test.dart`「系统给到 3.0 时渲染仍是 2.0」。
因此这一档记 **BLOCKED（App 上限 2.0，设计决定）**，不拿 2.0× 的结论外推成 3.0。


---

## 3. 结论

| 项 | 结论 | 说明 |
|---|---|---|
| 「更多」入口与榜单页 | **PASS** | 入口出现、页面可用、点卡仍走站源聚合搜索，不编线路 |
| 翻页游标进 URL / 不串缓存 | **PASS** | 单测断言 `page_start=0/20` 与负游标按 0；缓存键含 type/tag/offset |
| 跨页去重 / 到底判定 | **PASS** | 17 条单测（整页重复、部分重叠、id 为空、空页同实例、tv→综艺） |
| 真机翻页（综艺） | **PASS** | 20 → 200 条逐页追加，空页后 `exhausted=true` 停止（§2.2） |
| 真机翻页（电影 `tag=热门`） | **BLOCKED（上游限流）** | 该 tag 只给 6 条、`page_start>0` 恒空；逻辑上正确地判到底 |
| 榜单脏标题（字节串） | **PASS** | `repairDoubanText` 还原 `\xHH` 并去掉 `b'…'` 外壳；真机多张卡已验证 |
| 「接口失败」与「真的没条目」的文案区分 | **PASS** | `hotListFeed` 把失败与空表分开；断网时两栏写「接口不可达或被限流」，联网复推即恢复（§2.3） |
| 榜单页在 369dp **×2.0** 下的排布 | **PASS** | 修掉固定 `childAspectRatio` 造成的片名裁切；修复前后同区域 84.1% 像素不同（§2.4） |
| 榜单页在 369dp **×3.0** 下的排布 | **BLOCKED（设计钳制 2.0）** | 系统 3.0 被 `kMaxCombinedTextScale = 2.0` 钳到 2.0（`lib/ui/text_scale.dart:24`），真机逐像素相同正是这件事；护栏见 `test/p11_text_scale_test.dart` |

单测：`test/p7_douban_board_test.dart` **22 passed**、
`test/p7_douban_module_section_test.dart` **5 passed**（定向只跑这两个文件，共 27 条）；
`flutter analyze lib --no-pub` **0 error**。

全量对比（同一条命令 `D:\dev\flutter\bin\flutter.bat test`，同一台机器，无 `FLUTTER_TEST` 之外的额外环境变量）：

| 代码状态 | 结果 | 失败用例集 |
|---|---|---|
| 基线 `f77f7cc`（独立 `git worktree`，`flutter pub get` 后跑） | **1650 passed / 47 failed** | 47 条 |
| 当前工作树（P7 未提交改动 + 本次证据） | **1674 passed / 47 failed** | 同上 47 条，**逐项完全一致** |

逐项核对方法：把两份输出的失败行按 `test/xxx.dart: 用例名` 归一化（去掉各自的项目根路径）后做集合比较，
`only-in-current = 0`、`only-in-baseline = 0`。这 47 条分布于
`p4_host_dsl_test`(10)、`p4_js_site_client_test`(9)、`p4_js_http_replay_test`(8)、
`source_health_e2e_test`(4)、`source_health_test`(4)、`source_health_persistence_test`(3)、
`p4_js_category_filters_test`(2)、`vertical_dock_geometry_test`(2)、`l10n_coverage_test`(2)、
`app_smoke_test`(1)、`l10n_keys_test`(1)、`player_tracks_test`(1，加载失败)。

⚠️ 更正：此前报告过的「1666 passed / 18 failed」**与现测不符**，18 这个数字来自更早的代码状态/更早的统计口径，
本轮以「基线 worktree 与当前工作树各跑一次」为准。


---

## 4. 证据清单（P7 现有 10 张）

1. `p7_1_douban_7_4_tmdb_7_2_2207.png` — 豆瓣 7.4 与 TMDB 7.2 并列不混
2. `p7_1_douban_rails_with_posters_2286.png` — 两栏真海报
3. `p7_2_douban_movies_rail_2285.png` — 热门电影栏
4. `p7_3_douban_card_opens_detail_2286.png` — 点卡进统一详情
5. `p7_4_douban_and_tmdb_badges_2286.png` — 两个平台徽标同时出现
6. `p7_6_douban_rails_tmdb_api_down_2346.png` — TMDB 不可达时豆瓣照常
7. `p7_7_douban_only_without_tmdb_badge_2346.png` — 只有豆瓣分时不冒充 TMDB
8. `p7_8_discover_douban_more_button_2351.png` — 本片：更多入口
9. `p7_9_douban_board_page_end_2351.png` — 本片：榜单页 + 到底 + 修好的标题
10. `p7_10_douban_board_bytes_before_fix_2350.png` — 本片：修复前的字节串标题
11. `p7_11_douban_paging_probe_2351.txt` — 本片：上游分页探测与真机日志（电影 tag）
12. `p7_12_douban_both_rails_after_tag_fix_2352.png` — 本片：tag 修好后两栏都有数据
13. `p7_13_douban_tv_board_page1_2352.png` — 本片：综艺榜单页第一页 20 条
14. `p7_14_douban_tv_board_200_end_2352.png` — 本片：翻到 200 条、底部「已经到底了」
15. `p7_15_douban_tv_paging_log_2352.txt` — 本片：20→200 逐页日志 + 空页停手
16. `p7_16_douban_unavailable_offline_2353.png` — 本片：飞行模式下两栏如实写「取不到」
17. `p7_17_douban_movie_recovered_2353.png` — 本片：恢复网络后电影栏回来，综艺栏仍如实报失败
18. `p7_18_douban_detail_rating_only_2353.png` — 本片：只有豆瓣 9.5、不冒充 TMDB、标题已修复
19. `p7_19_douban_board_369dp_2_0x_before_fix_2353.png` — 369dp×2.0：修复前片名第二行被压掉
20. `p7_20_douban_board_369dp_2_0x_after_fix_2354.png` — 369dp×2.0：修复后海报/片名/豆瓣分完整
21. `p7_21_douban_board_scale3_not_applied_2354.png` — 尝试 3.0× 的那一帧（与 2.0× 像素相同，**不可当 3.0 证据**）
22. `p7_22_device_restored_home_1_0x_707dp.png` — 设备配置恢复后：1856×2160 / 707dp / 字号 1.0
23. `p7_23_p7_targeted_tests_2354.txt` — 定向测试原始输出（27 passed）
24. `p7_24_device_config_restore_20261203.txt` — 显示配置「测试遗留 → 恢复」逐项读数与依据

（编号里 `p7_1` 有两个文件，是历史遗留的同号不同名；引用时带后缀。）
