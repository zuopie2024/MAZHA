# MAZHA P3-3 · 发现页第一版（真实 TMDB 数据）

## 1. 交付范围

只做「发现」页与导航入口；未改观看记录、全局外观、导航栏、播放器、代理、站源运行时与聚合搜索核心。

| 项 | 状态 |
|---|---|
| 点播源 / 发现 两个独立导航入口 | **PASS**（`p33_nav_five.png`：点播源·发现·记录·搜索·我的） |
| 发现页 Hero（趋势影视，含标题/年份/评分） | **PARTIAL**：结构完成，真实数据未验证（无有效 TMDB Key） |
| 热门电影横排 | **PARTIAL**（同上，空态路径已验证） |
| 豆瓣热门剧集 | **PASS**：显式「待接入」，不使用 TMDB 数据冒充（`p33_discover.png`） |
| 本周趋势人物横排 | **PARTIAL**（结构完成，数据未验证） |
| 播出平台 / 电影公司 | **PARTIAL**：由趋势条目详情聚合 `networks`/`production_companies`，数据未验证 |
| TMDB 未配置：页面正常 + 配置入口 | **PASS**（代码分支 + 空态；配置入口打开现有 TMDB 设置 sheet，见 `p33_tmdb_sheet.png`） |
| TMDB 配置但请求失败：空态而非崩溃 | **PASS**（`testkey123` 无效 Key 下各模块显示「TMDB 暂无返回数据」，页面不崩） |
| 真实数据加载（Hero/电影/剧集/人物/平台/公司） | **NOT_TESTED**：本轮无可用 TMDB API Key，无法验证真实返回 |
| 点击作品进入统一详情页 | **NOT_TESTED**（依赖真实趋势条目；代码路径为聚合搜索→`UnifiedDetailView`） |
| 不影响搜索/详情/播放 | **PASS**（搜索 31/31 测试通过；本轮未改这些链路） |

## 2. 代码改动

| 文件 | 说明 |
|---|---|
| `lib/metadata/tmdb_card.dart`（新增） | `TmdbCard` / `TmdbFacet` / `tmdbImage()`，列表条目轻量模型 |
| `lib/metadata/tmdb_client.dart`（+76） | `trending({kind, window})`、`info(id, kind)`、`_cardOf()`；未配置或异常一律返回空 |
| `lib/providers/tmdb_providers.dart`（+89） | `tmdbTrendingProvider(kind)`、`tmdbSpotlightProvider`、`tmdbFacetsProvider`（详情聚合平台/公司，最多 8 条） |
| `lib/ui/discover/discover_view.dart`（新增） | 发现页：Hero、热门电影、豆瓣待接入、趋势人物、平台/公司；每模块独立 loading/空态/错误；点作品→聚合搜索→统一详情 |
| `lib/ui/shell/app_shell.dart`（+4/−1） | 新增「发现」页签；原「首页」标签改为「点播源」 |

## 3. 视觉与数据规则

- Hero 采用背景图 + 底部黑色渐变遮罩，保证标题/评分可读；海报缺失时回退 `primaryContainer`。
- 模块标题 + 数据来源副标题（TMDB 本周趋势 / 数据来源：豆瓣）。
- 豆瓣模块：灰底提示卡，明确「没有可靠豆瓣接口，不会用 TMDB 代替，也不生成榜单」。
- 未配置 TMDB 时，各模块只显示空态，不发起重复请求（provider 在 key 为空时短路）。

## 4. 测试与构建

- `flutter analyze lib`：**0 error**（本轮新增文件单独分析仅剩可忽略 info）。
- `flutter test test/aggregate_search_coverage_test.dart test/aggregate_search_coordinator_test.dart`：**31/31**（回归，未受本轮影响）。
- 构建：`flutter build apk --release --split-per-abi` 成功。
- APK：**`17,209,659 B`** / `56F6C4A2A4647D86DE80ED8D32C97931F0A95CC1D174EFB720255E60950F7076`，`adb install -r` Success。

## 5. 未验证原因（如实记录）

本轮设备上保存的是一枚无效 Key（`testkey123`），TMDB 所有请求返回失败；因此：

- 真实榜单/Hero/人物/平台/公司**未能验证**，只验证了「失败→空态、不崩溃、不伪造」这条路径；
- 「配置有效 Key 后的真实加载」与「点击作品进入详情」需要有效 Key 才能验收，标记 NOT_TESTED；
- 清除 Key 的「未配置」态因设备点击坐标未命中，未取得独立截图，代码分支已实现。

## 6. 后续（本任务范围外）

发现页的动态取色、折叠屏内外屏适配、模块顺序/显隐配置属于后续任务；本轮不实现拖拽式布局编辑。