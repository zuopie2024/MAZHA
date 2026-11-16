# P6 第 6 项 · 七语言本地化收尾（详情页 / 发现页 / 全应用扫描）

基线：`fce9dae`（第 6 项播放器面板接线完成）
本次代码提交：`6ce7483`；文档提交见本文件所在提交。

## 一、详情页入口诊断（m60248 要求先查清）

| 可能原因 | 结论 | 证据 |
| --- | --- | --- |
| 路由 / 页面跳转失败 | **否**。`UnifiedDetailView` 由 `Navigator.push` 进入，点击即入栈 | 真机截图 `item6_detail_zh.png`（音速三兄妹，从首页海报进入） |
| TMDB 认证失败 | **不影响进入**。TMDB 只影响「正在匹配 TMDB 资料…」之后的区块 | 详情页在无 TMDB 数据时正常渲染分区与线路 |
| 网络 / 接口失败 | 部分存在（TMDB 直连偶发超时） | 发现页模块出现 `tmdbNetworkFail` 文案与「重试」 |
| 作品匹配 / ID 映射 | **否**。站源 `vodId` 直接进 `_SourcePanel` | 线路与选集显示「光影｜不卡 · 线路 · 共 40 集」 |
| 无可用数据 | **否**。首页任选一部即可进入 | 同上 |
| adb 注入点击被无障碍悬浮层拦截 | **是（真实存在）** | `hello.litiaotiao.app`（`appop=CREATE_ACCESSIBILITY_OVERLAY`），先前点「记录」落「发现」、另一次落系统日历 —— 见 `docs/SOURCE_P6_ITEM6_OVERLAY_DIAG.md` |
| 测试环境无法渲染详情 | 已解决：新增组件级测试用 Fake 数据隔离网络 | `test/detail_view_l10n_test.dart` 9 例全绿 |

结论：详情页入口本身没有代码缺陷。真机上「进不去」的观测来自 adb 注入点击被悬浮层拦截与站源侧解析受限，不是详情页路由或数据映射问题，本次未改路由与数据逻辑。

## 二、详情页本地化

- 新增 `lib/l10n/detail_strings.dart`：**48 个 key**（`detail.*`），七语言 zh/en/es/fr/ja/ko/ru。
- 接线：`lib/ui/detail/unified_detail_view.dart`（48 处，中文覆盖从 48 行 → **0 行**）、`lib/ui/detail/unified_open.dart`（1 处 SnackBar）。
- 动态插值：`detail.asRole{role}`、`detail.minutes{count}`、`detail.lineN{index}`、`detail.totalEpisodes{count}`、`detail.showAllEpisodes{count}`、`detail.resourceSummary{resources}{sources}`、`detail.sourceError{error}`。
- 不改变数据源、排序、匹配规则与路由。

## 三、发现页本地化

- 新增 `lib/l10n/discover_strings.dart`：**61 个 key**（8 个模块标题 + TMDB 状态 + 分区标题 + 状态与面板），七语言。
- `lib/metadata/tmdb_module.dart`：`label` → `labelKey`；豆瓣阻断文案改稳定 key `discover.doubanBlocked`（已补七语）。
- `lib/metadata/tmdb_client.dart`：阻断模块不再塞中文，`message: ''`，由 UI 解析 key。
- 接线：`discover_view.dart`（35 行 → 0）、`discover_modules.dart`（8 → 0）、`immersive_hero.dart`（1 → 0）、`collection_view.dart`（4 → 0）。
- Hero 布局、海报、动态色、轮播、排序、交互未改。

## 四、全应用扫描（前后差异）

| 轮次 | 含中文字面量的文件数 | 行数 |
| --- | --- | --- |
| 本次开工前（排除 `lib/l10n/`、`lib/dev/`） | 73 | 829 |
| 本次完成后 | **59** | **499** |

剩余集中在（按行数）：`diag/diag_records.dart` 35、`ui/search/search_view.dart` 30、`catvod/aggregate_search_coordinator.dart` 28、`ui/pan/quark_tv_login_view.dart` 24、`ui/subscription/subscription_view.dart` 20、`ui/home/home_view.dart` 19、`catvod/catvod_repository.dart` 18、`theme/theme_style.dart` 17、`ui/pan/pan_login_view.dart` 17、`metadata/tmdb_client.dart` 16、`ui/pan/quark_drive_view.dart` 16、`ui/settings/diag_view.dart` 16、`providers/catvod_providers.dart` 14、`ui/player/widgets/player_media_info.dart` 14、`ui/settings/tmdb_section.dart` 14、`ui/person/person_detail_view.dart` 13、`ui/settings/player_settings_view.dart` 11、`ui/shell/source_sheet.dart` 10、`ui/player/controller/playback_error_text.dart` 9、`ui/theme/color_editor_dialog.dart` 9。

分类（不混为一谈）：

1. **技术日志 / 诊断**（不计入用户界面文案）：`diag/diag_records.dart`、`ui/settings/diag_view.dart`、`catvod/aggregate_search_coordinator.dart` 的 `_log` 文本、`providers/catvod_providers.dart` 的调试输出。
2. **站源回传数据**（不可本地化，来自第三方 jar）：`metadata/tmdb_client.dart` 的部分异常映射、`catvod/catvod_repository.dart` 的上游错误串。
3. **仍需本地化的正式界面文案**：search / home / subscription / quark 与 pan 登录 / source_sheet / player_settings / tmdb_section / person_detail / color_editor_dialog / player_media_info / playback_error_text。

本次交付的是第 1、2 类之外**详情页与发现页**的全部文案；第 3 类剩余清单已如上如实列出，作为下一步的确定范围（不缩减、不隐藏）。

## 五、测试

- `test/detail_view_l10n_test.dart`（新增，9 例）：七语渲染不溢出、无未替换占位、英文不出现中文分区标题、俄语长文案不溢出。
- `test/discover_module_l10n_test.dart`（新增，7 例）：七语模块标题取 `discover.module.*`、空态文案本地化、无溢出。
- `test/l10n_keys_test.dart`（新增，14 例）：四张表 × 七语齐全非空、插值占位一致、非中文不得照抄中文、源码 `id()/idf()` 字面量全部可解析、详情/发现源码零中文残留。
- 回归：`player_option_l10n_test`、`player_panel_layout_test`、`l10n_coverage_test`、`theme_preview_test`、`detail_section_order_test`、`player_episode_logic_test`。
- 合计 **70 passed**。
- `flutter analyze lib --no-pub`：**237 issues / 0 error**。

本轮修掉的真实缺陷（测试发现，非为了凑绿）：
1. `_SourcePanel` 标题行「线路与选集 + 来源名」英文溢出 77px → 两段均改 `Flexible + ellipsis`。
2. 资源中心标题行同结构，同样改为 `Flexible + ellipsis`。

## 六、真机（Samsung SM-W9025 / Android 15）

- 中文详情页渲染 PASS（`item6_detail_zh.png`）：剧情简介 / 演员及人物 / 主演 / 线路与选集 · 光影｜不卡 / 线路 / 选集 共 40 集 / 查看全部 40 集 / 第01集。
- English / Français 的详情页与发现页：**NOT_TESTED**。原因：`hello.litiaotiao.app` 无障碍悬浮层拦截 adb 注入点击（点「记录」落「发现」、点「我的」落详情、一次落系统日历），按任务要求未擅自关闭或改其授权；真机验证依赖用户手指操作，本轮未取得。
- 语言切换与重启保持：此前批次已在该设备验证 PASS（`item6_mine_en.png` English「我的」、`français` 同批）。

## 七、构建与保护范围

- APK：`18,338,952 B`
- SHA256：`5CA7D7832A100C6EAB69638A21C45B79F707C271AE443DD8A453F0ADEAEB6A20`
- `versionName=0.1.0`、`versionCode=2004`、arm64 release
- 装机时间：`2026-11-16 18:24:43`
- `android/`、`pubspec.yaml`、`spider/` 相对 `2692892`：**0 行 diff**
