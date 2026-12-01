# P8n 手动挑选字幕源（字幕来源页）

## 1. 为什么需要这一片

P8f/P8h 的自动取字幕走「片名 → SubtitleCat 搜一次 → 首选语言」。真机反复验证下来，这条路对**中文片名**几乎必然 0 命中：

```
SUBTITLE fail code=subtitle-no-result detail=kw=婆婆不护短，亲手揭穿丈夫谎言
SUBTITLE fail code=subtitle-no-result detail=kw=为了继承200亿，我把超市玩疯了
```

P8h+ 加了「用 TMDB 原始片名优先」、P8i 加了「手动检索词」，但两者都要先离开播放页去设置里改，属于离线配置。看片时想换一条字幕，缺的是**在播放器里直接搜**。

## 2. 交互落点

播放页 HUD 是六项固定顺序（`lib/ui/player/controller/player_hud_actions.dart` 注释写明不允许调用方重排），所以入口继续放「更多」面板，与 P8k（字幕状态行）、P8l（视频轨）、P8m（字号/延迟）同一套路：

```
更多 → 能力信息 → 字幕 已取到 N 条 / 未开启
                → 字号 −  1.1×  +
                → 延迟 −  延后 1.0s  +
                → 字幕来源  手动挑选   ← 本片新增
```

## 3. 实现

### 3.1 `lib/ui/player/panels/player_option_sheets.dart`

- `_MoreResult` 增 `final bool openSubtitlePicker;`（默认 false）与
  `const _MoreResult.openSubtitlePicker() : this._(openSubtitlePicker: true);`
- 字幕信息行之后插一行 `_ActionRow`：
  `icon: Icons.subtitles_rounded`、`label: player.p84`（字幕来源）、`value: player.p85`（手动挑选）、
  `onTap: () => Navigator.of(context).pop<_MoreResult>(const _MoreResult.openSubtitlePicker())`。
- 面板**不自己搜**：只把「用户要挑字幕」这件事交回播放页，保持「面板只问一次、播放页负责生效」的既有分工。

### 3.2 `lib/ui/player/widgets/subtitle_picker.dart`（新文件）

```dart
class SubtitlePicker extends StatefulWidget {
  const SubtitlePicker({super.key, required this.service, this.initialQuery = ''});
  final SubtitleService service;
  final String initialQuery;
}
```

- 打开即用 `initialQuery` 自动搜一次（初值非空时）。
- 检索只认最后一次请求（`int _requestSeq`），避免连打两次时旧结果后到覆盖新结果。
- 四态：搜索中 / 报错（`'${e.code}：${e.detail}'`）/ 未检索 / 空结果 / 列表。
- 每行：标题 + `语言 · 下载 N · 大小` + chevron，点按 `Navigator.pop<SubtitleOffer>(offer)`。
- 空检索词不发请求（与 `SubtitleService.search` 的 `emptyQuery` 口径一致，但页面层先挡掉，省一次往返）。

### 3.3 `lib/ui/player/player_view.dart`

```dart
Future<void> _applySubtitleOffer(SubtitleOffer offer) async {
  // service.load(offer) → setState(_subtitle = track)
  // 日志 SUBTITLE manual lang=… cues=… fallback=… truncated=…
  // 失败 SUBTITLE manual fail code=… detail=…，并用 AppFeedback 如实提示
}
```

`PlayerStage(...)` 传 `subtitleQuery: widget.subtitleQuery`（TMDB 原始片名）与 `onPickSubtitle: _applySubtitleOffer`。

### 3.4 `lib/ui/player/widgets/player_stage.dart`

`_openMore()` 在视频轨分支之后接：

```dart
if (result.openSubtitlePicker) { await _openSubtitlePicker(); }
```

`_openSubtitlePicker()` 用 `subtitleSearchCandidates(widget.vodName, originalTitle: widget.subtitleQuery, query: prefs.query)` 取**第一个候选**当初始检索词（顺序：手动检索词 → TMDB 原始片名 → 归一化片名），打日志 `player.subtitle picker kw=…`，push `<SubtitleOffer>` 页面，返回后把选中的 offer 交给 `onPickSubtitle`。

## 4. 一个真机才暴露的坑：两套 `MaterialLocalizations`

第一版 `subtitle_picker.dart` 写的是 `import 'package:flutter/material.dart';`。widget 测试 6 条全绿，真机却是**整页灰屏**（只有 AppBar 标题 + 左上角灰色小方块）：

```
flutter error: Null check operator used on a null value
flutter stack: #0 MaterialLocalizations.of (package:flutter/src/material/material_localizations.dart:718)
               #1 _TextFieldState._getEffectiveDecoration …
               #1 BackButton._getTooltip …
```

原因：

- 本工程的 `lib/app.dart:61` 注册的是 `...GlobalMaterialLocalizations.delegates`，而这个符号来自 **`package:material_ui/material_ui.dart`**（`material_ui-1.8.0/lib/src/global_material_localizations.dart:72` 自己实现了一份 `MaterialLocalizations`）。
- 所以 Localizations 里注册的是 **material_ui 的** `MaterialLocalizations`；用 `flutter/material.dart` 的 `TextField`/`BackButton` 去查 **flutter 的** `MaterialLocalizations`，拿到 null → 各自被 ErrorWidget（release 下纯灰块）替换。
- 全仓页面都写 `import 'package:material_ui/material_ui.dart';` 正是这个原因。

修法：`subtitle_picker.dart` 改 `material_ui`；测试也用 `material_ui` 的 `MaterialApp` 并显式给 `localizationsDelegates: GlobalMaterialLocalizations.delegates`（否则测试里同样 `No MaterialLocalizations found`）。

**教训**：用 `flutter/material.dart` 写的 widget 在测试里能过、真机必炸——测试环境的 `MaterialApp` 自带 flutter 的默认实现，掩盖了工程实际只注册了 material_ui 那一套。

## 5. 测试

`test/p8n_subtitle_picker_test.dart` **6 passed**（fake `SubtitleService`，覆写 `search`）：

1. 打开即用初始词搜一次，结果行显示 `简中 · 下载 4210 · 68KB`；
2. 点候选 → pop 回该 `SubtitleOffer`；
3. 空检索词 → 不发请求、显示「还没有检索」；
4. 搜到 0 条 → 「没有匹配的字幕」；
5. 服务报错 → 显示 `subtitle-http-status：503`（错误码确实带连字符 `subtitle-http-status`）；
6. 改词再搜 → 用新词重新请求。

全量 `flutter test --no-pub` **1435 passed / 18 failed**（18 条与基线同集）；`flutter analyze lib --no-pub` **0 error / 313 issues**。

> 注意：跑全量前必须把 `C:\Users\Administrator\AppData\Local\Pub\Cache\hosted\pub.dev\flutter_js-0.8.7\windows\shared` 加进 `PATH`，否则 10 条 QuickJS 宿主库用例（`p4_host_dsl_test` 等）在 Windows 主机上找不到原生库而假红（表现为 1425/28）。

## 6. 真机验证（APK 2252，SM-W9025 内屏 1856×2160 / 420dpi）

1. 记录页播《婆婆不护短，亲手揭穿丈夫谎言》→ 自动取字幕如实失败（中文片名 0 命中）。
2. 点画面 → 更多 → 滑到能力信息，uiautomator 读到 `字幕来源\n手动挑选 @(1252,1268)`。
3. 点进去：`字幕来源` 页正常渲染——检索框预填片名、helper 文案、空态 `搜不到字幕` + `subtitle-no-result: kw=婆婆不护短，亲手揭穿丈夫谎言`。
4. 改成 `FBI` 回车 → 列表出现真实候选（`FBI.S02E18_FBI.Most.Wanted.S01E09.HDTV.x264-KILLERS - m`、`英文 · 下载 13 · 121 KB` 等 10 条）。
5. 点第一条 → 回到播放页，画面下方出现英文字幕 `Tant, you got this. / Trust me.`，日志：
   `SUBTITLE manual lang=英文 cues=1668 fallback=false truncated=false`。

## 7. 结论

| 项 | 结论 |
| --- | --- |
| 入口（更多 → 字幕来源） | PASS（真机可点，面板值如实） |
| 检索页渲染与四态 | PASS（灰屏根因已修，真机复验） |
| 真实检索 + 真实下载 + 叠加 | PASS（`FBI` → 1668 条 cue，画面上有英文字幕） |
| 选完回播放页保留播放状态 | PASS（返回后仍在同一集同一位置） |
| 首选项自动排序（语言/下载量） | PARTIAL（`pickPreferredOffer` 只在自动取字幕路径用；手动列表按字幕站原始顺序，未加本地排序） |
| 搜索输入法中文 | NOT TESTED（真机用 ASCII 输入 `FBI`；`adb shell input text` 不支持中文，未验证中文检索） |
| 多文件字幕（.ass/.vtt 直链） | NOT TESTED（本轮候选全是 `.srt`） |

## 8. 产物

- 代码：`lib/ui/player/widgets/subtitle_picker.dart`、`lib/ui/player/player_view.dart`、`lib/ui/player/widgets/player_stage.dart`、`lib/ui/player/panels/player_option_sheets.dart`、`lib/l10n/player_option_strings.dart`（`player.p84` / `player.p85` 七语言）
- 测试：`test/p8n_subtitle_picker_test.dart`
- 证据：`docs/evidence/upstream_p8/p8n_1_picker_page_no_result_2252.png`、`p8n_2_picker_results_fbi_2252.png`、`p8n_3_manual_subtitle_overlay_2252.png`、`p8n_4_manual_subtitle_log_2252.txt`
- APK：`2252`，`39,932,944 B`，`SHA256 FC94C4B9390391494F64AD96DFF9AB3FB5949EBDA99395432AF5F2CF4BCC6431`
