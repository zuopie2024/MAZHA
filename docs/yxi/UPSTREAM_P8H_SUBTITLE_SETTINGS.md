# P8h：字幕设置 + 播放页自动取一次字幕

承接 P8d/P8e/P8f/P8g（解析引擎 → 站点解析 → 获取流水线 → 叠加图层）。这一片把
「能不能取到」变成「用户能开、能调、能看见」，并把入口放在**设置页**而不是播放器 HUD。

## 1. 为什么不塞进 HUD

`lib/ui/player/controller/player_hud_actions.dart` 明确写着「六项固定顺序，不允许调用方重排」，
现有测试也断言恰好 6 条。硬塞第 7 项会破坏播放器 HUD 规范，属"为了加功能改坏既有约束"。
三个方案对比后选 **设置页独立入口**：

| 方案 | 结论 |
| --- | --- |
| HUD 加第 7 项 | 违反既有固定顺序约束，测试会红 |
| 塞进选集面板 | 语义不符（选集不是字幕） |
| 设置页独立入口 | 与「记住播放进度/硬解优先」同层，最贴合现有信息架构 |

## 2. 新增文件

- `lib/catvod/subtitle/subtitle_settings.dart`
  - `enum SubtitleLanguagePreference { auto, simplified, traditional, english }` + `label`
  - `int? rankOf(String offerLabel)`：字幕站的语言标签（简中/繁中/中文/英文）换算成排序权重。
    **不接受就是 `null`**——宁可不显示，也不塞一部英文片的中文字幕。
  - `SubtitleSettings { bool enabled = false, language, double fontScale = 1, int delayMs = 0 }`
    + `copyWith`（内部 clamp）/`toJson`/`fromJson`/`fromRaw`（坏 JSON 只回落默认值）
  - `clampSubtitleFontScale`（0.7–1.8，NaN/Infinity → 1）、`clampSubtitleDelay`（±30000ms）
  - `String subtitleSearchKeyword(String vodName)`：去书名号/清晰度标签/季标记，只去装饰不改字
- `lib/catvod/subtitle/subtitle_http.dart`
  - `HttpSubtitleFetcher`：Dio + 桌面 UA + `Accept-Language`，`validateStatus: (_) => true`
    （HTTP 码交给业务层判断），只把 `text/*`、`application/octet-stream`、空 content-type 当正文
  - 超过 `maxBytes`（3MB）→ `SubtitleResponse(tooLarge: true)`；`DioException` 归一成 `status: 0`
    ——**不让 Dio 的异常类型泄漏到业务层**
- `lib/providers/subtitle_providers.dart`
  - `SubtitleNotifier`（SharedPreferences 键 `subtitle_settings`）+ `subtitleSettingsProvider`
  - `subtitleServiceProvider` 用真实 `HttpSubtitleFetcher`

## 3. 接线

- 设置页 `lib/ui/settings/player_settings_view.dart` 新增 `subtitleSection(...)`：
  「自动取字幕」开关（默认关——字幕要联网，不替用户做主）、语言优先级四 chip、
  字号滑块（0.7–1.8×）、延迟行（同步 / ±X.X 秒 + 提前 0.5s、延后 0.5s）。
- `lib/main.dart` 启动时 `await subtitleSettingsProvider.notifier.load();`。
- `lib/ui/player/player_view.dart`
  - `_loadSubtitle()`：只取一次（`_subtitleTried`），关键词走 `subtitleSearchKeyword`，
    成败都只写日志（`SUBTITLE ok/none/fail …`），**不弹窗、不阻塞起播**。
  - 触发点：`_bindPlaybackGuard(facade)` 末尾 `unawaited(_loadSubtitle());`
    （播放器就绪后取，不在 initState 抢网络）。
  - `PlayerStage` 新增 `subtitleCues / subtitleFontScale / subtitleDelayMs`，
    在画面之上、亮度/音量 HUD 之下插 `IgnorePointer(SubtitleOverlay(...))`，只读 snapshot。
  - `player_stage.dart` 是 `part of`，不能有 import —— 依赖全部加在 `player_view.dart`。

## 4. 测试

| 文件 | 条数 | 覆盖 |
| --- | --- | --- |
| `test/p8d_subtitle_text_test.dart` | 15 | 时间码/三种格式/编码回退/取词 |
| `test/p8e_subtitlecat_test.dart` | 13 | 真实页面解析/语言优选/相关性 |
| `test/p8f_subtitle_service_test.dart` | 10 | 检索→详情→下载、错误码分流、截断 |
| `test/p8g_subtitle_overlay_test.dart` | 6 | 命中/空档/左闭右开/字号钳制 |
| `test/p8h_subtitle_settings_test.dart` | **16** | 语言排序、clamp、JSON 往返、pickPreferredOffer、检索词归一 |

全量：**1358 passed / 18 failed**（18 条为仓库既存失败，与基线同集）；`flutter analyze lib --no-pub` **0 error**。

## 5. 真机

设备 SM-W9025（1856×2160 / 420dpi），APK **2231**（`39,426,182 B` /
`SHA-256 0261E1784F9BECC2615D6D97E30E657616005281941B6419D5749B5F6165CDCD`）：

1. 我的 → 播放设置 → 「字幕」段完整可见（截图 `p8h_1_subtitle_settings_2229.png`）。
2. 打开「自动取字幕」→ 播放《多喜一家人》→ 设备日志：
   `SUBTITLE fail code=subtitle-no-result detail=kw=多喜一家人`
   —— 走完了「开关 → 检索 → 无候选」全链路，**只记日志、播放不受影响**
   （截图 `p8h_3_playback_unaffected_2231.png`，日志 `p8h_2_subtitle_no_result_log_2231.txt`）。

## 6. 如实标注

- **字幕叠加的画面效果 = PARTIAL**：本机订阅里的作品名都是中文，SubtitleCat 只按拉丁片名索引
  （实测 `《指环王力量之戒》`/`多喜一家人`/`核潜密令` 检索均为 0 命中，而 `Inception`/`FBI`/
  `The Rings of Power` 有 40–120 条），因此设备上没走到"字幕出现"这一步；
  叠加层本身由 `p8g` 的 6 条组件测试覆盖（命中显示、空档隐藏、字号/延迟换算）。
- 未做：手动搜索/切换字幕、双字幕、字幕样式（描边/背景透明度）自定义、内嵌字幕轨提取。
- 语言标签依赖字幕站自报，同名不同改版仍可能取到不匹配的字幕；取不到就是取不到，不做模糊兜底。


## 7. 增补：优先用 TMDB 原始片名检索

真机验证暴露一个真问题：本机订阅的作品名全是中文，SubtitleCat 只按拉丁名索引，
中文名一律 0 命中（`《指环王力量之戒》`/`多喜一家人`/`核潜密令` 实测 0；
`Inception` 40 条、`FBI`/`The Rings of Power` 各 120 条）。

改法：`subtitleSearchCandidates(vodName, {originalTitle})` 生成**有序候选**
（原始片名优先，其次中文名，去重保空串不产生候选），`_loadSubtitle()` 逐条试，
第一条有候选即停。原始片名来自详情页已有的 TMDB 数据：
`playSourceEpisode(..., subtitleQuery: _subtitleQuery)`，`_subtitleQuery` 取
`tmdbInfoProvider(_query).value?.originalTitle`，四个起播点全部传入。

- 测试：`test/p8h_subtitle_settings_test.dart` 增至 **19 passed**（新增候选顺序、去重、空串三例）
- 全量：**1361 passed / 18 failed**；`flutter analyze lib` **0 error**
- APK **2232**：`39,434,130 B` / `SHA256 CCA2CD52A163151B600B4905D0E59D31F43AC009BBF6D1071F5B16CD4563770B`
- 真机复验受阻（如实记录）：试了两条外文命中——《联邦调查局 第九季》走夸克网盘线路，
  播放页直接提示「需要登录夸克网盘」；《核潜密令》该命中项 `选集 0`、主按钮是「搜索片源」。
  本机订阅里"有可播选集"的作品全是中文剧，因此设备端仍未走到"字幕出现"这一步。


## 8. 增补二：手动检索词（P8i）

真机一直卡在「取不到」：中文片名 0 命中，而 `联邦调查局` 只有夸克网盘线路（需授权）、
`核潜密令` 的命中项 `选集 0`。于是补上最后一块拼图——**用户自己能指定检索词**。

- `SubtitleSettings` 新增 `query`（默认空串，`copyWith` 去空白，随 JSON 往返；缺字段回落空串）
- `subtitleSearchCandidates(vodName, {originalTitle, query})`：`query` 排最前，其次原始片名，最后中文名
- 设置页字幕段新增 `SubtitleQueryField`（`TextField` + 「应用检索词」按钮，只在提交时写入，避免逐字落盘）
- `SubtitleNotifier.setQuery`

真机验证（APK **2234**，`SM-W9025`）：

1. 设置里把检索词填 `FBI` → 播放《为了继承200亿》→ 日志
   `SUBTITLE ok kw=FBI lang=英文 cues=1668 fallback=false truncated=false`
   —— **1668 条字幕真的下来了**，编码正常（`fallback=false`）、未截断（`truncated=false`）。
2. 但该集是单集短剧且已"看完"，进播放页即 `播放结束`，画面停在结束卡上，
   字幕图层没有可见文字可截 → 叠加**画面**仍只有组件测试覆盖。

证据：`p8i_1_query_field_after_typing_2234.png`、`p8i_2_subtitle_ok_cues_log_2234.txt`、
`p8i_3_ended_no_overlay_2234.png`。测试：`p8h` 增至 **22 passed**；全量 **1364 passed / 18 failed**；
`flutter analyze lib` 0 error。


## 9. 修复：字幕落到画面区外（P8i-2，APK 2235）

真机第一次看到字幕文字时（APK 2234，`C:\pt\p0\w6.png`），它落在**白色信息区**而不是视频里：

```
画面（黑）  0 – 660 px
字幕        ~1140 – 1260 px   ← 错误
信息区      660 – 2160 px
```

**根因**：`PlayerStage.build` 的最外层 `Stack(fit: StackFit.expand)` 覆盖整页（竖屏 C 态 = 画面 + 简介/选集），
字幕用 `Positioned.fill` + `bottomInset: 88` 贴的是**整页**底部，自然落到信息区。

**修法**（`lib/ui/player/widgets/player_stage.dart`）：

1. 新增 `Widget _withVideoSubtitle(Widget child)`：把 `SubtitleOverlay` 与视频画面放进同一个
   `Stack(fit: StackFit.expand)`，`bottomInset: 24`（贴画面底部、不压进度条）。
2. `_portraitStage` 的 `video:` 改为 `_withVideoSubtitle(_withGestures(PlayerVideoSurface(...)))`——
   字幕进入 `PlayerPortraitLayout` 的**画面盒子**，随 `aspectRatio` 一起缩放。
3. 顶层那一份字幕只保留给"整页就是画面"的布局：
   `if (window.layout != PlayerLayoutState.expandedPortrait && (widget.subtitleCues?.isNotEmpty ?? false))`。

**真机复验**（APK **2235**，`39,439,786 B`，`SHA256 C98FFE081EA7D3209491F5C4CB59371DED1DD9F5105500CC457EC5B640E4F68B`）：

- 日志 `SUBTITLE ok kw=FBI lang=英文 cues=1668 fallback=false truncated=false`
- 画面内：竖屏 AI 短剧自带的硬字幕「妈你怎么会在这」，下方是我们的图层
  **`It wasn't me.`**（半透明底 + 白字），位置在画面下缘内、进度条之上 → `p8i_5_subtitle_inside_video_area_2235.png`
- 对照：修前同一条链路 `p8i_4_overlay_outside_video_area_2234.png`（字幕掉进信息区）

**顺带解决上一轮遗留**：查询词 `FBI` 之前没生效，不是代码问题 —— 输入框要按**键盘完成键**（`keyevent 66`）
才触发 `onSubmitted`，点后缀按钮如果焦点已丢就不提交。真机上确认 `EditText.text == 'FBI'` 后再播放，
日志立刻变成 `kw=FBI`。
