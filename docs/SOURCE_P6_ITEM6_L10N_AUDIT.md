# DOCX 第 6 项 · 七语言覆盖审计

基线：`main @ beb838a`（四批提交 `1873b64`/`52faed7`/`f1d1a99`/`beb838a`）。

## 1. 实测口径

- 扫描 `lib/**`（排除 `lib/l10n/`），剔除注释后统计含中文的字符串字面量：**82 个文件、1065 条**。
- `app_strings.dart` 现有 **73 条中文 key**，en/es/fr/ja/ko/ru 各 **73 条**。
- 用户可见文案总量约 **1138 条**，已本地化 73 条 → 覆盖率 **6.4%**。

## 2. 覆盖率矩阵

| 语言 | 总 key | 已翻译 | 缺失 | 回退中文 | 覆盖率 |
| --- | --- | --- | --- | --- | --- |
| 中文 | 1138 | 1138 | 0 | 0 | 100%（源） |
| English | 1138 | 73 | 1065 | 1065 | 6.4% |
| Español | 1138 | 73 | 1065 | 1065 | 6.4% |
| Français | 1138 | 73 | 1065 | 1065 | 6.4% |
| 日本語 | 1138 | 73 | 1065 | 1065 | 6.4% |
| 한국어 | 1138 | 73 | 1065 | 1065 | 6.4% |
| Русский | 1138 | 73 | 1065 | 1065 | 6.4% |

结论：七语言仅在 73 条 key 上成立，其余 1065 条全部回退中文 → **未达 DOCX 标准**。

## 3. 未覆盖页面（前 12）

| 条数 | 文件 |
| --- | --- |
| 64 | `lib/dev/player_proto/proto_model.dart`（内部原型） |
| 52 | `lib/ui/player/panels/player_option_sheets.dart` |
| 50 | `lib/ui/detail/unified_detail_view.dart` |
| 46 | `lib/dev/player_proto/proto_sheets.dart`（内部原型） |
| 42 | `lib/dev/fold_probe/fold_test_page.dart`（内部探针） |
| 36 | `lib/ui/theme/theme_center_view.dart` |
| 35 | `lib/diag/diag_records.dart` |
| 35 | `lib/ui/discover/discover_view.dart` |
| 31 | `lib/catvod/aggregate_search_coordinator.dart` |
| 31 | `lib/ui/search/search_view.dart` |
| 24 | `lib/ui/pan/quark_tv_login_view.dart` |

剔除 `lib/dev/**`（152 条）后，面向用户的待翻译约 **913 条**。

## 4. 补齐方案

1. 按页面组生成 key，中文字面量为源；
2. 每批 60–80 条，同时写六语，禁止中文回退；
3. 调用点替换为 `s('中文原文')`；
4. 每批 `flutter analyze` + 新增 `test/l10n_coverage_test.dart`（断言六语键集合 == 中文键集合）；
5. 全量完成后重出矩阵，目标覆盖 ≥95%（内部原型除外）。

## 5. 状态

| 项 | 结果 |
| --- | --- |
| 扫描与矩阵 | PASS |
| 缺失翻译补齐 | **FAIL**（1065 条待办） |
| 切换立即刷新 | PARTIAL（仅 73 条生效） |
| 重启保持 / TMDB 联动 | 代码已接，真机 NOT_TESTED |

## 6. 观看记录底层（只读核对）

- `git show 1873b64 --stat` = 1 file：`lib/ui/mine/mine_view.dart`，只删一行入口。
- `WatchRecord`、`watchHistoryProvider`、`playbackSettingsProvider.savePosition` 仍有读写（详情页续播、播放器 `onPositionChanged`）。
- 入口移除 PASS；数据与续播服务保留 PASS（真机续播另属第 5 项遗留）。