# P6-BATCH2-B：Hero 物理贴顶 + 发现页内容模块

基线：`33b2e8a`（R1 文档）→ 代码提交 `8b6d1a1`。

## 一、阶段 0：Hero 顶部物理贴边

### 根因（逐层测量）

1. Android / FlutterView 已经是 edge-to-edge：`SHELL size=707.0x822.9 paddingTop=32.38 viewPaddingTop=32.38 pxH=2160.0`。
2. 发现页在 `app_shell.dart` 里做了 `MediaQuery.removePadding(removeTop: true)`，Hero 内部实测 `padding.top = 0.0`，组件盒子确实从逻辑 y=0 开始。
3. 临时在 Hero 顶层放 6dp 红色探针，截图 y=0..15px 全红 —— 证明「组件在 y=0」。
4. 但截图 y≈0..150px 是一段**均匀色带**（横向采样 spread ≤ 4），y≈150 才出现海报细节。
5. 真因：背景 `_Backdrop` 作为 `AnimatedSwitcher` 的**非定位子节点**，被 `AnimatedSwitcher` 内部 `Stack(alignment: center)` + 松约束按图片自身尺寸居中，于是图片顶部让出 150px（≈58dp）交给父级底色。

### 修复

`lib/ui/discover/immersive_hero.dart`：

- 背景改为 `Positioned.fill(child: AnimatedSwitcher(layoutBuilder: (current, previous) => Stack(fit: StackFit.expand, children: [...previous, if (current != null) current]), ...))`。
- 顶部压暗从「页面底色大色带」改成随海报亮度自适应的短黑渐变：`_topScrim = lum > 0.55 ? 0.42 : 0.26`，`stops: [0, 0.09, 0.22]`，末端透明。
- `bottomColor` 仍由页面动态色传入，底部 6 段渐变落点与页面底色同值（此前已验证像素差 ≤1）。

### 像素证据（同一张 1856×2160 截图）

| 采样行 | 采样值（x=16/240/700/1200/1800） | spread |
| --- | --- | --- |
| y=0 | (0,0,0) (0,0,0) (14,6,6) (18,10,8) (165,109,62) (32,21,22) | 165 |
| y=2 | 同上量级 | 167 |
| y=120 | 渐变 + 海报细节 | 227 |

对照修复前：y=0..144 全部为 (22,22,17) 均匀色，spread ≤ 4。→ 海报确实从物理 Y=0 开始绘制。

证据文件：`docs/evidence/source_p6_hero_r1/p6hero_r1b_top0.png`（深色海报）、`p6hero_r1b_bright.png`（明亮海报，状态栏图标仍可读）。

## 二、8 个内容模块

| 模块 | 接口 | 参数 |
| --- | --- | --- |
| 热门电影 | `/trending/movie/day` | `language` |
| 今日剧集 | `/discover/tv` | `sort_by=popularity.desc`、`air_date.gte/lte = 今天` |
| 正在热映 | `/movie/now_playing` | `language`、`region` |
| 正在播出 | `/tv/on_the_air` | `language` |
| 本周趋势 | `/trending/all/week` | `language`（按 `media_type` 解析） |
| 热门动漫 | `/discover/tv` | `with_genres=16`、`with_original_language=ja` |
| 豆瓣热门电影 | — | 阻断：无稳定合规公开接口 |
| 豆瓣热门综艺 | — | 阻断：同上 |

- 每个模块独立 `tmdbModuleProvider`（`FutureProvider.family`），有加载骨架、空态、错误 + 重试；单模块失败不影响整页。
- 缓存键包含语言 / 地区 / 模块（provider family 参数 + client 的 language/region）。
- 豆瓣模块只显示阻断说明，不填充任何 TMDB 数据。

## 三、平台 / 公司 / 人物入口

- 播出平台：`/watch/providers/movie?watch_region=<region>`，`display_priorities[region] <= 40`，前 14 个，真实 Logo。
- 当前地区无数据时回退 US，并在副标题写明「当前地区 CN 无平台数据 · 以 US 展示」，不伪装成 CN 数据。
- 制作公司：来自 Hero 详情 `production_companies`，真实 Logo，无 Logo 用名称前两字回退。
- 点击平台 / 公司 → `CollectionView`（`/discover/{movie|tv}` + `with_watch_providers` / `with_companies`）→ 点作品进统一详情页。
- 人物：头像 + 姓名可点，进入 `PersonBriefView`，显示真实 `TMDB #<personId>`（真机验证 #287 = 布拉德·皮特）。

## 四、发现页自定义布局

- 入口：Hero 下方左侧「自定义布局」按钮（原来在右侧会被悬浮纵向导航栏遮住）。
- 面板：8 个模块整行 `Listener` 原始指针排序（复用导航自定义方案，不依赖手势竞技场）、`Switch` 显隐（至少保留一项）、「恢复默认」。
- 松手即时生效；持久化键 `discoverOrder` / `discoverHidden` 写入 `AppearanceSettings` JSON；重启后保持。
- 隐藏只影响展示，模块代码与数据不动。

## 五、校验与真机结果

- `flutter analyze lib --no-pub`：214 issues / **0 error**。
- `flutter test test/hero_palette_test.dart test/hero_idle_gate_test.dart test/history_card_test.dart --no-pub` → **14 passed**。
- 真机（SM-W9025 内屏 1856×2160，dpr 2.625）：
  - Hero 顶部贴边、状态栏叠加：PASS（像素证据见上表）
  - 8 个模块真实海报与标题：PASS（今日剧集当天为空 → 空态 PASS）
  - 豆瓣阻断说明：PASS
  - 播出平台 Logo + 点击进集合：PASS（AMC Plus Apple TV channel）
  - 制作公司 Logo + 点击进集合：PASS（20th Television）
  - 人物入口与真实 Person ID：PASS（布拉德·皮特 #287）
  - 布局拖动排序 / 显隐 / 恢复默认 / 重启保持：PASS
  - 动态色仍由 Hero 主导：PASS
  - `flutter error` 计数：0
  - 外屏（折叠态）验证：NOT_TESTED（设备为展开态）

## 六、构建

- APK：`app-arm64-v8a-release.apk`，**17,334,787 B**
- SHA256：`CCAD8DD40D4C2EE3BBC1B11577046C7A0A9D72041B42AFA13B8017BE2BE28928`
- 版本：versionName 0.1.0
- 装机时间：2026-11-12 22:2x

## 七、已知限制

1. 设备直连 `api.themoviedb.org` 不可达，模块网络失败时显示「连接 TMDB 超时，请检查网络后重试」，属真实环境限制，非模块缺陷。
2. 启动时偶发第三方站源 jar 崩溃（`com.github.catvod.spider.merge.Nl.run` NPE），属受保护 `spider/` 范围，本批未改动。
3. 平台/公司详情页、人物时间轴按任务要求留待后续批次。
