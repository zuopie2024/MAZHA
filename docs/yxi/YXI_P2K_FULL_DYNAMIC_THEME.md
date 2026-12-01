# MAZHA P2K：详情页全域海报动态配色

基线：`fa3c8b63e9803ac4881c2898175aad30d9cd5e8a`（P2J）

## 1. 本轮做了什么

P2J 只把部分组件接到了 `DetailDynamicColors`；P2K 把配色表补成**完整语义角色**，
并把详情页里所有**仍在渲染**的组件逐个接进去，删掉一个零引用的死组件。

不是「多加几个字段」：每个角色按自己的语义取浓度 —— 主按钮拿实底、次按钮拿弱底、
胶囊拿更淡的底、缩略图占位拿辅色→暗色的渐变、文字分三级、描边与分隔线分两档，
所以整页是「一张海报的色相 + 合理的明度层次」，不是把 accent 涂满全屏。

## 2. 语义颜色角色（`lib/ui/detail/detail_dynamic_colors.dart`）

| 组 | 角色 |
| --- | --- |
| 画布 | `pageBackground` `pageTop` `pageMid` `pageBottom` `heroBackground` `heroFade` `glassTint` |
| 表面 | `surface` `surfaceSecondary` `surfaceElevated` `surfaceCard` |
| 按钮 | `buttonPrimary` `buttonSecondary` `buttonOutline` |
| 胶囊/选中 | `chipBackground` `selectedBackground` `selectedOutline` |
| 缩略图 | `thumbnailPlaceholder` `thumbnailPlaceholderDeep` `thumbnailSelected` |
| 强调 | `accent` `secondary` `shadow` `accentFill` `accentSubtle` `onAccent` |
| 文字 | `textPrimary` `textSecondary` `textMuted` `selectedText` |
| 图标/线 | `iconPrimary` `iconSecondary` `icon` `divider` `outline` |
| 交互 | `focus` `pressed` `disabled` |

派生规则（同一次取色，不重复解码海报）：

- `pageTop = blend(accent, surface, dark?0.34:0.24)`，`pageMid = blend(secondary, …, 0.18/0.13)`，
  `pageBottom = blend(shadow, …, 0.10/0.06)`；
- `surface = accent@0.16/0.11`，`surfaceSecondary = @0.09/0.06`，`surfaceElevated` 再叠 `secondary`；
- `buttonPrimary = accentFill`（`accent@0.30/0.22`），`buttonSecondary = accentSubtle`（`@0.14/0.10`）；
- `thumbnailPlaceholder = blend(secondary, …, 0.30/0.24)`、`…Deep = blend(shadow, …, 0.34/0.26)`；
- `textPrimary` 用主题 `onSurface`，`textSecondary` 混 22% accent，`textMuted` 降 78% 不透明度；
- `onAccent` 按实底亮度在近黑/白之间取，保证选中项对比度。

## 3. 全页面覆盖审计表（真实代码检查）

统计口径：`surfaceContainer*` / `outlineVariant` / `colorScheme.primary` 出现次数，
`dyn.` 与 `DetailDynamicScope` 出现次数（`lib/ui/detail/*.dart`，P2K 改动后）。

| 组件 | 背景来源 | 文字来源 | 描边来源 | 动态接入 |
| --- | --- | --- | --- | --- |
| 整页底色 `DetailTintBackground` | `dyn.pageTop/pageMid/pageBottom` | — | — | ✅ |
| Hero 背景与收口 | `dyn.heroBackground` / `heroFade` / `glassTint` | 主题 onSurface | — | ✅ |
| 详情信息区 | `dyn.surface` | `dyn.textPrimary` | `dyn.divider` | ✅ |
| 主操作组（播放/换源/追剧/日历） | `dyn.accent` / `accentFill` / `surface` | 由组件按选中态取 | `dyn.outline` | ✅ |
| 选集标题行相连组（站源/季/查看集数） | 同上 | 同上 | `dyn.outline` | ✅ |
| 横向缩略图（真实剧照） | 角标底 `dyn.pageTop@0.78` | `dyn.textPrimary` | 选中 `dyn.thumbnailSelected` | ✅ |
| 无图缩略图占位 | `dyn.thumbnailPlaceholder → …Deep` 渐变 | `dyn.textSecondary` / `textMuted` | — | ✅ |
| 选中集 | — | `dyn.thumbnailSelected` | 2dp `dyn.thumbnailSelected` | ✅ |
| 评分行 | 无容器（透明） | 平台品牌色（保留语义） | — | ✅（不染色，符合平台标识规则） |
| 播出日历抽屉 | `dyn.surfaceElevated` | `dyn.textPrimary` / `textSecondary` | `dyn.divider` | ✅ |
| 全部集数抽屉 | `dyn.surfaceElevated` / `dyn.surface` | 同上 | 选中 `dyn.thumbnailSelected` | ✅ |
| 消息胶囊 | 语气色 + `dyn.accent` 混合 | 白/近黑 | 无硬边 | ✅ |
| 信息卡片（详细信息、公司壳） | `dyn.surfaceCard` / `dyn.surface` | `dyn.textPrimary` | `dyn.outline` | ✅ |
| 演员区 | 占位 `dyn.accentSubtle` | `dyn.textPrimary` / `textMuted` | — | ✅ |
| 简介 | 透明 | `dyn.textPrimary` | — | ✅ |
| 预告片弹层 | `dyn.surfaceElevated` | `dyn.textPrimary` | — | ✅ |
| 季分区 | `dyn.selectedBackground` | `dyn.selectedOutline` | — | ✅ |
| 顶栏收藏入口 | `dyn.accent` | — | — | ✅ |
| 残留 `surfaceContainer*` / `outlineVariant` | 0 / 0 | | | ✅ |
| `EpisodeSelection`、`DetailAirBar` | — | — | — | ⚪ 零引用遗留组件，不参与渲染 |

`unified_detail_view.dart` 里剩余的 1 处 `colorScheme.primary` 是「没有海报时的兜底 Accent」
（`DetailAccent(color: scheme.primary, fromAccent: false, degraded: 'pending')`），
不是 UI 表面色，保留是有意的：海报取色失败时页面必须仍然可读。

## 4. 取色与切换

- 取色源：`tmdb.posterUrl` → 为空时 `_primary.vod.vodPic`（保证无 TMDB 作品也有作品色）；
- 缓存：先查 `PosterPalette.cached`，命中就同步 `setState`（首帧即作品色），未命中才异步取；
- 防串色：`_accentKey = '$source|$poster|$brightness|${primary.hashCode}'`，回调里 key 不一致直接丢弃；
- 全页共享：`_withAccent` 同时包 `DetailAccentScope` + `DetailDynamicScope`，抽屉单独传 `DetailDynamicColors`；
- 回退：海报取色失败 → `DetailAccent.fromSeed(primary)`，`degraded` 标记保留，页面不白屏。

## 5. 与背景/毛玻璃的关系

沿用 P2J 的层级：整页动态背景 → Hero 氛围 → 局部玻璃 → 内容 → 交互反馈。
本轮只把 Hero 没有背景图时的兜底从 `primaryContainer` 换成 `dyn.heroBackground`，
并把玻璃带的收口继续锁在 `pageTop`，没有重新引入横带或矩形硬边。

## 6. 清理

- 删除 `lib/ui/detail/detail_follow_capsule.dart`（P2I 后追剧已并入主操作组，该文件零引用，
  且内部还有 `outlineVariant` 固定色）；
- 移除 `unified_detail_view.dart` 对应 import；
- `message_capsule.dart` 的取色优先读 `DetailDynamicScope.accent`，回落到 `DetailAccentScope`。

## 7. 验证

| 项 | 结果 |
| --- | --- |
| `dart analyze lib --no-pub` | 0 error / 301 issues（基线 300） |
| `flutter test --no-pub` | 见交付报告（与本轮无关的 `player_tracks_test.dart` 因引用已移除的旧 API 编译失败，属基线既存） |
| 三张海报整页对照 | 暖金（妈妈发疯了）/ 暖棕（多喜一家人）/ 青绿（鲸口脱险） |
| 作品 A→B 切换 | 真机 screenrecord |
| 浅色 / 深色 | 均验证 |

## 8. 未完成 / 已知限制

- 快速连续切换（连点多个作品）没有专门的连拍录屏，只有 A→B 单次录屏 → PARTIAL；
- 滚动到顶与反向回滚的逐帧序列未重新采集（P2J 已修连续性，本轮未回归）→ PARTIAL；
- 多平台评分（豆瓣/IMDb/RT/Metacritic/国内三平台）仍 BLOCKED，原因见 P2H 报告：
  无公开 API、无授权 Logo 素材、上游依赖 Cloudflare Worker + Trakt client id。
