# YXI-P1 设计提案：TMDB 详情页体验升级

> 阶段：**只做设计与现状审计，不写实现代码**。
> 冻结基线：`993f891`（YXI-P0 正式验收节点）。
> 本文件不修改 `lib/**`、不构建 APK、不新增诊断入口。
> 上游对标：`https://github.com/jo32/tvbox-silicon`，本地克隆 `C:\pt\p0\yingxia`，HEAD `29e2f7d0c116992491cb37c4fb8079b69dd8bd2e`（2026-11-27 02:39 +0800）。

---

## 0. 结论摘要

| # | 维度 | MAZHA 现状 | 结论 |
|---|---|---|---|
| 1 | 沉浸 Hero | `_Hero` 已有 backdrop + 渐变 + 海报浮层，但无视差、无 Logo 层、无折叠屏分区 | 部分达成，需补动效与自适应 |
| 2 | TMDB Logo | 数据侧 `hasLogo`/`logoUrl` 完整，详情页**零消费者** | 缺失，P1 最高性价比项 |
| 3 | Metadata 排版 | 片名/评分/年份/片长/类型 chips 已有，但缺「类型 → 资源」的可点链路与分栏 | 部分达成 |
| 4 | 简介 | 4 行收起 + 展开/收起，短简介不出按钮 | 达成，仅需排版微调 |
| 5 | 季切换 / 选集 / 续播 | 选集与线路成熟（`EpisodeSection`）；**无季切换**；详情页**不读播放进度** | 缺失两块 |
| 6 | 演员与幕后 | 导演/编剧/公司/平台已渲染，人物头像走首字母 fallback | 部分达成 |
| 7 | 公司 / 剧照 / 预告片 / 推荐 | 公司+平台**合并**；剧照走 `TmdbPicture`；**预告片 `videos`/`bestTrailer` 有数据无 UI**；推荐已接 | 缺预告片、公司需拆分 |
| 8 | 多形态适配 | P0 已有 `decideLayout` + `FoldEnvironment`，详情页**尚未接入** | 缺失，P1 的核心结构改动 |
| 9 | 图片 / 缓存 / 动态色 | `TmdbPicture` 三态 + 缓存 + 原图回退 + 显式失败态（P0 验收通过） | 达成，需与 Hero/动态色协同 |

**P1 的四个真缺口**：TMDB Logo 展示、预告片、季切换与续播、详情页的多栏/铰链适配。

---

## 1. 沉浸式 Hero 区域与背景图

**Yingxia 对应实现**
`App/DiscoverDetailView.swift:183`（`identity` 区块：背景图 + 海报 + Logo 叠层）、`:1136`（`tvHero`）。做法是背景图铺满顶部安全区、海报与 Logo 之间留负空间重叠，背景图随滚动渐隐而不是硬切。

**MAZHA 现状**
`lib/ui/detail/unified_detail_view.dart:350` `class _Hero`：backdrop 用 `TmdbPicture.fromUrl(..., fallbackUrl: sourcePoster)`，其上叠渐变与海报浮层。**没有**：滚动视差、背景图随折叠状态切换裁切、Hero 高度不随视口收敛。

**缺失能力与真实原因**
- 不是数据问题：`backdropUrl` 已由 `tmdb_models.dart` 提供并经 P0 的三态验证可加载。
- 真实原因是 Hero 高度写死（`_Hero` 内部常量），没有接 `LayoutDecision.contentSize`，也没有 `ScrollController` 驱动的 fade/parallax。

**建议 UI/交互**
- Hero 分三段高度：Compact（≤600dp 宽）用 16:9、Expanded（≥840dp）用 21:9 并上下留黑边渐变，半展开（`FoldPosture.halfOpened`）按铰链轴切两段。
- 滚动 0→240dp 区间：背景图 `opacity 1→0.55`、`parallax offset 0→-48dp`、标题从 Hero 内浮层**落到** sticky 顶栏（共享同一 `Text`，用 `Hero`/`AnimatedOpacity` 过渡，不复制文案）。
- 动效统一走 `lib/ui/motion.dart` 的 `AppMotion.medium`（280ms）/`standard` 曲线，尊重「减少动效」。

**涉及文件与影响面**
`lib/ui/detail/unified_detail_view.dart`（`_Hero`）、`lib/ui/discover/immersive_hero.dart`（可复用的沉浸层实现）、`lib/ui/motion.dart`、`lib/adaptive/layout_decision.dart`（读 `contentSize`）。影响仅限详情页首屏，不触及播放器与导航。

**优先级与验收**
P1-2（批次 B）。验收：三种窗口（707×822 / 905.1×368.8 / 1280×800）下 Hero 无溢出、无裁切人脸；滚动渐隐后标题仍在顶栏可读；`reduce motion` 下动效降级为直接切换。

**依赖**
无新增依赖、无服务端能力。

---

## 2. TMDB Logo 的展示与缺失回退

**Yingxia 对应实现**
`DiscoverDetailView.swift:183`（Logo 作为身份层，优先于文字标题）、`:230`（metadata 在 Logo 之下）。缺失时回退到文字标题，不占额外高度。

**MAZHA 现状**
数据完整：`lib/metadata/tmdb_models.dart:108` `bool get hasLogo`、`:182`/`:215` `final String logoUrl`。UI **零消费者**——详情页 `:971-974` 用的平台 logo 是 Watch Providers 的图标，不是影片 Logo。

**缺失能力与真实原因**
纯 UI 缺口：没有读取 `tmdb.logoUrl`，也没有「Logo 高度按图片实际宽高比计算」的布局（Logo 是透明 PNG，固定高度会拉伸）。

**建议 UI/交互**
- Hero 内标题区：`hasLogo` 为真时用 `TmdbPicture.fromUrl(url: logoUrl, fit: BoxFit.contain)`，高度按 `min(96dp, 宽度 × 0.28)`，并**保留**文字标题作为 `Semantics(label: title)` 与无障碍替代。
- 加载失败/无 Logo：直接显示文字标题（当前行为），不显示破图占位——`TmdbPicture` 的 `showErrorLabel: false`。
- 与动态色协同：Logo 存在时把 `AppTextStyle.display` 字号降一级，避免 Logo + 大标题双重抢注意力。

**涉及文件与影响面**
`unified_detail_view.dart`（`_TitleBlock:441`）、`tmdb_picture.dart`（复用 `cached`/`network` outcome 打点）。影响面同上，纯展示。

**优先级与验收**
**P1-1（批次 A，最高性价比）**。验收：Inception(27205) 显示「潛行凶間 INCEPTION」Logo；无 Logo 条目（如《蜘蛛侠：崭新之日（偷跑）》这类未匹配项）不出现空白块；Logo 在任何宽度下不超出标题区、不遮评分行。

**依赖**
无。

---

## 3. 标题、评分、年份、片长、类型等 metadata 排版

**Yingxia 对应实现**
`:230` `metadata`：国家/年份/类型/时长/评分压成一行胶囊流，超出换行不省略；`:453` `genreRail` 把类型做成可点筛选入口。

**MAZHA 现状**
`_TitleBlock:441` 已输出片名、原名、评分、片长、类型 chips（审计于 `MAZHA_TMDB_DETAIL_AUDIT.md`）。问题：类型 chip 只是静态标签，点了不做事；宽屏下 metadata 与简介挤在同一栏。

**缺失能力与真实原因**
- 类型点击无链路：`typeName` 只是字符串，没接站源筛选，也没接 TMDB `/discover`。
- 宽屏排版：详情页未做两栏，`decideLayout` 未接入（见第 8 项）。

**建议 UI/交互**
- 类型 chip 保持 M3 FilterChip 外形但**明确不可点**（去掉 hover/ripple），除非后续接 `/discover?with_genres=`；不制造假交互。
- Expanded 宽度下 metadata 与评分右对齐成独立列（detail 两栏的右栏顶部），紧凑宽度下保持现状换行。
- 评分用 `媒体评分` 语义标签（"TMDB 8.4"），保留数字等宽。

**涉及文件与影响面**
`unified_detail_view.dart`（`_TitleBlock`）、`lib/ui/typography.dart`（字号档）、`lib/ui/metrics.dart`（`.ap()` 缩放）。

**优先级与验收**
P1-2（批次 B）。验收：1280dp 宽屏两栏下 metadata 不折行；707dp 下 chips 正常换行；评分与片长的语义标签在 TalkBack 下可分别朗读。

**依赖**
无。

---

## 4. 简介与展开收起

**Yingxia 对应实现**
`DiscoverDetailView.swift:183` 内部简介块：4 行截断 + "展开"，展开后按钮变为"收起"并保留滚动位置。

**MAZHA 现状**
`unified_detail_view.dart:155-162`：默认收起 4 行，可展开/收起；`:321` 注释明确"短简介不出现「展开」按钮"。已达成。

**缺失能力与真实原因**
无功能缺口。唯一可优化：展开/收起无过渡动画，高度瞬变导致下方内容跳动。

**建议 UI/交互**
`AnimatedSize`（`AppMotion.fast` 200ms）+ 展开时把滚动锚点锁在简介块顶部，避免"展开了但标题跑掉"。

**涉及文件与影响面**
`unified_detail_view.dart`（简介块）。影响面极小。

**优先级与验收**
P1-3（批次 C，打磨）。验收：展开/收起时页面不跳位；短简介无按钮。

**依赖**
无。

---

## 5. 季切换、选集与续播体验

**Yingxia 对应实现**
`:242 resumeEntry`（续播入口，带进度百分比与"继续观看"）、`:265 continueButton`、`:375 episodes`（季 + 集双层）、`:562 loadSeason`（切季重新拉取）、`:549 loadAiring`（在播信息）。

**MAZHA 现状**
- 选集/线路成熟：`lib/ui/detail/episode_selection.dart:538` `class EpisodeSection`，支持正序/倒序、每 50 集分组、线路切换（`detail_section_order.dart:5-12` 固定分区顺序）。
- **季切换：未实现**。`tmdb_models.dart:190`/`:191` 有 `episodeCount`/`seasonCount`，`:1096` `_DetailInfoSection` 只把季数当文本显示。
- **续播：未实现**。详情页不读 `watchHistoryProvider`，只有历史页能续播。

**缺失能力与真实原因**
- 季切换的真实难点不是 UI，而是**站源侧没有季维度**：`Vod.vodPlayUrl` 是扁平线路字符串，季信息只在 TMDB 侧。要么按 TMDB 季去站源重搜（命中率低），要么只在 TMDB 侧切季展示概要与剧照、并提示"站源未分季"。
- 续播缺的是**只读接线**：`watchHistoryProvider` 已有 `vodId + 线路 + 集号 + 进度`，详情页没 watch。

**建议 UI/交互**
- 续播（先做，低风险）：Hero 下方一行 `继续观看 S1E3 · 27%`，点击直接 `unified_open` 到该集并 seek；无历史则不显示该行（不占位）。
- 季切换（后做，**决策一已定稿**，见 §11.1）：两套数据严格分离 ——
  - **TMDB 资料季**：允许切换查看季简介、季海报、年份、演员等**资料**；
  - **站源播放线路**：继续保持站源真实返回的线路与选集，**不随 TMDB 季切换而改变**。
  - UI 必须显式标注「TMDB 资料季」，绝不能让用户误以为已切换到实际可播放的季与集。
  - 真正的"季 ↔ 选集"联动暂缓：等站源分季语义与映射关系经过专项审计后再设计。
- 不做"用 TMDB 季数伪造站源集数"，也不做"切季即换选集"。

**涉及文件与影响面**
`unified_detail_view.dart`、`episode_selection.dart`、`lib/providers/`（history 只读）、`lib/metadata/tmdb_client.dart`（`/tv/{id}/season/{n}` 需要新请求，注意上游 Worker 限流：`#2497` 已把每 IP 限制调到 200 次/分钟）。

**优先级与验收**
续播 P1-2（批次 B）；季切换 P1-4（批次 D，需先定站源语义）。验收：有历史的条目显示续播行且点击回到正确集与秒数；无历史不显示；`seasonCount == 1` 不出现切季控件。

**依赖**
季切换需新增 TMDB 请求（`append_to_response=season/…` 或独立端点），不需要新依赖、不需要自建服务端。

---

## 6. 演员、导演及幕后人员

**Yingxia 对应实现**
`:402 people`：横向人员卡片（头像 + 姓名 + 角色），幕后（导演/编剧/制片）单独一行文本。

**MAZHA 现状**
`_PeopleSection:564`：头像 + 姓名 + 角色横滑；`:584-596` 导演/编剧/公司/平台合并成文本行。头像在 P0 实测中**始终是绿色首字母占位**——因为 `TmdbPicture` 的 profile 链路走 initials fallback（`profileUrl` 存在但加载路径未覆盖全部尺寸）。

**缺失能力与真实原因**
- 头像占位不是"TMDB 没图"，而是**没有把 profile 路径映射到 `TmdbImageService`**（`tmdb_models.dart` 的 person 模型未暴露 `profileUrl` 到 `TmdbPicture.fromService`）。
- 幕后合并在一行，信息层级扁平。

**建议 UI/交互**
- 先修头像映射（真实技术缺口），保持首字母 fallback 作为兜底而不是默认。
- 导演/编剧独立成"幕后"小标题行，公司/平台移到第 7 项的公司区，避免一行塞四种实体。

**涉及文件与影响面**
`unified_detail_view.dart`（`_PeopleSection`）、`tmdb_models.dart`（person 的图片字段）、`tmdb_picture.dart`。

**优先级与验收**
P1-2（批次 B）。验收：Inception 演职员头像真实显示；任一头像失败时回落首字母且不破版；幕后与公司分区后 TalkBack 朗读顺序符合视觉顺序。

**依赖**
无。

---

## 7. 制片公司、剧照、预告片、相关推荐

**Yingxia 对应实现**
`:428 studioRail`（制片公司横滑，带 logo）、`:475 stillRail`（剧照墙）、`:490 trailerCard` + `:968`/`:995` 预告片全屏播放、`:519 related`（推荐）、`:873 DiscoverSourcePicker`（换源）。

**MAZHA 现状**
- 剧照：`_StillsSection:1039` 已用 `TmdbPicture.fromUrl(label: '剧照')`。
- 推荐：已接（`猜你喜欢`，`detail_section_order.dart:10`）。
- 公司：与平台合并成文本（`:184-190`）。
- 预告片：**数据有、UI 无**。`tmdb_models.dart:202` `final List<TmdbVideo> videos`、`:251` `TmdbVideo? bestTrailer(String language)`；详情页零调用。

**缺失能力与真实原因**
- 预告片缺的是**播放器接线**：`TmdbVideo` 给出 YouTube key，MAZHA 没有内嵌 webview/外链策略决定（播放器只处理直链视频）。这是产品与技术共同决策点，不是纯 UI。
- 公司缺 `company logo` 数据：`tmdb_models.dart:196` 只有 `List<String> companies`（名字），没有 logo path。

**建议 UI/交互**
- 公司：改为一行 chip（名字），不假装有 logo；若后续 `/movie/{id}` 增加 `production_companies[].logo_path` 再升级为图标墙。
- 预告片（**决策二已定稿**，见 §11.2）：卡片式入口，展示 TMDB 官方预告片的**来源与平台信息**（如「YouTube · Warner Bros.」），点击走系统外部打开；**不做内嵌播放**、不改正式播放器。
- 无有效预告片（无 `bestTrailer` 或 key 不可用）时**整块不渲染**，不留空卡片，不显示"暂无预告片"。
- 剧照：保持现有 `TmdbPicture`，补"点开大图"的沉浸查看（复用 `immersive_hero` 的层）。

**涉及文件与影响面**
`unified_detail_view.dart`（新增预告片区块 → 会改动 `detail_section_order.dart` 的固定顺序，需同步测试断言）、`tmdb_models.dart`、`lib/ui/discover/immersive_hero.dart`。

**优先级与验收**
公司拆分 P1-3（批次 C）；预告片 P1-4（批次 D，需先定外链/内嵌策略）；剧照大图 P1-3。验收：无预告片条目不出现空卡；外部跳转失败有 toast 而不是静默；公司区在 1280dp 下不换行溢出。

**依赖**
预告片外链无需依赖；若改内嵌需评估 `webview_flutter`（已在 `pubspec.yaml`，但属播放器范畴，P1 不做）。

---

## 8. 手机 / 折叠屏外屏 / 内屏 / 半展开适配

**Yingxia 对应实现**
上游为 iPhone/iPad 布局（`DiscoverDetailView.swift` 内 `GeometryReader` 分支），**没有折叠屏概念**，因此这一项不能照搬，只能借"内容分层"思路。

**MAZHA 现状**
- P0 已交付自适应底座：`lib/adaptive/layout_decision.dart`（`DensityTier:8`、`LayoutRequirement.immersive:68-72`、`LayoutDecision:98`、`paneCount:117`、`gutterDp:27/39`）、`lib/adaptive/fold_environment.dart`（`FoldPosture`/`HingeAxis`/`hingeThickness`）、`lib/adaptive/fold_environment_scope.dart`、`lib/dev/viewport_lab/*`（10 个预设 + 任意尺寸模拟）。
- **详情页尚未接入**：`unified_detail_view.dart` 里没有任何 `decideLayout` / `LayoutBuilder` / 铰链避让调用，仍是单栏纵向滚动。

**缺失能力与真实原因**
纯接线缺口：底座存在但页面没消费。另有真实约束：内屏 707.0×822.9dp（`DensityTier.standard`）只够 2 栏；半展开竖向铰链（book posture）时两栏必须落在铰链两侧，不能跨缝。

**建议 UI/交互**
- 一律用 `LayoutRequirement` + 真实可用空间（`LayoutDecision.contentSize`、`FoldEnvironment`）决定栏数，**禁止**按设备型号、`707dp` 这类精确尺寸或固定机型分支判断（**决策三已定稿**，见 §11.3）：
  - **外屏**：单栏（可用宽度不足，`paneCount` 自然算出 1）。
  - **内屏竖屏（707dp）**：**默认单栏**，不强制双栏；用户可主动展开辅助双栏（明确的可开合控件，默认收起）。
  - **内屏横屏**：由实际可用宽度决定是否双栏（不写死"横屏=双栏"）。
  - **半展开**：由实际可用空间、铰链遮挡（`hingeAvoidance`）与窗口约束共同决定；铰链两侧各成栏，不跨缝。

**涉及文件与影响面**
`unified_detail_view.dart`（结构性改动：外层包 `LayoutBuilder` + `decideLayout`）、`detail_section_order.dart`（栏内分区顺序需重新定义）、`lib/adaptive/*`（只读）、`episode_selection.dart`（窄栏宽度适配）。**这是 P1 影响面最大的一项**，需独立批次与回归。

**优先级与验收**
P1-1 的**结构前置**（批次 A 只做外层 `LayoutBuilder` + `decideLayout` 接线，**默认单栏**，可选展开辅助双栏，不重排内容）；三栏与半展开 P1-4（批次 D）。验收：三种窗口 layout 日志打印 `panes=N` 且无溢出；同尺寸窗口栏数一致（与机型无关）；半展开时内容不跨铰链；外屏竖屏（`supportsPortrait == false`）按 `outerPortraitUnsupported` 明确不进入详情页横排布局。

**依赖**
无新增依赖（`displayFeatures` 已通 `MediaQuery`）。

---

## 9. 图片加载、缓存、错误态与动态色协同

**Yingxia 对应实现**
图片由 `AsyncImage` + 内存缓存承担，失败静默回退背景色；无显式失败态（P0 审计已指出这是我们要**反过来做**的地方）。

**MAZHA 现状**
P0 已交付并验收：`lib/ui/widgets/tmdb_picture.dart`（`TmdbPictureOutcome{cached,network,fallbackPoster,failed,empty}`、`[用途档, original]` 两档候选、`CachedNetworkImageProvider`、显式失败卡「图片加载失败 + 原因 + 域名」）、`lib/metadata/tmdb_image_base.dart`（自定义基址、`{size}/{file}/{path}` 模板、`withOriginalTmdbSize`）、`lib/metadata/tmdb_net_probe.dart`（脱敏分层探针）。三态真机 PASS（2131/2132/2133）。

**剩余缺口与真实原因**
- 缓存命中行为与"二次进入是否重发请求"**未测**（NOT TESTED，不当 PASS 用）。
- 动态色未参与：Hero 渐变目前用主题色，没有从海报取色；直接引入取色会增加 CPU 与闪烁，且与 `SurfaceLevel` 语义冲突。
- 尺寸档位未按视口选择：`pickSize` 只按用途，不按 `DensityTier`（1280dp 上 w500 会糊）。

**建议 UI/交互**
- 尺寸档：`Dp ≥ 840` 用 w780/w1280，`< 600` 用 w342/w500，仍保留 original 作为第二候选（不改回退链语义）。
- 动态色：**不引入 palette 取色库**；改为"Hero 背景 = 海报主色的低饱和压暗版"，用既有 `ElevatedColorScheme` 的 `primaryContainer` 派生，零新依赖、零抖动。
- 失败态：维持显式文案，但在 Hero 位置降级为"纯渐变 + 文字标题"，不把错误文案压在主视觉上（错误文案只在海报位与剧照位出现）。

**涉及文件与影响面**
`tmdb_picture.dart`、`tmdb_image_service.dart`（`pickSize`）、`unified_detail_view.dart`（Hero 降级分支）、`lib/theme/*`（只读）。

**优先级与验收**
尺寸档 P1-2（批次 B）；动态色 P1-3（批次 C）。验收：1280dp 下 Hero 不糊；错误文案不在 Hero 主视觉上出现；`cached` outcome 计数可观测（探针已支持）；动态色在纯黑主题下不产生色带。

**依赖**
无新增依赖。

---

## 10. 优先级与实施批次

| 批次 | 内容 | 影响面 | 风险 |
|---|---|---|---|
| **A（P1-1）** | TMDB Logo 展示与回退；详情页外层 `LayoutBuilder` + `decideLayout` 接线（默认单栏，可选辅助双栏） | `unified_detail_view.dart`、`tmdb_picture.dart` | 低 |
| **B（P1-2）** | Hero 视差与标题落顶；metadata 宽屏排版；演职员头像真实化；图片尺寸档按视口；续播行 | 详情页 + `tmdb_models`/`tmdb_image_service` | 中（动效与头像链路） |
| **C（P1-3）** | 简介展开动画；公司/平台拆分；剧照大图；动态色协同 | 详情页局部 | 低 |
| **D（P1-4）** | D1 TMDB 资料季（仅资料，不动选集）；D2 预告片系统外链；三栏与半展开适配（按空间判定） | 详情页结构 + `detail_section_order.dart` | 高（结构） |

---

## 11. 三项决策（已定稿，2026-11-27 审阅通过）

> 本节为评审结论，取代原先待决策清单。下列约束对 P1-1 起的实现具有强制力。

### 11.1 决策一：季切换 —— 只做「TMDB 资料季」，不做伪季切换

**结论**：有条件接受 TMDB 季资料展示；**不接受**任何没有站源映射关系的"伪季切换"。

**两套数据必须严格分离**

| 层 | 数据来源 | 是否随季切换变化 |
|---|---|---|
| TMDB 资料季 | `/tv/{id}` + 季级资料（简介、季海报、年份、季演员） | 变（仅资料） |
| 站源播放线路 | 站源真实返回的 `vodPlayFrom` / `vodPlayUrl` 线路与选集 | **不变** |

**交互边界**
- 切季控件标注为「TMDB 资料季」或在季名旁加 `资料` 徽标，视觉上不得与「选集」控件同权并列。
- 切季后，选集区标题与集数**保持站源实际值**；若与 TMDB 季不符，显式提示"选集以站源为准"。
- 禁止：按 TMDB 季数重排、裁剪、改名站源选集；禁止"切季即换线路"。

**暂缓项**：真正的「季 ↔ 选集」联动，等站源分季语义与映射关系经过专项审计后另行设计（本轮不做审计，不写映射）。

**验收标准**
1. 只有 1 个 TMDB 季时不出现切季控件。
2. 切季只改变资料区（简介/海报/年份/演员），选集区字节级不变。
3. 站源未分季时，UI 明确显示"选集以站源为准"，无歧义文案。
4. 无障碍：切季控件与选集控件在 TalkBack 中可区分（不同语义标签）。

### 11.2 决策二：预告片 —— 系统外链，不内嵌

**结论**：P1 采用系统支持的**外部打开**方式，不做内嵌播放，**不修改 MAZHA 正式播放器**。

**展示要求**
- 必须展示**有效的 TMDB 官方预告片来源与平台信息**（例如「官方预告 · YouTube · 发行方名」），不展示无法播放的条目。
- 只取 `TmdbVideo` 中 `playable` 的项（`tmdb_models.dart:251` `bestTrailer(String language)` 已具备该过滤语义）。

**交互边界**
- 点击 → 系统外部打开（`https://www.youtube.com/watch?v=<key>` 或已注册的 `youtube://`）；失败给轻提示，不静默。
- 没有有效预告片时**隐藏入口**，不渲染空卡片、不显示占位文案、不占垂直空间。
- 内嵌播放留待**未来单独评估**（涉及播放器、WebView 与沉浸式控制的统一设计），P1 不触碰播放器。

**验收标准**
1. 有官方预告片的条目显示来源/平台信息，点击可外部打开。
2. 无预告片条目不出现任何占位块（对比截图无额外高度）。
3. 外部打开失败有可见反馈；不发生应用内嵌播放。
4. `git diff --stat -- lib/ui/player` 为 0（播放器零改动）。

### 11.3 决策三：内屏布局 —— 默认单栏，按真实空间自适应

**结论**：W25 内屏 707dp 竖屏**默认单栏**，不强制双栏。

**布局规则**
- **外屏**：单栏。
- **内屏竖屏**：默认单栏；用户可**主动展开**辅助双栏（可开合控件，状态按窗口会话保存，不写入业务配置）。
- **内屏横屏**：由实际可用宽度决定是否双栏。
- **半展开**：由实际可用空间、铰链遮挡与窗口约束共同决定；竖向铰链两侧各成一栏，不跨缝。

**硬约束**
- **禁止**用设备型号、`707dp` / `905.1×368.8` 这类精确尺寸或固定机型布尔判断布局。
- 唯一依据：`LayoutRequirement` + `LayoutDecision`（`lib/adaptive/layout_decision.dart`）与 `FoldEnvironment`（`lib/adaptive/fold_environment.dart`）算出的真实可用空间与栏数。
- 允许的例外只有一处：`outerPortraitUnsupported`（外屏竖屏）由 P0 的视口规格判定，属方向策略，不是机型判断。

**验收标准**
1. 同尺寸窗口（任意构造，如 Viewport Lab 的自定义尺寸）必须得到同一栏数，不因设备型号变化。
2. 707dp 竖屏首屏为单栏；展开辅助双栏后内容不重叠、不跨铰链。
3. 外屏（含横屏 905.1×368.8）为单栏且 `shortHeight` 分支生效。
4. 半展开时 `hingeAvoidance` 生效，栏宽不超过铰链侧可用宽度。
5. 代码中不出现 `width == 905.1`、`width == 707`、`SM-W9025` 之类判断（可用 grep 断言）。

### 11.4 决策对批次的调整

| 批次 | 变化 |
|---|---|
| A（P1-1） | 新增前置：`LayoutBuilder` + `decideLayout` 接线，**默认单栏**（不做"内屏强制双栏"） |
| B（P1-2） | 不变 |
| C（P1-3） | 不变 |
| D（P1-4） | 拆为 D1「TMDB 资料季（仅资料）」与 D2「预告片外链」；三栏/半展开仍留 D，且必须走空间判定 |

### 11.5 悬而未决（明确不在 P1 做）

1. 站源分季语义与「季 ↔ 选集」映射（需专项审计）。
2. 预告片内嵌播放（需与播放器统一评估）。
3. 详情页三栏在平板/超宽下的信息密度取舍（待 A/B 批次实测后再定）。

---

## 12. 本阶段不做什么

- 不改 `lib/**`、不构建 APK、不新增诊断入口。
- 不照搬 Yingxia 的页面结构；沿用 MAZHA 的 Cinema × Expressive 方向（暗色主视觉、金色点缀、`AppMotion` 统一动效、`AppCorner`/`AppTextStyle` 令牌）。
- 不为视觉效果堆模块：无数据的区块（如无预告片、无剧照）整块不渲染。
- 不把"未测"写成"通过"：缓存命中、二次进入重发、外屏与半展开三态、VPN 关闭下完整三态，继续标 NOT TESTED。
