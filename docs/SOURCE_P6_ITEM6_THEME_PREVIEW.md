# 外观页顶部实时预览：恢复与升级

## 1. 根因

外观页顶部的 `ThemeLivePreview` 在第 6 项批②被整块移除，原因是它内部第 69 行挂了 `DiscoverLivePreview`——那是一个 **TMDB 影视内容**预览（真实剧照/海报），既不符合「外观页只放外观设置」的要求，也让『预览』看上去像影视卡片而非主题效果。移除后顶部只剩设置项，用户感知为「预览没了」。

同时旧实现有两个结构性问题（即使留着也不满足「实时」）：

- `_MiniScreen` 只用 `colorScheme`，不套 `Theme`，内部若出现 Material 组件（按钮/胶囊）会吃外层主题，和真实界面不一致；
- 底部 dock 固定横向 4 格，不随「导航模式」变化。

## 2. 改法

`lib/ui/theme/theme_preview.dart` 重写：

- **同一份状态源**：`ref.watch(appearanceProvider)` + `ref.watch(systemAccentProvider)`，用 `resolveColorScheme(brightness, seed, style, pureBlack)` 现场推导浅/深两套 `ColorScheme`，不缓存、不复制配置。
- **不再引用 TMDB**：删除 `discover_preview.dart` 依赖与 `DiscoverLivePreview`，预览只画 MAZHA 自身界面语言（状态栏、标题栏、主色渐变卡、三张内容卡、底部 dock）。
- **每个缩略屏套 `Theme(ThemeData(useMaterial3: true, colorScheme: cs))`**，保证预览内的胶囊/容器用色与真实界面同源。
- **随设置变化的结构**：
  - `ThemeMode.system` → 左右分屏（左浅右深），否则单屏；
  - `primaryColor` / `colorStyle` / `pureBlack` → 换 seed 与深色表面；
  - `glassEnabled` → dock 选中项换成真实 `LiquidGlass` 胶囊；
  - `navMode` → dock 由横向 4 格切成右侧纵向 3 格。
- 说明文案走本地化：`appearance.previewFollowSystem`（跟随系统 · 左浅色 / 右深色）、`appearance.previewLight` / `appearance.previewDark`，其余用 `id()` 拼接，避免新增中文。

`lib/ui/theme/theme_center_view.dart`：ListView 顶部重新挂 `const ThemeLivePreview()` + 16dp 间距，恢复原有位置与设计意图。

## 3. 测试

新增 `test/theme_preview_test.dart` 4 例：

1. 预览文件不得引用 `discover_preview.dart` / `DiscoverLivePreview` / `tmdb`；
2. 必须 `ref.watch(appearanceProvider)` 且使用 `resolveColorScheme(`；
3. 外观页仍挂载 `const ThemeLivePreview()` 且保留 import；
4. 同时包含 `Brightness.light` / `Brightness.dark` / `ThemeMode.system`（分屏能力）。

结果：`flutter test test/theme_preview_test.dart test/l10n_coverage_test.dart` → **11 passed**；`flutter analyze lib --no-pub` → **0 error / 228 issues**。

## 4. 真机

APK `17,375,075 B` / `919BCFA9D23F40E254064F22193298058FF27FC5C28212801D6FBD31179AF585`，装机 `2026-11-16 14:19:30`。

| 验收 | 结果 |
| --- | --- |
| 进入外观页顶部出现预览（左浅右深分屏 + 说明「跟随系统 · 左浅色 / 右深色」） | PASS |
| 切「深色」后预览立刻变单屏深色、页面同步变深、说明变「深色 · 柔和基色」 | PASS（`item6_preview_before.png` → `item6_preview_dark.png`） |
| 切换主色后预览立刻换色 | NOT_TESTED（色板区域点击被系统无障碍悬浮层吞掉，连续两次点击截图字节完全一致，UI 未变化） |
| 退出再进入，预览与当前主题一致 | PASS（重启后仍为深色，预览同色） |
| 实际应用界面未被预览改动 | PASS（深色为外观设置本身生效，预览只读状态） |

## 5. 播放器选项面板本地化：开工扫描结果

`lib/ui/player` 全目录中文硬编码：**22 文件 / 168 条**（去重后，其中「选项面板」范围 `panels/*` + `controller/player_orientation.dart` + `controller/player_tracks.dart` 为 **74 条唯一文案**），远超原估 52 条。

本轮未开始该批的 key 定义与接线——扫描已完成并作为下一轮输入；不新增无意义 key，不为凑数拆条。

## 6. 保护范围

`android/`、`pubspec.yaml`、`spider/` 未改动；播放器、选集抽屉、全屏与方向控制零改动。
