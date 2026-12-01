# P8m：字幕字号 / 延迟在播放页就能调

## 1. 问题

P8h 把字幕字号与延迟做进了设置页（`播放设置 → 字幕`）。但字幕是**看的时候**才想调的东西：
发现字小或对不上口型时，要么退出播放器翻设置，要么忍着 —— 两条都不像成品。

HUD 不能加第七项（`player_hud_actions.dart` 写死六项顺序），所以入口放在「更多」面板，
和 P8l 的视频轨同一处理：面板负责问一次，播放页负责真正生效。

## 2. 改动

### 2.1 面板（`lib/ui/player/panels/player_option_sheets.dart`）

- `PlayerMorePanel` 新增两个真实值入参：`subtitleFontScale`（默认 1）、`subtitleDelayMs`（默认 0）；
- `_MoreResult` 新增两个**增量**动作：

```dart
const _MoreResult.subtitleFont(double delta) : this._(subtitleFontDelta: delta);
const _MoreResult.subtitleDelay(int delta) : this._(subtitleDelayDelta: delta);
```

- 新增 `_StepperRow`（标签 + 当前值 + `−` / `+`）与 `_StepperButton`，与 `_ActionRow` 同高同底色；
- 两行插在能力信息段的字幕行下面：
  - `字号 · 1.0×` → `−0.1 / +0.1`
  - `延迟 · 同步 | 延后 1.0s | 提前 0.5s` → `−500ms / +500ms`

面板**不累加、不钳制**：它只把增量带回去。值的真实来源永远是播放页读到的设置。

### 2.2 播放页（`player_stage.dart`）

```dart
final double? fontDelta = result.subtitleFontDelta;
if (fontDelta != null) {
  final notifier = ref.read(subtitleSettingsProvider.notifier);
  final double current = ref.read(subtitleSettingsProvider).fontScale;
  final double next = clampSubtitleFontScale(current + fontDelta);
  await notifier.setFontScale(next);
  sourceLog('SOURCE_03_B player.subtitle font=${next.toStringAsFixed(1)}');
}
```

延迟同理走 `clampSubtitleDelay(current + delta)` 与 `setDelay`，日志 `player.subtitle delay=…ms`。
两个钳制函数来自 P8h 的 `subtitle_settings.dart`（0.7–1.8 / ±30s），不新造规则。

### 2.3 文案（7 语言）

`player_option_strings.dart` 增 `p79` 字号、`p80` 延迟、`p81` 同步、`p82` 延后 `{seconds}s`、`p83` 提前 `{seconds}s`。

> 第一次直接写了中文literal（`label: '字号'`），`test/player_option_l10n_test.dart` 的
> 「六个播放器源文件里不得残留用户可见中文硬编码」立刻变红 —— 那条守卫是对的，改成 l10n key 后恢复。

## 3. 测试

`test/p8m_subtitle_controls_test.dart` 8 条：

- 默认值：`字号 1.0×`、`延迟 同步`；
- 非默认值照实显示：`1.8×`、`延后 0.5s`；
- 负延迟显示为 `提前 1.5s`；
- 点 `字号 +` → 面板关闭且 `Navigator` 返回值非空（证明真的回传增量，不是空点）；
- 播放页用的钳制：`1.75+0.1 → 1.8`、`0.75-0.1 → 0.7`、`29800+500 → 30000`、`-29800-500 → -30000`。

`flutter analyze lib --no-pub` **0 error / 309 issues**；
全量 `flutter test --no-pub` **1383 passed / 18 failed**（失败集合与基线 `C:\pt\p0\base_fail.txt` 完全一致；
中途因为上面那次中文字面量一度变成 19 failed，改完 l10n 后回到 18）。

## 4. 真机取证（SM-W9025 内屏 1856×2160 / 420dpi，APK 2240）

APK **2240** `39,478,842 B` / `SHA256 75B96B504BF59557A8E340D45D4F545493448B4F374BBDAC10312344D0D28974`。

1. 播《山中有只狐》→ 点画面 → 「更多」→ 上滑：`字号 1.0×` 与 `延迟 同步` 两行都在，
   uiautomator 同时读到四个步进按钮：
   `字号 −` `[1615,1363][1688,1437]`、`字号 +` `[1699,1363][1772,1437]`、`延迟 −`、`延迟 +`。
2. 点 `字号 +` → 面板关闭，日志 `player.subtitle font=1.1`；重新打开面板显示 **`字号 1.1×`**
   —— 写入落盘、再读回的是真值，不是面板内部记账。
3. 连点两次 `延迟 +`，每次都先关后开：`同步` → **`延后 0.5s`** → **`延后 1.0s`**；
   日志 `player.subtitle delay=500ms`、`player.subtitle delay=1000ms`。

证据：
- `docs/evidence/upstream_p8/p8m_1_font_row_persisted_1_1_2240.png`（重开后显示 1.1×）
- `docs/evidence/upstream_p8/p8m_2_delay_row_plus_1s_2240.png`（延后 1.0s）
- `docs/evidence/upstream_p8/p8m_3_subtitle_controls_log_2240.txt`（三条日志原文）

## 5. 结论

- **PASS**：面板显示真实值；点一次即生效并落盘；重开面板读回新值；日志与数值一一对应。
- **PASS**：不新增 HUD 项、不新增规则（钳制复用 P8h），六项顺序未动。
- **PARTIAL**：本轮样本取字幕失败（`SUBTITLE fail code=subtitle-no-result detail=kw=山中有只狐`），
  所以「字号变大后字幕文字确实变大」这一帧**没有同屏视觉证据**，只有单测（`fontScale 1.5 → 30px`，P8g）
  与设置值/日志；字幕叠加本身的视觉证据在 P8i（改前 `p8i_4_overlay_outside_…`、改后 PASS 帧）。
- **NOT TESTED**：延迟对「口型对齐」的主观一致性（需要人眼对照，机器只能证明时间轴位移量正确）。
