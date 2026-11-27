# YXI-P1 视觉补充：作品主题色与胶囊控件（Cinema × Expressive）

依据：用户提供的 Apple TV 风格详情页参考图（Scamtown），作为 **P1 后续视觉实现的补充约束**，
不另起页面、不扩大 P1 功能范围、不改 P0/P1 已确认的三个决策。
实现提交：见 `git log -1 --format=%h`（本文档与实现同一提交）。

## 一、参考图五点 → MAZHA 决策

| 参考图特征 | MAZHA 采用方式 | 刻意不做的事 |
| --- | --- | --- |
| 沉浸式作品主视觉（Hero Artwork 与标题融合） | `DetailHero` 已有背景图 + 海报 + TMDB Logo + tagline；本轮把底部 scrim 改为「作品色 → 表面色」三段渐变（`stops: 0 / 0.55 / 1`），标题区与主视觉同调 | 不做全屏插画式重排、不裁掉片名/Logo 的可读性、不用纯海报当背景（海报是 2:3，铺满会糊） |
| 动态主题色（整页跟随作品） | `lib/ui/detail/detail_accent.dart`：`PosterPalette` 取海报主色 → `DetailAccent.fromSeed` 做降级 → `DetailAccentScope` 下发；当前用于 Hero scrim、metadata 胶囊底、预告片入口、资料季选中态 | 不整页铺色（正文仍是 surface）、不改系统动态色方案（`dynamic_accent.dart` 不动）、不为缺图硬造颜色 |
| 圆润胶囊控件 | metadata 标签圆角 8 → `999`（胶囊）；预告片卡 16 → 22；资料季 chip 用作品色系 | 不把已有点击区域改成胶囊（收藏/换源/选集保持原有语义与命中区），不新增重复入口 |
| 内容分类胶囊切换 | 本轮**不新增**分类切换条：现有信息层级（简介 → 演职员 → 选集 → 类型/公司/平台 → 资料季 → 推荐 → 详细信息）已经是线性阅读；再加一层胶囊分类会与底部 Dock、选集入口重复 | 不做 Apple TV 的 Episodes / In Progress / Liked / Completed 分类（那是它的播放状态模型，MAZHA 用选集 + 历史，不复刻） |
| 单行剧集信息（封面 + 集名 + 时长 + 播放） | 由现有 `EpisodeSection` 承担，P1 不改其结构；选集与换源的位置不动 | 不在详情页里再造一套剧集列表（会与选集重复，也违反"胶囊不得造成重复入口"） |

## 二、动态色的四条回退（实现即测试）

`DetailAccent.fromSeed(seed, {fallback, brightness})`：

| 输入 | 行为 | `degraded` |
| --- | --- | --- |
| 取不到图（无 URL） | 回落主题 primary | `no-image` / `no-url` |
| 饱和度 < 0.04（灰白海报） | 回落主题 primary，不硬造作品色 | `achromatic` |
| 饱和度 0.04–0.12 | 保色相、提饱和到 0.32（不串成主题绿） | `saturation-boosted` |
| 暗色主题且亮度 < 0.20 | 提亮 0.18，保证控件可见 | `dark-lifted` |
| 取色未完成 | `DetailAccentScope` 用主题色顶上，不出现无色态 | `pending` |

取色顺序：**海报优先、背景图兜底**（海报通常比背景图更饱和、更能代表作品基调）。

## 三、范围与回归

- 改动文件：`detail_accent.dart`（新）、`detail_hero.dart`、`detail_trailer_card.dart`、`detail_season_section.dart`、`unified_detail_view.dart`、`test/detail_accent_test.dart`。
- 未改：播放器（`lib/ui/player/**` 零差异）、导航、网盘授权、`CloudDriveStore`、站源运行时、TMDB 数据层解析规则。
- 三个已定决策不变：资料季只切 TMDB 资料；预告片仅系统外链；布局只用真实可用空间（`LayoutDecision` / `FoldEnvironment`）。

## 四、已知限制

1. 取色依赖 `PosterPalette` 的图片抓取；断网或图片失败时一律回落主题色（符合预期，但页面会失去"作品色"这一层）。
2. 内容分类胶囊切换**未实现**，理由见上表；如需，必须先用真实数据证明它不产生重复入口。
3. 单行剧集信息沿用现有 `EpisodeSection`，未按参考图改造行内排版。
4. 本轮只对《盗梦空间》(TMDB 27205) 做真机目视确认；其它影片的取色表现属同一条代码路径，未逐部截图。
