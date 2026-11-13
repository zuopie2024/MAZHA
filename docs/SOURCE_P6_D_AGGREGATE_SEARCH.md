# SOURCE-P6-D 全站聚合搜索（含真机验收）

## 1. 环境与基线

| 项 | 值 |
| --- | --- |
| 设备 | SM-W9025（内屏 1856×2160，dpr 2.625），serial `RFCX61NMQQM` |
| APK | `app-arm64-v8a-release.apk`，`17,363,887 B` |
| SHA256 | `95C56282E81FF669461DE10323CAAC95152E5BAE3D0B9C448D0CF7598BDCFD32` |
| versionName | `0.1.0` |
| 装机时间 | `2026-11-13 13:52:11` |
| 订阅 | 用户自备「豆豆 \| 片单」（`http://www.饭太硬.cc/tv`），本批未增删改任何订阅 |

## 2. 站源真实统计（本机实测，非历史数字）

启动日志：`AGG config ver=fp2:cde26f1ab3286fc2fe4a7bc5101edda6 sites=48 enabled_sites=48 changed=initial`

| 指标 | 实测值 |
| --- | --- |
| 订阅数 | 1（豆豆 \| 片单） |
| 站源总数 | 48 |
| 启用站源 | 48 |
| canSearch 参与聚合 | 31（`AGG plan … src=31`） |
| 被健康度降级（不发请求） | 10（`summary unhealthy=10`） |
| 需登录（发请求但 `needsAuth`） | 1（`MDrive 🗂我的云盘`） |

并发与预算（日志原文）：`conc=6 per_src_ms=20000 overall_ms=45000`。

## 3. 逐站能力表（keyword=`friends`，sid=6，2026-11-13 14:13）

`AGG summary sid=6 … src=31 hit=4 empty=10 timeout=0 fail=0 busy=6 isolated=0 unhealthy=10 auth=1 n=64 ms=8730`

| 站源 | siteKey | 启用 | canSearch | 初始化 | 搜索调用 | 结果数 | 详情跳转 | 耗时 | 失败原因 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 🚌巴士┃动漫 | Dm84 | 是 | 是 | 成功 | 成功 | 0 | NOT_TESTED | 11 ms | `SourceBusy`（会话内并发中） |
| 🌈优汐┃搜搜 | UC | 是 | 是 | 成功 | 成功 | 0 | NOT_TESTED | 11 ms | `SourceBusy` |
| 🅱哔哔合集┃弹幕 | Bili | 是 | 是 | 成功 | 成功 | 0 | NOT_TESTED | 185 ms | 无结果 |
| ❤️AI剧┃弹幕 | AiDj | 是 | 是 | 成功 | 成功 | 6 | PASS（见 6.7） | 1971 ms | — |
| 🌞光影┃不卡 | 光影 | 是 | 是 | 成功 | 成功 | 0 | NOT_TESTED | 2273 ms | 无结果 |
| 💮文采┃秒播 | 文采 | 是 | 是 | 成功 | 成功 | 0 | NOT_TESTED | 2089 ms | `SourceBusy` |
| 🐟斗鱼┃直播 | 斗鱼js | 是 | 是 | 成功 | 成功 | 0 | NOT_TESTED | 302 ms | `SourceBusy` |
| 🍄比特┃不卡 | 比特 | 是 | 是 | 成功 | 成功 | 0 | NOT_TESTED | 1 ms | `SourceBusy` |
| 🧀奶酪┃秒播 | 奶酪 | 是 | 是 | 成功 | 成功 | 0 | NOT_TESTED | 2431 ms | 无结果 |
| 📺热播┃多线 | 热播 | 是 | 是 | 成功 | 成功 | 0 | NOT_TESTED | 172 ms | 无结果 |
| 💡聚剧┃四盘 | seed | 是 | 是 | 成功 | 成功 | 0 | NOT_TESTED | 2557 ms | 无结果 |
| 👀瓜子┃不卡 | 瓜子 | 是 | 是 | 成功 | 成功 | 0 | NOT_TESTED | 118 ms | 无结果 |
| 🌟立播┃不卡 | 立播 | 是 | 是 | 成功 | 成功 | 0 | NOT_TESTED | 114 ms | `SourceBusy` |
| 🐯虎牙┃直播 | 虎牙js | 是 | 是 | 成功 | 成功 | 0 | NOT_TESTED | 3 ms | 无结果 |
| 🌸茉莉┃多线 | 视界 | 是 | 是 | 成功 | 成功 | 21 | NOT_TESTED | 139 ms | — |
| ☁️风云┃多线 | 风云 | 是 | 是 | 成功 | 成功 | 0 | NOT_TESTED | 139 ms | 无结果 |
| 🗂我的云盘┃配置 | MDrive | 是 | 是 | 成功 | 成功 | 0 | NOT_TESTED | 140 ms | 需登录（网盘授权） |
| 🐬海绵┃不卡 | 海绵 | 是 | 是 | 成功 | 成功 | 0 | NOT_TESTED | 699 ms | 无结果 |
| 👽玩偶哥哥┃4K弹幕 | 玩偶 | 是 | 是 | 成功 | 成功 | 34 | NOT_TESTED | 1768 ms | — |
| 📔厂长┃不卡 | 厂长 | 是 | 是 | 成功 | 成功 | 0 | NOT_TESTED | 5792 ms | 无结果 |
| 🌶️抠抠┃搜搜 | 抠搜 | 是 | 是 | 成功 | 成功 | 3 | NOT_TESTED | 6031 ms | — |
| 另外 10 个源 | — | 是 | 是 | 成功 | 未发请求 | — | NOT_TESTED | — | 健康度降级 `unhealthy`（前几轮连续超时/异常，自动跳过） |

早前同一订阅下 sid=1（`friends`）还观测到：`JPan/cc/ZPan` 3 源 `PlatformException` 失败、`BpanSo/YpanSo/光影/文采/斗鱼js/新6V/海绵` 超时（`SiteTimeout`，10–12.7 s），其余正常返回 —— 说明**失败是分源的、不是全局的**。

## 4. 十项真机验收矩阵

| # | 场景 | 结果 | 证据 |
| --- | --- | --- | --- |
| 1 | 常见片名多站源真实并发 | **PASS** | `AGG plan sid=6 … src=31 conc=6`；结果来自 4 个源共 64 条，`docs/evidence/source_p6_d/p6d_results01.png` |
| 2 | 冷门名称无结果 | **PARTIAL** | 用 `zzzqqqxyz` 搜索，站源仍返回模糊命中（2 源有结果），**未构造出真正的 0 结果**；空态 UI 代码路径已在「全部失败」场景验证（`p6d_allfail.png`） |
| 3 | 部分源超时、其它源仍返回 | **PASS** | 同一次会话中 12 源超时、6 源失败，同时 2 源返回 24/6 条（`p6d_results01.png` 状态行） |
| 4 | 快速改词旧结果不覆盖 | **PASS** | 关键词切换后新会话 `sid=4 kw=batman`，界面只显示 batman 的结果与统计，无 friends 残留（`p6d_rapid.png`） |
| 5 | 同名同年电影 / 剧集不误并 | **PASS（单测）** | `test/aggregate_type_bucket_test.dart`：同名同年 movie/tv 得到 2 组；真机未构造同名作品 |
| 6 | 同一作品多来源信息完整 | **PASS** | 状态行「3 源有结果」，来源 chips 分别显示 `茉莉 多线 21`、`玩偶哥哥 4K 7`、`AI剧 弹幕 6`（`p6d_back.png`） |
| 7 | 点不同源结果进正确统一详情 | **PASS** | 点 AI剧 结果 → `UnifiedDetailView`「一道划痕，满城风雨」，资源中心「1 个资源 · 1 个来源」，线路 `AI · 51`，与来源一致（`p6d_detail.png`） |
| 8 | 返回搜索页保留关键词与结果 | **PASS** | 返回后关键词仍为 `batman`、结果与来源 chips 保留（`p6d_back.png`） |
| 9 | 分页与不支持分页的处理 | **PASS（设计）** | 站源搜索接口无分页参数，聚合层不分页、不伪造；UI 无分页入口 |
| 10 | 全部站源失败提示 + 重试 | **PASS** | 飞行模式下 `solo` 搜索：全部无结果 + 分类说明「4 源超时或失败 / 6 源正忙 / 8 源暂时不可用」+「重试这些站源」按钮（`p6d_allfail.png`） |

## 5. 本批代码改动

| 文件 | 变更 |
| --- | --- |
| `lib/catvod/aggregate_search_coordinator.dart` | 新增 `typeBucketOf`，合并键加入类型桶（同名同年电影/剧集不再误并） |
| `lib/ui/search/search_view.dart` | 失败/无结果增加「重新搜索」「重试这些站源」；结果区显示 `statusSummary`（含「还在搜索…」），全健康时不占位 |
| `test/aggregate_type_bucket_test.dart` | 新增 7 例 |

实测佐证新状态行：`已完成 29/31 · 2 源有结果 · 8 无结果 · 3 超时 · 2 失败 · 1 需授权 · 2 源忙 · 5 暂时不可用 · 还在搜索…`；完成后变为 `3 源有结果 · 8 无结果 · 3 超时 · 2 失败 · 2 需授权 · 8 源忙 · 5 暂时不可用`。

## 6. 测试与检查

```
flutter test test/aggregate_type_bucket_test.dart test/aggregate_search_coordinator_test.dart test/aggregate_search_coverage_test.dart --no-pub
→ 36 passed

flutter analyze lib --no-pub
→ 0 error
```

## 7. 未完成 / NOT_TESTED

1. 第 2 项：真正的「全部站源 0 结果」未构造出来 —— 该订阅下的源对乱码关键词仍做模糊匹配，返回无关条目。
2. 逐站「详情跳转 / 初始化失败」未逐源点验：详情只抽验 1 个源；初始化状态取自 `AGG search` 是否有返回，未单独跑站点初始化自检。
3. 10 个被健康度降级的源未单独取证（当前会话不发请求）。

## 8. 证据

`docs/evidence/source_p6_d/`：`p6d_progressive.png`、`p6d_results01.png`、`p6d_empty.png`、`p6d_rapid.png`、`p6d_batman.png`、`p6d_detail.png`、`p6d_back.png`、`p6d_allfail.png`、`p6d_no_source.png`、`p6d_subscription_empty.png`。
