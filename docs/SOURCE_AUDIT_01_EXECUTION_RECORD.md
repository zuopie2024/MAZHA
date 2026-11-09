# SOURCE-AUDIT-01 执行记录

## 1. 基本信息

| 项 | 值 |
| --- | --- |
| 阶段 | SOURCE-AUDIT-01 执行阶段（只读审计） |
| 基线 | `M3CatVod` @ `3be2778`（main，`git status` clean），此前导航交付 `93ead88` |
| 设备 | SM-W9025 / 序列号 `RFCX61NMQQM`，Android（内屏 1856×2160） |
| 应用 | `com.m3catvod` 0.1.0，`lastUpdateTime=2026-11-09 18:54:04` |
| 测试时间 | 2026-11-09 19:20–19:30 |
| 测试人 | 自动化审计（只读，未改任何代码/订阅/用户数据） |

## 2. 测试范围

1. 从真机还原生效订阅的完整 48 站明细（key / name / type / api / ext 相关字段）。
2. 用内核自带 `probeSites()` 对可探针站点执行 `init → home → detail`（玩偶额外 `player`）。
3. 枚举订阅 jar 的类与结构，核对 jar 是否真正进入类加载路径。
4. 与准备阶段确认的订阅（`http://www.xn--sss604efuw.cc/tv`）交叉核对。

## 3. 数据来源

- 订阅原文：`http://www.xn--sss604efuw.cc/tv` → 19,951 B JPEG（配置 base64 藏在图片尾部）。
- 解码后 JSON：12,291 字节，`sites=48 / lives=6 / parses=0`，48 站全部 `type=3`。
- 运行时日志：`adb logcat -s M3CatVod:V`，19:24 段，含 54 条探针相关行。
- 设备文件：`/data/data/com.m3catvod/files/catvod/spider.jar`（1,399,753 B）。

## 4. 实际完成数量

| 项 | 完成 / 总数 | 说明 |
| --- | --- | --- |
| 站源明细还原 | **48 / 48** | key/name/type/api 完整，无补造 |
| 初始化探针 | 47 / 48 | 1 条 JS 源（dr_兔小贝）未进探针 |
| 首页探针 | 47 / 48 | 同上 |
| 详情探针 | 4 / 48 | 仅首页有内容的站点继续 |
| 播放探针 | 1 / 48 | 仅玩偶（探针内置） |
| 分类 / 搜索 | 0 / 48 | 探针不覆盖，本阶段禁止改代码扩探针 |
| jar 加载验证 | 完成 | 定位到 `;md5;` 404 公共缺陷 |

## 5. 未完成原因

- **分类、搜索、真实播放未逐站验证**：内核 `probeSites()` 只覆盖 home/detail（玩偶加 player）；本阶段授权明确"不修改任何生产代码"，因此没有扩写探针，也没有在 Dart 层批量调用 `category/search`。这三项统一标 **NOT_TESTED**。
- **3 条 JS 源未验证**：`probeSites` 的过滤条件会把 `.js` 源跳过，属已知能力缺口，标 **NOT_TESTED**。
- **20 个"首页为空"站点无法定性**：它们都能实例化，但 `homeContent(true)` 返回 0 条；是否依赖未加载的订阅 jar，需要在 jar 修复后重测，标 **BLOCKED**。

## 6. 关键结论（一句话）

48 站里只有 4 站首页有内容、3 站详情能返回播放列表；**17 站被同一个公共缺陷阻断**——`CatVodEngine.installSpiderJar` 未解析订阅 `spider` 字段里的 `;md5;<hash>`，导致请求 404、jar 从未加载。

## 7. 约束遵守声明

- 未修改任何生产代码（`git status` 仅 docs 变更）。
- 未修改订阅源、未替换或删除任何站源、未改动用户数据。
- 未升级依赖、未引入 Spider、未实现聚合搜索、未重构 CatVodEngine。
- 巴士动漫（Dm84）、玩偶哥哥、夸克链路只做只读验证，未触碰 `QuarkTvAuth` / `_playQuark*` / `pan_identity.dart` / 历史身份逻辑。
- 报告中未写入 Cookie / Token / 账号等敏感值。

## 8. P0 修复后复测记录（SOURCE-P0-01）

| 项 | 值 |
| --- | --- |
| 修复提交 | 见 `docs/SOURCE_P0_01_SPIDER_JAR_FIX.md`（代码 + 文档分开提交） |
| APK | 16,967,607 B / SHA-256 `99554523316475C03431A4BDA540E78923C9F10C10245622B9D9BCFB498C78BD` |
| 复测时间 | 2026-11-09 19:40–19:52 |
| 复测方式 | 内核既有 `probeSites()`（未新增调试代码），`adb logcat -s M3CatVod:V` 全量抓取 |
| 探针覆盖 | `probe done, tested=48`（48/48） |

修复前 → 修复后：可实例化 24→42、缺类 17→0、首页有内容 4→10、失败 23→6。

- 原 17 个缺类站点：6 站恢复出内容（MTV1 24 条、吃瓜 20、多多 24、奶酪 20、光影 20、seed 20），10 站变为"可实例化但首页 0 条"（UC、风云、YpanSo、BpanSo、有声小说、海绵、视界、MDrive、AiDj、瓜子），1 站（剧圈）转为源站 8 s 无响应。
- 仍失败：文采、奥特、立播、剧圈（超时）；cc（NPE）；糯米（`init` 签名不符）。
- 本次复测未做真实起播与分类/搜索验证（不在本阶段范围）。
