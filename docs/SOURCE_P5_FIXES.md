# MAZHA P5 体验收尾修复批次

基线：`8b84f2e`（导航修复 `5cae810` / 观看记录 `79d6177` / 文档 `8b84f2e`）。
本批按「先修后说」执行：每个问题只留一个实现，不新增设置页，不动播放引擎、站源解析、TMDB 客户端与云盘认证。

## 1. 横向导航变形 + 设置合并

**根因**：`NavigationDock` 横向分支用 `Flexible` + `ConstrainedBox(maxWidth: _maxExtent)`，而 `_maxExtent` 在 5 个目标时返回 `double.infinity`。松散约束下整条栏缩成几枚图标的小胶囊贴在右侧，标签全部丢失（`p5_home.png` 可见）。

**实现**（`lib/ui/navigation_dock.dart`）：
- 横向约束改为有限值：`maxWidth = min(_maxExtent, MediaQuery.sizeOf(context).width - 2 * _edgeMargin)`，让栏铺满可用宽度、五项均分；
- 保持 `5cae810` 的有限几何前提（不能回到无限宽，否则玻璃捕获层算纹理时 `Infinity.toInt()` 会整屏黑）；
- 纵向分支完全未改（原尺寸、滑动收缩、标签显隐保留）。

**设置合并**（`lib/ui/theme/theme_center_view.dart`、`lib/ui/shell/app_shell.dart`）：
- 删除独立「导航模式」分区与重复的「显示悬浮纵向导航栏」开关，方向胶囊并入「导航栏样式」分区；
- 内屏默认纵向、外屏恒横向；`_dock` 去掉 `floatNavXxx` 开关判定与 `SizedBox.shrink()`（旧值会让 dock 永久消失且无从恢复）。

**验收**：内屏横向 `p5_nav_horizontal.png` —— 整条胶囊铺满、五项图标+标签均匀、Lens 覆盖当前项；切换后 `flutter error=0`、`invalid matrix` 计数 0。外屏（折叠态）本机无外屏，NOT_TESTED。

## 2. 只保留统一详情页

- 新增 `lib/ui/detail/unified_open.dart::openUnifiedDetail(siteKey:, vodId:, vodName:, year:)`：按订阅站点 + `detailProvider` 拉 `Vod`，再 push `UnifiedDetailView`；站点/条目缺失静默返回，无死路由。
- 入口统一：`home_view.dart`、`search_view.dart`（多来源弹层）、`site_view.dart` 全部改走该函数。
- 保留业务能力：`lib/ui/detail/detail_actions.dart` 承接 `playSourceEpisode(...)` 与 `decodeEpisodeName(...)`。
- **删除** `lib/ui/detail/detail_view.dart`（旧详情页与其抽屉、资源骨架、聚合分支全部移除）。`grep` 确认 `lib/` 内已无裸 `DetailView(`，仅剩 `unified_detail_view.dart` 的 import。

**验收**：`p5_detail_unified.png` —— 真实 TMDB 数据：背景大图、标题「走马上任」、2026 / 喜剧、TMDB 7.2、真实剧情简介、演员及人物（头像 + 姓名 + 角色）、导演/编剧/主演、制作公司（Tencent Video / 海西传媒集团 / BenMountain Media Group）、播出平台、类型。站源资源仍在同一页下方。

## 3. 搜索结果多行自适应

`lib/ui/search/search_view.dart` 结果网格由固定 `crossAxisCount: 3` 改为 `SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 132, childAspectRatio: 0.56, mainAxisSpacing: 14, crossAxisSpacing: 10)`。列数随可用宽度计算，展开态自动多列。

**验收**：`p5_search_grid.png` —— 内屏一行 4 列、多行滚动、标题两行不互相覆盖、年份/来源 chip 正常。外屏折叠态 NOT_TESTED。

## 4. 观看记录视觉

- 进度填充 `tintStrong` alpha `0.16 → 0.30`，圆角裁切保持不变；
- 末端百分比改为按卡片高度自适应：`LayoutBuilder` + `(maxHeight * 0.62).clamp(20, 56)`，仍粗体、向右渐隐；
- 未改左滑删除、确认删除、列表补位与数据隔离。

**验收**：代码 + `history_card_test.dart` 5 例通过；设备清除过数据后历史为空，本轮无真实记录可截图，真机视觉 PARTIAL/NOT_TESTED（不伪造）。

## 5. 语言选择与发现页实时预览

- 语言区改为两列胶囊网格（`_LangPill`：选中打勾 + 主题色描边），七语言 + 跟随系统，点选即生效并持久化；TMDB 语言/地区/图片语言联动逻辑未动。
- 删除「真实组件预览」，替换为 `lib/ui/theme/discover_preview.dart::DiscoverLivePreview`：真实发现页结构（主题渐变背景 + Hero 大图 + TMDB 胶囊 + 标题/年份/评分 + 海报横排），读取真实 `tmdbTrendingProvider`，只读、无副作用。
- `mine_view.dart` 状态卡文案（运行中/待就绪/个站点/订阅地址/内核/已就绪/未加载）接入 `AppStrings`。

**验收**：`p5_nav_horizontal.png` 同屏可见两列语言胶囊；发现页预览在 `theme_center_view` 顶部渲染真实《奥德赛》Hero（见导航截图同批证据）。其余页面硬编码中文仍存在，全局覆盖 PARTIAL。

## 6. 网盘扫码（未实现，已定位）

全仓（`lib/`、`android/` 的 dart/java/kt/xml）不存在「选择任意网盘扫码后即可播放 / 夸父扫码登录 / 优汐扫码登录 / 嘟嘟扫码登录」任何字符串；这些名字只出现在 `lib/catvod/catvod_models.dart` 的线路别名注释里。当前唯一的授权链路是 `player_view.dart::_authorizeQuark` → `showQuarkTvLogin` → 成功后重放 `playerProvider`。

判定：那个老式弹窗由站源 jar 自己弹出（Android 原生对话框），二维码生成与轮询都在 jar 内部。要统一到现有夸克扫码 UI，必须先反编译站源 jar 提取三大网盘的二维码/轮询接口，而 `android/`、`spider/` 属保护范围。**该项 NOT_TESTED / 未实现**，需要你确认是否允许对站源 jar 做逆向。

## 7. 站源导入默认选择

`home_view.dart` 的 `SelectedSiteNotifier` 重写：删除「优先 type==0」「含玩偶/wogg 就选它」两段特判；改为 `playableSites(config).first.key`（订阅原始顺序的第一个有效源），选择写入 `SharedPreferences` 的 `ui.selected_site`，重启恢复；已存在用户选择时不覆盖。

**验收**：代码 + 静态核对；设备端当前只有一条订阅，无法对照多源导入顺序，真机 PASS/PARTIAL 见总表。

## 汇总

| 项 | 状态 | 证据 |
| --- | --- | --- |
| 1 横向导航 | PASS（内屏）/ NOT_TESTED（外屏） | `p5_nav_horizontal.png` |
| 1 设置合并 | PASS | 同上（导航栏样式内胶囊） |
| 2 统一详情页 | PASS | `p5_detail_unified.png` |
| 3 搜索多行 | PASS（内屏）/ NOT_TESTED（外屏） | `p5_search_grid.png` |
| 4 记录视觉 | PARTIAL（代码+单测，无真实记录截图） | `history_card_test.dart` |
| 5 语言/预览 | PARTIAL（选择器与预览 PASS，硬编码中文未清完） | `p5_nav_horizontal.png` |
| 6 网盘扫码 | NOT_TESTED / 未实现（需逆向 jar） | 代码检索结论 |
| 7 站源默认 | PARTIAL（代码完成，缺多源导入对照） | 代码 |

- `flutter analyze lib --no-pub`：196 issues / **0 error**。
- `flutter test`：`history_card_test` + `aggregate_search_coverage_test` + `tmdb_settings_test` + `tmdb_image_service_test` = **28 passed**。
- 正式 APK：`app-arm64-v8a-release.apk` **17,287,851 B**，SHA256 `B3E3B934F25D7A55D4490BE5AC9FE927CB6F79E852FE62DF85A72565E517FEBE`，versionName `0.1.0`，装机 `2026-11-12 17:10:28`。
- 代码提交 `8f0d8e1`。
