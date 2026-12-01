# P2I：恢复横向实时缩略图选集 + 详情页全局海报动态取色

## 基线

| 项 | 值 |
| --- | --- |
| 起始提交 | `f35526aa955678e85b3b8a9756a0ff5174f3ccff`（P2H） |
| 起始 APK | 2181 |
| 结束提交 | 见 `git log -1`（本文件同批提交） |
| 结束 APK | **2182** |

## 1. 横向实时缩略图选集（P2H 误删的回归）

P2H 删重复入口时把 `episodeHeader` / `episodeStrip` 从 `pageChildrenBody` 里摘掉了，**声明本身没有删**。
本轮把它们原样接回页面流，不重写一套：

- `episodeHeader`：`选集` + 集数（`ValueKey('detail-episode-count')`）+ 右侧紧凑组。
- `episodeStrip`：`SizedBox(height: 122)` + `ListView.separated(scrollDirection: horizontal)`，
  每项 150 宽，`EpisodeThumb(url: stillForEpisode(seasonInfo, i + 1))` 用当前季的真实 `still_path`，
  无图走既有 `_EpisodePlaceholder`（主题渐变 + 大号集号），点击仍调 `playSourceEpisode(...)`。
- 选中态（新增）：选中集缩略图 2dp 描边 + 集名加粗，颜色取自当前海报的强调色（`dyn.accent`），
  未选中保持中性；播放后再返回，选中态仍留在该集（`_playingIndex` 属页面 state）。

## 2. 站源 / 季 / 全部集数 回到选集标题行右侧

`episodeActions` 由原来的 Hero 区独立整行 `sourceGroup` 改成标题行右侧的紧凑组：

```dart
ConnectedButtonGroup(
  height: 34, showLabels: true, compact: true,
  accent: dyn.accent, selectedFill: dyn.accentFill, outline: dyn.outline,
  actions: [站源(swap_horiz, 站点名截断 10 字 + '…'), if (seasonCount > 1) 季('第 N 季'), 查看集数(list_alt_rounded)],
)
```

- 右对齐、`MainAxisSize.min`、34dp 高（主操作组 48dp），不占整行；
- 无季时季段**不渲染**（不留空位）；
- Hero 区不再有第二个站源入口；`pageChildrenBody` 里也不再有重复的「选集/资料季」区块；
- 「查看集数」仍打开原来的完整集数抽屉（`showEpisodePicker`），站源仍走 `_openSourcePicker`，季仍读 `TMDB seasonCount`。

## 3. 全局动态配色：`DetailDynamicColors`

新增 `lib/ui/detail/detail_dynamic_colors.dart`：

- `DetailDynamicColors.from({accent, scheme, brightness})` 由一次取色结果派生整套语义色：
  `accent`（交互/选中）、`secondary`（高光/渐变中段）、`shadow`（压暗收口）、
  `accentFill`（选中实底，accent 混入 surface）、`accentSubtle`、`outline`、`divider`、
  `icon`（向 accent 偏的图标色）、`onAccent`（按实底亮度自动取白/近黑）。
- `DetailDynamicScope`（`InheritedWidget`）+ `maybeOf/of`，让子树一次读取；
  `updateShouldNotify` 比较 `accent`，作品切换即触发重建。
- `_withAccent` 现在同时包 `DetailAccentScope` 与 `DetailDynamicScope`，
  build 内直接用 `_accent` 计算 `dyn`（**不**在 Scope 之外读 Scope，避免永远拿到主题色兜底）。

分发到：

| UI | 取色来源 |
| --- | --- |
| 页面背景多层渐变（`DetailTintBackground`） | `accent / secondary / shadow` 三段 |
| Hero 交接与毛玻璃 | `glassTint = alphaBlend(accent@0.10, surfaceBase)` |
| 主操作组（播放/搜索片源、换源、追剧、日历） | `accent + accentFill + outline` |
| 选集标题行紧凑组 | 同上 |
| 横向选集选中态 | 缩略图 2dp 描边 + 集名 `dyn.accent` |
| 播出日历抽屉 | `scheme.copyWith(primary: accent)`（日期高亮、选中 chip） |
| 集数抽屉 | 同上 |
| 消息胶囊 | 已走 `DetailAccentScope`（P2G 起） |
| 评分行/图标/分隔线 | 评分保持平台语义色；图标/分隔线走 `icon`/`divider` |

毛玻璃本身也吃海报色：`glassTint` 作为模糊带各段基底，暖海报偏暖、冷海报偏青，
不再是一块恒定的灰白玻璃；收口段仍收敛到 `surfaceBase`，所以滚到纯正文时没有硬边。

## 4. 验证

| 项 | 结论 | 说明 |
| --- | --- | --- |
| 横向实时缩略图选集存在 | PASS | `p2i_1`：47 集真实剧照横排，集号角标 |
| 标题行右侧三按钮相连组 | PARTIAL | `p2i_1`/`p2i_4`：站源 + 查看集数两段（这两部剧 `seasonCount == 1`，季段按规则不渲染）；多季态本轮未在真机复验 |
| 选集选中态 | PASS | `p2i_2`：第 2 集描边 + 集名随海报金色 |
| 点缩略图真实播放 | PASS | 点击后进入播放器，返回后选中态保留 |
| 站源切换 / 全部集数抽屉 | PASS | 仍走原逻辑（P2D 已验证，本轮未改） |
| 全局取色三张差异海报 | PASS | 暖金（妈妈发疯了）`p2i_1/2`、暖棕（多喜一家人）`p2i_3`、青绿（鲸口脱险）`p2i_4/5`：背景、按钮、相连组、选集选中态同步变化 |
| 作品切换颜色过渡录屏 | NOT TESTED | 本轮只有静态帧，未录屏；如实标注 |
| 毛玻璃顶部→中段→正文连续帧 | PARTIAL | `p2i_5` 为中段/正文；顶部与反向回滚未逐段取帧 |
| 深色主题下的动态取色 | NOT TESTED | 重装后回到浅色，未在深色复验 |
| 重复入口检查 | PASS | Hero 区 `sourceGroup` 已删；`pageChildrenBody` 仅剩 `episodeHeader → episodeStrip → people → …` |
| `dart analyze lib --no-pub` | 0 error / 298 issues | 基线 294，新增为 unused 提示 |
| `flutter test --no-pub` | 1097 passed / 18 failed | 与基线完全一致（18 条为既有失败） |
| 相关用例 | 31 passed | `detail_scroll_tap` / `detail_view_l10n` / `detail_episode_media` / `p2e_expressive` |

## 5. APK

| 项 | 值 |
| --- | --- |
| versionCode | 2182 |
| 大小 | 37,780,962 B |
| SHA256 | `A142B4B5DF6464B734361BCCE440A27847D32878B68B725DD30C34195CB16120` |
| 装机 | SM-W9025 内屏 1856×2160 / 420dpi，`adb install -r` Success，`lastUpdateTime=2026-12-01 10:35:36` |

## 6. 未完成 / 风险

- 多季（`seasonCount > 1`）时季按钮落在标题行右侧的实机表现未复验（代码路径存在，宽度按内容收缩）。
- 作品切换的颜色过渡只有静态对照，没有录屏；需要在下一轮用 `screenrecord` 补齐。
- 深色主题下的毛玻璃与 accent 对比未逐项验证。
