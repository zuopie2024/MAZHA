# P6 · TMDB 连接方式（直接移植自 TV / FongMi 的 TmdbEndpoint）

## 1. 上游来源

| 项 | 值 |
| --- | --- |
| 仓库 | `wobuhui666/TV`（FongMi TV 派生 Android 工程） |
| 本地路径 | `C:\pt\up\TV` |
| 上游文件 | `app/src/main/java/com/fongmi/android/tv/utils/TmdbEndpoint.java`（92 行） |
| 上游测试 | `app/src/test/java/com/fongmi/android/tv/utils/TmdbEndpointTest.java`、`app/src/tvPreviewTest/java/com/fongmi/android/tv/.../TmdbConnectionSettingsIntegrationTest.java` |
| 上游文档 | `docs/testing/reports/2026-11-05-tmdb-direct-live/README.md`（官方直连在 CI 上实测可用：6 个栏目、图片 41 次、热门各 20 条） |
| 克隆方式 | `git clone --depth 1 https://github.com/wobuhui666/TV` |

## 2. 许可证与移植方式

- 上游 `TV`、`FongMi`、映匣 `jo32/tvbox-silicon` 与 MAZHA 自己（`M3CatVod/LICENSE`）**同为 GNU GPL v3**。
- 因此本阶段属于**同许可证之间的直接移植**：保留上游版权与出处说明，整体继续按 GPL-3.0 分发即满足义务。
- 移植方式：**直接移植**（算法、常量、边界处理 1:1），语言由 Java → Dart；未改写业务规则。

## 3. 上游规则与 MAZHA 实现对照

| 上游 | MAZHA（`lib/metadata/tmdb_endpoint.dart`） |
| --- | --- |
| `DEFAULT_ROOT = "https://t.coolmarket.eu.org/"` | `kTmdbBuiltinProxyRoot = 'https://t.coolmarket.eu.org'` |
| `DEFAULT_API_BASE = ROOT + "3/"` | `tmdbApiBaseFor(builtinProxy, root)` → `root + '/3'` |
| `DEFAULT_IMAGE_BASE = ROOT + "t/p/"` | `tmdbImageBaseFor(builtinProxy, root)` → `root + '/t/p'` |
| `DIRECT_API_BASE = "https://api.themoviedb.org/3/"` | `kTmdbDirectApiBase = 'https://api.themoviedb.org/3'` |
| `DIRECT_IMAGE_BASE = "https://image.tmdb.org/t/p/"` | `kTmdbDirectImageBase = 'https://image.tmdb.org/t/p'` |
| `Setting.TMDB_DEFAULT_PROXY / TMDB_DIRECT / TMDB_CUSTOM_PROXY` | `enum TmdbConnectionMode { builtinProxy, direct, custom }` + 键 `tmdb_connection_mode_v1` |
| `normalizeRoot()`：缺 scheme 补 `https://`、只收 http/https、去尾斜杠、剥 `/3` 与 `/t/p`、补单个 `/` | `normalizeTmdbRoot()` + `_normalizeRootPath()`，逐条同规则 |

**与上游刻意不同的一处**：上游把第三方公共反代 `t.coolmarket.eu.org` 设为默认；MAZHA 默认保持**官方直连**，反代只作为用户显式选择的第二档，并在弹窗里写明「可用性与隐私不由本项目控制」。理由是供应链与隐私风险，不改变功能可用性。

## 4. 代码差异

- 新增 `lib/metadata/tmdb_endpoint.dart`（161 行）：三档枚举、模式名往返、根域归一化、API/图片基址推导、`loadTmdbMode`/`saveTmdbMode`。
- 新增 `test/tmdb_endpoint_test.dart`（7 条，对齐上游 `TmdbEndpointTest` 的断言面）。
- 修改 `lib/ui/settings/tmdb_section.dart`：
  1. import `tmdb_endpoint.dart`；
  2. `_edit` 内 `ValueNotifier<TmdbConnectionMode>` 读取已存模式；
  3. 弹窗新增三段 `SegmentedButton`（直连官方 / 内置反代 / 自定义）+ 每档说明文案，点选即按档位回填两条基址；
  4. 保存时 `await saveTmdbMode(chosenMode)`，并 `mode.dispose()`。
  5. **顺手修掉一个既有缺陷**：保存回传串原本只有 `key / token / 图片基址` 三段，而解析端把第 3 段当 **API 基址** 用、又拿同一段当图片基址 → API 域名永远被图片域名覆盖（`p6_4` 就是修复前的残留现场：API 域名里出现了 `/t/p/3`）。修复为 `key / token / API 基址 / 图片基址` 四段，解析端对应取 `parts[2]`、`parts[3]`。

## 5. MAZHA 接入入口

- 我的 → 影视资料来源 → 「TMDB 影视资料」卡片 → 弹窗。
- 保存后仍走原有链路：`TmdbSettings.save` → `saveTmdbImageBase` → `invalidate(tmdbCredentialsProvider / tmdbImageBaseProvider / tmdbImageServiceProvider)`。解析、缓存、`TmdbPicture` 重试与回退**未改**。

## 6. 验证

| 项 | 结果 | 证据 |
| --- | --- | --- |
| 单测：三档基址、归一化边界、模式名往返 | PASS（7/7） | `test/tmdb_endpoint_test.dart` |
| 单测：凭据保存/掩码（回归） | PASS（9/9） | `test/tmdb_settings_test.dart` |
| `flutter analyze lib` | 0 error / 294 issues | — |
| 真机：三档切换 + 自动回填 | PASS | `p6_1` / `p6_2` / `p6_3` |
| 真机：直连档清空两栏（=官方默认） | PASS | `p6_5` |
| 真机：内置反代保存 → 重开仍是内置，且两栏为 `/3`、`/t/p` | PASS | `p6_6` |
| 真机：修复前的错误残留（API 域名被写成 `/t/p/3`） | 已修复 | `p6_4` |
| 无 VPN 真机连通性（搜索/发现/详情/演员/季集/图片全链） | NOT TESTED | 需在关闭 VPN 的网络环境跑一轮完整链路 |
| 自定义档的自有反代端到端 | PARTIAL | 只验证了回填与保存，没有可用自有反代实测拉数据 |

## 7. 未完成项与原因

- **无 VPN 全链路验证**：当前真机常年直连可用，无法证明「关掉 VPN 后靠反代可用」；需要一次切到受限网络 + 内置/自定义反代的实际拉取。
- **自有反代部署**：计划直接使用 TV 仓库同款方案（Cloudflare Worker / Vercel）部署一个属于本项目的反代，但需要在用户提供的账号下创建，属外部依赖，本轮未做。
- **MarcoMovie / MisaTV 仓库地址**：`danmo-jpg/MarcoMovie`、`wobuhui666/MisaTV` 两个推测地址均 404，尚未拿到正确仓库，故 P8/P10 的上游来源仍未落实。

## 8. 产物

- Release APK **2194**：`37,854,342 B`，SHA-256 `9071D6175BA44C704568E0401D9E3EA71BD731A8F936B4E9C569DD8E85305E46`，`versionCode=2194`。
- 证据目录：`docs/evidence/upstream_p6/`（6 张）。
