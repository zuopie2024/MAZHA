# DOCX 第 6 项 · 第一批：三页七语言本地化收尾

基线：`9565043`（第 6 项前四批 + 第一批 33 key 已提交）

## 1. 本轮做了什么

| 项 | 内容 |
| --- | --- |
| key 总数 | **78**（原 33 + 新增 45），全部在 `lib/l10n/surface_strings.dart` 的 `kSurfaceStrings` |
| 插值支持 | `AppStrings.idf(String key, Map<String,String> args)`，把 `{name}` 换成实参（`lib/l10n/app_strings.dart`） |
| 三页接线 | `lib/ui/mine/mine_view.dart`、`lib/ui/theme/theme_center_view.dart`、`lib/ui/about/about_view.dart` 的中文字面量全部替换为 `AppStrings.of(context).id(...)` / `idf(...)` |
| 残留中文 | 三页源码 **0 条**（`test/l10n_coverage_test.dart` 里的源码扫描用例保证） |

关键修正：

- `kNavItemLabels` 原本是顶层 `const Map`，无法拿 `context`；改为 `Map<String,String> navItemLabels(BuildContext)`，调用点同步修改。
- `about_view.dart` 的 `_intro` 常量改为 `_introOf(AppStrings)` 运行时拼接，去掉因此失效的 `const`。
- 4 条插值文案（`mine.parseCost`、`mine.itemsCount`、`appearance.primaryColor`、`appearance.currentStyle`）改为 `idf`，`'$cost'/'$urls'` 误写成 `'\$cost'` 的问题已修正为 `${cost}` / `${urls}`，真机不再显示 `$urls`。

## 2. 测试

`test/l10n_coverage_test.dart` 扩到 **7 例**：

1. 三页用到的 key 在七语下齐全且非空（顺带断言三页 key 数 > 60）
2. 每个 key 七语完整、不得混入未知语言
3. 目标语言不得直接复制中文（白名单除外；发现 `mine.parseCost/ja` 与中文相同，已改为「解析時間 {cost}」）
4. 三页源码不得残留中文字面量
5. 插值文案在七语下都能替换占位符且保留参数
6. 语言码与 `AppLanguage` 一致
7. key 规模 ≥ 60

结果：`flutter test test/l10n_coverage_test.dart test/detail_section_order_test.dart test/player_episode_logic_test.dart` → **22 passed**；`flutter analyze lib --no-pub` → **0 error / 225 issues**。

## 3. 真机

APK `17,368,259 B` / `1836FA9AF2D617A5FF6CD37F757FC285EA94B9CE9146D5A21B523900F1C57C50`，装机 `2026-11-16 14:02:44`。

| 验收 | 结果 |
| --- | --- |
| 「我的」不再有观看记录入口 | PASS |
| 语言入口在「我的」、弹出七语单选面板 | PASS |
| 切到 English 后整页文案变化（Running / sources / Parse time / Subscriptions / Ready / Engine / Library / Preferences / Appearance / Language / Playback / Metadata source / About MAZHA / 底部 dock） | PASS |
| 重启后保持 English | PASS |
| `$urls` 占位残留修复 | PASS（显示 `2 items`） |
| 外观页 / 关于抽屉的英文渲染 | NOT_TESTED（真机上无障碍悬浮层 `hello.litiaotiao.app` 拦截了「我的」页中段点击，三次点击均未跳转） |
| 西/法/日/韩/俄真机切换 | NOT_TESTED（同一拦截原因，仅静态测试覆盖） |

## 4. 已知遗留

- 「夸克网盘」行的「未登录」来自独立的状态组件，不在三页源码内，本轮未接线（下一批随夸克状态一起处理）。
- 三页之外（详情、播放、发现）仍有大量中文硬编码，按计划在后续批次推进，不在本批范围。
