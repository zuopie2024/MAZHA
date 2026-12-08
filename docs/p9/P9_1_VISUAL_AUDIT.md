# P9.1 全局 Expressive 视觉纠偏（A→G）

本文件按阶段记录：做了什么、证据在哪、什么还是 PARTIAL / NOT TESTED。
状态只用 `PASS / PARTIAL / NOT TESTED / FAIL`，不把「代码写了」写成 PASS。

基线：`df18d3e`（`main` 与 `origin/main` 一致，工作区 clean）。

---

## A 播放器

### A1 标题 Logo 视觉比例

| 项 | 之前 | 现在 |
| --- | --- | --- |
| 画布高度 | 22dp | **34dp** |
| 最大宽度 | 140dp | **220dp** |
| 图片清晰度 | `w500` 档 | 统一改写为 `original`（`hiResLogoUrl`） |
| 透明留白 | 直接 `Image.network + BoxFit.contain`，字标只占中间一条 → 看起来像细线 | 逐像素求 alpha 包围盒后 `drawImageRect`，画布高度全部给字标 |
| 失败/加载 | 各自为政 | `SizedBox.shrink()`，不留空白、不推挤进度条 |

参考读数（`22554.mp4` 抽帧）：字标块高约时间文字（11sp）2 倍、左缘与当前时间对齐、与时间行间距约 4dp。
22dp 画布在真机上只剩一条细线的原因已定位：TMDB 字标 PNG 上下有大量透明留白。

实现：`lib/ui/player/stage_v2/ref_logo.dart`（`PlayerLogoImage` + `alphaContentRectOfRgba`）、
`lib/ui/player/player_logo_url.dart`（`hiResLogoUrl`）、`ref_player_stage.dart` 的 Logo 槽。

真机（APK 2408，Fold6 1856×2160）：`docs/evidence/p91/p91_a1_logo_large_2408.png` ——
「多喜一家人」书法字标清晰可辨，位于左下、进度条上方、左缘与 `07:19` 对齐。

状态：**PASS**（尺寸与位置在真机可辨；`p91_a4_logo_log.txt` 记录 `logo=https://images.tmdb.org/t/p/original/vANQz9…png`）。

### A2 进度条取色范围

规则改为：

1. 有标题 Logo → 用 **Logo 主色**（`PlayerPaletteCache.resolve(url, source: 'logo')`）；
2. 无 Logo → `PlayerPalette.white`（纯白），**不再回退海报色**；
3 . Logo 取色落到 `PlayerPalette.fallback` → 同样走纯白（落盘 `PLAYER logo.color white-fallback`）；
4. 动态色只作用于**已播放段与拖拽拇指**，未播放段恒为 `0x38FFFFFF`。

海报取色分支（`_posterUrl()` / `logo ?? poster`）已删除。

真机：`p91_a1_logo_large_2408.png` 里已播放段是 Logo 主色衍生色（红系），未播放段是半透明白 —— 与规则一致。
「无 Logo → 纯白」在真机**未拿到可播放样本**（`皆大欢喜古装版(粤)` 的 TMDB 返回 `logo=none`，但该站源起播失败，
进度为 0 时没有已播放段可看颜色）→ 该条只有单测覆盖。

状态：**PASS**（有 Logo 走 Logo 主色、作用于已播放段）/ **PARTIAL**（无 Logo 纯白只有单测，缺真机像素证据）。

### A3 播放器按钮统一 Bunpod 机制

- 主控件（播放/暂停、±15、方向锁、显示模式、设置）：`MotionPressable`，`pressedRadius` 取 Bunpod 实测值
  （普通键 14、播放键 16、±15 键 12）。
- 更多设置面板（`lib/ui/player/stage_v2/ref_more_sheet.dart`）整体重写：行与关闭键改用 `MotionPressable`，
  圆角走 `ExpressiveTokens.cornerSheet`，保留三段分组与既有的 `RefMoreAction` 语义。
- 未收口的：字幕选择、音轨选择、清晰度面板内部控件仍是旧写法 → 下一轮处理。

状态：**PARTIAL**。

### A4 取色测试

`test/p9_1_player_logo_test.dart`（7 passed）：

1. `PlayerPalette.white` 三断言（`source == 'none'`、primary 为白、不等于 fallback）；
2. `fromSeed` 与白不同（证明不是硬编码白）；
3. `hiResLogoUrl` 七档替换 + 非 TMDB 原样 + 空串；
4. `alphaContentRectOfRgba` 裁边（40×20 图内容 10..29/5..14 → `Rect(9, 4, 31, 16)`）；
5. 全透明退回整幅；
6. 0 尺寸不崩。

缺的两类（缓存命中/失效、切换作品后 Logo 更新）仍是 **NOT TESTED**。

---

## B 详情页

已改：

- `unified_detail_view.dart` 的 `_openPerson`：演员对话框不再继承海报主色，改用 `colorScheme.surfaceContainerHigh`
  与 `onSurface/onSurfaceVariant` 文字 —— 演员信息属于系统级语义表面。
- `line_chips.dart`：删掉从未被使用的 `selectedBackground`（原本想从 `DetailDynamicScope` 取海报色，实际
  `ExpressiveChip` 自己按主题语义上色）。线路是「选择」语义，不跟随封面取色。
- `detail_shell.dart` 的 `DetailCapsuleTabs`：裸 `GestureDetector + AnimatedContainer(radius 999)` → `ExpressiveChip`
  （`SizedBox(height: 40)` + `ListView.separated`，间距 8），选中态走 `tone: cs.primary`。
  **注意：这个组件目前全仓无人引用（死组件）**，本次只是把它换成统一的表达方式，视觉上没有可见变化。
- 顺手清掉 5 处未用 import / 2 处未用变量（`detail_season_section.dart` 的 `accent`、
  `episode_selection.dart:424` 的 `colorScheme`、`detail_trailer_card.dart`/`pan_play.dart`/`line_chips.dart`/
  `detail_shell.dart`/`detail_season_section.dart` 的 import）。

**有意保留**：选集抽屉、线路抽屉、演员列表内部的 `dyn.*` 配色。它们整体处在「已按海报主色着色的抽屉表面」之上，
只把其中几个控件换成主题色会导致同一张抽屉里两套色系打架；要改就是整张抽屉一起改，属于下一轮设计决策，
不在本轮偷偷做一半。

状态：演员对话框 **PASS**（代码 + 单元层），线路 chip **PASS**（代码），真机逐页深浅色对照 **NOT TESTED**。


---

## C 集数实时缩略图（待做）

依据已查清的 Yingxia（`jo32/tvbox-silicon`，SwiftUI/AVKit，`C:\pt\yingxia` @ `d9d3e2f`）真实链路：

- 进度条预览 = **本地抽帧**：网格吸附 `step = min(10, max(2, duration / 240))`、单飞 + 最新目标覆盖、
  容差 seek、失败一次即对该 item 永久关闭、抬手 4s 回收。
- 集数格子图 = **TMDB 剧照**（服务端 Worker 返回），缺失按集号轮换 backdrop，再缺画 `%02d` 集号；
  **存在「拿背景图当格子图」的兜底**——本任务明确禁止用海报冒充视频帧。

MAZHA 的落地计划：Android `MediaMetadataRetriever` 平台通道（等价于 `AVAssetImageGenerator`）+ 上述节流/负缓存契约；
集数格子仍走 TMDB still，缺失退集号，不用海报冒充。

状态：**NOT TESTED**。

---

## D 抽屉双抓手与长按卡住（待做）

## E 尾部信息与系统栏（待做）

## F 标签可读性与角标（待做）

## G 文字体系与关于页（待做）

---

## 验证记录（本阶段结束时的实际数字）

- `flutter analyze lib --no-pub`：**0 error**（373 条 info/warning 全为存量）。
- `flutter test test/p9_1_player_logo_test.dart`：**7 passed**。
- `flutter test test/ref_player_ui_test.dart test/player_form_and_time_test.dart`：**30 passed**。
- APK **2408**：`40,219,464 B` / SHA-256 `22EFFCF69341623549426F39B16B70D5D4CB337EC3FBA6952BE5C3FBBED26E27`。
