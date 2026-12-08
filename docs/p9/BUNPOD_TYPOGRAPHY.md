# Bunpod Typography → MAZHA `AppTextStyle`

> 目的：把「文字系统」收成**一个入口 + 一套槽位**，并且真的把页面迁过去；
> 顺手按 Bunpod「关于」页的完成度重做 MAZHA 的关于页（用 MAZHA 自己的事实）。

## 1. Bunpod 到底做了什么（先纠正预期）

`C:\pt\bunpod\repo\lib\common\theme\material_themes.dart`（全文 31 行）：

| 它做的 | 具体写法 | 迁移到 MAZHA 的含义 |
| --- | --- | --- |
| 统一字族 | `GoogleFonts.googleSansTextTheme(base.textTheme)` | MAZHA 不需要 Google Sans；要的是**页面不许自造 TextStyle** |
| 从 brightness 正确的 base 派生 | 注释：直接 `googleSansTextTheme()` 会烘进浅色文字色，深色坏掉 | MAZHA 已经从 `Theme.of(context)` 取槽位，天然正确 |
| 页面只引用槽位 | 全仓 `TextStyle(` 最多 2 处/文件 | **这才是真正要抄的东西** |

结论：Bunpod **没有**自研字阶表。可迁移的是「一个入口 + 槽位引用」这条纪律，
不是某个字号。所以本轮不新增字阶文件，而是把散落的字号收进已有的 `AppTextStyle`。

## 2. MAZHA 的字阶（既有，未放大）

`lib/ui/typography.dart` 的 `enum AppTextStyle`（iOS Dynamic Type 默认档 + 两个补充档）：

| 槽位 | 字号 / 行高 | 用途 |
| --- | --- | --- |
| `display` | 40 / 44 | 仪表盘大数字（首页站点数） |
| `largeTitle` | 34 / 41 | 一级大标题 |
| `title1` | 28 / 34 | 页面主标题（关于页「简介」） |
| `pageTitle` | 24 / 30 | AppBar 标题 |
| `title2` | 22 / 28 | 卡片组标题、品牌字 |
| `title3` | 20 / 25 | 区块标题、登录页头部 |
| `headline` | 17 / 22 (w600) | 强调正文 |
| `body` | 17 / 22 | 正文 |
| `callout` | 16 / 21 | 次要正文 |
| `subheadline` | 15 / 20 | 行标题、备注 |
| `footnote` | 13 / 18 | 辅助说明、行值 |
| `caption1` | 12 / 16 | 角标、计数 |
| `caption2` | 11 / 13 | 最小标签 |

`AppTextStyle.custom(context, size:, leading:, weight:)` 是唯一的「非标准字号」出口：
给按容器尺寸缩放的文字用（历史卡百分比、评分徽标缩写），仍然走主题字体与字距。

## 3. 迁移规则（脚本 `g1_migrate.py` 的实际判据）

1. 只改 `TextStyle(fontSize: N, …)` 字面量，属性限定在
   `fontSize / color / fontWeight / height / letterSpacing / wordSpacing`。
2. 按阈值吸附到槽位：`≤11.6→caption2`、`≤12.6→caption1`、`≤13.6→footnote`、
   `≤15.6→subheadline`、`≤17.6→body`、`≤20.6→title3`、`≤22.6→title2`、
   `≤24.9→pageTitle`、`≤31→title1`、`≤41→largeTitle`、其余 `→display`。
3. `fontWeight: w600/w700` → `of(context, emphasized: true)`；其余字重进 `copyWith`。
4. **保尺寸不变**：与槽位差 > 0.5dp 时保留 `fontSize:` 覆盖（这是「不整体放大/缩小」的保证）。
5. 颜色、行高、字距一律进 `copyWith`，不丢。

## 4. 迁移结果

| 文件 | 处数 | 说明 |
| --- | --- | --- |
| `lib/ui/theme/color_editor_dialog.dart` | 7 | 色板编辑器全部标签、示例文字、按钮字 |
| `lib/ui/pan/quark_drive_view.dart` | 4 | 文件行标题/副标题 |
| `lib/ui/pan/quark_tv_login_view.dart` | 3 | 扫码页标题/错误/说明 |
| `lib/ui/pan/pan_qr_login_shell.dart` | 3 | 同上 |
| `lib/ui/pan/baidu_login_view.dart` / `pan_web_login_view.dart` / `web_cookie_login_view.dart` | 2 / 2 / 2 | 登录页头部与提示 |
| `lib/ui/mine/mine_view.dart` | 5 | 状态卡数字(46→`display`+覆盖)、站点评语、分组标签 |
| `lib/ui/discover/immersive_hero.dart` | 2 | 副标题吸附 `footnote`；主标题保留 30dp |
| `lib/ui/widgets/connected_button_group.dart` | 1 | 相连按钮组文字 |
| `lib/ui/history/history_card.dart` | 1 | 百分比数字改 `AppTextStyle.custom` |
| `lib/ui/widgets/rating_badges.dart` | 1 | 徽标缩写改 `AppTextStyle.custom` |
| `entity_header` / `entity_works` / `person_detail_view` / `source_sheet` / `message_capsule` / `segmented_capsule` | 6 | 槽位覆盖去掉多余 `fontSize`，吸附到相邻档 |

合计 **31 处**由脚本改写，**6 处**手工吸附，**2 处**改走 `custom()`。

## 5. 允许保留裸字号的位置（守卫白名单，逐条有理由）

| 位置 | 理由 |
| --- | --- |
| `lib/ui/player/**` | 播放器压在视频画面上，字阶直译自参考帧；颜色必须恒定白，不能随主题翻转 |
| `lib/ui/typography.dart` | 字阶定义本身 |
| `lib/ui/widgets/tmdb_picture.dart` | TMDB 角标固定 9px，比 caption2 还小一档，套槽位会被拉大 |
| `lib/ui/discover/immersive_hero.dart` | 主标题 30dp 的 copyWith 起点已是 `title1`，字号对齐参考帧 |

守卫：`test/p9_1_typography_and_about_test.dart`
- 断言 `AppTextStyle` 13 档单调不放大、行高恒大于字号；
- 用括号配对扫描 `lib/ui/**` 里每一个 `TextStyle(`，体内出现 `fontSize:` 即失败（白名单除外）；
- 任何新增裸字号都会红，而不是靠 review 盯。

## 6. 关于页重做（G2）

参考 `C:\pt\bunpod\repo` 的「关于/作者」页完成度：作者信息分组、品牌块、项目简介、
链接、版本、许可、卡片留白与层级。**只参考机制，不复制内容**（不使用其身份、头像、
文案、链接、赞助渠道）。

MAZHA 关于页现在的结构（`lib/ui/about/about_view.dart`）：

| 区块 | 内容来源（必须真实） |
| --- | --- |
| Hero | 品牌渐变 + Logo 预留框 + `MAZHA` + 定位语（`about.tagline`） |
| 简介 | 既有 `about.intro1..4` 文案 |
| 版本 | `PackageInfo.fromPlatform()` 的 `version+buildNumber`；构建类型 |
| 开源许可 | `GPL-3.0` 徽标 + `about.licenseBody` + 「查看全部开源许可」→ `showLicensePage` |
| 第三方组件 | Flutter / material_ui / motor / FongMi-TV kernel 3.8.7 / Bunpod Expressive（Apache-2.0）/ QuickJS |
| 项目与反馈 | GitHub 仓库（`url_launcher`，失败回落到提示）+ 依赖清单文档路径（可复制） |
| 致谢 | `about.supportNote` |

同时**删掉**旧版那个点了只弹提示的「支持我们」假按钮：
它既没有真实捐赠入口，也不该出现在一个不许虚构的产品页里。

## 7. 验证

| 项 | 结果 |
| --- | --- |
| `flutter analyze lib --no-pub` | 0 error |
| `test/p9_1_typography_and_about_test.dart` | 4 passed（字阶单调、守卫扫描、关于页内容、数据源） |
| 回归 8 套件（tail/overlay、badge、page-migration、bunpod-convergence、logo-ratio、scrub、sheet-handle） | 115 passed |
| 真机 | 见报告 G 段（关于页截图 + 深浅主题） |
