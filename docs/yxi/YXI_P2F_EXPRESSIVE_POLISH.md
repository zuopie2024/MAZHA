# MAZHA P2F：动态渐变胶囊、详情页主操作重排、横向密度优化

基线：`67b041f`（P2E）+ APK 2171。本轮不推翻 P2E 业务逻辑，不改播放器/订阅源/网盘/TMDB base/`WatchlistStore`/收藏与历史数据结构。

## 一、动态渐变消息胶囊（`lib/ui/feedback/message_capsule.dart`）

- 沿用同一组件，新增 `MessageTone { info, success, warning, error }` 与 `AppFeedback.warning(...)`、`show(..., tone)`、`once({key, ...})`。
- `_palette(tone)` 每类三段低饱和深色：success `#10231B/#1E3A2C/#16402F`、warning `#241B10/#3A2A12/#2C2410`、error `#26141A/#3B1A22/#2A121B`、info `#1B1A22/#2A2740/#1F2236`。
- 渐变缓慢漂移：`AnimationController(duration: 14s)..repeat(reverse: true)` + `_DriftTransform extends GradientTransform`，位移 `(progress - 0.5) * bounds.width * 0.12`，stops `[0, 0.45 + 0.1 * drift, 1]`。
- 同一条消息在显示期间色调固定（tone 决定，不随时间随机换色）；文字统一 `TextDecoration.none`、13.5sp、`height 1.28`；胶囊 `BorderRadius.circular(999)`、无硬边框、无矩形外观；不占布局（`Overlay` + `Positioned(top: safeTop + 10)`），保留队列/去重（`duplicateWindow = 1200ms`）/进出动画（260ms 进、200ms 退）。
- `once()` 用于「启动类提示」场景，同一 key 在进程内只弹一次；本轮没有可用调用点（见 §二）。

## 二、启动「软件接口免费」提示 —— BLOCKED

要求在仓库中**不存在**该文案，也没有任何启动 toast 实现，因此无法迁移：

```
grep -rn "软件接口免费" lib/ assets/            → 0 命中
git log --all -S"软件接口免费" --oneline        → 0 命中
adb shell grep -rn "软件接口免费" /sdcard/Android/data/com.m3catvod/files → 0 命中
```

`lib/main.dart` 的启动流程只做 Provider 预热与首帧，没有 SnackBar/Toast 调用。按「不得编造」处理：该项标 **BLOCKED**，待提供真实文案与触发条件后再接 `AppFeedback.once(...)`。

## 三、详情页主操作组（`lib/ui/detail/unified_detail_view.dart`）

- 顺序改为：Hero/Logo → **四段相连主操作组** → 评分徽标 → 元信息胶囊 → 简介 → 后续模块。
- 四段内容：`播放/搜索片源`（`playable` 决定，flex 2）→ `换源`（`hits.length > 1` 才高亮）→ `追剧`（`WatchlistStore`，电影 `enabled: false`）→ **`播出日历`**（`Icons.calendar_month_rounded`，`selected: hasAirData`，点击直接打开 P2D 抽屉 `showDetailAirCalendar(...)`，电影隐藏）。
- 收藏从操作组移出，改由顶栏 `DetailTopControls.favorite: DetailFavoriteButton(...)` 独立入口承载，存储/状态/取消行为不变；本组不新增第五段。
- 删除下方重复的 `DetailAirEntry` 长条；播出抽屉、`next/last` 数据与季切换逻辑保留。

## 四、演员头像（纵向椭圆）

`_CastAvatar`：`w = 52`、`h = 68`、`BorderRadius.circular(h / 2)`，`ClipRRect` + `TmdbPicture(alignment: Alignment.topCenter)`，无图时同形状占位（`surfaceContainerHighest`）。姓名/角色文案与人物顺序不变。

## 五、全部集数与播出日历

- 全部集数抽屉：`GridView.builder` + `SliverGridDelegateWithFixedCrossAxisCount`，列数按**当前逻辑宽度**推导：`>= 760 → 3 列`、`>= 520 → 2 列`、否则 1 列（707dp 内屏实际落 2 列）；`mainAxisExtent: 104`、间距 8。
- 剧集缩略图 96×54 → **118×66**，集号角标保留；可播集显示 TMDB 集名与时长，站源无此集仍灰显「站源无此集」。
- 修复重复标题：站源标题与 TMDB 集名相同时不再渲染第二行。
- 站源/线路：`lineChips` 改为横向 `SingleChildScrollView + Row<ChoiceChip>`（9 条线路不再换行溢出）；一条线路时不出组。
- 播出日历季切换已是 `ConnectedButtonGroup(height: 40, showLabels: true)`；内容仍为分组竖向行（剧照 + `S/E · 集名` + 日期 · 时长），**未做横向平铺** → PARTIAL。

## 六、详细信息横向布局

`_DetailInfoSection` 的两段行改为 `_InfoGrid`：`LayoutBuilder` 按宽度分 1 / 2 / 3 列（阈值 460 / 720），每格 `_InfoCell`（13px 图标 + `caption2` 标签 + `caption1` 值，无卡片）。去重规则继续生效（年份/片长/类型/评分不进表），空段隐藏。

## 七、制作公司 Logo 长椭圆

`_CompanyOvals`：高 44 横向滚动列表，每项胶囊 `BorderRadius.circular(999)` + `surfaceContainerHigh@0.55` + `outlineVariant@0.45`；有 `logoPath` 时先渲染 40×20 的 `TmdbPicture`（`TmdbImageKind.logo`、`fit: contain`、`showErrorLabel: false`，走现有图片基址与缓存），再跟公司名；无 logo 或加载失败只剩公司名（明确 fallback，不用图标冒充）。

## 八、预告片：不再唤起第三方

`detail_trailer_card.dart` 移除 `url_launcher` / `LaunchMode.externalApplication`。点击改为应用内底部说明面板：来源平台、说明「应用内播放器只播放站源直连媒体流，这类页面地址无法直接播」，提供「复制链接」与「关闭」。数据字段（name/site/official/watchUrl）完整保留，不伪造播放成功、不自动外跳。

## 九、验证

- `dart format`：本批 5 文件（0 changed，均已格式化）。
- `dart analyze lib`：**0 error / 291 issues**（warning/info；含 `favorited`/`_toggleFavorite` 未引用）。
- `flutter test --no-pub`：**1097 passed / 18 failed**，与基线 1097/18 同源（`app_smoke_test`、`l10n_coverage_test` ×2、`l10n_keys_test`、`vertical_dock_geometry` 等）。
- 模块测试：`p2e_expressive_test` + `detail_episode_media_test` + `detail_scroll_tap_test` = 22 条全过。

## 十、结论

| 项 | 结论 |
| --- | --- |
| 动态渐变胶囊（无下划线/语气/不抖动） | PASS（真机截图 + 单测） |
| 启动「软件接口免费」迁移 | BLOCKED（仓库无此文案） |
| 详情页顺序与日历第 4 段 | PASS |
| 删除下方重复播出长条 | PASS |
| 收藏保留于顶栏 | PASS |
| 纵向椭圆头像 | PASS |
| 全部集数多列 + 放大剧照 | PASS |
| 站源/线路相连组 | PARTIAL（横向滚动 ChoiceChip，未做相连组） |
| 播出日历横向平铺 | PARTIAL（仍是分组竖行） |
| 播出日历季切换相连组 | PASS |
| 详细信息横向多列 | PASS |
| 制作公司 Logo 长椭圆 | PASS（有 logo 显示，失败回退文字） |
| 预告片不外跳 | PASS |
| 「我的」设置项相连组 | NOT DONE（本轮未改） |
| 外屏 / 半展开 / 横屏 | NOT TESTED |
