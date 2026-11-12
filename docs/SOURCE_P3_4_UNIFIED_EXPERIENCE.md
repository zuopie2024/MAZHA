# SOURCE-P3-4 统一影视体验（语言 / 导航 / 详情 / 播放）

## 1. 范围
按 m54175 四批实施：①七语言 + TMDB 语言/地区联动 ②内屏导航模式 + Lens 覆盖 ③统一详情页信息分区 ④竖屏播放页影视信息区。

## 2. 批次与提交
| 批次 | 提交 | 内容 |
| --- | --- | --- |
| 1 | `a04e4b2` | `lib/l10n/app_language.dart`（7 语言 + TMDB language/region）、`lib/l10n/app_strings.dart`（中文为 key，当前语言→en→原文回退）、`ui_localizations.dart` 七语言、`AppearanceSettings.regionCode/navMode`、`TmdbClient` 增 `region/imageLanguage` 与 `append_to_response=credits,images,watch/providers,recommendations`、`include_image_language`、`watch_region`；`tmdb_models` 增 `TmdbImage/TmdbProvider/pickLocalizedImage`、`TmdbInfo` 扩字段 |
| 2 | `c155380` | 内屏「导航模式」胶囊分段（只在内屏渲染）、`innerDisplayProvider`、`_dock` 按 `navMode` 选轴、纵向导航尺寸回滚到原版、`verticalLensRect` 改为包住选中项并居中夹边 |
| 3 | `73e40f9` | `UnifiedDetailView` 补齐演员（含角色）/播出平台/类型/制作公司/剧照大图/详细信息/猜你喜欢 |
| 4 | `45d4c76` | `PlayerMediaInfo`：视频下方简介 + 预览选集（前 6 集）+ 查看全部集数 + 演员/平台/类型/详细信息/猜你喜欢；切集复用 `_switchTo` |

## 3. 语言与 TMDB 映射
`AppLanguage` 集中维护：zh-Hans→zh-CN/CN、en→en-US/US、es→es-ES/ES、fr→fr-FR/FR、ja→ja-JP/JP、ko→ko-KR/KR、ru→ru-RU/RU。
图片优先当前语言 → 无语言标记 → en → 票数最高，永不返回空；地区平台取 `watch/providers?watch_region=<region>`。
TMDB 资料与站源资源解耦：语言/地区只影响 TMDB 层，聚合搜索与播放链路不变。

## 4. 测试与构建
- `flutter analyze lib`：0 error（193 issues 均为既有 info/warning）。
- `flutter test tmdb_settings_test tmdb_image_service_test aggregate_search_coverage_test` → **23 passed**。
- 正式包 `app-arm64-v8a-release.apk`：**17,309,703 B**，SHA256 `BAA92138CB8AFA3964811AE346AA0B630C5784FA95DD661140223711EF29D5F3`，`adb install -r` 成功，`lastUpdateTime=2026-11-12 14:00:20`。

## 5. 真机验收（SM-W9025 内屏 1856×2160）
| 项 | 结果 | 依据 |
| --- | --- | --- |
| 语言选择器七种语言齐备 | PASS | 外观页「语言」分区含 跟随系统/中文/English/Español/Français/日本語/한국어/Русский |
| 切 English 全局刷新 | PARTIAL | 我的页 Library/Preferences/Appearance/Playback/About MAZHA、dock Sources/Discover/History/Search/Mine 均英文；状态卡「运行中·个站点·已就绪」与部分设置区块仍中文 |
| 切 日本語 全局刷新 | PARTIAL | ライブラリ/視聴履歴/Quark ドライブ/設定/外観/再生設定/MAZHA について、dock ソース/見つける/履歴/検索/マイページ 均日文；状态卡仍中文 |
| 语言持久化 | PASS | 切日本語后重进 App 仍为日文 |
| TMDB 随语言/地区更新（标题/简介/海报/平台） | NOT_TESTED | 该机直连 api.themoviedb.org 100% 丢包，需 `--dart-define=TMDB_BASE_URL=http://127.0.0.1:8099/3` + 代理包方可复验；本轮未构建代理包 |
| 导航模式仅内屏出现 | PASS | 内屏外观页出现「导航模式」，含说明「内屏默认悬浮纵向；外屏始终使用横向导航」 |
| 默认纵向 + 切换横向 | PASS | 默认选中悬浮纵向；切「悬浮横向」后开关文案变「显示悬浮横向导航栏」，返回后 dock 变为底部横排 |
| 选择持久化 | PASS | 重启 App 仍为横排 dock |
| 外屏不出现该设置项 | NOT_TESTED | 设备当前为展开态，无折叠外屏可测 |
| Lens 完整包住选中项 | PARTIAL | 纵向/横向 dock 观感正常、未越界，未逐像素核对覆盖尺寸 |
| 详情页新分区真实数据 | NOT_TESTED | 需 TMDB 网络与站源命中，本轮环境不具备 |
| 播放页下方信息区 / 查看全部集数 / 真实切集 | NOT_TESTED | 同上，未做真实播放链路验证 |

## 6. 保护范围
`git diff --stat 080aed1..HEAD -- android pubspec.yaml spider` 为空；`git status` clean。

## 7. 遗留
1. 我的页状态卡、播放诊断/TMDB 设置等区块文案尚未接入 `AppStrings`，七语言覆盖仍不完整（PARTIAL 根因）。
2. 语言切换后 TMDB 数据联动需在可访问 TMDB 的环境复验（代理包 + `adb reverse`）。
3. 外屏折叠态、Lens 逐项几何、详情/播放真机链路待补测。