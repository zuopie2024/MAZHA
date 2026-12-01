# YXI P2G：海报驱动色彩、滚动黏合与详情页结构重排

基线：`afd1e9e7fd165fb05edd892c951d760e306bd6b8`（P2F，APK 2175）
本阶段 APK：2177（`versionCode=2177`，装机 2026-12-01 09:10:02，SM-W9025 内屏 1856×2160 / 420dpi）

## 一、A：海报主色驱动的色彩系统

- 色源：沿用 `lib/ui/detail/detail_accent.dart` 的 `DetailAccent.resolve()`（海报优先、背景图兜底，走 `PosterPalette` 缓存，不重复下载），详情页仍通过 `DetailAccentScope` 下发同一色值。
- 消息胶囊（`lib/ui/feedback/message_capsule.dart`）改为读取 `DetailAccentScope.maybeOf(context)?.color`：
  - 新增 `_toneColors(tone, accent)`：先把语气底色压成低饱和深底，再把海报主色按语气强度（success 0.42 / warning 0.36 / error 0.34 / info 0.30）混入；
  - 主色使用 `HSLColor` 降到 0.18–0.46 亮度、0.15–0.70 饱和度后再混，保证白字对比度；
  - **删除 14 秒周期漂移**（`_drift` 控制器与 `_DriftTransform` 一并移除），换作品时用 420ms `TweenAnimationBuilder<Color?>` 做色值过渡；
  - 保留：不占布局、顶部滑入滑出、队列串行、`duplicateWindow` 去重、无下划线。
  - 非详情页没有 Scope 时回落 `Theme.colorScheme.primary`（中性），不崩。
- 验收：`p2g_5_capsule_poster_accent_2177.png`（同一作品暖棕主色下的胶囊底色，已不再是固定的深绿/深紫）。

## 二、B：海报—毛玻璃—滚动的黏合

根因不是渐变参数，而是 **视差位移会造出空隙**：旧实现 `Transform.translate(offset: -parallax)` 把图片整体上移，图片自身高度不变，于是 Hero 底部空出一条透明带，滚动到中段就会"露出海报底边"。

修法（`lib/ui/detail/detail_hero.dart`）：

- 背景图改为 `Positioned(top: -parallax, left: 0, right: 0, bottom: 0)`：图片实际高度 = `height + parallax`，任何滚动进度下都不存在空隙；
- 毛玻璃带高度由 `(height * 0.47).clamp(120.0, 280.0)` 推导（跟随窗口而非固定设备常量），`bottom: -1` 消除 1px 缝；
- 滚动过程证据：`p2g_1`（顶部）→ `p2g_2`（中段，海报延伸至视口顶且无硬线）→ `p2g_6`（完全进入正文，无残留边）。

结论：PASS（内屏；外屏/半展开/横屏 NOT TESTED）。

## 三、C：顶部结构重排与收藏下架

- 顺序改为：Hero/Logo → 元信息胶囊 → 四段相连操作组 → 评分 → 简介 → 选集/站源 → 其余。
- 四段组：播放/搜索片源 · 换源 · 追剧 · 播出日历（电影隐藏日历段，逻辑沿用 `hasAirData`）。
- 收藏下架：
  - 删除详情页顶栏 `DetailFavoriteButton`（改为 `SizedBox.shrink()`）；
  - 删除 `_toggleFavorite()` 及其实例状态引用；
  - 「我的 → 数据与同步」副标题去掉「收藏 · 」；
  - **未删除任何历史收藏数据、未清空本地存储**；`data_hub_view` 内的导入/兼容读取仍然存在（只读，不写入新数据），因此"收藏入口全站不可达"这一步标 **PARTIAL**，需要单独一轮把数据页的收藏区块也摘掉。
- 验收：`p2g_7_detail_top_return_2177.png`（顶栏仅返回 + 分享）。

## 四、D：评分平台真实 Logo —— BLOCKED

- 现状数据侧：`TmdbInfo` 只带 TMDB `vote_average` / `vote_count`；仓库没有豆瓣 / IMDb / Rotten Tomatoes / Metacritic / Trakt 的接口、Key 或 Worker。
- 现状资源侧：`assets/` 只有字体（JetBrainsMono / Outfit / Twemoji），**没有任何平台 Logo 资源**；`RatingSourceMeta.asset` 恒为 null，徽标是品牌色短名。
- 结论：D **BLOCKED**。缺的是"可用于分发的平台 Logo 素材 + 至少一个非 TMDB 的真实评分来源"。按任务要求，不用文字冒充 Logo、不自制图形、不虚构接口，因此本轮不实现。
- 需要补充的信息：平台 Logo 的合法来源与授权范围；非 TMDB 评分的获取方式（自建 Worker / 第三方 Key）。

## 五、E：制作公司只显示 Logo

- `_CompanyOvals` 改为只渲染 `ref.hasLogo` 的公司：无 Logo 直接隐藏，不显示公司名、不放占位图形，高度 40、宽 84、`BoxFit.contain` 不拉伸。
- 验收：`p2g_4_cast_rotated_oval_info_grid_2177.png`（该作品公司无 Logo，整段隐藏，不留空标题）。

## 六、F：演员头像旋转 45°（照片不转）

- 新增 `_RotatedOvalClipper(width: 52, height: 68, turns: 0.125)`：只把**裁剪路径**（椭圆）旋转 45°，照片本身保持正向、不拉伸。
- 旋转后外接圆 `extent = 72`，避免相邻头像互相裁切；无头像时用同形状的占位底 + 姓名首字。
- 验收：`p2g_4_cast_rotated_oval_info_grid_2177.png`（斜向椭圆，人脸正向）。

## 七、G：站源 → 季 → 查看集数

- `sourceAndEpisodes` 顶部改为 `ConnectedButtonGroup(height: 44, showLabels: true)`：
  1. 站源（真实站点名，`hits.length > 1` 才可点，点击走既有 `_openSourcePicker`）；
  2. 季（仅 `seasonCount > 1` 时出现，无季则整段不渲染、不留空位）；
  3. 查看集数（`firstEpisodes.isEmpty` 时禁用，打开既有集数抽屉）。
- 同时删掉旧的「全部集数」TextButton 与站源 TextButton，避免重复入口。
- 验收：`p2g_1_detail_order_meta_group_rating_2177.png`（站源｜查看集数 两段相连；该作品 1 季故季段隐藏）。

## 八、H：播出日历横向平铺

- 新增 `_AirGrid` / `_AirTile`：`LayoutBuilder` 按宽度 1/2/3 列，`mainAxisExtent: 96`，每格 `EpisodeThumb` 118×66 + `S/E · 集名` + `日期 · 时长`；分组（即将播出 / 已播出 / 暂无日期）保留，缺日期仍显示「暂无日期」，不补造日期。
- 验收：`p2g_3_air_calendar_grid_2177.png`（21 集两列平铺，真实剧照与 47 分钟）。

## 九、I：「我的」设置相连组 —— 未实施（PARTIAL/NOT DONE）

- `lib/ui/settings/settings_view.dart` 直接指向 `ThemeCenterView`，`player_settings_view.dart` 以独立开关/滑杆为主；本轮没有找到"同一维度、互斥、有明确选中态"的设置项可以直接换成相连组而不改变行为与存储键。
- 结论：I **NOT DONE**，需要先确认哪一组设置属于互斥同维度（例如外观"浅色/深色/跟随系统"是否允许改造成相连组）。

## 十、J：预告片

- 维持 P2F 的安全边界：不引入 `url_launcher`、不 `externalApplication`；点击展示应用内说明 + 复制链接。
- 本轮未改播放器内核。视觉与点击路径在样本作品上无预告片数据（样本无有效 trailer），标 **NOT TESTED**。

## 十一、验证

- `dart analyze lib`：**0 error / 289 issues**（P2F 为 0 error / 291；减少的是本阶段删除的死代码，无新增问题）。
- `flutter test --no-pub`：**1097 passed / 18 failed**，与 P2F 基线完全一致（18 条同源：`app_smoke_test`、`l10n_coverage_test`×2、`l10n_keys_test`、`vertical_dock_geometry` 等）。
- 测试调整（因需求导致的 IA 变化，非掩盖）：`test/data_hub_entry_test.dart` 副标题断言去掉"收藏 · "；`test/detail_scroll_tap_test.dart` 线路芯片选择器改为"ChoiceChip 内的文字"（站源相连组也会显示站点名，原选择器会命中两个），并去掉已不存在的"选集"分类页点击。
- APK 2177：`37,787,510 B` / `SHA256 70E7ED88347A7F3A5FABBD8A4C1CD54E0B5D06DB820B142602F1F3E9DC6AE01B`。

## 十二、逐项结论

| 项 | 结论 | 说明 |
| --- | --- | --- |
| A 海报主色驱动 + 胶囊联动 | PASS | 胶囊读 `DetailAccentScope`，删周期漂移，420ms 过渡 |
| B 滚动黏合不露边 | PASS（内屏） | 视差改为 `top:-parallax / bottom:0`，见三态截图 |
| C 顺序重排 | PASS | 元信息在组之前、评分在组之后 |
| C3 收藏下架 | PARTIAL | 详情页/入口已下架、不写新数据；数据页仍有只读兼容区块 |
| D 评分平台 Logo | BLOCKED | 无 Logo 素材、无非 TMDB 数据源 |
| E 公司只显示 Logo | PASS | 无 Logo 隐藏，不文字回退 |
| F 头像旋转 45° | PASS | 只转裁剪形状，照片正向 |
| G 站源→季→查看集数 | PASS | 无季不留空位，无重复入口 |
| H 日历平铺 | PASS | 两列网格，真实数据 |
| I 我的设置相连组 | NOT DONE | 未找到可安全替换的互斥同维度设置 |
| J 预告片 | NOT TESTED | 样本无预告片；代码仍禁外跳 |
| 外屏 / 半展开 / 横屏 | NOT TESTED | 设备全程展开，未用改分辨率伪造 |

## 十三、证据

`docs/evidence/yxi_p2g/`

- `p2g_1_detail_order_meta_group_rating_2177.png`
- `p2g_2_scroll_mid_hero_no_edge_2177.png`
- `p2g_3_air_calendar_grid_2177.png`
- `p2g_4_cast_rotated_oval_info_grid_2177.png`
- `p2g_5_capsule_poster_accent_2177.png`
- `p2g_6_scroll_pure_content_2176.png`
- `p2g_7_detail_top_return_2177.png`
